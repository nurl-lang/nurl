// nurllama/tests/topk_test.nu — lk_topk picks a row's top-k (id, logit)
// pairs by (logit desc, id asc), writes id -1 once a row runs out of
// candidates, and flags a row holding a NaN logit with id -2 in its first
// slot (the host path samples such a row itself: its insertion run keeps
// NaN candidates in an order the skip-NaN pick does not reproduce).
//
// Hand-written rows: plain, ties, running out, NaN first/last, all-NaN,
// and several rows at once — on both backends (the CPU backend runs the
// portable kernel, CUDA the warp one; both must agree).
//
// Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/topk_test.nu /tmp/tk && NURL_GPU=cpu /tmp/tk

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`

// 0x7FC00000 — a quiet NaN as an f32.
@ nanf32 → f32 { ^ ( bits_to_f32 2143289344 ) }

@ f32s ( Vec f32 ) v f a f b f c f d → ( Vec f32 ) {
    ( vec_push [f32] v a ) ( vec_push [f32] v b ) ( vec_push [f32] v c ) ( vec_push [f32] v d ) ^ v
}

@ i32s ( Vec i ) v i a i b i c i d → ( Vec i ) {
    ( vec_push [i] v a ) ( vec_push [i] v b ) ( vec_push [i] v c ) ( vec_push [i] v d ) ^ v
}

// One case: `count` rows of `vocab` logits (row-major), k picks. `exp0`
// holds each row's expected first-slot id (-2 NaN flag, -1 ran out, else
// the picked id); rows whose first slot is a real pick (>= 0) also check
// the full id row against `expids` and the value row against `expvals`
// (row-major, count·k entries; entries of unchecked rows are don't-care).
@ one GpuKit kit i vocab i count i k ( Vec f32 ) lg ( Vec i ) exp0 ( Vec i ) expids ( Vec f32 ) expvals → b {
    : ( Vec u ) raw ( vec_new [u] )
    : ~ i i 0
    ~ < i * count vocab { ( bytes_push_f32_le raw ( vec_at [f32] lg i ) ) = i + i 1 }
    : GkBuf logits ( gk_dbuf_new kit * count vocab GK_F32 )
    : GkBuf out_id ( gk_dbuf_new kit * count k GK_I64 )
    : GkBuf out_val ( gk_dbuf_new kit * count k GK_F32 )
    : b _u ( gk_dbuf_upload_bytes kit logits ( slice_from_vec [u] raw ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b warp != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` )
    : b ok ( lk_topk kit warp logits out_id out_val vocab count k p )
    : b _r ( lk_run p )
    ? ok {} { ( nurl_println `  FAIL the kernel did not run` ) ^ F }
    : ( Vec i ) gotids ( vec_zeroed [i] * count k )
    : b _d1 ( gk_dbuf_download_i kit out_id gotids )
    : ( Vec u ) gotv ( vec_zeroed [u] * * count k 4 )
    : b _d2 ( gk_dbuf_download_bytes kit out_val ( slice_from_vec [u] gotv ) )
    : ( Slice u ) gv ( slice_from_vec [u] gotv )
    : ~ i r 0
    ~ < r count {
        : i want0 ( vec_at [i] exp0 r )
        : i got0 ?? ( vec_get [i] gotids * r k ) { T x → x F → -99 }
        ? != want0 got0 {
            ( nurl_print `  FAIL row ` ) ( nurl_print_int r ) ( nurl_print ` first id want ` )
            ( nurl_print_int want0 ) ( nurl_print ` got ` ) ( nurl_print_int got0 ) ( nurl_println `` )
            ^ F
        } {}
        ? >= want0 0 {
            : ~ i j 0
            ~ < j k {
                : i wi ?? ( vec_get [i] expids + * r k j ) { T x → x F → -99 }
                : i gi ?? ( vec_get [i] gotids + * r k j ) { T x → x F → -99 }
                ? != wi gi {
                    ( nurl_print `  FAIL row ` ) ( nurl_print_int r ) ( nurl_print ` pick ` ) ( nurl_print_int j )
                    ( nurl_print ` want ` ) ( nurl_print_int wi ) ( nurl_print ` got ` ) ( nurl_print_int gi ) ( nurl_println `` )
                    ^ F
                } {}
                ? >= wi 0 {
                    : f wv ?? ( vec_get [f32] expvals + * r k j ) { T x → # f x F → -99.0 }
                    ? != ( f32_to_bits wv ) ( slice_u32_le gv * 4 + * r k j ) {
                        ( nurl_print `  FAIL row ` ) ( nurl_print_int r ) ( nurl_print ` pick ` ) ( nurl_print_int j ) ( nurl_println ` value bits differ` )
                        ^ F
                    } {}
                } {}
                = j + j 1
            }
        } {}
        = r + r 1
    }
    ^ T
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `topk_test: no compute device` ) ^ 2 }
    ( nurl_print `backend ` ) ( nurl_println ( gk_backend kit ) )
    : ~ i fails 0
    : ~ i cases 0
    // plain row: 3.0@1, 3.0@3 (tie → id order), 2.5@7
    : ( Vec f32 ) lg1 ( f32s ( vec_new [f32] ) 0.5 3.0 1.0 3.0 )
    ( vec_push [f32] lg1 -1.0 ) ( vec_push [f32] lg1 2.0 ) ( vec_push [f32] lg1 0.0 ) ( vec_push [f32] lg1 2.5 )
    ? ( one kit 8 1 3 lg1 ( i32s ( vec_new [i] ) 1 0 0 0 )
        ( i32s ( vec_new [i] ) 1 3 7 0 ) ( f32s ( vec_new [f32] ) 3.0 3.0 2.5 0.0 ) ) {} { = fails + fails 1 }
    = cases + cases 1
    // the same row running out: 8 picks then -1, -1
    : ( Vec i ) e2ids ( vec_new [i] )
    ( vec_push [i] e2ids 1 ) ( vec_push [i] e2ids 3 ) ( vec_push [i] e2ids 7 ) ( vec_push [i] e2ids 5 )
    ( vec_push [i] e2ids 2 ) ( vec_push [i] e2ids 0 ) ( vec_push [i] e2ids 6 ) ( vec_push [i] e2ids 4 )
    ( vec_push [i] e2ids -1 ) ( vec_push [i] e2ids -1 )
    : ( Vec f32 ) e2vals ( vec_new [f32] )
    ( vec_push [f32] e2vals 3.0 ) ( vec_push [f32] e2vals 3.0 ) ( vec_push [f32] e2vals 2.5 ) ( vec_push [f32] e2vals 2.0 )
    ( vec_push [f32] e2vals 1.0 ) ( vec_push [f32] e2vals 0.5 ) ( vec_push [f32] e2vals 0.0 ) ( vec_push [f32] e2vals -1.0 )
    ( vec_push [f32] e2vals 0.0 ) ( vec_push [f32] e2vals 0.0 )
    ? ( one kit 8 1 10 lg1 ( i32s ( vec_new [i] ) 1 0 0 0 ) e2ids e2vals ) {} { = fails + fails 1 }
    = cases + cases 1
    // NaN first: flagged -2
    : ( Vec f32 ) lg2 ( f32s ( vec_new [f32] ) ( nanf32 ) 1.0 2.0 3.0 )
    ? ( one kit 4 1 2 lg2 ( i32s ( vec_new [i] ) -2 0 0 0 ) ( vec_new [i] ) ( vec_new [f32] ) ) {} { = fails + fails 1 }
    = cases + cases 1
    // NaN last: flagged -2
    : ( Vec f32 ) lg3 ( f32s ( vec_new [f32] ) 1.0 2.0 ( nanf32 ) 0.0 )
    ? ( one kit 3 1 2 lg3 ( i32s ( vec_new [i] ) -2 0 0 0 ) ( vec_new [i] ) ( vec_new [f32] ) ) {} { = fails + fails 1 }
    = cases + cases 1
    // all NaN: flagged -2 (not -1)
    : ( Vec f32 ) lg4 ( vec_new [f32] )
    ( vec_push [f32] lg4 ( nanf32 ) )
    ( vec_push [f32] lg4 ( nanf32 ) )
    ? ( one kit 2 1 2 lg4 ( i32s ( vec_new [i] ) -2 0 0 0 ) ( vec_new [i] ) ( vec_new [f32] ) ) {} { = fails + fails 1 }
    = cases + cases 1
    // three rows at once: plain, NaN, plain
    : ( Vec f32 ) lg5 ( vec_new [f32] )
    ( vec_push [f32] lg5 1.0 ) ( vec_push [f32] lg5 4.0 ) ( vec_push [f32] lg5 2.0 ) ( vec_push [f32] lg5 3.0 )
    ( vec_push [f32] lg5 ( nanf32 ) ) ( vec_push [f32] lg5 1.0 ) ( vec_push [f32] lg5 2.0 ) ( vec_push [f32] lg5 3.0 )
    ( vec_push [f32] lg5 0.5 ) ( vec_push [f32] lg5 2.5 ) ( vec_push [f32] lg5 1.5 ) ( vec_push [f32] lg5 3.5 )
    : ( Vec i ) e5ids ( vec_new [i] )
    ( vec_push [i] e5ids 1 ) ( vec_push [i] e5ids 3 ) ( vec_push [i] e5ids 0 ) ( vec_push [i] e5ids 0 ) ( vec_push [i] e5ids 3 ) ( vec_push [i] e5ids 1 )
    : ( Vec f32 ) e5vals ( vec_new [f32] )
    ( vec_push [f32] e5vals 4.0 ) ( vec_push [f32] e5vals 3.0 ) ( vec_push [f32] e5vals 0.0 ) ( vec_push [f32] e5vals 0.0 ) ( vec_push [f32] e5vals 3.5 ) ( vec_push [f32] e5vals 2.5 )
    ? ( one kit 4 3 2 lg5 ( i32s ( vec_new [i] ) 1 -2 3 0 ) e5ids e5vals ) {} { = fails + fails 1 }
    = cases + cases 1
    ( nurl_print `picks: ` ) ( nurl_print_int - cases fails ) ( nurl_print ` of ` ) ( nurl_print_int cases ) ( nurl_println ` cases as expected` )
    ^ ? == fails 0 0 1
}
