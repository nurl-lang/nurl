// tests/exp_step_test.nu — a decode step's experts in q8_0 in two launches
// (kernels.nu: lk_experts_glu, lk_experts_down) against the four they stand in
// for (gate, up, silu(gate) · up, down): random weights in the slots' layout,
// the same bits. Prints a PASS line a shape; exit 1 when one fails.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`

: ~ i g_bad 0
: ~ i g_seed 12345

@ rnd i n → i {
    = g_seed % + * g_seed 1103515245 12345 2147483648
    ^ % / g_seed 256 n
}

// Rows of `cols` q8_0 values as the slots hold them: the row's f16 scales,
// then its quants.
@ weight GpuKit kit i rows i cols → LkW {
    : i nb / cols 32
    : i bytes * * rows nb 34
    : ( Vec u ) raw ( vec_zeroed [u] + bytes % - 0 bytes 4 )
    : ( Slice u ) w ( slice_from_vec [u] raw )
    : ~ i r 0
    ~ < r rows {
        : i at * * r nb 34
        : ~ i k 0
        ~ < k nb {
            // (a scale of 2^-11 to 2^-5)
            : i h + 4096 ( rnd 6144 )
            ( slice_put [u] w + at * 2 k # u & h 255 ) ( slice_put [u] w + + at * 2 k 1 # u / h 256 )
            = k + k 1
        }
        = k 0
        ~ < k * nb 32 { ( slice_put [u] w + + at * 2 nb k # u ( rnd 256 ) ) = k + k 1 }
        = r + r 1
    }
    : i nf / + bytes 3 4
    : GkBuf b ( gk_dbuf_new kit nf GK_F32 )
    ? ( gk_hbuf_upload_bytes kit ( gk_hbuf_of b 0 / bytes 2 F ) ( slice_window [u] w 0 bytes ) ) {} { = g_bad + g_bad 1 }
    ^ @ LkW { 8 ( gk_bbuf_of b 0 bytes ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
}

@ zeros GpuKit kit i n → GkBuf {
    : GkBuf b ( gk_dbuf_new kit n GK_F32 )
    ? ( gk_dbuf_upload_bytes kit b ( slice_from_vec [u] ( vec_zeroed [u] * 4 n ) ) ) {} { = g_bad + g_bad 1 }
    ^ b
}

// Values that are not each other's, of how many: −1 when a buffer did not
// come down, or holds nothing but zeros.
@ differ GpuKit kit GkBuf a GkBuf b i n → i {
    : ( Vec u ) x ( vec_zeroed [u] * 4 n )
    : ( Vec u ) y ( vec_zeroed [u] * 4 n )
    ? & ( gk_dbuf_download_bytes kit a ( slice_from_vec [u] x ) ) ( gk_dbuf_download_bytes kit b ( slice_from_vec [u] y ) ) {} { ^ -1 }
    : ~ i d 0
    : ~ i live 0
    : ~ i k 0
    ~ < k n {
        : i p ( slice_u32_le ( slice_from_vec [u] x ) * 4 k )
        ? != p ( slice_u32_le ( slice_from_vec [u] y ) * 4 k ) { = d + d 1 } {}
        ? != p 0 { = live + live 1 } {}
        = k + k 1
    }
    ^ ? < * 2 live n -1 d
}

@ shape GpuKit kit i d i ff i npos → v {
    : i K 8
    : i ne 11
    : i nasn * npos K
    : LkW g ( weight kit * ne ff d )
    : LkW u ( weight kit * ne ff d )
    : LkW w ( weight kit * ne d ff )
    : ( Vec i ) ids ( vec_new [i] )
    : ~ i k 0
    // (one assignment without an expert: its rows stay as they are)
    ~ < k nasn { ( vec_push [i] ids ? == k 5 -1 ( rnd ne ) ) = k + k 1 }
    : GkBuf eb ( gk_dbuf_new kit nasn GK_I64 )
    : ( Vec u ) xr ( vec_new [u] )
    = k 0
    ~ < k * npos d { ( bytes_push_u32_le xr # u32 ( f32_to_bits # f32 / - # f ( rnd 20001 ) 10000.0 5000.0 ) ) = k + k 1 }
    : GkBuf x ( gk_dbuf_new kit * npos d GK_F32 )
    : ~ b ok & ( gk_dbuf_upload_i kit eb ids ) ( gk_dbuf_upload_bytes kit x ( slice_from_vec [u] xr ) )
    : i nh * nasn ff
    : i no * nasn d
    : GkBuf h1 ( zeros kit nh )
    : GkBuf u1 ( zeros kit nh )
    : GkBuf o1 ( zeros kit no )
    : GkBuf h2 ( zeros kit nh )
    : GkBuf o2 ( zeros kit no )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    = ok & ok ( lk_matvec_experts_r kit g 0 x d h1 ff eb ff ff d K nasn p )
    = ok & ok ( lk_matvec_experts_r kit u 0 x d u1 ff eb ff ff d K nasn p )
    = ok & ok ( lk_silumul kit h1 u1 nh p )
    = ok & ok ( lk_matvec_experts kit w h1 ff o1 d eb d ff 1 nasn p )
    : b a ( lk_experts_glu kit g 0 u 0 x h2 eb ff ff d K nasn p )
    : b b2 ( lk_experts_down kit w h2 o2 eb d ff nasn p )
    = ok & ok ( lk_run p )
    : i dh ? & ok a ( differ kit h1 h2 nh ) -1
    : i do ? & ok b2 ( differ kit o1 o2 no ) -1
    : String m ( string_from ? & == dh 0 == do 0 `  PASS ` `  FAIL ` )
    ( string_push_int m d ) ( string_push_str m ` x ` ) ( string_push_int m ff ) ( string_push_str m `, positions: ` ) ( string_push_int m npos )
    ( string_push_str m `; other hidden values ` ) ( string_push_int m dh ) ( string_push_str m ` of ` ) ( string_push_int m nh )
    ( string_push_str m `, other outputs ` ) ( string_push_int m do ) ( string_push_str m ` of ` ) ( string_push_int m no )
    ( nurl_println ( string_data m ) )
    ? & == dh 0 == do 0 {} { = g_bad + g_bad 1 }
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? & ( gk_ok kit ) != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {} { ( nurl_println `  SKIP (no CUDA device)` ) ^ 0 }
    ( shape kit 2048 512 1 )
    ( shape kit 2048 512 2 )
    ( shape kit 2048 512 4 )
    ( shape kit 1024 256 1 )
    ( shape kit 1024 64 3 )
    ( shape kit 3072 512 1 )
    ^ ? == g_bad 0 0 1
}
