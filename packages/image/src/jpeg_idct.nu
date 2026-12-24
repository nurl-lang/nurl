// image/jpeg_idct.nu — the inverse DCT of an 8×8 block, in integers.
//
// The accurate integer method of the reference library (13 fraction bits
// for the constants, two more kept between the passes): one pass over the
// columns, one over the rows, each a loop over eight independent lanes the
// optimiser turns into vector code. The samples are the reference
// library's, bit for bit.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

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

inline @ __jidct_turn ( Slice i32 ) y ( Slice i32 ) x → v {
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

// The block of dequantised coefficients in `blk` (natural order, 64 words)
// to samples at `at` in `out`, rows `stride` apart. `tmp` is 64 words.
simd @ jidct_block ( Slice i32 ) blk ( Slice i32 ) tmp ( Slice u ) out i at i stride → v {
    : ( Slice i32 ) x ( slice_prefix [i32] blk 64 )
    : ( Slice i32 ) y ( slice_prefix [i32] tmp 64 )
    ( __jidct_pass x y 1024 11 )
    ( __jidct_turn y x )
    ( __jidct_pass x y 131072 18 )
    ( __jidct_turn y x )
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
    : u v ( __jidct_clamp # i32 >> + << dc 2 16 5 )
    : ~ i r 0
    ~ < r 8 {
        : ( Slice u ) o ( slice_window [u] out + at * r stride 8 )
        : ~ i c 0
        ~ < c 8 { ( slice_put [u] o c v ) = c + c 1 }
        = r + r 1
    }
}
