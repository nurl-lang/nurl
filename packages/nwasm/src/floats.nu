// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// floats.nu — wasm's scalar float instructions on bit patterns: what the
// interpreter computes, and simd.nu lane by lane. An f32 is the low 32 bits
// of its slot, the rest zero. `op` is the instruction's opcode.

$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`

// NaN tests on the IEEE-754 bit patterns. (NURL's float `!=` lowers to
// `fcmp one` — ordered — so the x≠x trick cannot see NaN; inspect bits.)
@ _f64_nan i bits → b { ^ > & bits 9223372036854775807 9218868437227405312 }

@ _f32_nan i bits → b { ^ > & bits 2147483647 2139095040 }

// 2^63 and 2^64 as f64 (too big for a float literal's integer part).
@ _f_2p63 → f { ^ ( bits_to_f64 4890909195324358656 ) }

@ _f_2p64 → f { ^ ( bits_to_f64 4895412794951729152 ) }

// Saturating counterpart (0xfc 0..7): NaN → 0, below lo → imin, at/above hi →
// imax, else the truncated value. (Targets whose values fit an i64 cell.)
@ _trunc_sat b isnan f x f lo f hi i imin i imax → i {
    ? isnan { ^ 0 } {}
    : f t ( trunc x )
    ? < t lo { ^ imin } {}
    ? >= t hi { ^ imax } {}
    ^ # i t
}

// An integral f64 in [0, 2^64) → its u64 bit pattern in the i64 cell (values
// ≥ 2^63 wrap into the negative half; NURL integer add wraps).
@ _f_to_u64 f t → i {
    ? >= t ( _f_2p63 ) { ^ + # i - t ( _f_2p63 ) -9223372036854775808 } {}
    ^ # i t
}

// Saturating trunc to u64 (needs _f_to_u64 for the in-range conversion).
@ _trunc_sat_u64 b isnan f x → i {
    ? isnan { ^ 0 } {}
    : f t ( trunc x )
    ? < t 0.0 { ^ 0 } {}
    ? >= t ( _f_2p64 ) { ^ -1 } {}
    ^ ( _f_to_u64 t )
}

// ── arithmetic and compares ─────────────────────────────────────

@ _f64_unary i op i ab → i {
    ? == op 153 { ^ & ab 9223372036854775807 } {}  // f64.abs (clear sign)
    ? == op 154 { ^ ^^ ab -9223372036854775808 } {}  // f64.neg (flip sign)
    : f x ( bits_to_f64 ab )
    ? == op 155 { ^ ( f64_to_bits ( ceil x ) ) } {}  // f64.ceil
    ? == op 156 { ^ ( f64_to_bits ( floor x ) ) } {}  // f64.floor
    ? == op 157 { ^ ( f64_to_bits ( trunc x ) ) } {}  // f64.trunc
    ? == op 158 { ^ ( f64_to_bits ( float_round_even x ) ) } {}  // f64.nearest
    ^ ( f64_to_bits ( sqrt x ) )  // 159 f64.sqrt
}

@ _f64_binary i op i ab i bb → i {
    ? == op 166 { ^ | & ab 9223372036854775807 & bb -9223372036854775808 } {}  // copysign
    : f a ( bits_to_f64 ab )
    : f b ( bits_to_f64 bb )
    ? == op 160 { ^ ( f64_to_bits + a b ) } {}
    ? == op 161 { ^ ( f64_to_bits - a b ) } {}
    ? == op 162 { ^ ( f64_to_bits * a b ) } {}
    ? == op 163 { ^ ( f64_to_bits / a b ) } {}
    // min/max, wasm semantics: any NaN → canonical NaN; min(±0,∓0) = −0 (sign
    // OR on the bits), max(±0,∓0) = +0 (sign AND).
    ? | ( _f64_nan ab ) ( _f64_nan bb ) { ^ 9221120237041090560 } {}
    ? & == & ab 9223372036854775807 0 == & bb 9223372036854775807 0 {
        ^ ? == op 164 | ab bb & ab bb } {}
    ? == op 164 { ^ ( f64_to_bits ? < a b a b ) } {}  // min
    ^ ( f64_to_bits ? > a b a b )  // 165 max
}

@ _f64_cmp i op i ab i bb → i {
    // unordered: NaN makes `ne` true and every other comparison false
    ? | ( _f64_nan ab ) ( _f64_nan bb ) { ^ ? == op 98 1 0 } {}
    : f a ( bits_to_f64 ab )
    : f b ( bits_to_f64 bb )
    ? == op 97 { ^ ? == a b 1 0 } {}
    ? == op 98 { ^ ? != a b 1 0 } {}
    ? == op 99 { ^ ? < a b 1 0 } {}
    ? == op 100 { ^ ? > a b 1 0 } {}
    ? == op 101 { ^ ? <= a b 1 0 } {}
    ^ ? >= a b 1 0  // 102
}

@ _f32_unary i op i ab → i {
    ? == op 139 { ^ & ab 2147483647 } {}  // f32.abs
    ? == op 140 { ^ & ^^ ab 2147483648 4294967295 } {}  // f32.neg
    : f x # f ( bits_to_f32 ab )
    ? == op 141 { ^ ( f32_to_bits # f32 ( ceil x ) ) } {}
    ? == op 142 { ^ ( f32_to_bits # f32 ( floor x ) ) } {}
    ? == op 143 { ^ ( f32_to_bits # f32 ( trunc x ) ) } {}
    ? == op 144 { ^ ( f32_to_bits # f32 ( float_round_even x ) ) } {}
    ^ ( f32_to_bits # f32 ( sqrt x ) )  // 145
}

@ _f32_binary i op i ab i bb → i {
    ? == op 152 { ^ & | & ab 2147483647 & bb 2147483648 4294967295 } {}  // copysign
    : f32 a ( bits_to_f32 ab )
    : f32 b ( bits_to_f32 bb )
    ? == op 146 { ^ ( f32_to_bits + a b ) } {}
    ? == op 147 { ^ ( f32_to_bits - a b ) } {}
    ? == op 148 { ^ ( f32_to_bits * a b ) } {}
    ? == op 149 { ^ ( f32_to_bits / a b ) } {}
    // min/max, wasm semantics (see the f64 twin)
    ? | ( _f32_nan ab ) ( _f32_nan bb ) { ^ 2143289344 } {}
    ? & == & ab 2147483647 0 == & bb 2147483647 0 {
        ^ ? == op 150 | ab bb & ab bb } {}
    ? == op 150 { ^ ( f32_to_bits ? < a b a b ) } {}
    ^ ( f32_to_bits ? > a b a b )  // 151
}

@ _f32_cmp i op i ab i bb → i {
    // unordered: NaN makes `ne` true and every other comparison false
    ? | ( _f32_nan ab ) ( _f32_nan bb ) { ^ ? == op 92 1 0 } {}
    : f32 b ( bits_to_f32 bb )
    : f32 a ( bits_to_f32 ab )
    ? == op 91 { ^ ? == a b 1 0 } {}
    ? == op 92 { ^ ? != a b 1 0 } {}
    ? == op 93 { ^ ? < a b 1 0 } {}
    ? == op 94 { ^ ? > a b 1 0 } {}
    ? == op 95 { ^ ? <= a b 1 0 } {}
    ^ ? >= a b 1 0  // 96
}
