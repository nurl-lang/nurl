// image/jpeg_idct.nu — the inverse DCT of an 8×8 block, in integers.
//
// The accurate integer method of the reference library (13 fraction bits
// for the constants, two more kept between the passes): one pass over the
// columns, one over the rows, eight transforms at once. The samples are the
// reference library's, bit for bit.
//
// It is here twice: in sixteen bits, for a block whose coefficients come to
// JIDCT_SMALL at the most, all their sizes added up, as any block made from
// samples has; and in thirty-two for what a damaged file can hold.
//
// A block's coefficients, and the steps they are multiplied by, lie in the
// order the first of the two takes them in (jidct_places): what a product of
// two pairs needs side by side, and the columns so that the pairs of the second
// pass come out of the first by one interleaving.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// ── Sixteen bits ─────────────────────────────────────────────────────
//
// No transform makes more of its input than 1.387 times its sizes' sum, and
// four times that is what the first pass hands on: it fits.
: i JIDCT_SMALL 5900

// Where the coefficient of each natural place (row · 8 + column) lies: rows in
// pairs, 0 and 4, 2 and 6, 7 and 1, 5 and 3, and in each the columns 0, 2, 7, 5,
// 4, 6, 1, 3.
@ jidct_places → ( Vec i ) {
    : ( Vec i ) out ( vec_with_cap [i] 64 )
    : ~ i k 0
    ~ < k 64 {
        // (three bits for each of 0 to 7: its pair and which of the two; its lane)
        : i row & 7 >> 0x8F1EA8 * 3 >> k 3
        : i column & 7 >> 0x55CE70 * 3 & k 7
        ( vec_push [i] out + + * & row 6 8 * column 2 & row 1 )
        = k + k 1
    }
    ^ out
}

// The four pairs of rows (or of columns) of eight transforms.
: JPairs { v256 p04 v256 p26 v256 p71 v256 p53 }

// Eight results of eight transforms, in thirty-two bits.
: JEight { v256 r0 v256 r1 v256 r2 v256 r3 v256 r4 v256 r5 v256 r6 v256 r7 }

// first · a + second · b, for the eight pairs of `p`.
inline @ __jidct_by v256 p i a i b2 → v256 { ^ ( nurl_v256_madd16 p ( nurl_v256_bcast32 | & a 65535 << & b2 65535 16 ) ) }

// One pass: `round` is added and `down` bits dropped.
inline @ __jidct_both JPairs x i round i down → JEight {
    : v256 half ( nurl_v256_bcast32 round )
    : v256 s0 ( nurl_v256_add32 ( __jidct_by . x p04 8192 8192 ) half )
    : v256 s1 ( nurl_v256_add32 ( __jidct_by . x p04 8192 -8192 ) half )
    : v256 e2 ( __jidct_by . x p26 4433 -10704 )
    : v256 e3 ( __jidct_by . x p26 10703 4433 )
    : v256 a0 ( nurl_v256_add32 s0 e3 )
    : v256 a3 ( nurl_v256_sub32 s0 e3 )
    : v256 a1 ( nurl_v256_add32 s1 e2 )
    : v256 a2 ( nurl_v256_sub32 s1 e2 )
    : v256 o0 ( nurl_v256_add32 ( __jidct_by . x p71 -11363 2260 ) ( __jidct_by . x p53 9633 -6436 ) )
    : v256 o1 ( nurl_v256_add32 ( __jidct_by . x p71 9633 6437 ) ( __jidct_by . x p53 2261 -11362 ) )
    : v256 o2 ( nurl_v256_add32 ( __jidct_by . x p71 -6436 9633 ) ( __jidct_by . x p53 -11362 -2259 ) )
    : v256 o3 ( nurl_v256_add32 ( __jidct_by . x p71 2260 11363 ) ( __jidct_by . x p53 6437 9633 ) )
    ^ @ JEight {
        ( nurl_v256_sra32 ( nurl_v256_add32 a0 o3 ) down ) ( nurl_v256_sra32 ( nurl_v256_add32 a1 o2 ) down )
        ( nurl_v256_sra32 ( nurl_v256_add32 a2 o1 ) down ) ( nurl_v256_sra32 ( nurl_v256_add32 a3 o0 ) down )
        ( nurl_v256_sra32 ( nurl_v256_sub32 a3 o0 ) down ) ( nurl_v256_sra32 ( nurl_v256_sub32 a2 o1 ) down )
        ( nurl_v256_sra32 ( nurl_v256_sub32 a1 o2 ) down ) ( nurl_v256_sra32 ( nurl_v256_sub32 a0 o3 ) down )
    }
}

// Two rows of the first pass, the columns 0 2 7 5 | 4 6 1 3 of each, as one row's
// four pairs after the other's.
inline @ __jidct_rows v256 a v256 b2 → v256 {
    : v256 p ( nurl_v256_packs32 a b2 )
    : v128 l ( nurl_v256_lo128 p )
    : v128 h ( nurl_v256_hi128 p )
    ^ ( nurl_v256_join128 ( nurl_v128_unpacklo16 l h ) ( nurl_v128_unpackhi16 l h ) )
}

// The pairs of the second pass: the first one of each row, then the second, …
inline @ __jidct_turn JEight y → JPairs {
    : v256 r01 ( __jidct_rows . y r0 . y r1 )
    : v256 r23 ( __jidct_rows . y r2 . y r3 )
    : v256 r45 ( __jidct_rows . y r4 . y r5 )
    : v256 r67 ( __jidct_rows . y r6 . y r7 )
    : v256 r04 ( nurl_v256_permlo128 r01 r45 )
    : v256 r15 ( nurl_v256_permhi128 r01 r45 )
    : v256 r26 ( nurl_v256_permlo128 r23 r67 )
    : v256 r37 ( nurl_v256_permhi128 r23 r67 )
    : v256 a ( nurl_v256_unpacklo32 r04 r15 )
    : v256 b2 ( nurl_v256_unpackhi32 r04 r15 )
    : v256 c ( nurl_v256_unpacklo32 r26 r37 )
    : v256 d ( nurl_v256_unpackhi32 r26 r37 )
    ^ @ JPairs { ( nurl_v256_unpacklo64 a c ) ( nurl_v256_unpackhi64 a c ) ( nurl_v256_unpacklo64 b2 d ) ( nurl_v256_unpackhi64 b2 d ) }
}

// Four bytes of each of four columns to four rows, in each half.
inline @ __jidct_square v256 x → v256 {
    : v256 y ( nurl_v256_unpacklo8 x ( nurl_v256_unpackhi64 x x ) )
    ^ ( nurl_v256_unpacklo8 y ( nurl_v256_unpackhi64 y y ) )
}

// The sizes of sixteen numbers. (That of -32768 is none in sixteen bits: it stays
// as it is.)
inline @ __jidct_sizes v256 x → v256 {
    : v256 minus ( nurl_v256_sra16 x 15 )
    ^ ( nurl_v256_sub16 ( nurl_v256_xor x minus ) minus )
}

// The block of coefficients in `blk`, each times its step in `steps`, to samples
// at `at` in `out`, rows `stride` apart. F, and nothing done, where they come to
// more than JIDCT_SMALL. (No step may be more than 255: the sizes are added up in
// thirty-two bits.)
simd @ jidct_small ( Slice i16 ) blk ( Slice i16 ) steps ( Slice u ) out i at i stride → b {
    : ( Slice i16 ) c ( slice_window [i16] blk 0 64 )
    : ( Slice i16 ) q ( slice_window [i16] steps 0 64 )
    : v256 c0 ( nurl_v256_join128 ( slice_v128_i16 c 0 ) ( slice_v128_i16 c 8 ) )
    : v256 c1 ( nurl_v256_join128 ( slice_v128_i16 c 16 ) ( slice_v128_i16 c 24 ) )
    : v256 c2 ( nurl_v256_join128 ( slice_v128_i16 c 32 ) ( slice_v128_i16 c 40 ) )
    : v256 c3 ( nurl_v256_join128 ( slice_v128_i16 c 48 ) ( slice_v128_i16 c 56 ) )
    : v256 q0 ( nurl_v256_join128 ( slice_v128_i16 q 0 ) ( slice_v128_i16 q 8 ) )
    : v256 q1 ( nurl_v256_join128 ( slice_v128_i16 q 16 ) ( slice_v128_i16 q 24 ) )
    : v256 q2 ( nurl_v256_join128 ( slice_v128_i16 q 32 ) ( slice_v128_i16 q 40 ) )
    : v256 q3 ( nurl_v256_join128 ( slice_v128_i16 q 48 ) ( slice_v128_i16 q 56 ) )
    : v256 a0 ( __jidct_sizes c0 )
    : v256 a1 ( __jidct_sizes c1 )
    : v256 a2 ( __jidct_sizes c2 )
    : v256 a3 ( __jidct_sizes c3 )
    : u64 signs ( nurl_v256_sltmask8 ( nurl_v256_or ( nurl_v256_or a0 a1 ) ( nurl_v256_or a2 a3 ) ) ( nurl_v256_zero ) )
    // The products' sizes, added up.
    : v256 sizes ( nurl_v256_add32 ( nurl_v256_add32 ( nurl_v256_madd16 a0 q0 ) ( nurl_v256_madd16 a1 q1 ) ) ( nurl_v256_add32 ( nurl_v256_madd16 a2 q2 ) ( nurl_v256_madd16 a3 q3 ) ) )
    : v128 s2 ( nurl_v128_add32 ( nurl_v256_lo128 sizes ) ( nurl_v256_hi128 sizes ) )
    : v128 s4 ( nurl_v128_add32 s2 ( nurl_v128_unpackhi64 s2 s2 ) )
    ? | != & signs # u64 0xAAAAAAAA # u64 0 > + # i ( nurl_v128_get32 s4 0 ) # i ( nurl_v128_get32 s4 1 ) JIDCT_SMALL { ^ F } {}
    : JEight y ( __jidct_both @ JPairs { ( nurl_v256_mullo16 c0 q0 ) ( nurl_v256_mullo16 c1 q1 ) ( nurl_v256_mullo16 c2 q2 ) ( nurl_v256_mullo16 c3 q3 ) } 1024 11 )
    // (Samples lie 128 up: that is added along with what rounds them.)
    : JEight z ( __jidct_both ( __jidct_turn y ) + 131072 << 128 18 18 )
    : v256 left ( __jidct_square ( nurl_v256_packus16 ( nurl_v256_packs32 . z r0 . z r1 ) ( nurl_v256_packs32 . z r2 . z r3 ) ) )
    : v256 right ( __jidct_square ( nurl_v256_packus16 ( nurl_v256_packs32 . z r4 . z r5 ) ( nurl_v256_packs32 . z r6 . z r7 ) ) )
    : v256 r01 ( nurl_v256_unpacklo32 left right )
    : v256 r23 ( nurl_v256_unpackhi32 left right )
    ( __jidct_two out at stride ( nurl_v256_lo128 r01 ) )
    ( __jidct_two out + at * 2 stride stride ( nurl_v256_lo128 r23 ) )
    ( __jidct_two out + at * 4 stride stride ( nurl_v256_hi128 r01 ) )
    ( __jidct_two out + at * 6 stride stride ( nurl_v256_hi128 r23 ) )
    ^ T
}

inline @ __jidct_two ( Slice u ) out i at i stride v128 x → v {
    ( slice_put_v128_low8 out at x )
    ( slice_put_v128_low8 out + at stride ( nurl_v128_unpackhi64 x x ) )
}

// ── Thirty-two bits ──────────────────────────────────────────────────

// One pass: eight transforms of stride 8, `round` added and `down` bits
// dropped. The result lies transposed, so the second pass is the same loop.
inline @ __jidct_pass ( Slice i32 ) x ( Slice i32 ) y i32 round i32 down → v {
    : ~ i c 0
    ~ < c 8 {
        : i32 i0 ( slice_at [i32] x c )
        : i32 i1 ( slice_at [i32] x + c 8 )
        : i32 i2 ( slice_at [i32] x + c 16 )
        : i32 i3 ( slice_at [i32] x + c 24 )
        : i32 i4 ( slice_at [i32] x + c 32 )
        : i32 i5 ( slice_at [i32] x + c 40 )
        : i32 i6 ( slice_at [i32] x + c 48 )
        : i32 i7 ( slice_at [i32] x + c 56 )
        // the even half
        : i32 e1 * + i2 i6 4433
        : i32 e2 - e1 * i6 15137
        : i32 e3 + e1 * i2 6270
        : i32 s0 << + i0 i4 13
        : i32 s1 << - i0 i4 13
        : i32 a0 + + s0 e3 round
        : i32 a3 + - s0 e3 round
        : i32 a1 + + s1 e2 round
        : i32 a2 + - s1 e2 round
        // the odd half
        : i32 z5 * + + i7 i3 + i5 i1 9633
        : i32 z1 * + i7 i1 -7373
        : i32 z2 * + i5 i3 -20995
        : i32 z3 + * + i7 i3 -16069 z5
        : i32 z4 + * + i5 i1 -3196 z5
        : i32 o0 + + * i7 2446 z1 z3
        : i32 o1 + + * i5 16819 z2 z4
        : i32 o2 + + * i3 25172 z2 z3
        : i32 o3 + + * i1 12299 z1 z4
        ( slice_put [i32] y c >> + a0 o3 down )
        ( slice_put [i32] y + c 56 >> - a0 o3 down )
        ( slice_put [i32] y + c 8 >> + a1 o2 down )
        ( slice_put [i32] y + c 48 >> - a1 o2 down )
        ( slice_put [i32] y + c 16 >> + a2 o1 down )
        ( slice_put [i32] y + c 40 >> - a2 o1 down )
        ( slice_put [i32] y + c 24 >> + a3 o0 down )
        ( slice_put [i32] y + c 32 >> - a3 o0 down )
        = c + c 1
    }
}

inline @ __jidct_flip ( Slice i32 ) y ( Slice i32 ) x → v {
    : ~ i r 0
    ~ < r 8 {
        : ~ i c 0
        ~ < c 8 { ( slice_put [i32] x + * c 8 r ( slice_at [i32] y + * r 8 c ) ) = c + c 1 }
        = r + r 1
    }
}

inline @ __jidct_clamp i32 v → u {
    : i32 s + v 128
    ^ # u ? < s 0 0 ? > s 255 255 s
}

// jidct_small for a block of any size: `steps` lies in natural order here, and
// `places` says where each coefficient is. `tmp` has 128 words.
simd @ jidct_block ( Slice i16 ) blk ( Slice i32 ) steps ( Slice i ) places ( Slice i32 ) tmp ( Slice u ) out i at i stride → v {
    : ( Slice i32 ) x ( slice_window [i32] tmp 0 64 )
    : ( Slice i32 ) y ( slice_window [i32] tmp 64 64 )
    : ~ i k 0
    ~ < k 64 {
        ( slice_put [i32] x k * # i32 ( slice_at [i16] blk ( slice_at [i] places k ) ) ( slice_at [i32] steps k ) )
        = k + k 1
    }
    ( __jidct_pass x y 1024 11 )
    ( __jidct_flip y x )
    ( __jidct_pass x y 131072 18 )
    ( __jidct_flip y x )
    : ~ i r 0
    ~ < r 8 {
        : ( Slice u ) o ( slice_window [u] out + at * r stride 8 )
        : ( Slice i32 ) q ( slice_window [i32] x * r 8 8 )
        : ~ i c 0
        ~ < c 8 { ( slice_put [u] o c ( __jidct_clamp ( slice_at [i32] q c ) ) ) = c + c 1 }
        = r + r 1
    }
}

// The same for a block whose only coefficient is the first: one value.
@ jidct_flat i dc ( Slice u ) out i at i stride → v {
    // what the two passes make of it: << 2, then rounded off by 5
    : v128 v ( nurl_v128_bcast8 # i ( __jidct_clamp # i32 >> + << dc 2 16 5 ) )
    : ~ i r 0
    ~ < r 8 {
        ( slice_put_v128_low8 out + at * r stride v )
        = r + r 1
    }
}
