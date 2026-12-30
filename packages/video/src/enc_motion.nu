// packages/video/src/enc_motion.nu — where a block came from.
//
// Every picture referred to is kept with its three pictures of half samples
// (enc_kept.nu), so any quarter of a sample is one of the four, or the mean
// of two. A search goes from the best of a few guesses along six-sided steps
// over whole samples, then over halves and quarters.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`
$ `h264_motion.nu`
$ `h264_inter.nu`
$ `h264_mb.nu`
$ `enc_cost.nu`
$ `enc_state.nu`

// A block of the macroblock, in samples.
: E4Block { i x i y i w i h }

// A vector and what it costs: difference and bits.
: E4Found { i32 mv i cost }

// ── Quarters ────────────────────────────────────────────────────────

inline @ __eo_plane E4Look p i which → ( Slice u ) {
    ^ ? == which 0 . p full ? == which 1 . p right ? == which 2 . p down . p both
}

// Which of the four pictures the two that make a quarter are, two bits for
// each of the sixteen places (x + 4 · y).
: i __EO_FIRST 1425953876

: i __EO_SECOND 3132799504

// The two places a vector points to, one of them twice where one will do.
: E4Pair { ( Slice u ) a i at ( Slice u ) c i also }

inline @ _e4_pair E4Look p i x i y i mx i my → E4Pair {
    : i which + & mx 3 * 4 & my 3
    : i from + + . p zero * + y >> my 2 . p step + x >> mx 2
    : ( Slice u ) a ( __eo_plane p & >> __EO_FIRST * 2 which 3 )
    : i at + from ? == 3 & my 3 . p step 0
    ? == 0 & which 5 { ^ @ E4Pair { a at a at } } {}
    ^ @ E4Pair { a at ( __eo_plane p & >> __EO_SECOND * 2 which 3 ) + from ? == 3 & mx 3 1 0 }
}

// ── What a vector costs ─────────────────────────────────────────────

inline @ __eo_bits ( Slice i32 ) reach i d → i {
    : i a ? < d 0 - 0 d d
    ^ # i ( slice_at [i32] reach ? < a E4_REACH a - E4_REACH 1 )
}

inline @ _e4_toll i price ( Slice i32 ) reach i dx i dy → i { ^ >> * price + ( __eo_bits reach dx ) ( __eo_bits reach dy ) 16 }

// Where vectors may point, in whole samples.
: E4Room { i left i right i up i down }

@ _e4_room inout E4Work w inout E4Scene sc → E4Room {
    : i x * 16 . . w k x
    : i y * 16 . . w k y
    : i down + - - . sc tall y 16 E4_BEYOND
    : i up - - 0 y E4_BEYOND
    ^ @ E4Room { - - 0 x E4_BEYOND + - - * 16 . . sc h w x 16 E4_BEYOND ? < up -500 -500 up ? < down . sc below down . sc below }
}

inline @ __eo_hold i v i low i high → i { ^ ? < v low low ? > v high high v }

// ── The search ──────────────────────────────────────────────────────

// What is searched: the block's first sample, in the picture and the one
// referred to, and the guess its vector is told against.
: E4Quest {
    ( Slice u ) s
    i at
    i stride
    E4Look p
    i x
    i y
    i w
    i h
    i gx
    i gy
    i price
    ( Slice i32 ) reach
    E4Room room
    i factor  // what a difference to it counts, over 64
}

@ _e4_quest inout E4Work w inout E4Scene sc i look E4Block o i32 guess E4Room room → E4Quest {
    : E4Look p ( slice_at [E4Look] . sc looks look )
    // a picture that is weighted is searched as it is, for what is wanted of
    // it without the weight
    : b other & . . sc weight on == look 0
    ^ @ E4Quest {
        ? other . sc y_like . sc y + + . . w k at_y * . o y . . sc h step . o x . . sc h step p
        + * 16 . . w k x . o x + * 16 . . w k y . o y . o w . o h ( _h4_mv_x guess ) ( _h4_mv_y guess ) . w price . sc reach room ? other . . sc weight luma 64
    }
}

// (mx, my) in whole samples.
inline @ __eo_full inout E4Quest q i mx i my → i {
    ^ + >> * . q factor ( _e4_sad . q s . q at . q stride . . q p full + + . . q p zero * + . q y my . . q p step + . q x mx . . q p step . q w . q h ) 6
    ( _e4_toll . q price . q reach - * 4 mx . q gx - * 4 my . q gy )
}

// …in quarters, after the transform.
inline @ _e4_fine inout E4Quest q i mx i my → i {
    : E4Pair r ( _e4_pair . q p . q x . q y mx my )
    ^ + >> * . q factor ( _e4_satd . q s . q at . q stride . r a . r at . r c . r also . . q p step . q w . q h ) 6
    ( _e4_toll . q price . q reach - mx . q gx - my . q gy )
}

// Search from the guesses `from`, vectors in quarters. `steps` limits the
// walk.
simd @ _e4_search inout E4Quest q ( Slice i32 ) from i guesses i steps i finer → E4Found {
    : E4Room r . q room
    : ~ i bx ( __eo_hold >> + . q gx 2 2 . r left . r right )
    : ~ i by ( __eo_hold >> + . q gy 2 2 . r up . r down )
    : ~ i best ( __eo_full q bx by )
    : ~ i k 0
    ~ < k guesses {
        : i32 mv ( slice_at [i32] from k )
        : i x ( __eo_hold >> + ( _h4_mv_x mv ) 2 2 . r left . r right )
        : i y ( __eo_hold >> + ( _h4_mv_y mv ) 2 2 . r up . r down )
        ? | != x bx != y by {
            : i c ( __eo_full q x y )
            ? < c best { = best c = bx x = by y } {}
        } {}
        = k + k 1
    }
    // six neighbours at a time, two samples away; -1: all of them
    : ~ i way -1
    : ~ i n 0
    ~ < n steps {
        : ~ i to -1
        : i first ? < way 0 0 + way 5
        : i count ? < way 0 6 3
        : ~ i j 0
        : i ox bx
        : i oy by
        ~ < j count {
            : i d % + first j 6
            : i x + ox ? == d 0 -2 ? == d 1 -1 ? == d 2 1 ? == d 3 2 ? == d 4 1 -1
            : i y + oy ? | == d 0 == d 3 0 ? < d 3 2 -2
            ? & & >= x . r left <= x . r right & >= y . r up <= y . r down {
                : i c ( __eo_full q x y )
                ? < c best { = best c = bx x = by y = to d } {}
            } {}
            = j + j 1
        }
        = way to
        = n ? < to 0 steps + n 1
    }
    // the eight around the best one
    : i ox bx
    : i oy by
    : ~ i j 0
    ~ < j 9 {
        : i x + ox - % j 3 1
        : i y + oy - / j 3 1
        ? & != j 4 & & >= x . r left <= x . r right & >= y . r up <= y . r down {
            : i c ( __eo_full q x y )
            ? < c best { = best c = bx x = by y } {}
        } {}
        = j + j 1
    }
    ^ ( _e4_refine q ( _h4_mv * 4 bx * 4 by ) finer )
}

// Halves, then quarters, around `from`: up to `finer` steps of each. The
// guess itself costs next to nothing to send, so it is looked at too.
simd @ _e4_refine inout E4Quest q i32 from i finer → E4Found {
    : E4Room r . q room
    : i left * 4 . r left
    : i right * 4 . r right
    : i up * 4 . r up
    : i down * 4 . r down
    : ~ i bx ( _h4_mv_x from )
    : ~ i by ( _h4_mv_y from )
    : ~ i best ( _e4_fine q bx by )
    : i px ( __eo_hold . q gx left right )
    : i py ( __eo_hold . q gy up down )
    ? | != px bx != py by {
        : i c ( _e4_fine q px py )
        ? < c best { = best c = bx px = by py } {}
    } {}
    : ~ i step 2
    ~ > step 0 {
        : ~ i n 0
        : ~ i came -1
        ~ < n finer {
            : i ox bx
            : i oy by
            : ~ i to -1
            : ~ i d 0
            ~ < d 4 {
                // (not back to where the last step came from)
                ? != d came {
                    : i x + ox ? == d 0 - 0 step ? == d 1 step 0
                    : i y + oy ? == d 2 - 0 step ? == d 3 step 0
                    ? & & >= x left <= x right & >= y up <= y down {
                        : i c ( _e4_fine q x y )
                        ? < c best { = best c = bx x = by y = to d } {}
                    } {}
                } {}
                = d + d 1
            }
            = came ^^ to 1
            = n ? < to 0 finer + n 1
        }
        = step - step 1
    }
    ^ @ E4Found { ( _h4_mv bx by ) best }
}

// ── The prediction ──────────────────────────────────────────────────

inline @ __eo_chroma_plane E4Look p ( Slice u ) all → H4Plane { ^ @ H4Plane { all . p step_c . p step_c / ( slice_len [u] all ) . p step_c 0 0 0 } }

// Block `o` of the macroblock at vector `mv` of picture `p`, luma and then
// chroma, to `d`, laid out as `guess`.
simd @ _e4_fetch inout E4Work w E4Look p E4Block o i32 mv ( Slice u ) d b chroma → v {
    : i x + * 16 . . w k x . o x
    : i y + * 16 . . w k y . o y
    : i mx ( _h4_mv_x mv )
    : i my ( _h4_mv_y mv )
    : E4Pair r ( _e4_pair p x y mx my )
    ( _e4_mix . r a . r at . r c . r also . p step d + * 16 . o y . o x 16 . o w . o h )
    ? ! chroma { ^ } {}
    // counted from the first sample the plane keeps
    : i margin * 8 / E4_PAD 2
    : i cx + + * 4 x mx margin
    : i cy + + * 4 y my margin
    : i to + * 16 / . o y 2 / . o x 2
    ( _h4_chroma ( __eo_chroma_plane p . p cb ) cx cy / . o w 2 / . o h 2 ( slice_from_vec [u] . . . w k room edge ) d + 256 to 16 F )
    ( _h4_chroma ( __eo_chroma_plane p . p cr ) cx cy / . o w 2 / . o h 2 ( slice_from_vec [u] . . . w k room edge ) d + 264 to 16 F )
}
