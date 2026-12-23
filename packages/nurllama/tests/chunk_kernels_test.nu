// nurllama/tests/chunk_kernels_test.nu — four kernels of a prefill chunk
// against what they must equal exactly:
//
//   lk_moe_sort      the assignments of random routings in (expert,
//                    assignment) order, each expert's segment and tiles, as
//                    the host sorts them
//   lk_matvec, f32   a batch (a warp for 4 rows × 8 positions on CUDA) gives
//                    the bits of the same positions one at a time
//   lk_gdp           a batch (prepared, then 32 columns a block on CUDA)
//                    gives the outputs and the state of the same positions
//                    one at a time, to the bit
//   lk_layernorm     the bits of one thread a row that adds it up from the
//                    first element to the last
//
// Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/chunk_kernels_test.nu /tmp/ck && /tmp/ck

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/nckern.nu`

: ~ i g_seed 12345

// A buffer was not made, or a copy to or from the device failed: whatever was
// compared after that was not the kernels' work, and no case passes.
: ~ b g_bad F

@ made GkBuf b → GkBuf {
    ? ( gk_buf_ok b ) {} { = g_bad T }
    ^ b
}

@ copied b ok → v { ? ok {} { = g_bad T } }

@ rnd i n → i {
    = g_seed % + * g_seed 1103515245 12345 2147483648
    ^ % / g_seed 65536 n
}

@ said s what i a i b b good → b {
    : b ok & good ! g_bad
    : String m ( string_from ? ok `  PASS ` `  FAIL ` )
    ( string_push_str m what )
    ( string_push_str m ` ` )
    ( string_push_int m a )
    ( string_push_str m ` x ` )
    ( string_push_int m b )
    ( nurl_println ( string_data m ) )
    ^ ok
}

// `nasn` picks of `ne` experts (those of the last `hot` alone when it is not
// 0: long segments, and experts with none).
@ sorted GpuKit kit i nasn i ne i hot i tn → b {
    : ( Vec i ) ids ( vec_new [i] )
    : ~ i a 0
    ~ < a nasn { ( vec_push [i] ids ? > hot 0 - - ne 1 ( rnd hot ) ( rnd ne ) ) = a + a 1 }
    : GkBuf idd ( made ( gk_dbuf_new kit nasn GK_I64 ) )
    : GkBuf perm ( made ( gk_dbuf_new kit nasn GK_I64 ) )
    : GkBuf seg ( made ( gk_dbuf_new kit + ne 1 GK_I64 ) )
    : GkBuf toff ( made ( gk_dbuf_new kit + ne 1 GK_I64 ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok & & ( gk_dbuf_upload_i kit idd ids ) ( lk_moe_sort kit idd perm seg toff nasn ne tn p ) ( lk_run p )
    : ( Vec i ) gp ( vec_zeroed [i] nasn )
    : ( Vec i ) gs ( vec_zeroed [i] + ne 1 )
    : ( Vec i ) gt ( vec_zeroed [i] + ne 1 )
    = ok & & & ok ( gk_dbuf_download_i kit perm gp ) ( gk_dbuf_download_i kit seg gs ) ( gk_dbuf_download_i kit toff gt )
    : ~ i at 0
    : ~ i tiles 0
    : ~ i e 0
    ~ & ok < e ne {
        = ok & == ( vec_at [i] gs e ) at == ( vec_at [i] gt e ) tiles
        : i at0 at
        = a 0
        ~ < a nasn {
            ? == ( vec_at [i] ids a ) e {
                = ok & ok == ( vec_at [i] gp at ) a
                = at + at 1
            } {}
            = a + a 1
        }
        = tiles + tiles / + - at at0 - tn 1 tn
        = e + e 1
    }
    ^ & & ok == ( vec_at [i] gs ne ) nasn == ( vec_at [i] gt ne ) tiles
}

@ floats GpuKit kit i n → GkBuf {
    : ( Vec u ) raw ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( bytes_push_f32_le raw / - # f32 ( rnd 2001 ) # f32 1000 # f32 737 ) = k + k 1 }
    : GkBuf b ( made ( gk_dbuf_new kit n GK_F32 ) )
    ( copied ( gk_dbuf_upload_bytes kit b ( slice_from_vec [u] raw ) ) )
    ^ b
}

@ bits GpuKit kit GkBuf b i n → ( Vec u ) {
    : ( Vec u ) v ( vec_zeroed [u] * 4 n )
    ( copied ( gk_dbuf_download_bytes kit b ( slice_from_vec [u] v ) ) )
    ^ v
}

@ batched GpuKit kit i rows i cols i batch → b {
    : b warp != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` )
    : LkW w @ LkW { 0 ( gk_bbuf_none ) ( floats kit * rows cols ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf x ( floats kit * batch cols )
    : GkBuf y1 ( made ( gk_dbuf_new kit * batch rows GK_F32 ) )
    : GkBuf y2 ( made ( gk_dbuf_new kit * batch rows GK_F32 ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok ( lk_matvec kit warp w 0 x 0 y1 0 rows cols batch p )
    : ~ i k 0
    ~ < k batch {
        = ok & ok ( lk_matvec kit warp w 0 x * k cols y2 * k rows rows cols 1 p )
        = k + k 1
    }
    = ok & ok ( lk_run p )
    : ( Vec u ) a ( bits kit y1 * batch rows )
    : ( Vec u ) b ( bits kit y2 * batch rows )
    : ~ i j 0
    ~ & ok < j ( vec_len [u] a ) { = ok == ( vec_at [u] a j ) ( vec_at [u] b j ) = j + j 1 }
    ^ ok
}

@ same GpuKit kit GkBuf a GkBuf b i n → b {
    : ( Vec u ) x ( bits kit a n )
    : ( Vec u ) y ( bits kit b n )
    : ~ b ok T
    : ~ i j 0
    ~ & ok < j ( vec_len [u] x ) { = ok == ( vec_at [u] x j ) ( vec_at [u] y j ) = j + j 1 }
    ^ ok
}

// lk_layernorm against one thread a row that adds it up from the first
// element to the last: the same bits.
@ normed GpuKit kit i n i batch → b {
    : GkBuf x ( floats kit * batch n )
    : GkBuf w ( floats kit n )
    : GkBuf o ( floats kit n )
    : GkBuf y1 ( made ( gk_dbuf_new kit * batch n GK_F32 ) )
    : GkBuf y2 ( made ( gk_dbuf_new kit * batch n GK_F32 ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok ( lk_layernorm kit x w o y1 n 0.00001 batch p )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `w` w ) ( gk_call_dev_in c `o` o ) ( gk_call_dev c `y` y2 )
    ( gk_call_i64 c `n` n ) ( gk_call_f64 c `eps` 0.00001 ) ( gk_call_i64 c `batch` batch )
    = ok & ok ( _lk_rec kit c `ck_norm` `if (gid < batch) {
    float mean = 0.0f;
    for (long long j = 0; j < n; j++) { mean += LD(x, gid * n + j); }
    mean = mean / n;
    float var = 0.0f;
    for (long long j = 0; j < n; j++) { float d = LD(x, gid * n + j) - mean; var += d * d; }
    float inv = rsqrtf(var / n + (float)eps);
    for (long long j = 0; j < n; j++) { ST(y, gid * n + j, (LD(x, gid * n + j) - mean) * inv * LD(w, j) + LD(o, j)); }
}` ( gk_grid batch 64 ) 64 p )
    = ok & ok ( lk_run p )
    ^ & ok ( same kit y1 y2 * batch n )
}

@ delta_product GpuKit kit i nh i r i n → b {
    : i dk 128
    : i dv 64
    : i C + * * nh dk + 1 r * * r nh dv
    : i ns * * nh dk dv
    : GkBuf x ( floats kit * n C )
    : GkBuf bt ( floats kit * * n r nh )
    : GkBuf al ( floats kit * n nh )
    : GkBuf dt ( floats kit nh )
    : GkBuf A ( made ( gk_dbuf_new kit nh GK_F32 ) )
    : ( Vec u ) rate ( vec_new [u] )
    : ~ i h 0
    ~ < h nh { ( bytes_push_f32_le rate - # f32 0.0 / # f32 + h 1 # f32 nh ) = h + h 1 }
    : GkBuf s0 ( floats kit ns )
    : GkBuf s1 ( made ( gk_dbuf_new kit ns GK_F32 ) )
    : GkBuf s2 ( made ( gk_dbuf_new kit ns GK_F32 ) )
    : GkBuf o1 ( made ( gk_dbuf_new kit * * n nh dv GK_F32 ) )
    : GkBuf o2 ( made ( gk_dbuf_new kit * * n nh dv GK_F32 ) )
    : GkBuf ws ( made ( gk_dbuf_new kit * * n nh ( lk_gdp_ws r ) GK_F32 ) )
    : GkBuf no ( gk_buf_none GK_F32 )
    : ~ b ok & & ( gk_dbuf_upload_bytes kit A ( slice_from_vec [u] rate ) ) ( gk_dbuf_copy kit s1 s0 ) ( gk_dbuf_copy kit s2 s0 )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    = ok & ok ( lk_gdp kit x bt al dt A - 0.0 4.0 s1 o1 ws nh dk dv r n no 0 -1 p )
    : ~ i k 0
    ~ < k n {
        = ok & ok ( lk_gdp kit ( gk_buf_view x * k C C ) ( gk_buf_view bt * k * r nh * r nh ) ( gk_buf_view al * k nh nh ) dt A - 0.0 4.0 s2 ( gk_buf_view o2 * k * nh dv * nh dv ) no nh dk dv r 1 no 0 -1 p )
        = k + k 1
    }
    = ok & ok ( lk_run p )
    ^ & & ok ( same kit o1 o2 * * n nh dv ) ( same kit s1 s2 ns )
}

@ main → i {
    : GpuKit kit ( gk_open 0 )
    ( copied ( gk_ok kit ) )
    : String m ( string_from `backend: ` )
    ( string_push_str m ( gk_backend kit ) )
    ( nurl_println ( string_data m ) )
    : ~ b ok T
    = ok & ( said `picks sorted by expert:` 5120 512 ( sorted kit 5120 512 0 16 ) ) ok
    = ok & ( said `picks sorted by expert:` 4096 256 ( sorted kit 4096 256 0 32 ) ) ok
    = ok & ( said `picks sorted by expert:` 8192 512 ( sorted kit 8192 512 0 16 ) ) ok
    = ok & ( said `picks sorted by expert:` 90 300 ( sorted kit 90 300 0 16 ) ) ok
    = ok & ( said `picks sorted by expert:` 1 4 ( sorted kit 1 4 0 16 ) ) ok
    = ok & ( said `picks of three experts sorted:` 5000 512 ( sorted kit 5000 512 3 16 ) ) ok
    = ok & ( said `picks of one expert sorted:` 257 1 ( sorted kit 257 1 0 32 ) ) ok
    = ok & ( said `f32 rows, 512 positions as one at a time:` 512 3072 ( batched kit 512 3072 512 ) ) ok
    = ok & ( said `f32 rows, 9 positions as one at a time:` 5 1024 ( batched kit 5 1024 9 ) ) ok
    = ok & ( said `f32 rows, 8 positions as one at a time:` 4 2048 ( batched kit 4 2048 8 ) ) ok
    = ok & ( said `f32 rows, 27 positions as one at a time:` 130 1056 ( batched kit 130 1056 27 ) ) ok
    = ok & ( said `delta rules, 64 positions as one at a time:` 24 3 ( delta_product kit 24 3 64 ) ) ok
    = ok & ( said `delta rules, 9 positions as one at a time:` 5 1 ( delta_product kit 5 1 9 ) ) ok
    = ok & ( said `delta rules, 33 positions as one at a time:` 2 4 ( delta_product kit 2 4 33 ) ) ok
    = ok & ( said `rows normed as from first to last:` 3072 1 ( normed kit 3072 1 ) ) ok
    = ok & ( said `rows normed as from first to last:` 3072 512 ( normed kit 3072 512 ) ) ok
    = ok & ( said `rows normed as from first to last:` 64 5 ( normed kit 64 5 ) ) ok
    = ok & ( said `rows normed as from first to last:` 130 40 ( normed kit 130 40 ) ) ok
    = ok & ( said `rows normed as from first to last:` 4096 3 ( normed kit 4096 3 ) ) ok
    = ok & ( said `rows normed as from first to last:` 4100 3 ( normed kit 4100 3 ) ) ok
    ^ ? ok 0 1
}
