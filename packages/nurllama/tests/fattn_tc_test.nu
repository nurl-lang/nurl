// nurllama/tests/fattn_tc_test.nu — prefill attention on the tensor cores
// (lk_fattn_tc) against lk_fattn, on random queries, keys and values: heads
// of 64 (f16), 128 and 256, one to sixteen query heads a kv head, f16 and q4 rows,
// causal or not, with and without a window, chunks that fill their last
// block and chunks that do not.
//
// The two sum the same products, one with the queries and the softmax in
// f16: an output may differ by 4e-3 of the largest one. (f16 keeps 11 bits,
// and a sum has as many terms as there are keys.)
//
// Run from the package root (it needs a device with tensor cores):
//   ./tests/fattn_tc_test.sh

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/time.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`
$ `src/fattn_tc.nu`

: ~ i g_seed 88172645463325252

@ rnd → f {
    = g_seed & + * g_seed 6364136223846793005 1442695040888963407 9223372036854775807
    ^ - / # f % >> g_seed 17 65536 32768.0 1.0
}

@ noise GpuKit kit i n → GkBuf {
    : ( Vec f ) v ( vec_zeroed [f] n )
    : ~ i k 0
    ~ < k n { ( vec_set [f] v k ( rnd ) ) = k + k 1 }
    : GkBuf b ( gk_dbuf_new kit n GK_F32 )
    ? ( gk_dbuf_upload kit b v ) {} { ^ ( gk_buf_none GK_F32 ) }
    ^ b
}

: ~ i g_bad 0

: ~ i g_ran 0

@ one GpuKit kit i kvt i hd i nh i nkv i npos0 i batch i window i causal i time → v {
    : i kvd * nkv hd
    : i keys + npos0 batch
    : i words / + * keys ( lk_kv_row_bytes kvt kvd ) 3 4
    : GkBuf q ( noise kit * * batch nh hd )
    : GkBuf kf ( noise kit * keys kvd )
    : GkBuf vf ( noise kit * keys kvd )
    : GkBuf kc ( gk_dbuf_new kit words GK_F32 )
    : GkBuf vc ( gk_dbuf_new kit words GK_F32 )
    : GkBuf a ( gk_dbuf_new kit * * batch nh hd GK_F32 )
    : GkBuf b ( gk_dbuf_new kit * * batch nh hd GK_F32 )
    : GkBuf part ( gk_dbuf_new kit ( lk_fattn_part_len batch nh nkv hd ) GK_F32 )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b filled & & ( gk_buf_ok q ) ( gk_buf_ok kf ) ( gk_buf_ok vf )
    : ~ b ok ? == kvt 16 & ( lk_kv_put16 kit kc kf 0 kvd * keys kvd p ) ( lk_kv_put16 kit vc vf 0 kvd * keys kvd p )
    & ( lk_kv_putq kit kvt kc kf 0 * keys kvd kvd p ) ( lk_kv_putq kit kvt vc vf 0 * keys kvd kvd p )
    = ok & ok filled
    : f scale / 4.0 # f hd
    // (causal: the count takes in the first position's own key)
    : i n0 ? == causal 1 + npos0 1 npos0
    = ok & ok ( lk_fattn kit kvt q kc vc a part nh nkv hd n0 batch scale window causal p )
    = ok & ok ( lk_run p )
    : ( Vec f ) x ( vec_zeroed [f] * * batch nh hd )
    = ok & ok ( gk_dbuf_download kit a x )
    : ~ ( Vec GkLaunch ) t ( vec_new [GkLaunch] )
    ? ( lk_fattn_tc_ok kit kvt nh nkv hd batch ) {} { = ok F }
    = ok & ok ( lk_fattn_tc kit kvt q kc vc b nh nkv hd n0 batch scale window causal t )
    = ok & ok ( lk_run t )
    : ( Vec f ) y ( vec_zeroed [f] * * batch nh hd )
    = ok & ok ( gk_dbuf_download kit b y )
    : ~ f top 0.0
    : ~ f far 0.0
    : ~ i k 0
    ~ < k ( vec_len [f] x ) {
        : f u ( vec_at [f] x k )
        : f w ( vec_at [f] y k )
        : f m ? < u 0.0 - 0.0 u u
        : f e ? < u w - w u - u w
        ? > m top { = top m } {}
        ? > e far { = far e } {}
        // (a NaN fails the case, whatever comes after it)
        ? == e e {} { = ok F }
        = k + k 1
    }
    : f rel ? > top 0.0 / far top 1.0
    : b good & ok <= rel 0.004
    = g_ran + g_ran 1
    ? good {} { = g_bad + g_bad 1 }
    ? | ! good == time 1 {
        : ~ String s ( string_from ? good `ok   ` `FAR  ` )
        ( string_push_str s ? == kvt 16 `f16 hd ` `q4 hd ` ) ( string_push_int s hd ) ( string_push_str s ` heads ` ) ( string_push_int s nh ) ( string_push_str s `/` ) ( string_push_int s nkv )
        ( string_push_str s ` at ` ) ( string_push_int s npos0 ) ( string_push_str s ` + ` ) ( string_push_int s batch ) ( string_push_str s ` window ` ) ( string_push_int s window ) ( string_push_str s ` causal ` ) ( string_push_int s causal )
        ( string_push_str s `: ` ) ( string_push_float s rel )
        ? == time 1 {
            : b _s ( gk_sync kit )
            : ~ i t0 ( monotonic_ns )
            : b _r ( lk_run p )
            : b _s2 ( gk_sync kit )
            ( string_push_str s `, us ` ) ( string_push_int s / - ( monotonic_ns ) t0 1000 )
            = t0 ( monotonic_ns )
            : b _r3 ( lk_run t )
            : b _s3 ( gk_sync kit )
            ( string_push_str s ` against ` ) ( string_push_int s / - ( monotonic_ns ) t0 1000 )
        } {}
        ( nurl_println ( string_data s ) )
    } {}
}

@ main → i {
    // the text for heads of 256, as it was when each was written out
    ( nurl_print `text f16 ` ) ( nurl_println ( string_data ( sha256_hex ( string_data ( _fa_tc_body 16 256 1 ) ) ) ) )
    ( nurl_print `text q4 ` ) ( nurl_println ( string_data ( sha256_hex ( string_data ( _fa_tc_body 4 256 1 ) ) ) ) )
    : GpuKit kit ( gk_open_best )
    // (only the card may be a reason to skip: shapes the kernel refuses fail)
    ? ( gk_tensor_cores kit ) {} { ( nurl_println `no tensor cores` ) ^ 0 }
    : ~ i t 0
    ~ < t 2 {
        : i kvt ? == t 0 16 4
        : ~ i h ? == t 0 64 128
        ~ <= h 256 {
            : ~ i g 1
            ~ <= g 16 {
                ( one kit kvt h * 2 g 2 0 64 0 1 0 )
                ( one kit kvt h * 2 g 2 777 100 0 1 0 )
                ( one kit kvt h * 2 g 2 777 100 200 1 0 )
                ( one kit kvt h g 1 300 33 0 0 0 )
                = g * 2 g
            }
            = h * h 2
        }
        = t + t 1
    }
    // (not eight a block: 3 of 3, 2 of 6, 2 of 5)
    ( one kit 16 128 18 2 777 100 0 1 0 )
    ( one kit 4 256 12 1 777 100 200 1 0 )
    ( one kit 16 64 20 2 0 64 0 1 0 )
    ( one kit 16 128 32 2 32768 4096 0 1 1 )
    ( one kit 16 128 32 8 32768 4096 0 1 1 )
    ( nurl_print_int - g_ran g_bad ) ( nurl_print ` of ` ) ( nurl_print_int g_ran ) ( nurl_println ` within the bound` )
    ^ g_bad
}
