// packages/video/src/enc_cost.nu — how far a prediction is from the picture.
//
//   _e4_sad    the sum of the differences' sizes
//   _e4_satd   the same after a transform of each 4 × 4 block, halved: near
//              to what coding the difference takes
//   _e4_ssd    the sum of their squares
//
// Blocks are 16 or 8 samples wide, for the first of them; 16, 8 or 4 for
// others.

$ `stdlib/core/slice.nu`

// The rows of a block and no more.
inline @ _e4_rows ( Slice u ) p i at i stride i w i h → ( Slice u ) { ^ ( slice_window [u] p at + * - h 1 stride w ) }

// (Written sample by sample: the compiler knows the loop and the instruction
// for it.)
inline @ __ec_far ( Slice u ) a i at ( Slice u ) c i from i n → i32 {
    : ( Slice u ) r ( slice_window [u] a at n )
    : ( Slice u ) q ( slice_window [u] c from n )
    : ~ i32 sum 0
    : ~ i x 0
    ~ < x n {
        : i32 d - # i32 ( slice_at [u] r x ) # i32 ( slice_at [u] q x )
        = sum + sum ? < d 0 - 0 d d
        = x + x 1
    }
    ^ sum
}

simd @ _e4_sad ( Slice u ) s i at i stride ( Slice u ) p i from i step i w i h → i {
    : ( Slice u ) a ( _e4_rows s at stride w h )
    : ( Slice u ) c ( _e4_rows p from step w h )
    : ~ i32 sum 0
    : ~ i y 0
    ? == w 16 {
        ~ < y h { = sum + sum ( __ec_far a * y stride c * y step 16 ) = y + y 1 }
    } {
        ~ < y h { = sum + sum ( __ec_far a * y stride c * y step 8 ) = y + y 1 }
    }
    ^ # i sum
}

inline @ __ec_square ( Slice u ) a i at ( Slice u ) c i from i n → i32 {
    : ( Slice u ) r ( slice_window [u] a at n )
    : ( Slice u ) q ( slice_window [u] c from n )
    : ~ i32 sum 0
    : ~ i x 0
    ~ < x n {
        : i32 d - # i32 ( slice_at [u] r x ) # i32 ( slice_at [u] q x )
        = sum + sum * d d
        = x + x 1
    }
    ^ sum
}

simd @ _e4_ssd ( Slice u ) s i at i stride ( Slice u ) p i from i step i w i h → i {
    : ( Slice u ) a ( _e4_rows s at stride w h )
    : ( Slice u ) c ( _e4_rows p from step w h )
    : ~ i32 sum 0
    : ~ i y 0
    ~ < y h {
        = sum + sum ? == w 16 ( __ec_square a * y stride c * y step 16 ) ? == w 8 ( __ec_square a * y stride c * y step 8 ) ( __ec_square a * y stride c * y step 4 )
        = y + y 1
    }
    ^ # i sum
}

inline @ __ec_size v128 x → v128 { ^ ( nurl_v128_max16 x ( nurl_v128_sub16 ( nurl_v128_zero ) x ) ) }

inline @ __ec_less v128 a v128 b → v128 {
    : v128 z ( nurl_v128_zero )
    ^ ( nurl_v128_sub16 ( nurl_v128_unpacklo8 a z ) ( nurl_v128_unpacklo8 b z ) )
}

// Two 4 × 4 blocks beside each other: four rows of differences to eight
// lanes that add up to both blocks' transformed sizes, halved. (The last of
// the four sums and differences are not made: |a + b| + |a - b| is twice the
// larger of the two.)
inline @ __ec_blocks v128 a v128 b v128 c v128 d → v128 {
    : v128 p ( nurl_v128_add16 a b )
    : v128 q ( nurl_v128_sub16 a b )
    : v128 r ( nurl_v128_add16 c d )
    : v128 s ( nurl_v128_sub16 c d )
    : v128 e ( nurl_v128_add16 p r )
    : v128 f ( nurl_v128_add16 q s )
    : v128 g ( nurl_v128_sub16 p r )
    : v128 h ( nurl_v128_sub16 q s )
    : v128 x ( nurl_v128_unpacklo16 e f )
    : v128 y ( nurl_v128_unpacklo16 g h )
    : v128 z ( nurl_v128_unpackhi16 e f )
    : v128 w ( nurl_v128_unpackhi16 g h )
    : v128 k ( nurl_v128_unpacklo32 x y )
    : v128 l ( nurl_v128_unpackhi32 x y )
    : v128 m ( nurl_v128_unpacklo32 z w )
    : v128 n ( nurl_v128_unpackhi32 z w )
    : v128 c0 ( nurl_v128_unpacklo64 k m )
    : v128 c1 ( nurl_v128_unpackhi64 k m )
    : v128 c2 ( nurl_v128_unpacklo64 l n )
    : v128 c3 ( nurl_v128_unpackhi64 l n )
    ^ ( nurl_v128_add16
    ( nurl_v128_max16 ( __ec_size ( nurl_v128_add16 c0 c1 ) ) ( __ec_size ( nurl_v128_add16 c2 c3 ) ) )
    ( nurl_v128_max16 ( __ec_size ( nurl_v128_sub16 c0 c1 ) ) ( __ec_size ( nurl_v128_sub16 c2 c3 ) ) ) )
}

inline @ _e4_total v128 four → i {
    : v128 two ( nurl_v128_add32 four ( nurl_v128_rotlanes2 four ) )
    ^ # i ( nurl_v128_get32 ( nurl_v128_add32 two ( nurl_v128_rotlanes1 two ) ) 0 )
}

inline @ __ec_four V128x4 a V128x4 b → v128 {
    ^ ( __ec_blocks ( __ec_less . a a . b a ) ( __ec_less . a b . b b ) ( __ec_less . a c . b c ) ( __ec_less . a d . b d ) )
}

// The same for four blocks, two in each half of the registers.
inline @ __ec_wide_size v256 x → v256 { : v256 s ( nurl_v256_sra16 x 15 ) ^ ( nurl_v256_sub16 ( nurl_v256_xor x s ) s ) }

inline @ __ec_wide_less v128 a v128 b → v256 {
    : v128 z ( nurl_v128_zero )
    ^ ( nurl_v256_sub16 ( nurl_v256_join128 ( nurl_v128_unpacklo8 a z ) ( nurl_v128_unpackhi8 a z ) ) ( nurl_v256_join128 ( nurl_v128_unpacklo8 b z ) ( nurl_v128_unpackhi8 b z ) ) )
}

inline @ __ec_wide_blocks v256 a v256 b v256 c v256 d → v256 {
    : v256 p ( nurl_v256_add16 a b )
    : v256 q ( nurl_v256_sub16 a b )
    : v256 r ( nurl_v256_add16 c d )
    : v256 s ( nurl_v256_sub16 c d )
    : v256 e ( nurl_v256_add16 p r )
    : v256 f ( nurl_v256_add16 q s )
    : v256 g ( nurl_v256_sub16 p r )
    : v256 h ( nurl_v256_sub16 q s )
    : v256 x ( nurl_v256_unpacklo16 e f )
    : v256 y ( nurl_v256_unpacklo16 g h )
    : v256 z ( nurl_v256_unpackhi16 e f )
    : v256 w ( nurl_v256_unpackhi16 g h )
    : v256 k ( nurl_v256_unpacklo32 x y )
    : v256 l ( nurl_v256_unpackhi32 x y )
    : v256 m ( nurl_v256_unpacklo32 z w )
    : v256 n ( nurl_v256_unpackhi32 z w )
    : v256 c0 ( nurl_v256_unpacklo64 k m )
    : v256 c1 ( nurl_v256_unpackhi64 k m )
    : v256 c2 ( nurl_v256_unpacklo64 l n )
    : v256 c3 ( nurl_v256_unpackhi64 l n )
    // (the halves of |a + b| + |a - b|, as there is no larger of two here)
    : v256 s0 ( nurl_v256_add16 c0 c1 )
    : v256 s1 ( nurl_v256_sub16 c0 c1 )
    : v256 s2 ( nurl_v256_add16 c2 c3 )
    : v256 s3 ( nurl_v256_sub16 c2 c3 )
    : v256 u ( nurl_v256_add16 ( __ec_wide_size ( nurl_v256_add16 s0 s2 ) ) ( __ec_wide_size ( nurl_v256_sub16 s0 s2 ) ) )
    : v256 v ( nurl_v256_add16 ( __ec_wide_size ( nurl_v256_add16 s1 s3 ) ) ( __ec_wide_size ( nurl_v256_sub16 s1 s3 ) ) )
    ^ ( nurl_v256_add32 ( nurl_v256_madd16 u ( nurl_v256_bcast16 1 ) ) ( nurl_v256_madd16 v ( nurl_v256_bcast16 1 ) ) )
}

inline @ __ec_wide_row ( Slice u ) s i at ( Slice u ) p ( Slice u ) q i from → v256 { ^ ( __ec_wide_less ( slice_v128 s at ) ( nurl_v128_avg8u ( slice_v128 p from ) ( slice_v128 q from ) ) ) }

// 16 samples wide, against the mean of two predictions; one of them twice is
// that one.
simd @ _e4_satd16 ( Slice u ) s i at i stride ( Slice u ) p i from ( Slice u ) q i also i step i h → i {
    : ( Slice u ) a ( _e4_rows s at stride 16 h )
    : ( Slice u ) c ( _e4_rows p from step 16 h )
    : ( Slice u ) d ( _e4_rows q also step 16 h )
    : ~ v256 sum ( nurl_v256_zero )
    : ~ i y 0
    ~ < y h {
        : i r * y stride
        : i o * y step
        = sum ( nurl_v256_add32 sum ( __ec_wide_blocks ( __ec_wide_row a r c d o ) ( __ec_wide_row a + r stride c d + o step )
        ( __ec_wide_row a + r * 2 stride c d + o * 2 step ) ( __ec_wide_row a + r * 3 stride c d + o * 3 step ) ) )
        = y + y 4
    }
    ^ >> ( _e4_total ( nurl_v128_add32 ( nurl_v256_lo128 sum ) ( nurl_v256_hi128 sum ) ) ) 1
}

inline @ __ec_row_pair ( Slice u ) s i at i under ( Slice u ) p ( Slice u ) q i from i below → v256 {
    ^ ( nurl_v256_join128
    ( __ec_less ( slice_v128_low8 s at ) ( nurl_v128_avg8u ( slice_v128_low8 p from ) ( slice_v128_low8 q from ) ) )
    ( __ec_less ( slice_v128_low8 s + at under ) ( nurl_v128_avg8u ( slice_v128_low8 p + from below ) ( slice_v128_low8 q + from below ) ) ) )
}

// The same for a width of 16 or 8, `h` a multiple of 8.
simd @ _e4_satd ( Slice u ) s i at i stride ( Slice u ) p i from ( Slice u ) q i also i step i w i h → i {
    ? == w 16 { ^ ( _e4_satd16 s at stride p from q also step h ) } {}
    : ( Slice u ) a ( _e4_rows s at stride 8 h )
    : ( Slice u ) c ( _e4_rows p from step 8 h )
    : ( Slice u ) d ( _e4_rows q also step 8 h )
    : i under * 4 stride
    : i below * 4 step
    : ~ v256 sum ( nurl_v256_zero )
    : ~ i y 0
    ~ < y h {
        : i r * y stride
        : i o * y step
        // the upper four rows in one half of each register, the lower in the other
        = sum ( nurl_v256_add32 sum ( __ec_wide_blocks ( __ec_row_pair a r under c d o below ) ( __ec_row_pair a + r stride under c d + o step below )
        ( __ec_row_pair a + r * 2 stride under c d + o * 2 step below ) ( __ec_row_pair a + r * 3 stride under c d + o * 3 step below ) ) )
        = y + y 8
    }
    ^ >> ( _e4_total ( nurl_v128_add32 ( nurl_v256_lo128 sum ) ( nurl_v256_hi128 sum ) ) ) 1
}

// Of one 4 × 4 block.
simd @ _e4_satd4 ( Slice u ) s i at i stride ( Slice u ) p i from i step → i {
    : V128x4 a ( slice_v128x4_low4 s at stride )
    : V128x4 b ( slice_v128x4_low4 p from step )
    ^ ( _e4_total ( nurl_v128_madd16 ( __ec_four a b ) ( nurl_v128_bcast16 1 ) ) )
}

// The mean of two predictions, or of one twice, where samples are made: `w`
// 16, 8 or 4.
simd @ _e4_mix ( Slice u ) p i from ( Slice u ) q i also i step ( Slice u ) d i to i stride i w i h → v {
    : ( Slice u ) a ( _e4_rows p from step w h )
    : ( Slice u ) c ( _e4_rows q also step w h )
    : ( Slice u ) o ( _e4_rows d to stride w h )
    : ~ i y 0
    ~ < y h {
        ? == w 16 { ( slice_put_v128 o * y stride ( nurl_v128_avg8u ( slice_v128 a * y step ) ( slice_v128 c * y step ) ) ) } {
            ? == w 8 { ( slice_put_v128_low8 o * y stride ( nurl_v128_avg8u ( slice_v128_low8 a * y step ) ( slice_v128_low8 c * y step ) ) ) } {
                ( slice_put_v128_low4 o * y stride ( nurl_v128_avg8u ( slice_v128_low4 a * y step ) ( slice_v128_low4 c * y step ) ) )
            }
        }
        = y + y 1
    }
}

// How much the samples of a block differ from their mean: the sum of the
// squares, `w` 16 or 8.
: E4Spread { i sum i squares }

inline @ __ec_spread_row ( Slice u ) a i at i n → E4Spread {
    : ( Slice u ) r ( slice_window [u] a at n )
    : ~ i32 sum 0
    : ~ i32 sq 0
    : ~ i x 0
    ~ < x n {
        : i32 v # i32 ( slice_at [u] r x )
        = sum + sum v
        = sq + sq * v v
        = x + x 1
    }
    ^ @ E4Spread { # i sum # i sq }
}

simd @ _e4_energy ( Slice u ) s i at i stride i w → i {
    : ( Slice u ) a ( _e4_rows s at stride w w )
    : ~ i sum 0
    : ~ i sq 0
    : ~ i y 0
    ~ < y w {
        : E4Spread r ? == w 16 ( __ec_spread_row a * y stride 16 ) ( __ec_spread_row a * y stride 8 )
        = sum + sum . r sum
        = sq + sq . r squares
        = y + y 1
    }
    ^ - sq / * sum sum * w w
}

// The mean of 16 × 16 samples.
simd @ _e4_mean ( Slice u ) s i at i stride → i {
    : ( Slice u ) a ( _e4_rows s at stride 16 16 )
    : ~ i sum 128
    : ~ i y 0
    ~ < y 16 { = sum + sum . ( __ec_spread_row a * y stride 16 ) sum = y + y 1 }
    ^ >> sum 8
}
