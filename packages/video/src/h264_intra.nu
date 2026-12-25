// packages/video/src/h264_intra.nu — a block predicted from the samples
// beside it (ITU-T H.264, 8.3).
//
// `p` holds the picture, `at` is the block's first sample. The neighbours are
// read straight out of the picture: deblocking runs behind, so they are
// still as they were decoded.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

inline @ __hn_get ( Slice u ) p i at → i { ^ # i ( slice_at [u] p at ) }

inline @ __hn_rows v128 a v128 b v128 c v128 d → V128x4 { ^ @ V128x4 { a b c d } }

// Four rows of `w` samples, 4, 8 or 16.
inline @ __hn_put ( Slice u ) p i at i stride i w V128x4 x → v {
    ? == w 4 { ( slice_put_v128x4_low4 p at stride x ) ^ } {}
    ? == w 8 { ( slice_put_v128x4_low8 p at stride x ) ^ } {}
    ( slice_put_v128x4 p at stride x )
}

// `w` × `h` samples whose rows are all the register's; 4, 8 or 16 each way.
@ __hn_same ( Slice u ) p i at i stride i w i h v128 x → v {
    : ~ i y 0
    ~ < y h {
        ( __hn_put p + at * y stride stride w ( __hn_rows x x x x ) )
        = y + y 4
    }
}

inline @ __hn_flat ( Slice u ) p i at i stride i w i h i v → v { ( __hn_same p at stride w h ( nurl_v128_bcast8 v ) ) }

// The row above, again in every row.
@ __hn_down ( Slice u ) p i at i stride i n → v {
    : i up - at stride
    ( __hn_same p at stride n n ? == n 16 ( slice_v128 p up ) ? == n 8 ( slice_v128_low8 p up ) ( slice_v128_low4 p up ) )
}

// The sample to the left, across every row.
@ __hn_across ( Slice u ) p i at i stride i n → v {
    : ~ i y 0
    ~ < y n {
        : i r + at * y stride
        : i left - r 1
        ( __hn_put p r stride n ( __hn_rows
        ( nurl_v128_bcast8 ( __hn_get p left ) ) ( nurl_v128_bcast8 ( __hn_get p + left stride ) )
        ( nurl_v128_bcast8 ( __hn_get p + left * 2 stride ) ) ( nurl_v128_bcast8 ( __hn_get p + left * 3 stride ) ) ) )
        = y + y 4
    }
}

// The sum of the n samples above, or to the left.
@ __hn_above ( Slice u ) p i at i stride i n → i {
    : ( Slice u ) top ( slice_window [u] p - at stride n )
    : ~ i sum 0
    : ~ i x 0
    ~ < x n { = sum + sum ( __hn_get top x ) = x + x 1 }
    ^ sum
}

@ __hn_beside ( Slice u ) p i at i stride i n → i {
    : ~ i sum 0
    : ~ i y 0
    ~ < y n { = sum + sum ( __hn_get p - + at * y stride 1 ) = y + y 1 }
    ^ sum
}

// The mean of what there is of the two, 128 when there is nothing.
@ __hn_mean ( Slice u ) p i at i stride i n b left b top → i {
    : i half / n 2
    ? & left top { ^ / + + ( __hn_above p at stride n ) ( __hn_beside p at stride n ) n * 2 n } {}
    ? top { ^ / + ( __hn_above p at stride n ) half n } {}
    ? left { ^ / + ( __hn_beside p at stride n ) half n } {}
    ^ 128
}

// ── 4 × 4 and 8 × 8, nine directions ────────────────────────────────

// The neighbours of an n × n block in one line of bytes: from the lowest one
// on the left up to the corner at place `n`, and on to the right above the
// block and past it. In that line every direction is a mean of two or three
// neighbours, and each row of the block is a run of such means.
//
// `line` has H4_LINE bytes: the neighbours from __HN_LINE on, room before
// and after them for reading more than is used, and from __HN_RUN on room
// for the runs.
: i __HN_LINE 8

: i __HN_RUN 64

: i H4_LINE 112

// Of each lane and the next one, the mean.
inline @ __hn_two ( Slice u ) line i k → v128 {
    ^ ( nurl_v128_avg8u ( slice_v128 line + __HN_LINE k ) ( slice_v128 line + + __HN_LINE k 1 ) )
}

// (a + 2 · b + c + 2) >> 2: the mean of b, rounded up, and of the mean of the
// other two, rounded down.
inline @ __hn_quarter v128 a v128 b v128 c → v128 {
    ^ ( nurl_v128_avg8u ( nurl_v128_sub8 ( nurl_v128_avg8u a c ) ( nurl_v128_and ( nurl_v128_xor a c ) ( nurl_v128_bcast8 1 ) ) ) b )
}

// That of the lanes from `k` on with the ones beside them.
inline @ __hn_three ( Slice u ) line i k → v128 {
    : i at + __HN_LINE k
    ^ ( __hn_quarter ( slice_v128 line - at 1 ) ( slice_v128 line at ) ( slice_v128 line + at 1 ) )
}

// The block's rows: row y begins at `first` in the runs, every second one at
// `second`, and `step` further on every two rows.
@ __hn_runs ( Slice u ) line i first i second i step ( Slice u ) p i at i stride i n → v {
    : i a + __HN_RUN first
    : i b + __HN_RUN second
    : ~ i y 0
    ~ < y n {
        : i s * step >> y 1
        ( __hn_put p + at * y stride stride n ( __hn_rows
        ( slice_v128_low8 line + a s ) ( slice_v128_low8 line + b s )
        ( slice_v128_low8 line + + a s step ) ( slice_v128_low8 line + + b s step ) ) )
        = y + y 4
    }
}

// The directions 3 to 8.
@ __hn_direction i mode i n ( Slice u ) line ( Slice u ) p i at i stride → v {
    ? == mode 3 {
        // down and left
        ( slice_put_v128 line __HN_RUN ( __hn_three line + n 2 ) )
        ( __hn_runs line 0 1 2 p at stride n )
        ^
    } {}
    ? == mode 4 {
        // down and right
        ( slice_put_v128 line __HN_RUN ( __hn_three line 1 ) )
        ( __hn_runs line - n 1 - n 2 -2 p at stride n )
        ^
    } {}
    ? == mode 5 {
        // vertical, a little to the right: every second row is the one two
        // above it moved by a place, with one more neighbour from the left
        ( slice_put_v128 line + __HN_RUN 32 ( __hn_three line - n 6 ) )
        ( slice_put_v128 line + __HN_RUN 3 ( __hn_two line n ) )
        ( slice_put_v128_low8 line + __HN_RUN 23 ( slice_v128_low8 line + __HN_RUN 38 ) )
        : ~ i j 0
        ~ < j 3 {
            ( slice_put [u] line + + __HN_RUN 20 j ( slice_at [u] line + + __HN_RUN 32 * 2 j ) )
            ( slice_put [u] line + __HN_RUN j ( slice_at [u] line + + __HN_RUN 33 * 2 j ) )
            = j + j 1
        }
        ( __hn_runs line 3 23 -1 p at stride n )
        ^
    } {}
    ? == mode 6 {
        // horizontal, a little down: means of two and of three in turns
        ( slice_put_v128 line __HN_RUN ( nurl_v128_unpacklo8 ( __hn_two line 0 ) ( __hn_three line 1 ) ) )
        ( slice_put_v128 line + __HN_RUN * 2 n ( __hn_three line + n 1 ) )
        ( __hn_runs line - * 2 n 2 - * 2 n 4 -4 p at stride n )
        ^
    } {}
    ? == mode 7 {
        // vertical, a little to the left
        ( slice_put_v128 line __HN_RUN ( __hn_two line + n 1 ) )
        ( slice_put_v128 line + __HN_RUN 16 ( __hn_three line + n 2 ) )
        ( __hn_runs line 0 16 1 p at stride n )
        ^
    } {}
    // horizontal, a little up: those on the left from the top down, and the
    // lowest one for all below it
    : u last ( slice_at [u] line __HN_LINE )
    ( slice_put_v128 line + __HN_RUN 24 ( nurl_v128_bcast8 # i last ) )
    ( slice_put_v128_low8 line + __HN_RUN 40 ( nurl_v128_bcast8 # i last ) )
    : ~ i j 0
    ~ < j n { ( slice_put [u] line + + __HN_RUN 24 j ( slice_at [u] line - + __HN_LINE n + j 1 ) ) = j + j 1 }
    : v128 a ( slice_v128_low8 line + __HN_RUN 24 )
    : v128 b ( slice_v128_low8 line + __HN_RUN 25 )
    ( slice_put_v128 line __HN_RUN ( nurl_v128_unpacklo8 ( nurl_v128_avg8u a b ) ( __hn_quarter a b ( slice_v128_low8 line + __HN_RUN 26 ) ) ) )
    ( slice_put_v128_low8 line + __HN_RUN 16 ( nurl_v128_bcast8 # i last ) )
    ( __hn_runs line 0 2 4 p at stride n )
}

// F when the mode needs a neighbour that is not there.
@ __hn_can i mode b left b top b corner → b {
    ? | == mode 0 | == mode 3 == mode 7 { ^ top } {}
    ? | == mode 1 == mode 8 { ^ left } {}
    ? == mode 2 { ^ T } {}
    ^ & & left top corner
}

// Collect the neighbours that `left`, `top`, `corner` and `right` (above and
// past the block) say are there. Where only those past the block are missing
// the last one above stands for them.
inline @ __hn_collect ( Slice u ) p i at i stride i n b left b top b corner b right ( Slice u ) line → v {
    ? left { : ~ i y 0 ~ < y n { ( slice_put [u] line - + __HN_LINE - n 1 y ( slice_at [u] p - + at * y stride 1 ) ) = y + y 1 } } {}
    ? corner { ( slice_put [u] line + __HN_LINE n ( slice_at [u] p - - at stride 1 ) ) } {}
    ? top {
        : i up - at stride
        : i to + + __HN_LINE n 1
        ? == n 4 {
            ? right { ( slice_put_v128_low8 line to ( slice_v128_low8 p up ) ) } {
                ( slice_put_v128_low4 line to ( slice_v128_low4 p up ) )
                ( slice_put_v128_low4 line + to 4 ( nurl_v128_bcast8 ( __hn_get p + up 3 ) ) )
            }
        } {
            ? right { ( slice_put_v128 line to ( slice_v128 p up ) ) } {
                ( slice_put_v128_low8 line to ( slice_v128_low8 p up ) )
                ( slice_put_v128_low8 line + to 8 ( nurl_v128_bcast8 ( __hn_get p + up 7 ) ) )
            }
        }
        // and past the last one it goes on as it is
        ( slice_put [u] line + to * 2 n ( slice_at [u] line - + to * 2 n 1 ) )
    } {}
}

// Predict a 4 × 4 block. `room` is for the neighbours: H4_LINE bytes.
simd @ _h4_intra4 i mode ( Slice u ) p i at i stride b left b top b corner b right ( Slice u ) room → b {
    ? ! ( __hn_can mode left top corner ) { ^ F } {}
    ? == mode 0 { ( __hn_down p at stride 4 ) ^ T } {}
    ? == mode 1 { ( __hn_across p at stride 4 ) ^ T } {}
    ? == mode 2 { ( __hn_flat p at stride 4 4 ( __hn_mean p at stride 4 left top ) ) ^ T } {}
    : ( Slice u ) line ( slice_window [u] room 0 H4_LINE )
    ( __hn_collect p at stride 4 left top corner right line )
    ( __hn_direction mode 4 line p at stride )
    ^ T
}

// Of the raw neighbours `a` and `b` at the end of a line, b's smoothed value.
inline @ __hn_end i a i b → u { ^ # u >> + + a * 3 b 2 2 }

// Predict an 8 × 8 block. Its neighbours are smoothed along their line first
// (8.3.2.2.1).
simd @ _h4_intra8 i mode ( Slice u ) p i at i stride b left b top b corner b right ( Slice u ) room → b {
    ? ! ( __hn_can mode left top corner ) { ^ F } {}
    : ( Slice u ) line ( slice_window [u] room 0 H4_LINE )
    ( __hn_collect p at stride 8 left top corner right line )
    : ( Slice u ) e ( slice_window [u] line __HN_LINE 32 )
    // the line goes on past either end as it is there, and past a gap too
    ( slice_put [u] line - __HN_LINE 1 ( slice_at [u] e 0 ) )
    : i raw6 ( __hn_get e 6 )
    : i raw7 ( __hn_get e 7 )
    ? corner {
        ? ! left { ( slice_put [u] e 7 ( slice_at [u] e 8 ) ) } {}
        ? ! top { ( slice_put [u] e 9 ( slice_at [u] e 8 ) ) } {}
    } { ( slice_put [u] e 8 ( slice_at [u] e ? top 9 7 ) ) }
    : v128 low ( __hn_three line 0 )
    : v128 high ( __hn_three line 16 )
    ( slice_put_v128 e 0 low )
    ( slice_put_v128 e 16 high )
    // a missing corner stood for the one above it: not for the one below
    ? & & left top ! corner { ( slice_put [u] e 7 ( __hn_end raw6 raw7 ) ) } {}
    ? > mode 2 {
        ( slice_put [u] e 25 ( slice_at [u] e 24 ) )
        ( __hn_direction mode 8 line p at stride )
        ^ T
    } {}
    ? == mode 0 { ( __hn_same p at stride 8 8 ( slice_v128_low8 e 9 ) ) ^ T } {}
    ? == mode 1 {
        : ~ i y 0
        ~ < y 8 {
            ( slice_put_v128x4_low8 p + at * y stride stride ( __hn_rows
            ( nurl_v128_bcast8 ( __hn_get e - 7 y ) ) ( nurl_v128_bcast8 ( __hn_get e - 6 y ) )
            ( nurl_v128_bcast8 ( __hn_get e - 5 y ) ) ( nurl_v128_bcast8 ( __hn_get e - 4 y ) ) ) )
            = y + y 4
        }
        ^ T
    } {}
    : ~ i sum 0
    : ~ i k 0
    ~ < k 8 {
        = sum + sum + ? left ( __hn_get e k ) 0 ? top ( __hn_get e + 9 k ) 0
        = k + k 1
    }
    ( __hn_flat p at stride 8 8 ? & left top >> + sum 8 4 ? | left top >> + sum 4 3 128 )
    ^ T
}

// ── 16 × 16 and chroma ──────────────────────────────────────────────

// A plane through the neighbours: n × n samples, slopes from the n/2 pairs
// on either side of the middle.
@ __hn_plane ( Slice u ) p i at i stride i n → v {
    : i half / n 2
    : ~ i h 0
    : ~ i v 0
    : ~ i k 1
    ~ <= k half {
        = h + h * k - ( __hn_get p + - at stride + - half 1 k ) ( __hn_get p + - at stride - - half 1 k )
        = v + v * k - ( __hn_get p - + at * + - half 1 k stride 1 ) ( __hn_get p - + at * - - half 1 k stride 1 )
        = k + k 1
    }
    : i b ? == n 16 >> + * 5 h 32 6 >> + * 34 h 32 6
    : i c ? == n 16 >> + * 5 v 32 6 >> + * 34 v 32 6
    : i a * 16 + ( __hn_get p - + at * - n 1 stride 1 ) ( __hn_get p + - at stride - n 1 )
    // none of the sums is beyond 20 000 either way
    : v128 ramp ( nurl_v128_mul16 ( nurl_v128_set64 844433520132096 1970350607106052 ) ( nurl_v128_bcast16 b ) )
    : v128 eight ( nurl_v128_bcast16 * 8 b )
    : ~ i y 0
    ~ < y n {
        : v128 lo ( nurl_v128_add16 ramp ( nurl_v128_bcast16 + + a * c - y - half 1 - 16 * b - half 1 ) )
        : i to + at * y stride
        ? == n 16 {
            ( slice_put_v128 p to ( nurl_v128_packus16 ( nurl_v128_sra16 lo 5 ) ( nurl_v128_sra16 ( nurl_v128_add16 lo eight ) 5 ) ) )
        } {
            : v128 x ( nurl_v128_sra16 lo 5 )
            ( slice_put_v128_low8 p to ( nurl_v128_packus16 x x ) )
        }
        = y + y 1
    }
}

simd @ _h4_intra16 i mode ( Slice u ) p i at i stride b left b top b corner → b {
    ? == mode 0 { ? ! top { ^ F } {} ( __hn_down p at stride 16 ) ^ T } {}
    ? == mode 1 { ? ! left { ^ F } {} ( __hn_across p at stride 16 ) ^ T } {}
    ? == mode 2 { ( __hn_flat p at stride 16 16 ( __hn_mean p at stride 16 left top ) ) ^ T } {}
    ? ! & & left top corner { ^ F } {}
    ( __hn_plane p at stride 16 )
    ^ T
}

// One chroma component, 8 × 8. Its mean is taken for each quarter of it. What
// is to the left may be there for one half only: `left` for the upper one,
// `low` for the lower one.
simd @ _h4_intra_chroma i mode ( Slice u ) p i at i stride b left b low b top b corner → b {
    ? == mode 1 { ? ! & left low { ^ F } {} ( __hn_across p at stride 8 ) ^ T } {}
    ? == mode 2 { ? ! top { ^ F } {} ( __hn_down p at stride 8 ) ^ T } {}
    ? == mode 3 {
        ? ! & & & left low top corner { ^ F } {}
        ( __hn_plane p at stride 8 )
        ^ T
    } {}
    : i a0 ? top ( __hn_above p at stride 4 ) 0
    : i a1 ? top ( __hn_above p + at 4 stride 4 ) 0
    : i b0 ? left ( __hn_beside p at stride 4 ) 0
    : i b1 ? low ( __hn_beside p + at * 4 stride stride 4 ) 0
    : i one ? & left top >> + + a0 b0 4 3 ? top >> + a0 2 2 ? left >> + b0 2 2 128
    // the quarter at the top right prefers what is above it, the one at the
    // bottom left what is beside it
    : i two ? top >> + a1 2 2 ? left >> + b0 2 2 128
    : i three ? low >> + b1 2 2 ? top >> + a0 2 2 128
    : i four ? & low top >> + + a1 b1 4 3 ? top >> + a1 2 2 ? low >> + b1 2 2 128
    ( __hn_same p at stride 8 4 ( nurl_v128_unpacklo32 ( nurl_v128_bcast8 one ) ( nurl_v128_bcast8 two ) ) )
    ( __hn_same p + at * 4 stride stride 8 4 ( nurl_v128_unpacklo32 ( nurl_v128_bcast8 three ) ( nurl_v128_bcast8 four ) ) )
    ^ T
}
