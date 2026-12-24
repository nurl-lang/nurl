// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// simd.nu — the 128-bit vector instructions (0xfd page) but for those that
// touch memory: what each computes, lane by lane, on two 64-bit halves. The
// interpreter runs this code; tier 8 has an instruction for most of them.
//
// A vector takes two slots of the frame, the low half first. `sub` is the
// number behind the 0xfd prefix.

$ `floats.nu`

: V2 { i lo i hi }

@ v2_same i x → V2 { ^ @ V2 { x x } }

// lane k of w bits, zero-extended
@ v2_lane V2 v i w i k → i {
    : i at * w k
    : i x ? < at 64 . v lo . v hi
    ? == w 64 { ^ x } {}
    ^ & >> x & at 63 - << 1 w 1
}

// the low w bits of x, sign-extended
@ v2_sx i x i w → i { ^ ? == w 64 x >> << x - 64 w - 64 w }

@ v2_slane V2 v i w i k → i { ^ ( v2_sx ( v2_lane v w k ) w ) }

// v with lane k (w bits) set to x
@ v2_put V2 v i w i k i x → V2 {
    : i at * w k
    ? == w 64 { ^ ? == k 0 @ V2 { x . v hi } @ V2 { . v lo x } } {}
    : i m << - << 1 w 1 & at 63
    : i y & << x & at 63 m
    ? < at 64 { ^ @ V2 { | & . v lo ^^ -1 m y . v hi } } {}
    ^ @ V2 { . v lo | & . v hi ^^ -1 m y }
}

@ v2_splat i x i w → V2 {
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k / 128 w { = r ( v2_put r w k x ) = k + k 1 }
    ^ r
}

@ __clamp i x i lo i hi → i { ^ ? < x lo lo ? > x hi hi x }

// ── a lane at a time ────────────────────────────────────────────
// Integer lane operations: 0 add, 1 sub, 2 mul, 3 add_sat_s, 4 add_sat_u,
// 5 sub_sat_s, 6 sub_sat_u, 7 min_s, 8 min_u, 9 max_s, 10 max_u, 11 avgr_u,
// 12 q15mulr_sat_s, 13 eq, 14 ne, 15 lt_s, 16 lt_u, 17 gt_s, 18 gt_u,
// 19 le_s, 20 le_u, 21 ge_s, 22 ge_u; the unsigned ones on lanes of 32 bits
// at most. a and b are zero-extended.
@ __ilane i f i w i a i b → i {
    ? == f 0 { ^ + a b } {}
    ? == f 1 { ^ - a b } {}
    ? == f 2 { ^ * a b } {}
    : i sa ( v2_sx a w )
    : i sb ( v2_sx b w )
    : i top ? == w 64 0 << 1 - w 1
    ? == f 3 { ^ ( __clamp + sa sb - 0 top - top 1 ) } {}
    ? == f 4 { ^ ( __clamp + a b 0 - * 2 top 1 ) } {}
    ? == f 5 { ^ ( __clamp - sa sb - 0 top - top 1 ) } {}
    ? == f 6 { ^ ( __clamp - a b 0 - * 2 top 1 ) } {}
    ? == f 7 { ^ ? < sa sb sa sb } {}
    ? == f 8 { ^ ? < a b a b } {}
    ? == f 9 { ^ ? > sa sb sa sb } {}
    ? == f 10 { ^ ? > a b a b } {}
    ? == f 11 { ^ >> + + a b 1 1 } {}
    ? == f 12 { ^ ( __clamp >> + * sa sb 16384 15 - 0 top - top 1 ) } {}
    : b yes ? == f 13 == a b ? == f 14 != a b ? == f 15 < sa sb ? == f 16 < a b ? == f 17 > sa sb ? == f 18 > a b
    ? == f 19 <= sa sb ? == f 20 <= a b ? == f 21 >= sa sb >= a b
    ^ ? yes -1 0
}

@ __imap i f i w V2 a V2 b → V2 {
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k / 128 w { = r ( v2_put r w k ( __ilane f w ( v2_lane a w k ) ( v2_lane b w k ) ) ) = k + k 1 }
    ^ r
}

// 0 shl, 1 shr_s, 2 shr_u, by n modulo the lane's width
@ __ishift i f i w V2 a i n0 → V2 {
    : i n & n0 - w 1
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k / 128 w {
        : i x ( v2_lane a w k )
        : i y ? == f 0 << x n ? == f 1 >> ( v2_sx x w ) n ? == n 0 x & >> x n - << 1 - w n 1
        = r ( v2_put r w k y )
        = k + k 1
    }
    ^ r
}

// Two vectors' lanes of w bits, narrowed to half with signed or unsigned
// saturation: a's in the low half.
@ __narrow i w b sgn V2 a V2 b0 → V2 {
    : i h / w 2
    : i n / 128 w
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k * 2 n {
        : i x ? < k n ( v2_slane a w k ) ( v2_slane b0 w - k n )
        = r ( v2_put r h k ? sgn ( __clamp x - 0 << 1 - h 1 - << 1 - h 1 1 ) ( __clamp x 0 - << 1 h 1 ) )
        = k + k 1
    }
    ^ r
}

// lane k of the low (hi 0) or high half, widened from h bits
@ __half V2 a i h i hi b sgn i k → i {
    : i j + k ? == hi 0 0 / 64 h
    ^ ? sgn ( v2_slane a h j ) ( v2_lane a h j )
}

@ __extend i h i hi b sgn V2 a → V2 {
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k / 64 h { = r ( v2_put r * 2 h k ( __half a h hi sgn k ) ) = k + k 1 }
    ^ r
}

// the low half's lanes of h bits, widened
@ v2_widen i h b sgn V2 a → V2 { ^ ( __extend h 0 sgn a ) }

@ __extmul i h i hi b sgn V2 a V2 b0 → V2 {
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k / 64 h { = r ( v2_put r * 2 h k * ( __half a h hi sgn k ) ( __half b0 h hi sgn k ) ) = k + k 1 }
    ^ r
}

@ __pairwise i h b sgn V2 a → V2 {
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k / 64 h {
        : i x ? sgn + ( v2_slane a h * 2 k ) ( v2_slane a h + * 2 k 1 ) + ( v2_lane a h * 2 k ) ( v2_lane a h + * 2 k 1 )
        = r ( v2_put r * 2 h k x )
        = k + k 1
    }
    ^ r
}

// ── float lanes ─────────────────────────────────────────────────
// The scalar instruction `op` (its opcode, floats.nu) over the lanes.
@ __fmap1 i op i w V2 a → V2 {
    ? == w 64 { ^ @ V2 { ( _f64_unary op . a lo ) ( _f64_unary op . a hi ) } } {}
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k 4 { = r ( v2_put r 32 k ( _f32_unary op ( v2_lane a 32 k ) ) ) = k + k 1 }
    ^ r
}

@ __fmap2 i op i w V2 a V2 b → V2 {
    ? == w 64 { ^ @ V2 { ( _f64_binary op . a lo . b lo ) ( _f64_binary op . a hi . b hi ) } } {}
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k 4 { = r ( v2_put r 32 k ( _f32_binary op ( v2_lane a 32 k ) ( v2_lane b 32 k ) ) ) = k + k 1 }
    ^ r
}

// a compare: all ones where it holds
@ __fcmp i op i w V2 a V2 b → V2 {
    ? == w 64 { ^ @ V2 { - 0 ( _f64_cmp op . a lo . b lo ) - 0 ( _f64_cmp op . a hi . b hi ) } } {}
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k 4 { = r ( v2_put r 32 k - 0 ( _f32_cmp op ( v2_lane a 32 k ) ( v2_lane b 32 k ) ) ) = k + k 1 }
    ^ r
}

// The conversions: 94, 95 and 248 … 255.
@ __fcvt i sub V2 a → V2 {
    : V2 z @ V2 { 0 0 }
    // two lanes wide on one side: the low halves
    ? == sub 94 { ^ @ V2 { | ( _demote . a lo ) << ( _demote . a hi ) 32 0 } } {}
    ? == sub 95 { ^ @ V2 { ( _promote ( v2_lane a 32 0 ) ) ( _promote ( v2_lane a 32 1 ) ) } } {}
    ? | == sub 254 == sub 255 {
        ? == sub 254 { ^ @ V2 { ( f64_to_bits # f ( v2_slane a 32 0 ) ) ( f64_to_bits # f ( v2_slane a 32 1 ) ) } } {}
        ^ @ V2 { ( f64_to_bits # f ( v2_lane a 32 0 ) ) ( f64_to_bits # f ( v2_lane a 32 1 ) ) }
    } {}
    ? | == sub 252 == sub 253 {
        : b s == sub 252
        ^ @ V2 { | & 4294967295 ( __to_i32 s ( _f64_nan . a lo ) ( bits_to_f64 . a lo ) ) << ( __to_i32 s ( _f64_nan . a hi ) ( bits_to_f64 . a hi ) ) 32 0 }
    } {}
    : ~ V2 r z
    : ~ i k 0
    ~ < k 4 {
        : i x ( v2_lane a 32 k )
        : i y ? < sub 250 ( __to_i32 == sub 248 ( _f32_nan x ) # f ( bits_to_f32 x ) ) ( f32_to_bits # f32 ? == sub 250 ( v2_sx x 32 ) x )
        = r ( v2_put r 32 k y )
        = k + k 1
    }
    ^ r
}

@ _demote i x → i { ^ ( f32_to_bits # f32 ( bits_to_f64 x ) ) }

@ _promote i x → i { ^ ( f64_to_bits # f ( bits_to_f32 x ) ) }

@ __to_i32 b s b isnan f x → i {
    ^ ? s ( _trunc_sat isnan x -2147483648.0 2147483648.0 -2147483648 2147483647 ) ( _trunc_sat isnan x 0.0 4294967296.0 0 4294967295 )
}

// ── the instructions ────────────────────────────────────────────
// What an instruction reads and writes, as a mask: 1 B is a scalar, 2 B is a
// vector, 4 C a scalar, 8 C a vector, 16 D a scalar, 32 D a vector, 64 the
// result is a scalar, 128 the result is a vector; 256 A is no result but the
// scalar address of a store. A record's operands are A, B, C, D in the order
// the instruction takes them, a lane number or a memory offset is a plain
// number behind them.
@ simd_shape i sub → i {
    ? | <= sub 10 | == sub 92 == sub 93 { ^ 129 } {}  // loads: B the address, C the offset
    ? == sub 11 { ^ 258 } {}  // store: C the offset
    ? == sub 12 { ^ 128 } {}  // const: B and C its halves
    ? | == sub 13 == sub 14 { ^ 138 } {}
    ? <= sub 20 { ^ 129 } {}  // splat
    ? <= sub 34 {
        ? | | | <= sub 22 == sub 24 | == sub 25 == sub 27 | | == sub 29 == sub 31 == sub 33 { ^ 66 } {}  // extract: C the lane
        ^ 134  // replace: C the scalar, D the lane
    } {}
    ? == sub 77 { ^ 130 } {}
    ? == sub 82 { ^ 170 } {}
    ? == sub 83 { ^ 66 } {}
    ? <= sub 81 { ^ 138 } {}
    ? <= sub 87 { ^ 137 } {}  // load lane: B the address, C the vector, D offset << 8 | lane
    ? <= sub 91 { ^ 258 } {}  // store lane: C the offset, D the lane
    ? | == sub 99 | == sub 100 | == sub 131 | == sub 132 | == sub 163 | == sub 164 | == sub 195 == sub 196 { ^ 66 } {}
    ? | & >= sub 107 <= sub 109 | & >= sub 139 <= sub 141 | & >= sub 171 <= sub 173 & >= sub 203 <= sub 205 { ^ 134 } {}
    ? | & >= sub 94 <= sub 98 | & >= sub 103 <= sub 106 | == sub 116 | == sub 117 | == sub 122 | & >= sub 124 <= sub 129 | & >= sub 135 <= sub 138 == sub 148 { ^ 130 } {}
    ? | == sub 160 | == sub 161 | & >= sub 167 <= sub 170 | == sub 192 | == sub 193 | & >= sub 199 <= sub 202 | == sub 224 | == sub 225 | == sub 227 | == sub 236 | == sub 237 | == sub 239 >= sub 248 { ^ 130 } {}
    ^ 138
}

// a lane compare's function by its place in a group of ten
@ __cmpf i k → i { ^ + 13 k }

// Instruction `sub` on the vectors a, b, d; `n` its scalar operand or lane.
// The scalar result of one that has one is in `lo`.
@ simd_op i sub V2 a V2 b0 V2 d i n → V2 {
    ? == sub 14 {  // i8x16.swizzle
        : ~ V2 r @ V2 { 0 0 }
        : ~ i k 0
        ~ < k 16 { : i s ( v2_lane b0 8 k ) = r ( v2_put r 8 k ? < s 16 ( v2_lane a 8 s ) 0 ) = k + k 1 }
        ^ r
    } {}
    // splats: the scalar comes in a.lo
    ? & >= sub 15 <= sub 20 { ^ ( v2_splat . a lo ? == sub 15 8 ? == sub 16 16 ? | == sub 17 == sub 19 32 64 ) } {}
    ? & >= sub 21 <= sub 34 {
        : i w ? <= sub 23 8 ? <= sub 26 16 ? | <= sub 28 & >= sub 31 <= sub 32 32 64
        ? | == sub 23 | == sub 26 | == sub 28 | == sub 30 | == sub 32 == sub 34 { ^ ( v2_put a w n . b0 lo ) } {}
        ? | | == sub 21 == sub 24 == sub 27 { ^ ( v2_same ( v2_slane a w n ) ) } {}
        ^ ( v2_same ( v2_lane a w n ) )
    } {}
    ? & >= sub 35 <= sub 64 { : i k - sub 35 ^ ( __imap ( __cmpf % k 10 ) ? < k 10 8 ? < k 20 16 32 a b0 ) } {}
    ? & >= sub 65 <= sub 76 {  // eq ne lt gt le ge: the scalar opcodes' order
        ^ ? < sub 71 ( __fcmp + 91 - sub 65 32 a b0 ) ( __fcmp + 97 - sub 71 64 a b0 )
    } {}
    ? == sub 77 { ^ @ V2 { ^^ -1 . a lo ^^ -1 . a hi } } {}
    ? == sub 78 { ^ @ V2 { & . a lo . b0 lo & . a hi . b0 hi } } {}
    ? == sub 79 { ^ @ V2 { & . a lo ^^ -1 . b0 lo & . a hi ^^ -1 . b0 hi } } {}
    ? == sub 80 { ^ @ V2 { | . a lo . b0 lo | . a hi . b0 hi } } {}
    ? == sub 81 { ^ @ V2 { ^^ . a lo . b0 lo ^^ . a hi . b0 hi } } {}
    ? == sub 82 { ^ @ V2 { | & . a lo . d lo & . b0 lo ^^ -1 . d lo | & . a hi . d hi & . b0 hi ^^ -1 . d hi } } {}
    ? == sub 83 { ^ ( v2_same ? != 0 | . a lo . a hi 1 0 ) } {}
    // the float lanes: opcodes of the scalar instructions
    ? & >= sub 103 <= sub 106 { ^ ( __fmap1 + 141 - sub 103 32 a ) } {}
    ? | == sub 116 == sub 117 { ^ ( __fmap1 + 155 - sub 116 64 a ) } {}
    ? == sub 122 { ^ ( __fmap1 157 64 a ) } {}
    ? == sub 148 { ^ ( __fmap1 158 64 a ) } {}
    ? | | == sub 224 == sub 225 == sub 227 { ^ ( __fmap1 ? == sub 227 145 - sub 85 32 a ) } {}
    ? | | == sub 236 == sub 237 == sub 239 { ^ ( __fmap1 ? == sub 239 159 - sub 83 64 a ) } {}
    ? & >= sub 228 <= sub 233 { ^ ( __fmap2 - sub 82 32 a b0 ) } {}
    ? & >= sub 240 <= sub 245 { ^ ( __fmap2 - sub 80 64 a b0 ) } {}
    // pmin: b < a ? b : a; pmax: a < b ? b : a
    ? | == sub 234 == sub 235 {
        : ~ V2 r a
        : ~ i k 0
        ~ < k 4 {
            : i x ( v2_lane a 32 k )
            : i y ( v2_lane b0 32 k )
            ? == 1 ? == sub 234 ( _f32_cmp 93 y x ) ( _f32_cmp 93 x y ) { = r ( v2_put r 32 k y ) } {}
            = k + k 1
        }
        ^ r
    } {}
    ? | == sub 246 == sub 247 {
        : b l == 1 ? == sub 246 ( _f64_cmp 99 . b0 lo . a lo ) ( _f64_cmp 99 . a lo . b0 lo )
        : b h == 1 ? == sub 246 ( _f64_cmp 99 . b0 hi . a hi ) ( _f64_cmp 99 . a hi . b0 hi )
        ^ @ V2 { ? l . b0 lo . a lo ? h . b0 hi . a hi }
    } {}
    ? | | == sub 94 == sub 95 >= sub 248 { ^ ( __fcvt sub a ) } {}
    ^ ( __simd_int sub a b0 n )
}

// the integer instructions 96 … 223
@ __simd_int i sub V2 a V2 b0 i n → V2 {
    : V2 z @ V2 { 0 0 }
    // 32 numbers a lane width, laid out alike
    : i g / - sub 96 32
    : i w << 8 g
    : i k % - sub 96 32
    // i8x16's page has instructions of its own, and i16x8's too
    ? == sub 98 {  // popcnt
        : ~ V2 r z
        : ~ i j 0
        ~ < j 16 {
            : ~ i x ( v2_lane a 8 j )
            : ~ i c 0
            ~ != x 0 { = x & x - x 1 = c + c 1 }
            = r ( v2_put r 8 j c )
            = j + j 1
        }
        ^ r
    } {}
    ? == sub 123 { ^ ( __imap 11 8 a b0 ) } {}
    ? == sub 130 { ^ ( __imap 12 16 a b0 ) } {}
    ? == sub 155 { ^ ( __imap 11 16 a b0 ) } {}
    ? | == sub 124 == sub 125 { ^ ( __pairwise 8 == sub 124 a ) } {}
    ? | == sub 126 == sub 127 { ^ ( __pairwise 16 == sub 126 a ) } {}
    ? == sub 186 {  // i32x4.dot_i16x8_s
        : ~ V2 r z
        : ~ i j 0
        ~ < j 4 {
            : i p * ( v2_slane a 16 * 2 j ) ( v2_slane b0 16 * 2 j )
            : i q * ( v2_slane a 16 + * 2 j 1 ) ( v2_slane b0 16 + * 2 j 1 )
            = r ( v2_put r 32 j + p q )
            = j + j 1
        }
        ^ r
    } {}
    ? >= sub 214 {
        ? <= sub 219 { ^ ( __imap ? == sub 214 13 ? == sub 215 14 ? == sub 216 15 ? == sub 217 17 ? == sub 218 19 21 64 a b0 ) } {}
        ^ ( __extmul 32 & 1 - sub 220 < sub 222 a b0 )
    } {}
    ? == k 0 {  // abs
        : ~ V2 r z
        : ~ i j 0
        ~ < j / 128 w { : i x ( v2_slane a w j ) = r ( v2_put r w j ? < x 0 - 0 x x ) = j + j 1 }
        ^ r
    } {}
    ? == k 1 { ^ ( __imap 1 w z a ) } {}
    ? == k 3 {  // all_true
        : ~ i j 0
        ~ < j / 128 w { ? == 0 ( v2_lane a w j ) { ^ z } {} = j + j 1 }
        ^ ( v2_same 1 )
    } {}
    ? == k 4 {  // bitmask
        : ~ i m 0
        : ~ i j 0
        ~ < j / 128 w { ? < ( v2_slane a w j ) 0 { = m | m << 1 j } {} = j + j 1 }
        ^ ( v2_same m )
    } {}
    ? | == k 5 == k 6 { ^ ( __narrow * 2 w == k 5 a b0 ) } {}
    ? & >= k 7 <= k 10 { ^ ( __extend / w 2 & 1 - k 7 < k 9 a ) } {}
    ? & >= k 11 <= k 13 { ^ ( __ishift - k 11 w a n ) } {}
    ? == k 14 { ^ ( __imap 0 w a b0 ) } {}
    ? == k 15 { ^ ( __imap 3 w a b0 ) } {}
    ? == k 16 { ^ ( __imap 4 w a b0 ) } {}
    ? == k 17 { ^ ( __imap 1 w a b0 ) } {}
    ? == k 18 { ^ ( __imap 5 w a b0 ) } {}
    ? == k 19 { ^ ( __imap 6 w a b0 ) } {}
    ? == k 21 { ^ ( __imap 2 w a b0 ) } {}
    ? & >= k 22 <= k 25 { ^ ( __imap - k 15 w a b0 ) } {}
    ^ ( __extmul / w 2 & 1 - k 28 < k 30 a b0 )  // 28 … 31
}

// i8x16.shuffle: the sixteen lane numbers, a byte each, in s
@ simd_shuffle V2 a V2 b0 V2 s → V2 {
    : ~ V2 r @ V2 { 0 0 }
    : ~ i k 0
    ~ < k 16 {
        : i j ( v2_lane s 8 k )
        = r ( v2_put r 8 k ? < j 16 ( v2_lane a 8 j ) ( v2_lane b0 8 - j 16 ) )
        = k + k 1
    }
    ^ r
}
