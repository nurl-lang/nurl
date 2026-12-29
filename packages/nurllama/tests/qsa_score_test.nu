// nurllama/tests/qsa_score_test.nu — lk_qsa_score writes each past-budget
// position's block scores: position b (pos0 + b) sees ncb = (pos + 1) / kp
// complete blocks, and while ncb ≤ topkb it attends every earlier position
// (nothing scored, isc untouched); past it block k < ncb scores
// Σ_h relu(q[b, h] · pool[k]) / √dhi over the nhi indexer heads.
//
// The host recomputes every score from the same inputs (same j order, same
// relu, same divide) and compares within a 1% relative tolerance (CUDA
// contracts the dot product into fmaf, the CPU and host don't, and
// cancellation in the random inputs amplifies the difference); positions
// within budget must leave isc at its sentinel. Random queries and pools
// with negative entries (relu clamps), at positions below, at and past the
// budget, one position and batches, several nhi·dhi shapes — on both
// backends (the CPU backend runs the serial body, CUDA the shared-memory
// block body).
//
// A chunk of 16 positions or more is scored as a product on CUDA
// (nl_qsa_score_t), and that must be the other kernel's result to the bit:
// each such case also scores its positions one launch each and compares the
// words.
//
// And the pooled keys: `n` positions' raw keys fed a few at a time, with the
// last block in the ring only (lk_qsa_keep) and a part of a batch taken back
// and fed again as a refused draft is, give the bits of all fed at once — for
// blocks of 4 and for blocks longer than what a step takes back.
//
// Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/qsa_score_test.nu /tmp/qs && NURL_GPU=cpu /tmp/qs

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/bytes.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`

: ~ i g_seed 88172645463325252

@ rnd i m → i {
    = g_seed & + * g_seed 6364136223846793005 1442695040888963407 9223372036854775807
    ^ % >> g_seed 17 m
}

// The f32 a downloaded word holds, as bits, against an expected f32.
@ word_is ( Slice u ) gv i off f32 want → b {
    ^ == ( slice_u32_le gv off ) ( f32_to_bits want )
}

// The f32 a downloaded or uploaded word holds.
@ word_f32 ( Slice u ) gv i off → f32 { ^ ( bits_to_f32 ( slice_u32_le gv off ) ) }

// One case: `batch` positions from pos0, nhi heads of dhi dims, block size
// kp, topkb blocks kept. F when a score differs from the host recomputation
// (it says which), or a within-budget position touched isc.
@ one GpuKit kit i pos0 i batch i nhi i dhi i kp i topkb → b {
    : i maxblk + / + pos0 batch kp 1
    : i nq * nhi dhi
    // queries: batch · nhi · dhi floats, row-major (b, h, j)
    : ( Vec u ) qraw ( vec_new [u] )
    : ( Vec f32 ) qv ( vec_new [f32] )
    : ~ i i 0
    ~ < i * batch nq {
        : f32 v # f32 - ( rnd 2000001 ) 1000000
        ( vec_push [f32] qv v ) ( bytes_push_f32_le qraw v )
        = i + i 1
    }
    // pool: maxblk · dhi floats, row-major (k, j)
    : ( Vec u ) praw ( vec_new [u] )
    : ( Vec f32 ) pv ( vec_new [f32] )
    : ~ i i 0
    ~ < i * maxblk dhi {
        : f32 v # f32 - ( rnd 2000001 ) 1000000
        ( vec_push [f32] pv v ) ( bytes_push_f32_le praw v )
        = i + i 1
    }
    : GkBuf iq ( gk_dbuf_new kit * batch nq GK_F32 )
    : GkBuf pool ( gk_dbuf_new kit * maxblk dhi GK_F32 )
    : GkBuf isc ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : b _u1 ( gk_dbuf_upload_bytes kit iq ( slice_from_vec [u] qraw ) )
    : b _u2 ( gk_dbuf_upload_bytes kit pool ( slice_from_vec [u] praw ) )
    // sentinel-fill isc so within-budget positions are provably untouched
    : ( Vec u ) sent ( vec_new [u] )
    : ~ i i 0
    ~ < i * batch maxblk { ( bytes_push_f32_le sent -777.0 ) = i + i 1 }
    : b _u3 ( gk_dbuf_upload_bytes kit isc ( slice_from_vec [u] sent ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b ok ( lk_qsa_score kit iq pool isc nhi dhi kp topkb pos0 batch maxblk p )
    : b run_ok ( lk_run p )
    ? & ok run_ok {} { ( nurl_println `  FAIL the kernel did not run` ) ^ F }
    : ( Vec u ) got ( vec_zeroed [u] * * batch maxblk 4 )
    : b down_ok ( gk_dbuf_download_bytes kit isc ( slice_from_vec [u] got ) )
    ? down_ok {} { ( nurl_println `  FAIL the isc download failed` ) ^ F }
    : ( Slice u ) gv ( slice_from_vec [u] got )
    : ~ i b 0
    ~ < b batch {
        : i pos + pos0 b
        : i ncb / + pos 1 kp
        ? <= ncb topkb {
            // within budget: isc must stay at the sentinel
            : ~ i k 0
            ~ < k maxblk {
                ? ( word_is gv * 4 + * b maxblk k # f32 -777.0 ) {} {
                    ( nurl_print `  FAIL within-budget pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` b ` ) ( nurl_print_int b )
                    ( nurl_print ` k ` ) ( nurl_print_int k ) ( nurl_println ` touched isc` )
                    ^ F
                }
                = k + k 1
            }
        } {
            // past the budget: every k < ncb scored, k ≥ ncb untouched
            : ~ i k 0
            ~ < k maxblk {
                ? < k ncb {
                    // host recomputation: same j order, same relu, same divide
                    : ~ f32 s 0.0
                    : ~ i h 0
                    ~ < h nhi {
                        : ~ f32 d 0.0
                        : ~ i j 0
                        ~ < j dhi {
                            = d + d * ( vec_at [f32] qv + * + * b nhi h dhi j ) ( vec_at [f32] pv + * k dhi j )
                            = j + j 1
                        }
                        ? > d 0.0 { = s + s d } {}
                        = h + h 1
                    }
                    : f32 want # f32 / # f s ( float_sqrt # f dhi )
                    // Relative tolerance: CUDA contracts d += q*p into
                    // fmaf while the CPU and host keep separate multiply
                    // and add. With random inputs the dot product's
                    // positive and negative terms cancel, amplifying the
                    // per-operation rounding difference — so the two
                    // backends can differ by far more than a few ulps.
                    // A logic error (wrong index, wrong window, missing
                    // relu) moves the result by a factor, not a fraction.
                    : f32 got ( bits_to_f32 ( slice_u32_le gv * 4 + * b maxblk k ) )
                    : f fgot # f got
                    : f fwant # f want
                    : ~ f fdiff - fgot fwant
                    ? < fdiff 0.0 { = fdiff - 0.0 fdiff } {}
                    : ~ f fmag ? < fwant 0.0 - 0.0 fwant fwant
                    ? < fmag 1.0 { = fmag 1.0 } {}
                    ? <= fdiff * fmag 0.01 {} {
                        ( nurl_print `  FAIL score pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` nhi ` ) ( nurl_print_int nhi )
                        ( nurl_print ` dhi ` ) ( nurl_print_int dhi ) ( nurl_print ` kp ` ) ( nurl_print_int kp )
                        ( nurl_print ` topkb ` ) ( nurl_print_int topkb ) ( nurl_print ` b ` ) ( nurl_print_int b )
                        ( nurl_print ` k ` ) ( nurl_print_int k )
                        ( nurl_print ` got_bits ` ) ( nurl_print_int ( f32_to_bits got ) )
                        ( nurl_print ` want_bits ` ) ( nurl_print_int ( f32_to_bits want ) )
                        ( nurl_println ` outside tolerance` )
                        ^ F
                    }
                } {
                    ? ( word_is gv * 4 + * b maxblk k # f32 -777.0 ) {} {
                        ( nurl_print `  FAIL past-ncb pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` b ` ) ( nurl_print_int b )
                        ( nurl_print ` k ` ) ( nurl_print_int k ) ( nurl_println ` touched isc` )
                        ^ F
                    }
                }
                = k + k 1
            }
        }
        = b + b 1
    }
    ^ T
}

// `batch` positions from pos0 scored by one launch and by one launch each:
// the same words everywhere, within the budget and past ncb too.
@ same_bits GpuKit kit i pos0 i batch i nhi i dhi i kp i topkb → b { ^ ( same_bits_w kit pos0 0 batch nhi dhi kp topkb F ) }

// … for the positions b0 … of a chunk at pos0, and with a weight a (position,
// head). The launches of one position get views that begin at theirs, so
// nothing but the one launch takes b0.
@ same_bits_w GpuKit kit i pos0 i b0 i batch i nhi i dhi i kp i topkb b wd → b {
    : i maxblk + / + + pos0 b0 batch kp 1
    : i nq * nhi dhi
    : i rows + b0 batch
    : ( Vec u ) qraw ( vec_new [u] )
    : ~ i i 0
    ~ < i * rows nq { ( bytes_push_f32_le qraw # f32 / # f - ( rnd 2000001 ) 1000000 777777.0 ) = i + i 1 }
    : ( Vec u ) praw ( vec_new [u] )
    = i 0
    ~ < i * maxblk dhi { ( bytes_push_f32_le praw # f32 / # f - ( rnd 2000001 ) 1000000 555555.0 ) = i + i 1 }
    : ( Vec u ) sent ( vec_new [u] )
    = i 0
    ~ < i * batch maxblk { ( bytes_push_f32_le sent -777.0 ) = i + i 1 }
    : ( Vec u ) wraw ( vec_new [u] )
    = i 0
    ~ < i * rows nhi { ( bytes_push_f32_le wraw # f32 / # f + ( rnd 1000000 ) 1 999999.0 ) = i + i 1 }
    : GkBuf iq ( gk_dbuf_new kit * rows nq GK_F32 )
    : GkBuf wts ( gk_dbuf_new kit * rows nhi GK_F32 )
    : GkBuf pool ( gk_dbuf_new kit * maxblk dhi GK_F32 )
    : GkBuf one ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : GkBuf each ( gk_dbuf_new kit * batch maxblk GK_F32 )
    : ~ b ok ( gk_dbuf_upload_bytes kit iq ( slice_from_vec [u] qraw ) )
    = ok & ok ( gk_dbuf_upload_bytes kit wts ( slice_from_vec [u] wraw ) )
    = ok & ok ( gk_dbuf_upload_bytes kit pool ( slice_from_vec [u] praw ) )
    = ok & ok ( gk_dbuf_upload_bytes kit one ( slice_from_vec [u] sent ) )
    = ok & ok ( gk_dbuf_upload_bytes kit each ( slice_from_vec [u] sent ) )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    = ok & ok ( lk_qsa_score_w kit iq ? wd wts ( gk_buf_none GK_F32 ) pool one nhi dhi kp topkb pos0 b0 batch maxblk p )
    = i 0
    ~ < i batch {
        : i at + b0 i
        : GkBuf wat ? wd ( gk_buf_view wts * at nhi nhi ) ( gk_buf_none GK_F32 )
        = ok & ok ( lk_qsa_score_w kit ( gk_buf_view iq * at nq nq ) wat pool ( gk_buf_view each * i maxblk maxblk ) nhi dhi kp topkb + pos0 at 0 1 maxblk p )
        = i + i 1
    }
    = ok & ok ( lk_run p )
    : ( Vec u ) g1 ( vec_zeroed [u] * * batch maxblk 4 )
    : ( Vec u ) g2 ( vec_zeroed [u] * * batch maxblk 4 )
    = ok & ok ( gk_dbuf_download_bytes kit one ( slice_from_vec [u] g1 ) )
    = ok & ok ( gk_dbuf_download_bytes kit each ( slice_from_vec [u] g2 ) )
    ? ok {} { ( nurl_println `  FAIL the kernels did not run` ) ^ F }
    : ( Slice u ) v1 ( slice_from_vec [u] g1 )
    : ( Slice u ) v2 ( slice_from_vec [u] g2 )
    : ~ i diff 0
    : ~ i scored 0
    = i 0
    ~ < i * batch maxblk {
        : i w ( slice_u32_le v2 * 4 i )
        ? == w ( slice_u32_le v1 * 4 i ) {} { = diff + diff 1 }
        ? == w ( f32_to_bits # f32 -777.0 ) {} { = scored + scored 1 }
        = i + i 1
    }
    : ~ i want 0
    = i 0
    ~ < i batch {
        : i ncb / + + + pos0 b0 i 1 kp
        ? > ncb topkb { = want + want ncb } {}
        = i + i 1
    }
    // (both could be wrong the same way, where one launch is no other kernel:
    // three positions against the host's own sum, weights by its own index)
    : f den ( float_sqrt # f * dhi ? wd nhi 1 )
    : ~ i off 0
    = i 0
    ~ < i ? < batch 3 batch 3 {
        : i at + b0 i
        : i ncb / + + pos0 at 1 kp
        : ~ i k 0
        ~ < k ? > ncb topkb ncb 0 {
            : ~ f sum 0.0
            : ~ i h 0
            ~ < h nhi {
                : ~ f d 0.0
                : ~ i j 0
                ~ < j dhi {
                    = d + d * # f ( word_f32 ( slice_from_vec [u] qraw ) * 4 + * + * at nhi h dhi j ) # f ( word_f32 ( slice_from_vec [u] praw ) * 4 + * k dhi j )
                    = j + j 1
                }
                : f w ? wd # f ( word_f32 ( slice_from_vec [u] wraw ) * 4 + * at nhi h ) 1.0
                ? > d 0.0 { = sum + sum * w d } {}
                = h + h 1
            }
            : f e - # f ( word_f32 v1 * 4 + * i maxblk k ) / sum den
            ? & < e 0.0001 > e -0.0001 {} { = off + off 1 }
            = k + k 1
        }
        = i + i 1
    }
    ? & & == diff 0 == scored want == off 0 { ^ T } {}
    ( nurl_print `  FAIL one launch against one each: pos0 ` ) ( nurl_print_int pos0 ) ( nurl_print ` b0 ` ) ( nurl_print_int b0 ) ( nurl_print ` batch ` ) ( nurl_print_int batch )
    ( nurl_print ? wd ` weighted` `` )
    ( nurl_print ` nhi ` ) ( nurl_print_int nhi ) ( nurl_print ` dhi ` ) ( nurl_print_int dhi )
    ( nurl_print `: words that differ ` ) ( nurl_print_int diff ) ( nurl_print `, off the host's ` ) ( nurl_print_int off ) ( nurl_print `, scored ` ) ( nurl_print_int scored ) ( nurl_print ` of ` ) ( nurl_print_int want ) ( nurl_println `` )
    ^ F
}

// The raw keys `v` of positions at … at + n − 1, pooled.
@ feed GpuKit kit GkBuf ring GkBuf w GkBuf pool ( Vec u ) v i hd i kp i at i n b wrong → b {
    : ( Vec u ) part ( vec_new [u] )
    ( vec_extend_range [u] part v * * 4 hd at * * 4 hd n )
    // (`wrong`: all but the first position's are not theirs)
    ? wrong { : ~ i k * 4 hd ~ < k ( vec_len [u] part ) { ( vec_set [u] part k # u ( rnd 100 ) ) = k + k 1 } } {}
    : GkBuf fresh ( gk_dbuf_new kit * hd n GK_F32 )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok ( gk_dbuf_upload_bytes kit fresh ( slice_from_vec [u] part ) )
    = ok & ok ( lk_qsa_pool kit ring fresh w pool hd kp / hd 2 10000.0 0.000001 at ( gk_buf_none GK_F32 ) 0 0 0 n p )
    = ok & ok ( lk_qsa_keep kit ring fresh hd kp at n p )
    ^ & ok ( lk_run p )
}

@ pooled GpuKit kit i hd i kp i n → b {
    : i nb / n kp
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k * n hd { ( bytes_push_u32_le v # u32 ( f32_to_bits # f32 / - # f ( rnd 2001 ) 1000.0 500.0 ) ) = k + k 1 }
    : ( Vec u ) ones ( vec_new [u] )
    = k 0
    ~ < k hd { ( bytes_push_u32_le ones # u32 ( f32_to_bits # f32 + 1.0 / # f k 100.0 ) ) = k + k 1 }
    : GkBuf w ( gk_dbuf_new kit hd GK_F32 )
    : GkBuf ra ( gk_dbuf_new kit * hd ( lk_qsa_ring kp ) GK_F32 )
    : GkBuf rb ( gk_dbuf_new kit * hd ( lk_qsa_ring kp ) GK_F32 )
    : GkBuf pa ( gk_dbuf_new kit * hd + nb 1 GK_F32 )
    : GkBuf pb ( gk_dbuf_new kit * hd + nb 1 GK_F32 )
    : ~ b ok & ( gk_dbuf_upload_bytes kit w ( slice_from_vec [u] ones ) ) ( feed kit ra w pa v hd kp 0 n F )
    : ~ i at 0
    : ~ i turn 0
    ~ & ok < at n {
        : i want + 1 % * turn 3 5
        : i take ? < - n at want - n at want
        // (now and then all but the first of them are refused)
        : b back & > take 1 == % turn 3 1
        = ok ( feed kit rb w pb v hd kp at take back )
        = at + at ? back 1 take
        = turn + turn 1
    }
    : ( Vec u ) a ( vec_zeroed [u] * * 4 hd nb )
    : ( Vec u ) b2 ( vec_zeroed [u] * * 4 hd nb )
    = ok & & ok ( gk_dbuf_download_bytes kit ( gk_buf_view pa 0 * hd nb ) ( slice_from_vec [u] a ) ) ( gk_dbuf_download_bytes kit ( gk_buf_view pb 0 * hd nb ) ( slice_from_vec [u] b2 ) )
    : ~ i bad 0
    : ~ i live 0
    = k 0
    ~ < k ( vec_len [u] a ) {
        ? != ( vec_at [u] a k ) ( vec_at [u] b2 k ) { = bad + bad 1 } {}
        ? != # i ( vec_at [u] a k ) 0 { = live + live 1 } {}
        = k + k 1
    }
    ? & & ok == bad 0 > live * hd nb { ^ T } {}
    ( nurl_print `  pooled keys, blocks of ` ) ( nurl_print_int kp ) ( nurl_print `: other bytes ` ) ( nurl_print_int bad ) ( nurl_print ` of ` ) ( nurl_print_int ( vec_len [u] a ) ) ( nurl_println `` )
    ^ F
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `qsa_score_test: no compute device` ) ^ 2 }
    ( nurl_print `backend ` ) ( nurl_println ( gk_backend kit ) )
    : ~ i fails 0
    : ~ i cases 0
    // below, at and past the budget; one position and batches; several
    // nhi·dhi shapes (the CUDA path caps nhi·dhi at 4096 for shared memory,
    // the CPU path has no cap); negative entries exercise the relu.
    ? ( one kit 20 1 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 31 1 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 35 1 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 36 1 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 100 3 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 1000 8 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 5000 17 4 128 4 8 ) {} { = fails + fails 1 }
    = cases + cases 7
    // other head/dim shapes
    ? ( one kit 100 2 1 64 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 100 2 2 32 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 100 2 8 64 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 100 2 4 256 4 8 ) {} { = fails + fails 1 }
    ? ( one kit 100 2 16 128 4 8 ) {} { = fails + fails 1 }
    = cases + cases 5
    // other block sizes and budgets
    ? ( one kit 100 2 4 128 64 3 ) {} { = fails + fails 1 }
    ? ( one kit 255 2 4 128 64 3 ) {} { = fails + fails 1 }
    ? ( one kit 100 1 4 128 4 512 ) {} { = fails + fails 1 }
    ? ( one kit 3000 2 4 128 4 512 ) {} { = fails + fails 1 }
    = cases + cases 4
    // a shape past the CUDA shared cap (nhi·dhi > 4096) falls back to serial
    ? ( one kit 100 2 64 128 4 8 ) {} { = fails + fails 1 }
    = cases + cases 1
    // a large context (64K positions, maxblk 16384, nblocks 2048) exercises
    // the warp-cooperative grid dimensions at scale
    ? ( one kit 65536 1 4 128 4 512 ) {} { = fails + fails 1 }
    = cases + cases 1
    // a chunk against its positions one by one, to the bit: whole tiles and
    // part ones of positions and of keys, a budget that ends inside the
    // chunk, every shape a tile holds and one it does not
    ? ( same_bits kit 5000 16 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( same_bits kit 5000 37 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( same_bits kit 16 64 4 128 4 8 ) {} { = fails + fails 1 }
    ? ( same_bits kit 1900 300 4 128 4 512 ) {} { = fails + fails 1 }
    ? ( same_bits kit 900 20 1 32 1 16 ) {} { = fails + fails 1 }
    ? ( same_bits kit 900 33 8 64 4 16 ) {} { = fails + fails 1 }
    ? ( same_bits kit 900 48 5 96 3 16 ) {} { = fails + fails 1 }
    ? ( same_bits kit 900 18 4 256 4 16 ) {} { = fails + fails 1 }
    ? ( same_bits kit 0 512 4 128 4 16 ) {} { = fails + fails 1 }
    = cases + cases 9
    // so many keys that a block takes several groups of positions for a run
    // of them (QSA_BLOCKS): even shares, and a last one that is smaller, with
    // a part group and a budget that ends inside the chunk
    ? ( same_bits kit 20000 64 1 32 1 2048 ) {} { = fails + fails 1 }
    ? ( same_bits kit 19900 300 4 32 1 20000 ) {} { = fails + fails 1 }
    = cases + cases 2
    // a part of a chunk, from b0 on; and with weights
    ? ( same_bits_w kit 5000 17 37 4 128 4 8 F ) {} { = fails + fails 1 }
    ? ( same_bits_w kit 5000 0 37 4 128 1 8 T ) {} { = fails + fails 1 }
    ? ( same_bits_w kit 900 21 48 5 96 3 16 T ) {} { = fails + fails 1 }
    ? ( same_bits_w kit 19900 40 300 4 32 1 20050 T ) {} { = fails + fails 1 }
    ? ( same_bits_w kit 5000 3 5 4 128 1 8 T ) {} { = fails + fails 1 }
    = cases + cases 5
    ? ( pooled kit 128 4 203 ) {} { = fails + fails 1 }
    ? ( pooled kit 128 32 203 ) {} { = fails + fails 1 }
    ? ( pooled kit 96 5 77 ) {} { = fails + fails 1 }
    = cases + cases 3
    ( nurl_print `scores: ` ) ( nurl_print_int - cases fails ) ( nurl_print ` of ` ) ( nurl_print_int cases ) ( nurl_println ` cases as the host recomputation` )
    ^ ? == fails 0 0 1
}
