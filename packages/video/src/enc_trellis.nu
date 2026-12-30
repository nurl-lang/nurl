// packages/video/src/enc_trellis.nu — which levels to send for a block.
//
// Rounding a coefficient to the nearest level is best for the picture and
// not for the size: a level less costs fewer bits, and one that is 0 may end
// the block sooner. Here every coefficient has two candidates or three, and
// the way through them with the least squared error plus lambda times bits
// is found from the last coefficient to the first, in the order the levels
// are written. What a level costs depends on those written before it by no
// more than eight states, so eight ways are kept at a time.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `enc_pen.nu`
$ `enc_syntax.nu`

// Room for the ways: 64 places of 8 states, and the places that have a
// choice.
: E4Ways { ( Vec i32 ) back ( Vec i32 ) spots }

@ _e4_ways → E4Ways { ^ @ E4Ways { ( vec_zeroed [i32] 512 ) ( vec_zeroed [i32] 64 ) } }

// What a block is quantised by.
: E4Step {
    ( Slice i32 ) factors
    i shift  // the factor's
    ( Slice f ) worths
    f lambda  // squared error for one part of a bit
}

inline @ __et_price ( Slice u ) state ( Slice i32 ) price i k i bit → f {
    ^ # f # i ( slice_at [i32] price & ^^ # i ( slice_at [u] state & k 1023 ) bit 255 )
}

// The states: nothing written yet; one, two, three or more ones; then with
// one, two, three, four or more larger levels.
inline @ __et_first i node → i { ^ ? < node 4 + node 1 0 }

inline @ __et_after i node i level → i {
    ^ ? == level 1 ? < node 3 + node 1 node ? < node 4 4 ? < node 7 + node 1 7
}

// Bits, in parts, of what follows the first decision of a level above 1.
inline @ __et_rest ( Slice u ) state ( Slice i32 ) price i more i level → f {
    : i n ? < level 15 level 15
    : ~ f bits * # f - n 2 ( __et_price state price more 1 )
    ? < level 15 { = bits + bits ( __et_price state price more 0 ) } {
        = bits + bits # f * E4_BIT + 1 * 2 - 63 ( nurl_clz # u64 - level 14 )
    }
    ^ bits
}

// Choose the levels of the block of kind `cat` whose coefficients begin at
// `k` in `c`: `most` of them, where `scan` says. `skip` is what saying that
// there are none takes less than that there are some, in parts of a bit.
// Answers how much better than no levels they are, 0 for none; they go to the
// same places of `lev`.
simd @ _e4_trellis ( Slice i32 ) c ( Slice i32 ) lev i k i cat i most ( Slice i ) scan ( Slice i ) places E4Step q ( Slice u ) state ( Slice i32 ) price i skip E4Ways ways → f {
    : i size ? == cat 5 64 16
    : ( Slice i32 ) a ( slice_window [i32] c k size )
    : ( Slice i32 ) o ( slice_window [i32] lev k size )
    : ( Slice i ) order ( slice_prefix [i] scan most )
    : ( Slice i32 ) back ( slice_from_vec [i32] . ways back )
    : ( Slice i32 ) spots ( slice_from_vec [i32] . ways spots )
    : E4Places at ( _e4_places cat )
    : i half << 1 - . q shift 1
    : f unit / # f << 1 . q shift 1.0
    : f never 1.0e30
    // the ways' costs so far, less those of sending nothing
    : ~ f c0 0.0
    : ~ f c1 never
    : ~ f c2 never
    : ~ f c3 never
    : ~ f c4 never
    : ~ f c5 never
    : ~ f c6 never
    : ~ f c7 never
    : ~ b begun F
    : ~ i n 0
    : ~ i j most
    ~ > j 0 {
        = j - j 1
        : i place ( slice_at [i] order j )
        : i32 raw ( slice_at [i32] a place )
        ( slice_put [i32] o place # i32 0 )
        : i v # i ? < raw # i32 0 - # i32 0 raw raw
        : i factor # i ( slice_at [i32] . q factors place )
        : i top >> + * v factor half . q shift
        : i ctx ? == cat 5 ( slice_at [i] places & j 63 ) ? & == cat 3 > j 2 2 j
        ? & == top 0 ! begun {} {
            : b end == j - most 1
            : f none ? end 0.0 * . q lambda ( __et_price state price + . at sig ctx 0 )
            ? == top 0 {
                = c1 + c1 none = c2 + c2 none = c3 + c3 none = c4 + c4 none
                = c5 + c5 none = c6 + c6 none = c7 + c7 none
            } {
                = begun T
                : f some ? end 0.0 * . q lambda ( __et_price state price + . at sig ctx 1 )
                : i lctx ? == cat 5 ( slice_at [i] places + 64 & j 63 ) ctx
                : f last ? end 0.0 * . q lambda ( __et_price state price + . at last lctx 1 )
                : f more ? end 0.0 * . q lambda ( __et_price state price + . at last lctx 0 )
                : f worth ( slice_at [f] . q worths place )
                : f all * * # f v # f v worth
                // begin with the level 0
                : ~ f n0 c0
                : ~ f n1 + c1 none
                : ~ f n2 + c2 none
                : ~ f n3 + c3 none
                : ~ f n4 + c4 none
                : ~ f n5 + c5 none
                : ~ f n6 + c6 none
                : ~ f n7 + c7 none
                : ( Slice i32 ) row ( slice_window [i32] back * 8 n 8 )
                : ~ i z 0
                ~ < z 8 { ( slice_put [i32] row z # i32 z ) = z + z 1 }
                : ~ i level top
                ~ & >= level 1 >= level - top 1 {
                    : f off - # f v / * # f level unit # f factor
                    : f gain + - * * off off worth all * . q lambda # f E4_BIT
                    : ~ i node 0
                    ~ < node 8 {
                        : f was ? == node 0 c0 ? == node 1 c1 ? == node 2 c2 ? == node 3 c3 ? == node 4 c4 ? == node 5 c5 ? == node 6 c6 c7
                        ? < was 1.0e29 {
                            : i one + . at abs ( __et_first node )
                            : ~ f bits ( __et_price state price one ? == level 1 0 1 )
                            ? > level 1 {
                                : i large ? < node 4 0 - node 3
                                = bits + bits ( __et_rest state price + + . at abs 5 ? < large . at top large . at top level )
                            } {}
                            : f now + + + was gain * . q lambda bits + some ? == node 0 last more
                            : i to ( __et_after node level )
                            : f best ? == to 1 n1 ? == to 2 n2 ? == to 3 n3 ? == to 4 n4 ? == to 5 n5 ? == to 6 n6 n7
                            ? < now best {
                                ( slice_put [i32] row to # i32 | node << level 3 )
                                ? == to 1 { = n1 now } ? == to 2 { = n2 now } ? == to 3 { = n3 now } ? == to 4 { = n4 now } ? == to 5 { = n5 now } ? == to 6 { = n6 now } { = n7 now }
                            } {}
                        } {}
                        = node + node 1
                    }
                    = level - level 1
                }
                = c0 n0 = c1 n1 = c2 n2 = c3 n3 = c4 n4 = c5 n5 = c6 n6 = c7 n7
                ( slice_put [i32] spots & n 63 # i32 place )
                = n + n 1
            }
        }
    }
    : ~ f best c1
    : ~ i node 1
    ? < c2 best { = best c2 = node 2 } {}
    ? < c3 best { = best c3 = node 3 } {}
    ? < c4 best { = best c4 = node 4 } {}
    ? < c5 best { = best c5 = node 5 } {}
    ? < c6 best { = best c6 = node 6 } {}
    ? < c7 best { = best c7 = node 7 } {}
    = best + best * . q lambda # f skip
    ? >= best 0.0 { ^ 0.0 } {}
    ~ > n 0 {
        = n - n 1
        : i one # i ( slice_at [i32] back + * 8 n node )
        : i level >> one 3
        ? > level 0 {
            : i place # i ( slice_at [i32] spots n )
            ( slice_put [i32] o place # i32 ? < ( slice_at [i32] a place ) # i32 0 - 0 level level )
        } {}
        = node & one 7
    }
    ^ - 0.0 best
}
