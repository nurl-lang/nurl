// packages/video/src/enc_look.nu — how the pictures move, seen from afar.
//
// Before a picture is coded it is compared, half as large, with those around
// it: which of them each block of it could come from, and how much of it
// would be left. The kinds of the pictures, what later ones owe to a block
// and where to begin the real search all follow from these numbers.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/thread.nu`
$ `h264_state.nu`
$ `h264_motion.nu`
$ `enc_cost.nu`
$ `enc_source.nu`
$ `enc_kept.nu`

// Pictures looked at before and after one.
: i E4_BACK 4

: i E4_AHEAD 2

// What is seen of a picture lies in runs of a word a macroblock: for each
// distance back a run of vectors, in quarters of a sample of the full
// picture, and a run of costs; the same for each one ahead; then for three
// pairs of distances, 1 and 1, 2 and 2, 1 and 2, the cost from either or both
// sides, times 4, plus which sides.
: i E4_SEEN 15

: i E4_SEEN_PAIRS 12

// Then the sums over all macroblocks, each no more than it costs alone.
: i E4_SUMS 9

: i E4_SUM_ALONE 0

: i E4_SUM_BACK 1  // …of distance 1 to 4

: i E4_SUM_PAIR 5  // …of the three pairs

: i E4_SUM_NEW 8  // macroblocks that do not come from the picture before

// Then for each distance back how the picture there is to be weighted, where
// it is this one brighter or darker: a factor over 64, 0 for not at all, and
// what is added.
: i E4_FADES 8

@ _e4_seen_writer ( FrontPool i32 ) words i w i h → ( FrontWriter i32 ) {
    : ( Vec i ) per ( vec_new [i] )
    : i size + + * E4_SEEN * w h E4_SUMS E4_FADES
    ( vec_push [i] per size )
    ^ ( front_new_in [i32] words ( _e4_taken [i32] words size 0 ) 1 per )
}

// A picture to be looked at, and those around it; one that is not there is
// F.
: E4Scan {
    i w
    i h
    E4Source own
    ( Vec ? E4Source ) back
    ( Vec ? E4Source ) ahead
    ( FrontWriter i32 ) to
}

// ── The search ──────────────────────────────────────────────────────

// Two small pictures, and what a bit counts there.
: E4Pairing { ( Slice u ) s ( Slice u ) p i step i price }

inline @ __el_toll i a i b → i { : i d ? < a b - b a - a b ^ ? == d 0 1 * 2 - 64 ( nurl_clz # u64 d ) }

// (mx, my) in halves of a small sample.
inline @ __el_half E4Pairing q i at i mx i my i gx i gy → i {
    : i from + + at * >> my 1 . q step >> mx 1
    : i also + + from ? == 1 & my 1 . q step 0 & mx 1
    ^ + ( _e4_satd . q s at . q step . q p from . q p also . q step 8 8 ) * . q price + ( __el_toll mx gx ) ( __el_toll my gy )
}

inline @ __el_full E4Pairing q i at i mx i my i gx i gy → i {
    ^ + ( _e4_sad . q s at . q step . q p + + at * my . q step mx . q step 8 8 ) * . q price + ( __el_toll * 2 mx gx ) ( __el_toll * 2 my gy )
}

inline @ __el_hold i v i low i high → i { ^ ? < v low low ? > v high high v }

inline @ __el_median i a i b i c → i {
    : i low ? < a b a b
    : i high ? < a b b a
    ^ ? < c low low ? > c high high c
}

// Every macroblock's block of 8 × 8, looked for in one other picture. `near`
// has the vectors found at a distance a step smaller, or is empty.
simd @ __el_pass E4Pairing q i w i h ( Slice i32 ) mvs ( Slice i32 ) costs ( Slice i32 ) near i ratio → v {
    : i pad E4_SMALL_PAD
    : i reach - pad 10
    : ~ i my 0
    ~ < my h {
        : ~ i mx 0
        ~ < mx w {
            : i k + * my w mx
            : i at + * + pad * 8 my . q step + pad * 8 mx
            : i left - - 0 * 8 mx reach
            : i right + * 8 - - w 1 mx reach
            : i up - - 0 * 8 my reach
            : i down + * 8 - - h 1 my reach
            : i32 a ? > mx 0 ( slice_at [i32] mvs - k 1 ) # i32 0
            : i32 b ? > my 0 ( slice_at [i32] mvs - k w ) # i32 0
            : i32 c ? & > my 0 < mx - w 1 ( slice_at [i32] mvs - k - w 1 ) # i32 0
            // the guess, in halves
            : i gx ? == my 0 >> ( _h4_mv_x a ) 2 >> ( __el_median ( _h4_mv_x a ) ( _h4_mv_x b ) ( _h4_mv_x c ) ) 2
            : i gy ? == my 0 >> ( _h4_mv_y a ) 2 >> ( __el_median ( _h4_mv_y a ) ( _h4_mv_y b ) ( _h4_mv_y c ) ) 2
            : ~ i bx ( __el_hold >> + gx 1 1 left right )
            : ~ i by ( __el_hold >> + gy 1 1 up down )
            : ~ i best ( __el_full q at bx by gx gy )
            : ~ i n 0
            ~ < n 4 {
                : i32 mv ? == n 0 # i32 0 ? == n 1 a ? == n 2 b ? == ( slice_len [i32] near ) 0 c ( _h4_mv / * ( _h4_mv_x ( slice_at [i32] near k ) ) ratio 2 / * ( _h4_mv_y ( slice_at [i32] near k ) ) ratio 2 )
                : i x ( __el_hold >> + ( _h4_mv_x mv ) 4 3 left right )
                : i y ( __el_hold >> + ( _h4_mv_y mv ) 4 3 up down )
                ? | != x bx != y by {
                    : i cost ( __el_full q at x y gx gy )
                    ? < cost best { = best cost = bx x = by y } {}
                } {}
                = n + n 1
            }
            // steps to one of four sides, wide ones first
            : ~ i step 2
            = n 0
            ~ > step 0 {
                : i ox bx
                : i oy by
                : ~ i d 0
                ~ < d 4 {
                    : i x + ox ? == d 0 - 0 step ? == d 1 step 0
                    : i y + oy ? == d 2 - 0 step ? == d 3 step 0
                    ? & & >= x left <= x right & >= y up <= y down {
                        : i cost ( __el_full q at x y gx gy )
                        ? < cost best { = best cost = bx x = by y } {}
                    } {}
                    = d + d 1
                }
                = n + n 1
                ? | & == ox bx == oy by > n 12 { = step - step 1 } {}
            }
            // then halves
            : ~ i hx * 2 bx
            : ~ i hy * 2 by
            = best ( __el_half q at hx hy gx gy )
            = n 0
            ~ < n 2 {
                : i ox hx
                : i oy hy
                : ~ i d 0
                ~ < d 4 {
                    : i x + ox ? == d 0 -1 ? == d 1 1 0
                    : i y + oy ? == d 2 -1 ? == d 3 1 0
                    ? & & >= x * 2 left <= x * 2 right & >= y * 2 up <= y * 2 down {
                        : i cost ( __el_half q at x y gx gy )
                        ? < cost best { = best cost = hx x = hy y } {}
                    } {}
                    = d + d 1
                }
                = n ? & == ox hx == oy hy 2 + n 1
            }
            ( slice_put [i32] mvs k ( _h4_mv * 4 hx * 4 hy ) )
            ( slice_put [i32] costs k # i32 best )
            = mx + mx 1
        }
        = my + my 1
    }
}

// The cost from one side, the other, or the mean of both.
simd @ __el_pair ( Slice u ) s ( Slice u ) p ( Slice u ) c i step i w i h ( Slice i32 ) mv0 ( Slice i32 ) cost0 ( Slice i32 ) mv1 ( Slice i32 ) cost1 i price ( Slice i32 ) out → v {
    : i pad E4_SMALL_PAD
    : ( Vec u ) room ( vec_zeroed [u] 128 )
    : ( Slice u ) two ( slice_from_vec [u] room )
    : ~ i k 0
    ~ < k * w h {
        : i at + * + pad * 8 / k w step + pad * 8 % k w
        : i a # i ( slice_at [i32] cost0 k )
        : i b # i ( slice_at [i32] cost1 k )
        : ~ i best ? < a b a b
        : ~ i uses ? < a b 1 2
        ( __el_fetch p + at 0 ( slice_at [i32] mv0 k ) step two 0 )
        ( __el_fetch c + at 0 ( slice_at [i32] mv1 k ) step two 64 )
        : i both + ( _e4_satd s at step two 0 two 64 8 8 8 ) * 6 price
        ? < both best { = best both = uses 3 } {}
        ( slice_put [i32] out k # i32 | << best 2 uses )
        = k + k 1
    }
}

inline @ __el_fetch ( Slice u ) p i at i32 mv i step ( Slice u ) d i to → v {
    : i mx >> ( _h4_mv_x mv ) 2
    : i my >> ( _h4_mv_y mv ) 2
    : i from + + at * >> my 1 step >> mx 1
    ( _e4_mix p from p + + from ? == 1 & my 1 step 0 & mx 1 step d to 8 8 8 )
}

// ── Fades ───────────────────────────────────────────────────────────

// How bright a small picture is, and how much it differs from that: 256
// times the means.
: E4Tone { i light i spread }

simd @ __el_tone ( Slice u ) s i w i h → E4Tone {
    : i step ( _e4_small_step w )
    : i n * * 64 w h
    : ~ i sum 0
    : ~ i y 0
    ~ < y * 8 h {
        : ( Slice u ) r ( slice_window [u] s + * + y E4_SMALL_PAD step E4_SMALL_PAD * 8 w )
        : ~ i32 one 0
        : ~ i x 0
        ~ < x * 8 w { = one + one # i32 ( slice_at [u] r x ) = x + x 1 }
        = sum + sum # i one
        = y + y 1
    }
    : i32 mean # i32 / + sum / n 2 n
    : ~ i far 0
    = y 0
    ~ < y * 8 h {
        : ( Slice u ) r ( slice_window [u] s + * + y E4_SMALL_PAD step E4_SMALL_PAD * 8 w )
        : ~ i32 one 0
        : ~ i x 0
        ~ < x * 8 w {
            : i32 d - # i32 ( slice_at [u] r x ) mean
            = one + one ? < d 0 - 0 d d
            = x + x 1
        }
        = far + far # i one
        = y + y 1
    }
    ^ @ E4Tone { / * 256 sum n / * 256 far n }
}

simd @ _e4_weigh_all ( Slice u ) s i factor i more ( Slice u ) out → v {
    : i n ( slice_len [u] s )
    : ( Slice u ) o ( slice_prefix [u] out n )
    : i32 f # i32 factor
    : i32 a # i32 more
    : ~ i k 0
    ~ < k n {
        : i32 v + >> + * # i32 ( slice_at [u] s k ) f # i32 32 # i32 6 a
        ( slice_put [u] o k # u ? < v # i32 0 # i32 0 ? > v # i32 255 # i32 255 v )
        = k + k 1
    }
}

@ __el_moved_sum ( Slice i32 ) costs ( Slice i32 ) facts → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k ( slice_len [i32] costs ) {
        : i a # i ( slice_at [i32] costs k )
        : i b # i ( slice_at [i32] facts + * E4_FACTS k E4_ALONE )
        = sum + sum ? < a b a b
        = k + k 1
    }
    ^ sum
}

// Look for the picture again in one `d` back, weighted, where their tones say
// that it may be the same one in another light; keep the better of the two.
@ __el_fade E4Pairing q i w i h E4Tone now E4Tone then ( Slice i32 ) mvs ( Slice i32 ) costs ( Slice i32 ) facts ( Slice i32 ) out → v {
    ( slice_put [i32] out 0 # i32 0 )
    ( slice_put [i32] out 1 # i32 0 )
    ? < . then spread 256 { ^ } {}
    : i factor / + * 64 . now spread / . then spread 2 . then spread
    : i lit - . now light . then light
    ? | | < factor 1 > factor 127 & == factor 64 < ( __el_size lit ) 128 { ^ } {}
    : i more / + - * 64 . now light * factor . then light ? < - * 64 . now light * factor . then light 0 -8192 8192 16384
    ? | < more -127 > more 127 { ^ } {}
    : i n * w h
    : ( Vec u ) lit_too ( vec_zeroed [u] ( slice_len [u] . q p ) )
    ( _e4_weigh_all . q p factor more ( slice_from_vec [u] lit_too ) )
    : ( Vec i32 ) mvs2 ( vec_zeroed [i32] n )
    : ( Vec i32 ) costs2 ( vec_zeroed [i32] n )
    ( __el_pass @ E4Pairing { . q s ( slice_from_vec [u] lit_too ) . q step . q price } w h ( slice_from_vec [i32] mvs2 ) ( slice_from_vec [i32] costs2 ) ( slice_empty [i32] ) 2 )
    ? < * 100 ( __el_moved_sum ( slice_from_vec [i32] costs2 ) facts ) * 97 ( __el_moved_sum costs facts ) {
        : i _a ( slice_copy [i32] mvs ( slice_from_vec [i32] mvs2 ) )
        : i _b ( slice_copy [i32] costs ( slice_from_vec [i32] costs2 ) )
        ( slice_put [i32] out 0 # i32 factor )
        ( slice_put [i32] out 1 # i32 more )
    } {}
}

inline @ __el_size i v → i { ^ ? < v 0 - 0 v v }

// Look at a picture.
@ _e4_scan sink E4Scan from Semaphore turn → v {
    : ~ E4Scan j from
    : i n * . j w . j h
    : i w . j w
    : i h . j h
    : i step ( _e4_small_step w )
    ( _e4_wait [i32] . . j own facts 1 turn )
    : ( FrontView u ) own ( front_view [u] . . j own small )
    : ( FrontView i32 ) known ( front_view [i32] . . j own facts )
    : ( Slice i32 ) facts ( front_lane [i32] known 0 )
    : ( Vec ( FrontView u ) ) views ( vec_new [( FrontView u )] )
    : ( Vec i ) place ( vec_new [i] )
    : ~ i k 0
    ~ < k + E4_BACK E4_AHEAD {
        ( vec_push [i] place -1 )
        ?? ? < k E4_BACK ( vec_at [? E4Source] . j back k ) ( vec_at [? E4Source] . j ahead - k E4_BACK ) {
            T x → {
                ( _e4_wait [u] . x small 1 turn )
                ( vec_put [i] place k ( vec_len [( FrontView u )] views ) )
                ( vec_push [( FrontView u )] views ( front_view [u] . x small ) )
            }
            F → {}
        }
        = k + k 1
    }
    : ( Slice i32 ) all ( front_rest [i32] . j to 0 )
    : ( Slice u ) s ( front_lane [u] own 0 )
    : i price 2
    : E4Tone tone ( __el_tone s w h )
    : ( Slice i32 ) fades ( slice_window [i32] all + * E4_SEEN n E4_SUMS E4_FADES )
    = k 0
    ~ < k + E4_BACK E4_AHEAD {
        : ( Slice i32 ) mvs ( slice_window [i32] all * * 2 k n n )
        : ( Slice i32 ) costs ( slice_window [i32] all * + * 2 k 1 n n )
        : i v ( vec_at [i] place k )
        ? >= v 0 {
            : b first | == k 0 == k E4_BACK
            : i d ? < k E4_BACK + k 1 + - k E4_BACK 1
            ( __el_pass @ E4Pairing { s ( front_lane [u] ( vec_at [( FrontView u )] views v ) 0 ) step price } w h mvs costs
            ? first ( slice_empty [i32] ) ( slice_window [i32] all * * 2 - k 1 n n ) ? == d 2 4 ? == d 3 3 2 )
            ? < k E4_BACK {
                : ( Slice u ) there ( front_lane [u] ( vec_at [( FrontView u )] views v ) 0 )
                ( __el_fade @ E4Pairing { s there step price } w h tone ( __el_tone there w h ) mvs costs facts ( slice_window [i32] fades * 2 k 2 ) )
            } {}
        } {
            : ~ i z 0
            ~ < z n { ( slice_put [i32] mvs z # i32 0 ) ( slice_put [i32] costs z # i32 1048576 ) = z + z 1 }
            ? < k E4_BACK { ( slice_put [i32] fades * 2 k # i32 0 ) ( slice_put [i32] fades + * 2 k 1 # i32 0 ) } {}
        }
        = k + k 1
    }
    : ( Slice i32 ) sums ( slice_window [i32] all * E4_SEEN n E4_SUMS )
    : ~ i pair 0
    ~ < pair 3 {
        : i a ? == pair 1 1 0
        : i b + E4_BACK ? == pair 0 0 1
        : ( Slice i32 ) out ( slice_window [i32] all * + E4_SEEN_PAIRS pair n n )
        : i va ( vec_at [i] place a )
        : i vb ( vec_at [i] place b )
        ? & >= va 0 >= vb 0 {
            ( __el_pair s ( front_lane [u] ( vec_at [( FrontView u )] views va ) 0 ) ( front_lane [u] ( vec_at [( FrontView u )] views vb ) 0 ) step w h
            ( slice_window [i32] all * * 2 a n n ) ( slice_window [i32] all * + * 2 a 1 n n )
            ( slice_window [i32] all * * 2 b n n ) ( slice_window [i32] all * + * 2 b 1 n n ) price out )
        } {
            : ~ i z 0
            ~ < z n { ( slice_put [i32] out z # i32 4194304 ) = z + z 1 }
        }
        = pair + pair 1
    }
    = k 0
    ~ < k E4_SUMS {
        : ~ i sum 0
        : ~ i z 0
        ~ < z n {
            : i alone # i ( slice_at [i32] facts + * E4_FACTS z E4_ALONE )
            : i v ? == k E4_SUM_ALONE alone ? < k E4_SUM_PAIR # i ( slice_at [i32] all + * - * 2 k 1 n z ) ? < k E4_SUM_NEW >> # i ( slice_at [i32] all + * + E4_SEEN_PAIRS - k E4_SUM_PAIR n z ) 2 ? < alone # i ( slice_at [i32] all + n z ) 1 0
            = sum + sum ? & != k E4_SUM_NEW < alone v alone v
            = z + z 1
        }
        ( slice_put [i32] sums k # i32 sum )
        = k + k 1
    }
    ( front_publish [i32] . j to 1 )
}
