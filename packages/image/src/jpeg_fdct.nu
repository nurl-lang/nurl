// image/jpeg_fdct.nu — an 8×8 block of samples to quantised coefficients.
//
// The reference library's accurate integer transform, whose constants are
// those of the inverse in jpeg_idct.nu: a pass over the rows, one over the
// columns, each a loop over eight independent lanes. The coefficients are
// the reference library's, bit for bit.
//
// All of it happens in one array of 128 words, in two halves: what a loop
// reads and writes is then a fixed distance apart, which is what lets the
// optimiser make vector code of a loop this short.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// One pass over eight transforms of stride 8. The two sums that need no
// multiplication are shifted up by `up` or down by `off`, the others down by
// `down`; `half` and `ohalf` round.
// They go from place `x` of `w` to place `y`.
inline @ __jfdct_pass ( Slice i32 ) w i x i y i32 up i32 off i32 ohalf i32 down i32 half → v {
    : ~ i c 0
    ~ < c 8 {
        : i32 d0 ( slice_at [i32] w + x c )
        : i32 d1 ( slice_at [i32] w + + x c 8 )
        : i32 d2 ( slice_at [i32] w + + x c 16 )
        : i32 d3 ( slice_at [i32] w + + x c 24 )
        : i32 d4 ( slice_at [i32] w + + x c 32 )
        : i32 d5 ( slice_at [i32] w + + x c 40 )
        : i32 d6 ( slice_at [i32] w + + x c 48 )
        : i32 d7 ( slice_at [i32] w + + x c 56 )
        // the even half
        : i32 s0 + d0 d7
        : i32 s1 + d1 d6
        : i32 s2 + d2 d5
        : i32 s3 + d3 d4
        : i32 e0 + s0 s3
        : i32 e3 - s0 s3
        : i32 e1 + s1 s2
        : i32 e2 - s1 s2
        : i32 z * + e2 e3 4433
        // the odd half
        : i32 t4 - d3 d4
        : i32 t5 - d2 d5
        : i32 t6 - d1 d6
        : i32 t7 - d0 d7
        : i32 z5 * + + t4 t6 + t5 t7 9633
        : i32 z1 * + t4 t7 -7373
        : i32 z2 * + t5 t6 -20995
        : i32 z3 + * + t4 t6 -16069 z5
        : i32 z4 + * + t5 t7 -3196 z5
        ( slice_put [i32] w + y c >> + << + e0 e1 up ohalf off )
        ( slice_put [i32] w + + y c 32 >> + << - e0 e1 up ohalf off )
        ( slice_put [i32] w + + y c 16 >> + + z * e3 6270 half down )
        ( slice_put [i32] w + + y c 48 >> + - z * e2 15137 half down )
        ( slice_put [i32] w + + y c 56 >> + + + * t4 2446 z1 z3 half down )
        ( slice_put [i32] w + + y c 40 >> + + + * t5 16819 z2 z4 half down )
        ( slice_put [i32] w + + y c 24 >> + + + * t6 25172 z2 z3 half down )
        ( slice_put [i32] w + + y c 8 >> + + + * t7 12299 z1 z4 half down )
        = c + c 1
    }
}

// The two halves of 64 words from `x` on, a word from each by turns, to `y`.
// Three times over, rows are columns.
inline @ __jfdct_deal ( Slice i32 ) w i x i y → v {
    : ~ i k 0
    ~ < k 32 {
        ( slice_put [i32] w + y * k 2 ( slice_at [i32] w + x k ) )
        ( slice_put [i32] w + + y * k 2 1 ( slice_at [i32] w + + x k 32 ) )
        = k + k 1
    }
}

// What to divide by, for each coefficient of a block, as a multiplication
// and a shift: 64 factors, 64 shifts, and 64 halves to round with. The
// numbers divided have 15 bits, so with a factor of 16 the quotient is
// exact.
@ jfdct_divisors ( Vec i ) quant → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_zeroed [i32] 192 )
    : ~ i k 0
    ~ < k 64 {
        // the transform leaves its numbers eight times too large
        : i d * 8 ( vec_at [i] quant k )
        : i shift - 79 # i ( nurl_clz # u64 - d 1 )
        ( vec_put [i32] out k # i32 / + << 1 shift - d 1 d )
        ( vec_put [i32] out + k 64 # i32 shift )
        ( vec_put [i32] out + k 128 # i32 / d 2 )
        = k + k 1
    }
    ^ out
}

// The block at `at` in `px`, rows `stride` apart, to coefficients in the
// first half of `work`, row after row, divided and rounded to nearest,
// halves away from zero.
simd @ jfdct_block ( Slice u ) px i at i stride ( Slice i32 ) per ( Slice i32 ) work → v {
    : ( Slice i32 ) w ( slice_prefix [i32] work 128 )
    : ~ i r 0
    ~ < r 8 {
        // eight samples in one word
        : i row ( slice_u64_le px + at * r stride )
        : ~ i c 0
        ~ < c 8 { ( slice_put [i32] w + * r 8 c # i32 - & >> row * c 8 255 128 ) = c + c 1 }
        = r + r 1
    }
    ( __jfdct_deal w 0 64 ) ( __jfdct_deal w 64 0 ) ( __jfdct_deal w 0 64 )
    ( __jfdct_pass w 64 0 2 0 0 11 1024 )
    ( __jfdct_deal w 0 64 ) ( __jfdct_deal w 64 0 ) ( __jfdct_deal w 0 64 )
    ( __jfdct_pass w 64 0 0 2 2 15 16384 )
    : ( Slice i32 ) y ( slice_prefix [i32] w 64 )
    : ( Slice i32 ) factor ( slice_window [i32] per 0 64 )
    : ( Slice i32 ) shift ( slice_window [i32] per 64 64 )
    : ( Slice i32 ) half ( slice_window [i32] per 128 64 )
    : ~ i k 0
    ~ < k 64 {
        : i32 v ( slice_at [i32] y k )
        : i32 sign >> v 31
        : i32 a - ^^ v sign sign
        : i32 m >> * + a ( slice_at [i32] half k ) ( slice_at [i32] factor k ) & ( slice_at [i32] shift k ) # i32 31
        ( slice_put [i32] y k - ^^ m sign sign )
        = k + k 1
    }
}
