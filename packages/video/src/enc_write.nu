// packages/video/src/enc_write.nu — one macroblock's bits (ITU-T H.264,
// 7.3.5), what h264_mb.nu reads.
//
// What the macroblock is stands in E4Work, how it moves in the picture's
// motion, its levels in `lev`. With a dry pen nothing is changed but what
// belongs to this macroblock alone, so it can be written any number of times.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`
$ `h264_slice.nu`
$ `h264_motion.nu`
$ `h264_mb.nu`
$ `enc_pen.nu`
$ `enc_syntax.nu`
$ `enc_state.nu`

// Whether the neighbours are of other kinds than `flags`, 0 to 2.
@ __et_other inout E4Work w inout E4Scene sc i flags → i {
    : i a . . w k addr
    ^ + ? & . . . w k near left == 0 & ( _h4_mb_kind . sc h ? . . . w k near left - a 1 a ) flags 1 0
    ? & . . . w k near top == 0 & ( _h4_mb_kind . sc h ? . . . w k near top - a . . sc h w a ) flags 1 0
}

@ __et_eight inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i a . . w k addr
    : i beside + ( _h4_mb_is . sc h . . . w k near left - a 1 H4_DCT8 ) ( _h4_mb_is . sc h . . . w k near top - a . . sc h w H4_DCT8 )
    ( _e4_bin p + 399 beside ? != 0 & . . w k kind H4_DCT8 1 0 )
}

@ __et_pattern inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i a . . w k addr
    : i left ? . . . w k near left # i ( slice_at [i32] . . . sc h m cbp - a 1 ) 15
    : i top ? . . . w k near top # i ( slice_at [i32] . . . sc h m cbp - a . . sc h w ) 15
    ( _e4_cbp p left top . . w k cbp )
}

// ── Coefficients ────────────────────────────────────────────────────

// Whether the block has any, by what its neighbours have, then the block.
// `k` is where its levels begin, `scan` where its order does.
simd @ __et_block inout E4Work w inout E4Scene sc inout E4Pen p i cat i k i scan i most H4Counts near b any → v {
    : i none ? != 0 & . . w k kind H4_INTRA 1 0
    : i beside + ? < . near left 0 none ? > . near left 0 1 0 * 2 ? < . near top 0 none ? > . near top 0 1 0
    ( _e4_bin p + + 85 * 4 cat beside ? any 1 0 )
    ? any { ( _e4_block p cat most ( slice_window [i] . . sc h scan4 scan most ) . . sc h places8 ( slice_window [i32] ( slice_from_vec [i32] . w lev ) k ? == cat 3 4 16 ) ) } {}
}

simd @ __et_residual inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i cbp . . w k cbp
    : b whole != 0 & . . w k kind H4_I16
    ? & == 0 & cbp 63 ! whole {
        ? ! . p dry { = . . w k qp . w last_qp = . . w k qp_moved F } {}
        ^
    } {}
    ( _e4_qp p . . w k qp_moved - . w qp . w last_qp )
    ? ! . p dry {
        = . . w k qp_moved != . w qp . w last_qp
        = . . w k qp . w qp
        = . w last_qp . w qp
    } {}
    ? whole { ( __et_block w sc p 0 E4_DC 16 16 ( _h4_mb_dc_beside . w k . sc h 8 ) != 0 & cbp 256 ) } {}
    : ~ i q 0
    ~ < q 4 {
        ? != 0 & >> cbp q 1 {
            ? != 0 & . . w k kind H4_DCT8 {
                ( _e4_block p 5 64 ( slice_window [i] . . sc h scan8 0 64 ) . . sc h places8 ( slice_window [i32] ( slice_from_vec [i32] . w lev ) * 64 q 64 ) )
            } {
                : ~ i j 0
                ~ < j 4 {
                    : i x + * 2 & q 1 & j 1
                    : i y + & q 2 >> j 1
                    : b any != ( slice_at [u] . . . sc h m count + + * . . w k seat 24 * 4 y x ) # u 0
                    ( __et_block w sc p ? whole 1 2 * 16 + * 4 q j ? whole 32 0 ? whole 15 16 ( _h4_mb_counts . w k . sc h 0 4 x y ) any )
                    = j + j 1
                }
            }
        } {}
        = q + q 1
    }
    : i some & >> cbp 4 3
    ? == some 0 { ^ } {}
    : ~ i comp 0
    ~ < comp 2 {
        ( __et_block w sc p 3 + + E4_DC 16 * 4 comp 47 4 ( _h4_mb_dc_beside . w k . sc h + 9 comp ) != 0 & cbp << 512 comp )
        = comp + comp 1
    }
    ? != some 2 { ^ } {}
    = comp 0
    ~ < comp 8 {
        : i first + 16 & comp 4
        : i j & comp 3
        : b any != ( slice_at [u] . . . sc h m count + + * . . w k seat 24 16 comp ) # u 0
        ( __et_block w sc p 4 * 16 + 16 comp 32 15 ( _h4_mb_counts . w k . sc h first 2 & j 1 >> j 1 ) any )
        = comp + comp 1
    }
}

// ── Intra ───────────────────────────────────────────────────────────

// The direction a block is taken to have: the lower of the two beside it, or
// the mean where one of them is not to be seen.
@ _e4_direction_guess inout E4Work w inout E4Scene sc i x i y → i {
    : i base * . . w k seat 16
    : i a ? > x 0 # i ( slice_at [u] . . . sc h m mode + base - + * y 4 x 1 ) ? . . . w k near left # i ( slice_at [u] . . . sc h m mode + - base 16 + * y 4 3 ) -1
    : i d ? > y 0 # i ( slice_at [u] . . . sc h m mode + base + * - y 1 4 x ) ? . . . w k near top # i ( slice_at [u] . . . sc h m mode + - base * 16 . . sc h w + 12 x ) -1
    ^ ? | < a 0 < d 0 2 ? < a d a d
}

@ __et_directions inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i base * . . w k seat 16
    : i step ? != 0 & . . w k kind H4_DCT8 4 1
    : ~ i j 0
    ~ < j 16 {
        : i x | & j 1 & >> j 1 2
        : i y | & >> j 1 1 & >> j 2 2
        : i mode # i ( slice_at [u] . . . sc h m mode + + base * 4 y x )
        : i guess ( _e4_direction_guess w sc x y )
        ( _e4_direction p ? == mode guess -1 ? < mode guess mode - mode 1 )
        = j + j step
    }
}

@ __et_intra inout E4Work w inout E4Scene sc inout E4Pen p → v {
    ? == . w kind E4_NXN {
        ( __et_eight w sc p )
        ( __et_directions w sc p )
    } {}
    : i a . . w k addr
    : i beside + ? & . . . w k near left > # i ( slice_at [u] . . . sc h m chroma_mode ? . . . w k near left - a 1 a ) 0 1 0 ? & . . . w k near top > # i ( slice_at [u] . . . sc h m chroma_mode ? . . . w k near top - a . . sc h w a ) 0 1 0
    ( _e4_chroma_mode p beside . . w k mode_chroma )
    ? == . w kind E4_NXN { ( __et_pattern w sc p ) } {}
}

// ── Inter ───────────────────────────────────────────────────────────

// Which lists the partition or quarter `n` uses: 1, 2 or 3 for both, 0 for
// direct motion. In a P slice always the first.
@ _e4_uses i kind i parts i slice i n → i {
    ? == slice H4_P { ^ 1 } {}
    ? == kind 22 { ^ & >> parts * 4 n 3 } {}
    : i how ( _h4_b_kind kind )
    ^ & >> how ? == n 0 2 4 3
}

@ __et_vector inout E4Work w inout E4Scene sc inout E4Pen p i list i x i y i wide i high → v {
    : i at . . w k words
    : ( Slice i32 ) mo . . . sc h r motion
    : i ref & # i ( slice_at [i32] mo + + + + at H4_REFS * list 4 >> x 1 & y 2 ) 31
    : i32 mv ( slice_at [i32] mo + + + at * list 16 * y 4 x )
    : i32 guess ( _h4_guess mo @ H4Spot { at * H4_MOTION . . sc h w . . w k near } list x y wide high ref )
    : i dx - ( _h4_mv_x mv ) ( _h4_mv_x guess )
    : i dy - ( _h4_mv_y mv ) ( _h4_mv_y guess )
    ( _e4_mvd p 40 ( _h4_mb_mvd_beside . w k . sc h list x y 0 ) dx )
    ( _e4_mvd p 47 ( _h4_mb_mvd_beside . w k . sc h list x y 1 ) dy )
    : i base + * . . w k seat 64 * list 32
    : i sizes | ( _h4_mb_size dx ) << ( _h4_mb_size dy ) 8
    : ~ i j y
    ~ < j + y high {
        : ~ i i2 x
        ~ < i2 + x wide {
            ( slice_put_u16_le . . . sc h m mvd + base * 2 + * j 4 i2 sizes )
            = i2 + i2 1
        }
        = j + j 1
    }
}

@ __et_ref inout E4Work w inout E4Scene sc inout E4Pen p i list i x i y → v {
    : i n ? == list 0 . . sc h refs0 . . sc h refs1
    ? < n 2 { ^ } {}
    : i at . . w k words
    : i ref & # i ( slice_at [i32] . . . sc h r motion + + + + at H4_REFS * list 4 >> x 1 & y 2 ) 31
    ( _e4_ref p ( _h4_mb_ref_beside . w k . sc h at list x y ) ref )
}

// How a macroblock that moves is cut: 0 not at all, 1 into an upper and a
// lower half, 2 a left and a right one, 3 quarters.
@ _e4_cut i kind i slice → i {
    ? == slice H4_P { ^ kind } {}
    ^ ? == kind 22 3 & ( _h4_b_kind kind ) 3
}

@ __et_inter inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i slice . . sc h kind
    ( _h4_mb_fill . . . sc h m mvd * . . w k seat 64 64 0 )
    : i cut ? & == slice H4_B == . w kind 0 -1 ( _e4_cut . w kind slice )
    ? == cut 3 {
        : ~ i q 0
        ~ < q 4 {
            ? == slice H4_P { ( _e4_p_part p ) } { ( _e4_b_part p ( _e4_uses 22 . w parts slice q ) ) }
            = q + q 1
        }
    } {}
    ? >= cut 0 {
        : i n ? == cut 0 1 ? == cut 3 4 2
        : i wide ? >= cut 2 2 4
        : i high ? & 1 cut 2 4
        : ~ i pass 0
        ~ < pass 4 {
            // all references, then all vectors, each list by itself
            : i list & pass 1
            : ~ i k 0
            ~ < k n {
                ? != 0 & ( _e4_uses . w kind . w parts slice k ) + 1 list {
                    : i x ? == cut 1 0 * 2 & k 1
                    : i y ? == cut 1 * 2 k & k 2
                    ? < pass 2 { ( __et_ref w sc p list x y ) } { ( __et_vector w sc p list x y wide high ) }
                } {}
                = k + k 1
            }
            = pass + pass 1
        }
    } {}
    ( __et_pattern w sc p )
    ? != 0 & . . w k cbp 15 { ( __et_eight w sc p ) } {}
}

// ── The macroblock ──────────────────────────────────────────────────

simd @ _e4_write inout E4Work w inout E4Scene sc inout E4Pen p → v {
    : i slice . . sc h kind
    : i kind . w kind
    ? != slice H4_I {
        ( _e4_bin p + ? == slice H4_P 11 24 ( __et_other w sc H4_SKIP ) ? == kind E4_SKIP 1 0 )
        ? == kind E4_SKIP {
            ? ! . p dry { = . . w k qp . w last_qp = . . w k qp_moved F } {}
            ^
        } {}
    } {}
    : b intra >= kind E4_NXN
    : i said ? == kind E4_NXN 0 ? == kind E4_I16 + + + 1 . . w k mode16 * 4 & >> . . w k cbp 4 3 ? != 0 & . . w k cbp 15 12 0 kind
    ? == slice H4_I { ( _e4_intra_kind p ( __et_other w sc H4_NXN ) said ) } {
        ? == slice H4_P { ( _e4_p_kind p ? intra + 5 said said ) } { ( _e4_b_kind p ( __et_other w sc | H4_SKIP H4_DIRECT ) ? intra + 23 said said ) }
    }
    ? intra {
        ? & ! . p dry != slice H4_I { ( _h4_mb_fill . . . sc h m mvd * . . w k seat 64 64 0 ) } {}
        ( __et_intra w sc p )
    } { ( __et_inter w sc p ) }
    ( __et_residual w sc p )
}
