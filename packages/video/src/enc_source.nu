// packages/video/src/enc_source.nu — a picture to be coded, made ready.
//
// Its samples in whole macroblocks, a copy half as large for looking ahead,
// and of each macroblock how much is going on in it. Pictures given as RGB
// become BT.709 in the limited range, chroma halfway between two rows and
// on the left one of two columns, where the stream says it lies.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/float.nu`
$ `deps/image/src/core.nu`
$ `enc_cost.nu`

// The small copy goes on past its edges by so many samples.
: i E4_SMALL_PAD 24

: E4Source {
    ( Front u ) samples  // three lanes, rows of macroblocks
    ( Front u ) small  // one lane, one unit
    ( Front i32 ) facts  // four words a macroblock, _e4_facts
}

// What the words of a macroblock are.
: i E4_FACTS 4

// How much finer than the rest it is to be quantised, or coarser, in parts of
// 256 of a quantiser.
: i E4_SHIFT 0

// The mean of its luma.
: i E4_LIGHT 1

// What the small copy's block costs predicted from its neighbours.
: i E4_ALONE 2

// 256 times what squared error counts there by that shift.
: i E4_WEIGH 3

: E4Fresh {
    ( FrontWriter u ) samples
    ( FrontWriter u ) small
    ( FrontWriter i32 ) facts
}

inline @ _e4_small_step i w → i { ^ + * 8 w * 2 E4_SMALL_PAD }

@ _e4_taken [A : Send : Sync] ( FrontPool A ) pool i n A none → ( Vec A ) {
    ?? ( front_pool_take [A] pool n ) { T x → { ^ x } F → {} }
    : ( Vec A ) v ( vec_with_cap [A] n )
    ~ < ( vec_len [A] v ) n { ( vec_push [A] v none ) }
    ^ v
}

@ _e4_fresh ( FrontPool u ) pool ( FrontPool i32 ) words i w i h → E4Fresh {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per * 256 w ) ( vec_push [i] per * 64 w ) ( vec_push [i] per * 64 w )
    : ( Vec i ) one ( vec_new [i] )
    : i small * ( _e4_small_step w ) + * 8 h * 2 E4_SMALL_PAD
    ( vec_push [i] one small )
    : ( Vec i ) four ( vec_new [i] )
    : i facts * * w h E4_FACTS
    ( vec_push [i] four facts )
    ^ @ E4Fresh {
        ( front_new_in [u] pool ( _e4_taken [u] pool * 384 * w h 0 ) h per )
        ( front_new_in [u] pool ( _e4_taken [u] pool small 0 ) 1 one )
        ( front_new_in [i32] words ( _e4_taken [i32] words facts 0 ) 1 four )
    }
}

@ _e4_fresh_source E4Fresh f → E4Source { ^ @ E4Source { ( front_reader [u] . f samples ) ( front_reader [u] . f small ) ( front_reader [i32] . f facts ) } }

// ── Colours ─────────────────────────────────────────────────────────

// Y, and what R, G and B give to Cb and Cr, times 65536.
: i32 __ES_YR 11966

: i32 __ES_YG 40254

: i32 __ES_YB 4064

simd @ __es_luma_row ( Slice u ) rgb i at i ch i n ( Slice u ) out i to → v {
    : ( Slice u ) o ( slice_window [u] out to n )
    ? == ch 1 {
        : ( Slice u ) s ( slice_window [u] rgb at n )
        : ~ i x 0
        ~ < x n { ( slice_put [u] o x # u >> + * # i32 ( slice_at [u] s x ) # i32 56284 # i32 1081344 # i32 16 ) = x + x 1 }
        ^
    } {}
    ? == ch 3 {
        : ( Slice u ) s ( slice_window [u] rgb at * 3 n )
        : ~ i x 0
        ~ < x n {
            : i32 r # i32 ( slice_at [u] s * 3 x )
            : i32 g # i32 ( slice_at [u] s + * 3 x 1 )
            : i32 b # i32 ( slice_at [u] s + * 3 x 2 )
            ( slice_put [u] o x # u >> + + + * r __ES_YR * g __ES_YG * b __ES_YB # i32 1081344 # i32 16 )
            = x + x 1
        }
        ^
    } {}
    : ( Slice u ) s ( slice_window [u] rgb at * 4 n )
    : ~ i x 0
    ~ < x n {
        : i32 r # i32 ( slice_at [u] s * 4 x )
        : i32 g # i32 ( slice_at [u] s + * 4 x 1 )
        : i32 b # i32 ( slice_at [u] s + * 4 x 2 )
        ( slice_put [u] o x # u >> + + + * r __ES_YR * g __ES_YG * b __ES_YB # i32 1081344 # i32 16 )
        = x + x 1
    }
}

// The sums of two rows: R, G and B in three runs of `n`.
simd @ __es_two_rows ( Slice u ) rgb i a i b i ch i n ( Slice i32 ) sums → v {
    : ( Slice u ) p ( slice_window [u] rgb a * ch n )
    : ( Slice u ) q ( slice_window [u] rgb b * ch n )
    : ( Slice i32 ) o ( slice_window [i32] sums 0 * 3 n )
    ? == ch 3 {
        : ~ i x 0
        ~ < x n {
            ( slice_put [i32] o x + # i32 ( slice_at [u] p * 3 x ) # i32 ( slice_at [u] q * 3 x ) )
            ( slice_put [i32] o + n x + # i32 ( slice_at [u] p + * 3 x 1 ) # i32 ( slice_at [u] q + * 3 x 1 ) )
            ( slice_put [i32] o + * 2 n x + # i32 ( slice_at [u] p + * 3 x 2 ) # i32 ( slice_at [u] q + * 3 x 2 ) )
            = x + x 1
        }
        ^
    } {}
    : ~ i x 0
    ~ < x n {
        ( slice_put [i32] o x + # i32 ( slice_at [u] p * 4 x ) # i32 ( slice_at [u] q * 4 x ) )
        ( slice_put [i32] o + n x + # i32 ( slice_at [u] p + * 4 x 1 ) # i32 ( slice_at [u] q + * 4 x 1 ) )
        ( slice_put [i32] o + * 2 n x + # i32 ( slice_at [u] p + * 4 x 2 ) # i32 ( slice_at [u] q + * 4 x 2 ) )
        = x + x 1
    }
}

// Every second column of those, with the ones beside it by halves, as
// chroma: eight samples a sum.
simd @ __es_chroma_row ( Slice i32 ) sums i n ( Slice u ) cb ( Slice u ) cr i to → v {
    : i half / + n 1 2
    : ( Slice i32 ) s ( slice_window [i32] sums 0 * 3 n )
    : ( Slice u ) u8 ( slice_window [u] cb to half )
    : ( Slice u ) v8 ( slice_window [u] cr to half )
    : ~ i x 0
    ~ < x half {
        : i m * 2 x
        : i l ? > m 0 - m 1 0
        : i k ? < + m 1 n + m 1 m
        : i32 r + + ( slice_at [i32] s l ) * 2 ( slice_at [i32] s m ) ( slice_at [i32] s k )
        : i32 g + + ( slice_at [i32] s + n l ) * 2 ( slice_at [i32] s + n m ) ( slice_at [i32] s + n k )
        : i32 b + + ( slice_at [i32] s + * 2 n l ) * 2 ( slice_at [i32] s + * 2 n m ) ( slice_at [i32] s + * 2 n k )
        ( slice_put [u] u8 x # u >> - - + * b # i32 28784 # i32 67371008 * r # i32 6596 * g # i32 22188 # i32 19 )
        ( slice_put [u] v8 x # u >> - - + * r # i32 28784 # i32 67371008 * g # i32 26145 * b # i32 2639 # i32 19 )
        = x + x 1
    }
}

// The last sample of each row again up to `wide`, the last row again up to
// `tall`.
@ __es_fill ( Slice u ) d i n i m i wide i tall → v {
    : ~ i y 0
    ~ & < y m < n wide {
        : ( Slice u ) o ( slice_window [u] d * y wide wide )
        : u last ( slice_at [u] o - n 1 )
        : ~ i x n
        ~ < x wide { ( slice_put [u] o x last ) = x + x 1 }
        = y + y 1
    }
    = y m
    ~ < y tall {
        : i _n ( slice_copy [u] ( slice_window [u] d * y wide wide ) ( slice_window [u] d * - m 1 wide wide ) )
        = y + y 1
    }
}

// Take an image; its size has been checked.
@ _e4_take_image E4Fresh f Image im i w i h → v {
    : i n . im width
    : i m . im height
    : i ch . im channels
    : ( Slice u ) rgb ( slice_from_vec [u] . im data )
    : ( Slice u ) y ( front_rest [u] . f samples 0 )
    : ( Slice u ) cb ( front_rest [u] . f samples 1 )
    : ( Slice u ) cr ( front_rest [u] . f samples 2 )
    : ~ i r 0
    ~ < r m { ( __es_luma_row rgb * * r n ch ch n y * * r 16 w ) = r + r 1 }
    : i half / + n 1 2
    : i rows / + m 1 2
    ? == ch 1 {
        : i all * 64 * w h
        : ~ i k 0
        ~ < k all { ( slice_put [u] cb k # u 128 ) ( slice_put [u] cr k # u 128 ) = k + k 1 }
    } {
        : ( Vec i32 ) sums ( vec_zeroed [i32] * 3 n )
        : ( Slice i32 ) s ( slice_from_vec [i32] sums )
        = r 0
        ~ < r rows {
            : i a * 2 r
            ( __es_two_rows rgb * * a n ch * * ? < + a 1 m + a 1 a n ch ch n s )
            ( __es_chroma_row s n cb cr * r * 8 w )
            = r + r 1
        }
    }
    ( __es_fill y n m * 16 w * 16 h )
    ( __es_fill cb half rows * 8 w * 8 h )
    ( __es_fill cr half rows * 8 w * 8 h )
}

// Take samples that are BT.709 already: three planes, without gaps.
@ _e4_take_planes E4Fresh f ( Vec u ) data i n i m i w i h → v {
    : ( Slice u ) s ( slice_from_vec [u] data )
    : ~ i at 0
    : ~ i lane 0
    ~ < lane 3 {
        : i wide ? == lane 0 n / + n 1 2
        : i tall ? == lane 0 m / + m 1 2
        : i step * w ? == lane 0 16 8
        : ( Slice u ) d ( front_rest [u] . f samples lane )
        : ~ i y 0
        ~ < y tall {
            : i _n ( slice_copy [u] ( slice_window [u] d * y step wide ) ( slice_window [u] s + at * y wide wide ) )
            = y + y 1
        }
        ( __es_fill d wide tall step * h ? == lane 0 16 8 )
        = at + at * wide tall
        = lane + lane 1
    }
}

// ── The small copy, and the facts ───────────────────────────────────

simd @ __es_halve ( Slice u ) s i at i stride i n ( Slice u ) o i to → v {
    : ( Slice u ) a ( slice_window [u] s at * 2 n )
    : ( Slice u ) b ( slice_window [u] s + at stride * 2 n )
    : ( Slice u ) d ( slice_window [u] o to n )
    : ~ i x 0
    ~ < x n {
        : i32 v + + # i32 ( slice_at [u] a * 2 x ) # i32 ( slice_at [u] a + * 2 x 1 ) + # i32 ( slice_at [u] b * 2 x ) # i32 ( slice_at [u] b + * 2 x 1 )
        ( slice_put [u] d x # u >> + v # i32 2 # i32 2 )
        = x + x 1
    }
}

// A block of 8 × 8 of the small copy from its neighbours in the picture
// itself: by columns, by rows, or their mean; the least of the three.
simd @ __es_alone ( Slice u ) s i at i step ( Slice u ) room → i {
    : ~ i sum 8
    : ~ i k 0
    ~ < k 8 { = sum + sum + # i ( slice_at [u] s + - at step k ) # i ( slice_at [u] s - + at * k step 1 ) = k + k 1 }
    : ( Slice u ) flat ( slice_window [u] room 0 64 )
    : ( Slice u ) across ( slice_window [u] room 64 64 )
    : ( Slice u ) down ( slice_window [u] room 128 64 )
    : v128 mean ( nurl_v128_bcast8 >> sum 4 )
    : v128 above ( slice_v128_low8 s - at step )
    = k 0
    ~ < k 8 {
        ( slice_put_v128_low8 flat * 8 k mean )
        ( slice_put_v128_low8 down * 8 k above )
        ( slice_put_v128_low8 across * 8 k ( nurl_v128_bcast8 # i ( slice_at [u] s - + at * k step 1 ) ) )
        = k + k 1
    }
    : i a ( _e4_satd s at step flat 0 flat 0 8 8 8 )
    : i b ( _e4_satd s at step across 0 across 0 8 8 8 )
    : i c ( _e4_satd s at step down 0 down 0 8 8 8 )
    : i d ? < a b a b
    ^ ? < c d c d
}

// By how much a macroblock's quantiser differs from the picture's. The eye
// takes in an error by what is around it: where nothing happens the least
// step shows, in turmoil nothing does. In the dark of a sky it sees steps of
// a single level, so what is dark and nearly even gets finer still.
@ __es_shift i busy i light → f {
    : f much / ( log # f + busy 1 ) ( log 2.0 )
    : f plain * 1.04 - much 14.427
    : f even ( __es_part - 11.0 much 4.0 )
    // (black is not seen to have steps)
    : f dark * ( __es_part - 100.0 # f light 50.0 ) ( __es_part - # f light 16.0 8.0 )
    ^ - plain * E4_DARK * even dark
}

// v / all, from 0 to 1.
@ __es_part f v f all → f { ^ ? < v 0.0 0.0 ? > v all 1.0 / v all }

: f E4_DARK 5.0

// The rest of getting ready, once the samples are there: then all of it is
// handed out.
simd @ _e4_ready inout E4Fresh f i w i h → v {
    : ( Slice u ) y ( front_rest [u] . f samples 0 )
    : ( Slice u ) cb ( front_rest [u] . f samples 1 )
    : ( Slice u ) cr ( front_rest [u] . f samples 2 )
    : ( Slice u ) o ( front_rest [u] . f small 0 )
    : i step ( _e4_small_step w )
    : i n * 8 w
    : i m * 8 h
    : i pad E4_SMALL_PAD
    : ~ i r 0
    ~ < r m {
        : i to * + r pad step
        ( __es_halve y * * 2 r * 16 w * 16 w n o + to pad )
        : ( Slice u ) row ( slice_window [u] o to step )
        : u first ( slice_at [u] row pad )
        : u last ( slice_at [u] row - + pad n 1 )
        : ~ i x 0
        ~ < x pad { ( slice_put [u] row x first ) ( slice_put [u] row + + pad n x last ) = x + x 1 }
        = r + r 1
    }
    = r 0
    ~ < r pad {
        : i _a ( slice_copy [u] ( slice_window [u] o * r step step ) ( slice_window [u] o * pad step step ) )
        : i _b ( slice_copy [u] ( slice_window [u] o * + + pad m r step step ) ( slice_window [u] o * - + pad m 1 step step ) )
        = r + r 1
    }
    : ( Slice i32 ) facts ( front_rest [i32] . f facts 0 )
    : ( Vec u ) room ( vec_zeroed [u] 192 )
    : ( Slice u ) scratch ( slice_from_vec [u] room )
    : ~ i k 0
    ~ < k * w h {
        : i my / k w
        : i mx % k w
        : i at + * * 256 my w * 16 mx
        : i at_c + * * 64 my w * 8 mx
        : i busy + + ( _e4_energy y at * 16 w 16 ) ( _e4_energy cb at_c * 8 w 8 ) ( _e4_energy cr at_c * 8 w 8 )
        : i light ( _e4_mean y at * 16 w )
        : f shift ( __es_shift busy light )
        ( slice_put [i32] facts + * E4_FACTS k E4_SHIFT # i32 # i * 256.0 shift )
        ( slice_put [i32] facts + * E4_FACTS k E4_LIGHT # i32 light )
        ( slice_put [i32] facts + * E4_FACTS k E4_WEIGH # i32 # i * 256.0 ( pow 2.0 / shift -6.0 ) )
        ( slice_put [i32] facts + * E4_FACTS k E4_ALONE # i32 ( __es_alone o + * + pad * 8 my step + pad * 8 mx step scratch ) )
        = k + k 1
    }
    ( front_publish [u] . f samples h )
    ( front_publish [u] . f small 1 )
    ( front_publish [i32] . f facts 1 )
}
