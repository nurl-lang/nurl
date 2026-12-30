// packages/video/src/enc_code.nu — a macroblock's coefficients: from the
// prediction to levels, and to the samples a decoder will have.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_idct.nu`
$ `h264_inter.nu`
$ `h264_mb.nu`
$ `h264_recon.nu`
$ `enc_pen.nu`
$ `enc_dct.nu`
$ `enc_trellis.nu`
$ `enc_state.nu`

// How far a coefficient is rounded up to the next level, of 64 parts.
@ __en_round b intra i shift → i { ^ / << ? intra 21 11 shift 64 }

@ __en_step4 inout E4Scene sc i qp f lambda → E4Step { ^ @ E4Step { ( slice_window [i32] . sc factors4 * 16 qp 16 ) + 15 / qp 6 . sc worths4 / lambda # f E4_BIT } }

@ __en_step8 inout E4Scene sc i qp f lambda → E4Step { ^ @ E4Step { ( slice_window [i32] . sc factors8 * 64 qp 64 ) + 16 / qp 6 . sc worths8 / lambda # f E4_BIT } }

// Whether the block's few ones are worth less than saying so: none is above
// 1, and they are far apart. A score for the run of zeros before each; 9 is
// always worth it.
@ __en_score ( Slice i32 ) lev i k ( Slice i ) scan i most → i {
    : ~ i score 0
    : ~ i run 0
    : ~ b any F
    : ~ i j - most 1
    ~ >= j 0 {
        : i v # i ( slice_at [i32] lev + k ( slice_at [i] scan j ) )
        ? == v 0 { = run + run 1 } {
            ? | > v 1 < v -1 { ^ 9 } {}
            ? any { = score + score ( __en_far run most ) } {}
            = any T
            = run 0
        }
        = j - j 1
    }
    ? any { = score + score ( __en_far run most ) } {}
    ^ score
}

@ __en_far i run i most → i {
    : i r ? == most 64 / run 4 run
    ^ ? == r 0 3 ? < r 3 2 ? < r 6 1 0
}

// ── One block ───────────────────────────────────────────────────────

// The levels of a block of 4 × 4 whose coefficients are at 16 · n: cat 1, 2
// or 4. `left` and `top` are its neighbours' counts. What it is better than
// nothing by goes to `gain`.
simd @ _e4_levels4 inout E4Work w inout E4Scene sc i cat i n E4Step q i round H4Counts near inout f gain ( Slice u ) state → b {
    : ( Slice i32 ) c ( slice_from_vec [i32] . w c )
    : ( Slice i32 ) lev ( slice_from_vec [i32] . w lev )
    : i k * 16 n
    ? ! ( _e4_quant c k 16 . q factors # i32 ? . w careful << 1 - . q shift 1 round # i32 . q shift lev ) { ^ F } {}
    ? ! . w careful { ^ T } {}
    : i none ? != 0 & . . w k kind H4_INTRA 1 0
    : i flag + + 85 * 4 cat + ? < . near left 0 none ? > . near left 0 1 0 * 2 ? < . near top 0 none ? > . near top 0 1 0
    : i s # i ( slice_at [u] state flag )
    : i skip - # i ( slice_at [i32] . sc price ^^ s 1 ) # i ( slice_at [i32] . sc price s )
    : f got ( _e4_trellis c lev k cat ? == cat 2 16 15 ( slice_window [i] . . sc h scan4 ? == cat 2 0 32 ? == cat 2 16 15 ) . . sc h places8 q state . sc price skip . w ways )
    = gain + gain got
    ^ > got 0.0
}

// …of 8 × 8 at 64 · n.
simd @ _e4_levels8 inout E4Work w inout E4Scene sc i n E4Step q i round inout f gain ( Slice u ) state → b {
    : ( Slice i32 ) c ( slice_from_vec [i32] . w c )
    : ( Slice i32 ) lev ( slice_from_vec [i32] . w lev )
    : i k * 64 n
    ? ! ( _e4_quant c k 64 . q factors # i32 ? . w careful << 1 - . q shift 1 round # i32 . q shift lev ) { ^ F } {}
    ? ! . w careful { ^ T } {}
    : f got ( _e4_trellis c lev k 5 64 ( slice_window [i] . . sc h scan8 0 64 ) . . sc h places8 q state . sc price 0 . w ways )
    = gain + gain got
    ^ > got 0.0
}

// ── Luma from a prediction ──────────────────────────────────────────

// Code the difference to the prediction in `guess`, with one transform or
// the other, and put the outcome where the picture is made.
simd @ _e4_luma inout E4Work w inout E4Scene sc b eight ( Slice u ) state → v {
    : ( Slice u ) guess ( slice_from_vec [u] . w guess )
    : i at . . w k at_y
    : i step . . sc h step
    : i qp . w qp
    : b intra != 0 & . . w k kind H4_INTRA
    : ( Slice i32 ) lev ( slice_from_vec [i32] . w lev )
    = . . w k kind | & . . w k kind ~ H4_DCT8 ? eight H4_DCT8 0
    : ~ i cbp 0
    : ~ i coded 0
    : ~ i total 0
    : E4Step q ? eight ( __en_step8 sc qp . w lambda ) ( __en_step4 sc qp . w lambda )
    : i round ( __en_round intra . q shift )
    : ~ i n 0
    ~ < n 4 {
        : i qx & n 1
        : i qy >> n 1
        : i from + at + * * 8 qy step * 8 qx
        : i to + * 128 qy * 8 qx
        : ~ i some 0
        : ~ f gain 0.0
        : ~ i score 0
        ? eight {
            ( _e4_fdct8 . sc y from step guess to 16 ( slice_from_vec [i32] . w c ) * 64 n )
            ? ( _e4_levels8 w sc n q round gain state ) {
                = some 15
                ? ! . w careful { = score ( __en_score lev * 64 n ( slice_window [i] . . sc h scan8 0 64 ) 64 ) } {}
            } {}
        } {
            ( _e4_fdct4x4 . sc y from step guess to 16 ( slice_from_vec [i32] . w c ) * 64 n )
            : ~ i j 0
            ~ < j 4 {
                : i x + * 2 qx & j 1
                : i y + * 2 qy >> j 1
                : b any ( _e4_levels4 w sc 2 + * 4 n j q round ( _h4_mb_counts . w k . sc h 0 4 x y ) gain state )
                ( _h4_mb_set_count . w k . sc h + * 4 y x ? any 1 0 )
                ? any {
                    = some | some << 1 j
                    ? ! . w careful { = score + score ( __en_score lev * 16 + * 4 n j ( slice_window [i] . . sc h scan4 0 16 ) 16 ) } {}
                } {}
                = j + j 1
            }
        }
        // a quarter with next to nothing in it is better left as it is
        ? & != some 0 ? . w careful < gain * 3.0 . w lambda & ! intra < score 4 { = some 0 } { = total + total score }
        ? != some 0 {
            = cbp | cbp << 1 n
            : ~ i j 0
            ~ < j 4 {
                : i place + * 4 + * 2 qy >> j 1 + * 2 qx & j 1
                : b on != 0 & >> some j 1
                ( _h4_mb_set_count . w k . sc h place ? on 1 0 )
                ? on { = coded | coded << 1 place } {}
                = j + j 1
            }
        } {
            : ~ i j 0
            ~ < j 4 { ( _h4_mb_set_count . w k . sc h + * 4 + * 2 qy >> j 1 + * 2 qx & j 1 0 ) = j + j 1 }
        }
        = n + n 1
    }
    ? & & ! . w careful ! intra < total 6 {
        = cbp 0
        = coded 0
        = n 0
        ~ < n 16 { ( _h4_mb_set_count . w k . sc h n 0 ) = n + n 1 }
    } {}
    = . . w k cbp | & . . w k cbp 1584 cbp
    ( slice_put [i32] . . . sc h m coded . . w k addr # i32 coded )
    // what the decoder makes of it
    ( _h4_copy guess 0 16 . . . sc h r y at step 16 16 )
    ? == cbp 0 { ^ } {}
    : ( Slice i32 ) coef ( slice_from_vec [i32] . . w k coef )
    : ( Slice i32 ) scale ? eight ( _h4_scale8 . . sc h scales 0 qp ) ( _h4_scale4 . . sc h scales 0 qp )
    = n 0
    ~ < n 4 {
        ? != 0 & >> cbp n 1 {
            : i from + at + * * 8 >> n 1 step * 8 & n 1
            ? eight {
                ( _e4_scale lev * 64 n 64 scale # i32 6 coef )
                ( _h4_add8 coef * 64 n . . . sc h r y from step )
            } {
                : ~ i j 0
                ~ < j 4 {
                    : i b4 + * 4 n j
                    : i x + * 2 & n 1 & j 1
                    : i y + * 2 >> n 1 >> j 1
                    ? != 0 & >> coded + * 4 y x 1 {
                        ( _e4_scale lev * 16 b4 16 scale # i32 4 coef )
                        ( _h4_add4 coef * 16 b4 . . . sc h r y + at + * * 4 y step * 4 x step )
                    } {}
                    = j + j 1
                }
            }
        } {}
        = n + n 1
    }
}

// ── Luma from its neighbours ────────────────────────────────────────

// A block of 4 × 4 or a quarter, predicted where the picture is made: code
// the difference and add it. `n` in decoding order; answers whether there is
// any.
simd @ _e4_block4 inout E4Work w inout E4Scene sc i n i at ( Slice u ) state → b {
    : i step . . sc h step
    : i x | & n 1 & >> n 1 2
    : i y | & >> n 1 1 & >> n 2 2
    : E4Step q ( __en_step4 sc . w qp . w lambda )
    ( _e4_fdct4 . sc y at step . . . sc h r y at step ( slice_from_vec [i32] . w c ) * 16 n )
    : ~ f gain 0.0
    : b any ( _e4_levels4 w sc 2 n q ( __en_round T . q shift ) ( _h4_mb_counts . w k . sc h 0 4 x y ) gain state )
    ( _h4_mb_set_count . w k . sc h + * 4 y x ? any 1 0 )
    ? any {
        : ( Slice i32 ) coef ( slice_from_vec [i32] . . w k coef )
        ( _e4_scale ( slice_from_vec [i32] . w lev ) * 16 n 16 ( _h4_scale4 . . sc h scales 0 . w qp ) # i32 4 coef )
        ( _h4_add4 coef * 16 n . . . sc h r y at step )
    } {}
    ^ any
}

simd @ _e4_block8 inout E4Work w inout E4Scene sc i n i at ( Slice u ) state → b {
    : i step . . sc h step
    : E4Step q ( __en_step8 sc . w qp . w lambda )
    ( _e4_fdct8 . sc y at step . . . sc h r y at step ( slice_from_vec [i32] . w c ) * 64 n )
    : ~ f gain 0.0
    : b any ( _e4_levels8 w sc n q ( __en_round T . q shift ) gain state )
    : i place + * 2 & n 1 * 4 & n 2
    : i one ? any 1 0
    ( _h4_mb_set_count . w k . sc h place one ) ( _h4_mb_set_count . w k . sc h + place 1 one )
    ( _h4_mb_set_count . w k . sc h + place 4 one ) ( _h4_mb_set_count . w k . sc h + place 5 one )
    ? any {
        : ( Slice i32 ) coef ( slice_from_vec [i32] . . w k coef )
        ( _e4_scale ( slice_from_vec [i32] . w lev ) * 64 n 64 ( _h4_scale8 . . sc h scales 0 . w qp ) # i32 6 coef )
        ( _h4_add8 coef * 64 n . . . sc h r y at step )
    } {}
    ^ any
}

// The macroblock as a whole, predicted where the picture is made.
simd @ _e4_whole inout E4Work w inout E4Scene sc ( Slice u ) state → v {
    : i at . . w k at_y
    : i step . . sc h step
    : i qp . w qp
    : ( Slice i32 ) c ( slice_from_vec [i32] . w c )
    : ( Slice i32 ) lev ( slice_from_vec [i32] . w lev )
    : ( Slice i32 ) coef ( slice_from_vec [i32] . . w k coef )
    : E4Step q ( __en_step4 sc qp . w lambda )
    : i round ( __en_round T . q shift )
    : ~ i n 0
    ~ < n 4 {
        : i from + at + * * 8 >> n 1 step * 8 & n 1
        ( _e4_fdct4x4 . sc y from step . . . sc h r y from step c * 64 n )
        = n + n 1
    }
    : b first ( _e4_luma_dc c ( slice_window [i32] lev E4_DC 16 ) # i ( slice_at [i32] . q factors 0 ) round . q shift )
    : ~ i coded 0
    : ~ f gain 0.0
    = n 0
    ~ < n 16 {
        : i x | & n 1 & >> n 1 2
        : i y | & >> n 1 1 & >> n 2 2
        : b any ( _e4_levels4 w sc 1 n q round ( _h4_mb_counts . w k . sc h 0 4 x y ) gain state )
        ( _h4_mb_set_count . w k . sc h + * 4 y x ? any 1 0 )
        ? any { = coded | coded << 1 + * 4 y x } {}
        = n + n 1
    }
    ? & . w careful < gain * 8.0 . w lambda { = coded 0 } {}
    ? == coded 0 {
        = n 0
        ~ < n 16 { ( _h4_mb_set_count . w k . sc h n 0 ) = n + n 1 }
    } {}
    = . . w k cbp | & . . w k cbp 1584 | ? != coded 0 15 0 ? first 256 0
    ( slice_put [i32] . . . sc h m coded . . w k addr # i32 coded )
    : ( Slice i32 ) scale ( _h4_scale4 . . sc h scales 0 qp )
    ? != coded 0 {
        = n 0
        ~ < n 16 {
            : i x | & n 1 & >> n 1 2
            : i y | & >> n 1 1 & >> n 2 2
            ? != 0 & >> coded + * 4 y x 1 {
                ( slice_put [i32] lev * 16 n # i32 0 )
                ( _e4_scale lev * 16 n 16 scale # i32 4 coef )
            } {}
            = n + n 1
        }
    } {}
    ? first {
        : ( Slice i32 ) dc ( slice_from_vec [i32] . . w k dc )
        = n 0
        ~ < n 16 { ( slice_put [i32] dc n ( slice_at [i32] lev + E4_DC n ) ) = n + n 1 }
        ( _h4_luma_dc dc # i ( slice_at [i32] scale 0 ) coef )
    } {}
    ? | first != coded 0 { ( _h4_add_luma . w k . sc h . . . sc h r y at step ) } {}
}

// ── Chroma ──────────────────────────────────────────────────────────

// Code both chroma planes against their predictions in `guess`.
simd @ _e4_chroma inout E4Work w inout E4Scene sc ( Slice u ) state → v {
    : i at . . w k at_c
    : i step / . . sc h step 2
    : i qp . w qp_c
    : b intra != 0 & . . w k kind H4_INTRA
    : ( Slice u ) guess ( slice_from_vec [u] . w guess )
    : ( Slice i32 ) c ( slice_from_vec [i32] . w c )
    : ( Slice i32 ) lev ( slice_from_vec [i32] . w lev )
    : ( Slice i32 ) coef ( slice_from_vec [i32] . . w k coef )
    : E4Step q ( __en_step4 sc qp . w lambda )
    : i round ( __en_round intra . q shift )
    : ~ i some 0
    : ~ i first 0
    : ~ f gain 0.0
    : ~ i score 0
    : ~ i comp 0
    ~ < comp 2 {
        : ( Slice u ) s ? == comp 0 . sc cb . sc cr
        : i k + 16 * 4 comp
        ( _e4_fdct4x4 s at step guess + 256 * 8 comp 16 c * 16 k )
        ? ( _e4_chroma_dc c * 16 k ( slice_window [i32] lev + + E4_DC 16 * 4 comp 4 ) # i ( slice_at [i32] . q factors 0 ) round . q shift ) { = first | first << 1 comp } {}
        : ~ i j 0
        ~ < j 4 {
            : b any ( _e4_levels4 w sc 4 + k j q round ( _h4_mb_counts . w k . sc h k 2 & j 1 >> j 1 ) gain state )
            ( _h4_mb_set_count . w k . sc h + k j ? any 1 0 )
            ? any {
                = some | some << 1 + * 4 comp j
                ? ! . w careful { = score + score ( __en_score lev * 16 + k j ( slice_window [i] . . sc h scan4 32 15 ) 15 ) } {}
            } {}
            = j + j 1
        }
        = comp + comp 1
    }
    ? & != some 0 ? . w careful < gain * 6.0 . w lambda & ! intra < score 7 { = some 0 } {}
    ? == some 0 {
        : ~ i j 0
        ~ < j 8 { ( _h4_mb_set_count . w k . sc h + 16 j 0 ) = j + j 1 }
    } {}
    : i level ? != some 0 2 ? != first 0 1 0
    = . . w k cbp | & . . w k cbp 271 | << level 4 << first 9
    = comp 0
    ~ < comp 2 {
        : ( Slice u ) d ? == comp 0 . . . sc h r cb . . . sc h r cr
        : i k + 16 * 4 comp
        ( _h4_copy guess + 256 * 8 comp 16 d at step 8 8 )
        ? > level 0 {
            : ( Slice i32 ) scale ( _h4_scale4 . . sc h scales 0 qp )
            : ~ i j 0
            ~ < j 4 {
                ? != 0 & >> some + * 4 comp j 1 {
                    ( slice_put [i32] lev * 16 + k j # i32 0 )
                    ( _e4_scale lev * 16 + k j 16 scale # i32 4 coef )
                } {}
                = j + j 1
            }
            ? != 0 & >> first comp 1 {
                : ( Slice i32 ) dc ( slice_from_vec [i32] . . w k dc )
                = j 0
                ~ < j 4 { ( slice_put [i32] dc j ( slice_at [i32] lev + + + E4_DC 16 * 4 comp j ) ) = j + j 1 }
                ( _h4_chroma_dc dc # i ( slice_at [i32] scale 0 ) coef * 16 k )
            } {}
            ( _h4_add_chroma . w k . sc h d at step comp )
        } {}
        = comp + comp 1
    }
}
