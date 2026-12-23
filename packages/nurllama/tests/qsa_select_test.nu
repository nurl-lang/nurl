// nurllama/tests/qsa_select_test.nu — lk_qsa_select keeps exactly the blocks
// the counting rule keeps, and writes their tokens in the order lk_fattn_sel
// reads them.
//
// The rule: past its budget a position attends its topkb best-scoring blocks
// (the topkb largest scores; of equal ones the first by index) and its
// incomplete tail. Block k is kept when fewer than topkb blocks beat it — a
// higher score, or an equal one at a lower index. The kernel's idx row is
// the count, then the kept blocks' tokens in ascending order, then the tail
// ncb·kp … pos; within budget the count is 0 (the dense path). For the f32
// cache (mask 1) the same set is written as sel[b·maxpos + t].
//
// Random scores, from widely spread to one distinct value (ties everywhere),
// at positions below, at and past the budget, with empty and non-empty
// tails, one position and batches, on both backends: the CPU backend runs
// the serial quickselect and CUDA the block-parallel selection, and both must
// match the rule here — so the two paths agree with each other. Then the
// time a launch takes at decode and prefill shapes.
//
// Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/qsa_select_test.nu /tmp/qs && NURL_GPU=cpu /tmp/qs

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`

: ~ i g_seed 88172645463325252

@ rnd i m → i {
    = g_seed & + * g_seed 6364136223846793005 1442695040888963407 9223372036854775807
    ^ % >> g_seed 17 m
}

// Long rows picked from what their sample left (siftkern.nu), and those the
// whole-row kernel had to do.
: ~ i g_sifted 0

: ~ i g_whole 0

// How many of the row's ncb blocks beat each of them: a higher score, or an
// equal one at a lower index. The scores are the integers from −(distinct / 2)
// up (one, below), so they are counted by value.
@ ranks ( Vec f32 ) sc i row i ncb i distinct → ( Vec i ) {
    : ( Vec i ) over ( vec_zeroed [i] + distinct 1 )
    : ~ i k 0
    ~ < k ncb {
        : i v + # i ( vec_at [f32] sc + row k ) / distinct 2
        : b _a ( vec_set [i] over v + ( vec_at [i] over v ) 1 )
        = k + k 1
    }
    // (… and by value, the ones above it)
    : ~ i v - distinct 1
    ~ >= v 0 { : b _b ( vec_set [i] over v + ( vec_at [i] over v ) ( vec_at [i] over + v 1 ) ) = v - v 1 }
    : ( Vec i ) equal ( vec_zeroed [i] distinct )
    : ( Vec i ) out ( vec_new [i] )
    = k 0
    ~ < k ncb {
        : i x + # i ( vec_at [f32] sc + row k ) / distinct 2
        ( vec_push [i] out + ( vec_at [i] over + x 1 ) ( vec_at [i] equal x ) )
        : b _c ( vec_set [i] equal x + ( vec_at [i] equal x ) 1 )
        = k + k 1
    }
    ^ out
}

// The f32 a downloaded word holds, as bits, against an expected integer.
@ word_is ( Slice u ) gv i off i want → b {
    ^ == ( slice_u32_le gv off ) ( f32_to_bits # f32 want )
}

// One case: `batch` positions from pos0, block size kp, topkb blocks kept,
// `distinct` score values, mask 0 (the idx row) or 1 (the sel row). F when
// a row differs from the rule (it says which).
// The row is whole groups of four blocks, as the model makes them — but for
// a pos0 of 255, whose row is not: the block kernel does not take it.
@ one GpuKit kit i pos0 i batch i kp i topkb i distinct i mask → b {
    : i maxblk + * 4 / + / + pos0 batch kp 4 4 ? == pos0 255 1 0
    : i lmax + * topkb kp kp
    : i maxpos + + pos0 batch kp
    : ( Vec u ) raw ( vec_new [u] )
    : ( Vec f32 ) sc ( vec_new [f32] )
    : ~ i i 0
    ~ < i * batch maxblk {
        : f32 v # f32 - ( rnd distinct ) / distinct 2
        ( vec_push [f32] sc v ) ( bytes_push_f32_le raw v )
        = i + i 1
    }
    : GkBuf isc ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : GkBuf scr ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : GkBuf idx ( gk_dbuf_new kit * batch + lmax 1 GK_F32 )
    : GkBuf sel ( gk_dbuf_new kit * batch maxpos GK_F32 )
    : b _u ( gk_dbuf_upload_bytes kit isc ( slice_from_vec [u] raw ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b ok ( lk_qsa_select kit isc scr idx sel mask kp topkb lmax pos0 batch maxblk maxpos p )
    : b run_ok ( lk_run p )
    ? & ok run_ok {} { ( nurl_println `  FAIL the kernel did not run` ) ^ F }
    ? & & == mask 0 > maxblk SEL_MIN != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        : ~ i r 0
        ~ < r batch {
            : ( Vec u ) mark ( vec_zeroed [u] 4 )
            : b _m ( gk_dbuf_download_bytes kit ( gk_buf_view isc - * + r 1 maxblk 1 1 ) ( slice_from_vec [u] mark ) )
            ? == ( slice_u32_le ( slice_from_vec [u] mark ) 0 ) ( f32_to_bits 1.0 ) { = g_sifted + g_sifted 1 } { = g_whole + g_whole 1 }
            = r + r 1
        }
    } {}
    : ( Vec u ) got ( vec_zeroed [u] * * batch + lmax 1 4 )
    : b down_ok ( gk_dbuf_download_bytes kit idx ( slice_from_vec [u] got ) )
    ? down_ok {} { ( nurl_println `  FAIL the idx download failed` ) ^ F }
    : ( Slice u ) gv ( slice_from_vec [u] got )
    : ( Vec u ) gots ( vec_zeroed [u] * * batch maxpos 4 )
    : b down2_ok ( gk_dbuf_download_bytes kit sel ( slice_from_vec [u] gots ) )
    ? down2_ok {} { ( nurl_println `  FAIL the sel download failed` ) ^ F }
    : ( Slice u ) gsv ( slice_from_vec [u] gots )
    : ~ i b 0
    ~ < b batch {
        : i pos + pos0 b
        : i ncb / + pos 1 kp
        : i ib * b + lmax 1
        : i sb * b maxpos
        ? <= ncb topkb {
            // within budget: the dense path — count 0 (idx rows only; the
            // mask-1 path writes sel alone), every t ≤ pos attended
            ? == mask 0 {
                ? ( word_is gv * 4 ib 0 ) {} {
                    ( nurl_print `  FAIL dense count pos0 ` ) ( nurl_print_int pos0 ) ( nurl_println ` b ` ) ( nurl_print_int b )
                    ^ F
                }
            } {}
            ? == mask 1 {
                : ~ i t 0
                ~ < t maxpos {
                    : b want <= t pos
                    : f wantv ? want 1.0 0.0
                    ? != ( slice_u32_le gsv * 4 + sb t ) ( f32_to_bits wantv ) {
                        ( nurl_print `  FAIL dense sel pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` t ` ) ( nurl_print_int t ) ( nurl_println `` )
                        ^ F
                    } {}
                    = t + t 1
                }
            } {}
        } {
            // past the budget: the kept blocks' tokens, then the tail
            : ( Vec i ) toks ( vec_new [i] )
            : ( Vec i ) kept ( vec_new [i] )
            : ( Vec i ) rk ( ranks sc * b maxblk ncb distinct )
            : ~ i k 0
            ~ < k ncb {
                ? < ( vec_at [i] rk k ) topkb {
                    ( vec_push [i] kept k )
                    : ~ i j 0
                    ~ < j kp { ( vec_push [i] toks + * k kp j ) = j + j 1 }
                } {}
                = k + k 1
            }
            : ~ i t * ncb kp
            ~ <= t pos { ( vec_push [i] toks t ) = t + t 1 }
            : i n ( vec_len [i] toks )
            ? > n lmax { ( nurl_println `  FAIL the rule itself overflows lmax` ) ^ F } {}
            ? == mask 0 {
                ? ( word_is gv * 4 ib n ) {} {
                    ( nurl_print `  FAIL count pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` kp ` ) ( nurl_print_int kp )
                    ( nurl_print ` topkb ` ) ( nurl_print_int topkb ) ( nurl_print ` distinct ` ) ( nurl_print_int distinct )
                    ( nurl_print ` b ` ) ( nurl_print_int b ) ( nurl_print ` want ` ) ( nurl_print_int n ) ( nurl_println `` )
                    ^ F
                }
                : ~ i i 0
                ~ < i n {
                    ? ( word_is gv * 4 + + ib 1 i ( vec_at [i] toks i ) ) {} {
                        ( nurl_print `  FAIL token pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` kp ` ) ( nurl_print_int kp )
                        ( nurl_print ` topkb ` ) ( nurl_print_int topkb ) ( nurl_print ` distinct ` ) ( nurl_print_int distinct )
                        ( nurl_print ` b ` ) ( nurl_print_int b ) ( nurl_print ` i ` ) ( nurl_print_int i )
                        ( nurl_print ` want ` ) ( nurl_print_int ( vec_at [i] toks i ) ) ( nurl_println `` )
                        ^ F
                    }
                    = i + i 1
                }
            } {}
            ? == mask 1 {
                : ~ i t 0
                ~ < t maxpos {
                    // attended: the tail, or a kept block's token
                    : ~ b want & <= t pos >= t * ncb kp
                    : ~ i ki 0
                    ~ < ki ( vec_len [i] kept ) {
                        : i k ( vec_at [i] kept ki )
                        ? & >= t * k kp < t + * k kp kp { = want T } {}
                        = ki + ki 1
                    }
                    : f wantv ? want 1.0 0.0
                    ? != ( slice_u32_le gsv * 4 + sb t ) ( f32_to_bits wantv ) {
                        ( nurl_print `  FAIL sel pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` t ` ) ( nurl_print_int t ) ( nurl_println `` )
                        ^ F
                    } {}
                    = t + t 1
                }
            } {}
        }
        = b + b 1
    }
    ^ T
}

@ timed GpuKit kit i pos0 i batch i kp i topkb → v {
    : i maxblk * 4 / + / + pos0 batch kp 4 4
    : i lmax + * topkb kp kp
    : i maxpos + + pos0 batch kp
    : ( Vec u ) raw ( vec_new [u] )
    : ~ i i 0
    ~ < i * batch maxblk { ( bytes_push_f32_le raw # f32 ( rnd 1000003 ) ) = i + i 1 }
    : GkBuf isc ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : GkBuf scr ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : GkBuf idx ( gk_dbuf_new kit * batch + lmax 1 GK_F32 )
    : GkBuf sel ( gk_dbuf_new kit * batch maxpos GK_F32 )
    : b _u ( gk_dbuf_upload_bytes kit isc ( slice_from_vec [u] raw ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b _r ( lk_qsa_select kit isc scr idx sel 0 kp topkb lmax pos0 batch maxblk maxpos p )
    : b _w ( lk_run p )
    : i t0 ( monotonic_ns )
    : ~ i r 0
    ~ < r 5 { : b _x ( lk_run p ) = r + r 1 }
    : i dt / - ( monotonic_ns ) t0 5
    ( nurl_print `  pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` × ` ) ( nurl_print_int batch )
    ( nurl_print ` (ncb ` ) ( nurl_print_int / pos0 kp ) ( nurl_println `): ` ) ( nurl_print_int / dt 1000 ) ( nurl_println ` µs a launch` )
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `qsa_select_test: no compute device` ) ^ 2 }
    ( nurl_print `backend ` ) ( nurl_println ( gk_backend kit ) )
    : ~ i fails 0
    : ~ i cases 0
    : ( Vec i ) ds ( vec_new [i] ) ( vec_push [i] ds 1000000 ) ( vec_push [i] ds 50 ) ( vec_push [i] ds 3 ) ( vec_push [i] ds 1 )
    : ~ i di 0
    ~ < di ( vec_len [i] ds ) {
        : i d ( vec_at [i] ds di )
        // mask 0, the idx row: below, at and past the budget; empty and
        // non-empty tails; one position, a batch, a batch past one block;
        // two block sizes; a large topkb.
        ? ( one kit 20 1 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 31 1 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 35 1 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 36 1 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 100 3 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 1000 8 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 5000 17 4 8 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 100 2 64 3 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 255 2 64 3 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 5000 3 64 3 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 100 1 4 512 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 3000 2 4 512 d 0 ) {} { = fails + fails 1 }
        // long rows: a thread's keys past one group of sixteen, the blocks
        // of 512 threads, a chunk
        ? ( one kit 40003 1 4 512 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 140002 1 4 512 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 9000 40 4 512 d 0 ) {} { = fails + fails 1 }
        // the last position of a window of 1 048 576: the longest row there is
        ? ( one kit 1048575 1 4 512 d 0 ) {} { = fails + fails 1 }
        = cases + cases 16
        // mask 1, the f32 cache's sel row (the serial path on both backends)
        ? ( one kit 20 1 4 8 d 1 ) {} { = fails + fails 1 }
        ? ( one kit 35 2 4 8 d 1 ) {} { = fails + fails 1 }
        ? ( one kit 1000 3 4 8 d 1 ) {} { = fails + fails 1 }
        = cases + cases 3
        = di + di 1
    }
    // the longest rows a block of 256 threads takes, and the first it does
    // not, sixteen at once, every score the same: one digit counts a whole
    // warp's keys
    ? ( one kit - * QSA_SEL_MAX 4 20 16 4 512 1 0 ) {} { = fails + fails 1 }
    ? ( one kit * QSA_SEL_MAX 4 16 4 512 1 0 ) {} { = fails + fails 1 }
    // … and of blocks of one position: the longest whose warps count whole,
    // the first counted by halves, a window of 1 048 576, the longest there
    // is, and the first the serial walk takes; equal scores, then others
    = di 0
    ~ < di 2 {
        : i d ? == di 0 1 1000000
        ? ( one kit - * 2 QSA_SEL_MAX 8 2 1 2048 d 0 ) {} { = fails + fails 1 }
        ? ( one kit * 2 QSA_SEL_MAX 2 1 2048 d 0 ) {} { = fails + fails 1 }
        ? ( one kit 1048574 2 1 2048 d 0 ) {} { = fails + fails 1 }
        = di + di 1
    }
    ? ( one kit - * 4 QSA_SEL_MAX 8 1 1 2048 1 0 ) {} { = fails + fails 1 }
    ? ( one kit * 4 QSA_SEL_MAX 1 1 2048 1 0 ) {} { = fails + fails 1 }
    = cases + cases 10
    ( nurl_print `selections: ` ) ( nurl_print_int - cases fails ) ( nurl_print ` of ` ) ( nurl_print_int cases ) ( nurl_println ` cases as the rule` )
    // (both ways taken: rows of many scores, and of one, whose sample says nothing)
    ? != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {
        ( nurl_print `long rows: ` ) ( nurl_print_int g_sifted ) ( nurl_print ` picked from what a sample left, ` ) ( nurl_print_int g_whole ) ( nurl_println ` whole` )
        ? | < g_sifted 4 < g_whole 4 { = fails + fails 1 ( nurl_println `  FAIL one of the two ways was not taken` ) } {}
    } {}
    // decode-shaped (one position) and prefill-shaped launches, kp 4
    : ( Vec i ) ps ( vec_new [i] ) ( vec_push [i] ps 16384 ) ( vec_push [i] ps 65536 ) ( vec_push [i] ps 262144 )
    : ~ i pi 0
    ~ < pi ( vec_len [i] ps ) {
        ( timed kit ( vec_at [i] ps pi ) 1 4 512 )
        ( timed kit ( vec_at [i] ps pi ) 64 4 512 )
        = pi + pi 1
    }
    // … and blocks of one position, up to a window of 1 048 576
    ( timed kit 40000 1 1 2048 )
    ( timed kit 65000 1 1 2048 )
    ( timed kit 131000 1 1 2048 )
    ( timed kit 262000 1 1 2048 )
    ( timed kit 1048000 1 1 2048 )
    ( timed kit 1048000 32 1 2048 )
    ^ ? == fails 0 0 1
}
