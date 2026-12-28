// src/fpu.nu — floating-point operations on bit patterns.
//
// A value is its bits in an i, and `es` says which format they are: 8 for
// binary64, 4 for binary32 (in the low half, the upper half zero). The host's
// unit does the arithmetic, rounding to nearest-even. What A64 defines more
// closely than IEEE 754 is done here: which NaN comes out of an operation, the
// sign of a zero, what a conversion gives for a value that does not fit.
//
// The exception flags (FPSR) are not kept.

$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`

: i FP_NAN64 0x7FF8000000000000
: i FP_NAN32 0x7FC00000
: i FP_ABS64 0x7FFFFFFFFFFFFFFF

inline @ fp_sign_bit i es → i { ^ ? == es 8 - -9223372036854775807 1 0x80000000 }

inline @ fp_abs i x i es → i { ^ & x ? == es 8 FP_ABS64 0x7FFFFFFF }

inline @ fp_neg i x i es → i { ^ ^^ x ( fp_sign_bit es ) }

inline @ fp_inf i es → i { ^ ? == es 8 0x7FF0000000000000 0x7F800000 }

inline @ fp_nan i es → i { ^ ? == es 8 FP_NAN64 FP_NAN32 }

inline @ fp_is_nan i x i es → b { ^ > ( fp_abs x es ) ( fp_inf es ) }

inline @ fp_is_inf i x i es → b { ^ == ( fp_abs x es ) ( fp_inf es ) }

inline @ fp_is_zero i x i es → b { ^ == ( fp_abs x es ) 0 }

inline @ fp_quiet_bit i es → i { ^ ? == es 8 0x8000000000000 0x400000 }

inline @ fp_quiet i x i es → i { ^ | x ( fp_quiet_bit es ) }

@ fp_is_snan i x i es → b {
    ^ & ( fp_is_nan x es ) == & x ( fp_quiet_bit es ) 0
}

// binary32 widens to binary64 without loss, so comparing and rounding to an
// integer need one format only
inline @ fp_value i x i es → f {
    ? == es 8 { ^ ( bits_to_f64 x ) } {}
    ^ # f ( bits_to_f32 x )
}

@ fp_bits f x i es → i {
    ? == es 8 { ^ ( f64_to_bits x ) } {}
    ^ & ( f32_to_bits # f32 x ) 0xFFFFFFFF
}

// The NaN an operation gives when an operand is one: the first signalling
// one, made quiet, or else the first.
@ fp_nan_of i a i b i es → i {
    ? ( fp_is_snan a es ) { ^ ( fp_quiet a es ) } {}
    ? ( fp_is_snan b es ) { ^ ( fp_quiet b es ) } {}
    ? ( fp_is_nan a es ) { ^ a } {}
    ^ b
}

// A NaN out of numbers is the default one; the host's has its sign set.
inline @ fp_made i r i es → i {
    ? ( fp_is_nan r es ) { ^ ( fp_nan es ) } {}
    ^ r
}

inline @ fp_either_nan i a i b i es → b { ^ | ( fp_is_nan a es ) ( fp_is_nan b es ) }

@ fp_add i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ ( fp_nan_of a b es ) } {}
    ? == es 8 { ^ ( fp_made ( f64_to_bits + ( bits_to_f64 a ) ( bits_to_f64 b ) ) 8 ) } {}
    ^ ( fp_made & ( f32_to_bits + ( bits_to_f32 a ) ( bits_to_f32 b ) ) 0xFFFFFFFF 4 )
}

@ fp_sub i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ ( fp_nan_of a b es ) } {}
    ? == es 8 { ^ ( fp_made ( f64_to_bits - ( bits_to_f64 a ) ( bits_to_f64 b ) ) 8 ) } {}
    ^ ( fp_made & ( f32_to_bits - ( bits_to_f32 a ) ( bits_to_f32 b ) ) 0xFFFFFFFF 4 )
}

@ fp_mul i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ ( fp_nan_of a b es ) } {}
    ? == es 8 { ^ ( fp_made ( f64_to_bits * ( bits_to_f64 a ) ( bits_to_f64 b ) ) 8 ) } {}
    ^ ( fp_made & ( f32_to_bits * ( bits_to_f32 a ) ( bits_to_f32 b ) ) 0xFFFFFFFF 4 )
}

@ fp_div i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ ( fp_nan_of a b es ) } {}
    ? == es 8 { ^ ( fp_made ( f64_to_bits / ( bits_to_f64 a ) ( bits_to_f64 b ) ) 8 ) } {}
    ^ ( fp_made & ( f32_to_bits / ( bits_to_f32 a ) ( bits_to_f32 b ) ) 0xFFFFFFFF 4 )
}

// binary64 carries more than twice binary32's digits and two more, so the
// root rounded twice is the root rounded once
@ fp_sqrt i a i es → i {
    ? ( fp_is_nan a es ) { ^ ( fp_quiet a es ) } {}
    ^ ( fp_made ( fp_bits ( float_sqrt ( fp_value a es ) ) es ) es )
}

// max and min: of two zeros the positive one is the greater
@ fp_max i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ ( fp_nan_of a b es ) } {}
    ? & ( fp_is_zero a es ) ( fp_is_zero b es ) { ^ & a b } {}
    ^ ? > ( fp_value a es ) ( fp_value b es ) a b
}

@ fp_min i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ ( fp_nan_of a b es ) } {}
    ? & ( fp_is_zero a es ) ( fp_is_zero b es ) { ^ | a b } {}
    ^ ? < ( fp_value a es ) ( fp_value b es ) a b
}

// maxnm and minnm: a number wins over a quiet NaN
@ fp_maxnm i a i b i es b least → i {
    : b na ( fp_is_nan a es )
    : b nb ( fp_is_nan b es )
    ? != na nb {
        ? & na ! ( fp_is_snan a es ) { ^ b } {}
        ? & nb ! ( fp_is_snan b es ) { ^ a } {}
    } {}
    ^ ? least ( fp_min a b es ) ( fp_max a b es )
}

// x + y rounded to odd: when the sum is not exact, its last bit is set, so
// that whoever rounds it once more sees which side it lies on.
@ fp_odd_sum f x f y → f {
    : f s + x y
    : f back - s x
    : f lost + - x - s back - y back
    ? == lost 0.0 { ^ s } {}
    : i bits ( f64_to_bits s )
    ? != & bits 1 0 { ^ s } {}
    ^ ( bits_to_f64 ? == > lost 0.0 > s 0.0 + bits 1 - bits 1 )
}

// In binary32 the product is exact in binary64, and the sum rounded to odd
// there rounds to binary32 as the exact one would.
@ fp_fma32 f32 a f32 b f32 c → i {
    : f p * # f a # f b
    : f s ? ( fp_is_inf ( f64_to_bits + p # f c ) 8 ) + p # f c ( fp_odd_sum p # f c )
    ^ & ( f32_to_bits # f32 s ) 0xFFFFFFFF
}

inline @ fp_mid i x → b {
    : i e & >> x 52 2047
    ^ & > e 700 < e 1346
}

// In binary64, for numbers of middling size, by the method of Boldo and
// Melquiond: product and sums are kept with what their roundings lose, and
// the lost parts are added rounded to odd.
@ fp_fma64_mid f a f b f c → f {
    : f split 134217729.0
    : f ga * split a
    : f ah - ga - ga a
    : f al - a ah
    : f gb * split b
    : f bh - gb - gb b
    : f bl - b bh
    : f uh * a b
    : f ul - * al bl - - - uh * ah bh * al bh * ah bl
    : f th + c ul
    : f t1 - th c
    : f tl + - c - th t1 - ul t1
    : f vh + uh th
    : f v1 - vh uh
    : f vl + - uh - vh v1 - th v1
    ^ + vh ( fp_odd_sum tl vl )
}

// 128 bits, as two halves
: Wide {
    i hi
    i lo
}

inline @ fp_ult i a i b → b { ^ < # u64 a # u64 b }

inline @ fp_usr i a i n → i { ^ # i >> # u64 a n }

@ wide_mul i a i b → Wide {
    : i a0 & a 0xFFFFFFFF
    : i a1 ( fp_usr a 32 )
    : i b0 & b 0xFFFFFFFF
    : i b1 ( fp_usr b 32 )
    : i low * a0 b0
    : i m1 + * a1 b0 ( fp_usr low 32 )
    : i m2 + * a0 b1 & m1 0xFFFFFFFF
    ^ @ Wide { + + * a1 b1 ( fp_usr m1 32 ) ( fp_usr m2 32 ) | << m2 32 & low 0xFFFFFFFF }
}

@ wide_shl Wide x i n → Wide {
    ? == n 0 { ^ @ Wide { . x hi . x lo } } {}
    ? >= n 64 { ^ @ Wide { << . x lo - n 64 0 } } {}
    ^ @ Wide { | << . x hi n ( fp_usr . x lo - 64 n ) << . x lo n }
}

// what is shifted out leaves its mark in the last bit
@ wide_shr Wide x i n → Wide {
    ? == n 0 { ^ @ Wide { . x hi . x lo } } {}
    ? >= n 128 { ^ @ Wide { 0 ? == | . x hi . x lo 0 0 1 } } {}
    ? == n 64 { ^ @ Wide { 0 | . x hi ? == . x lo 0 0 1 } } {}
    ? > n 64 {
        : i k - n 64
        : i out | . x lo << . x hi - 64 k
        ^ @ Wide { 0 | ( fp_usr . x hi k ) ? == out 0 0 1 }
    } {}
    : i out << . x lo - 64 n
    ^ @ Wide { ( fp_usr . x hi n ) | | ( fp_usr . x lo n ) << . x hi - 64 n ? == out 0 0 1 }
}

// how far the highest set bit is from the top; not for 0
@ wide_clz Wide x → i {
    : ~ i n 0
    : ~ i v . x hi
    ? == v 0 { = n 64 = v . x lo } {}
    ~ >= v 0 { = n + n 1 = v << v 1 }
    ^ n
}

// The significand of a binary64 that is not 0, with its bit 52 set, in lo;
// hi is the exponent of its last bit.
@ fp_parts i x → Wide {
    : ~ i e & >> x 52 2047
    : ~ i m & x 0xFFFFFFFFFFFFF
    ? == e 0 {
        = e 1
        ~ == & m 0x10000000000000 0 { = m << m 1 = e - e 1 }
    } { = m | m 0x10000000000000 }
    ^ @ Wide { - e 1075 m }
}

// In binary64, for any finite numbers but 0.
@ fp_fma64_any i a i b i c → i {
    : i top ( fp_sign_bit 8 )
    : Wide pa ( fp_parts a )
    : Wide pb ( fp_parts b )
    : Wide pc ( fp_parts c )
    // product and addend, each with its highest bit at 125
    : Wide raw ( wide_mul . pa lo . pb lo )
    : i up - ( wide_clz raw ) 2
    : ~ Wide big ( wide_shl raw up )
    : ~ i exp - + . pa hi . pb hi up
    : ~ i sign & ^^ a b top
    : ~ Wide small ( wide_shl @ Wide { 0 . pc lo } 73 )
    : ~ i sexp - . pc hi 73
    : ~ i ssign & c top
    : b swap | < exp sexp & == exp sexp | ( fp_ult . big hi . small hi ) & == . big hi . small hi ( fp_ult . big lo . small lo )
    ? swap {
        : Wide w big
        = big small
        = small w
        : i e exp
        = exp sexp
        = sexp e
        : i g sign
        = sign ssign
        = ssign g
    } {}
    = small ( wide_shr small - exp sexp )
    : ~ Wide sum @ Wide { 0 0 }
    ? == sign ssign {
        : i lo + . big lo . small lo
        = sum @ Wide { + + . big hi . small hi ? ( fp_ult lo . big lo ) 1 0 lo }
    } {
        : i lo - . big lo . small lo
        = sum @ Wide { - - . big hi . small hi ? ( fp_ult . big lo . small lo ) 1 0 lo }
    }
    ? == | . sum hi . sum lo 0 { ^ 0 } {}
    // the highest bit to 127; its weight is then 2^(exp + 127)
    : i n ( wide_clz sum )
    = sum ( wide_shl sum n )
    = exp - exp n
    : ~ i biased + + exp 127 1023
    ? >= biased 2047 { ^ | sign ( fp_inf 8 ) } {}
    : ~ i drop 75
    ? <= biased 0 { = drop + 75 - 1 biased = biased 0 } {}
    // keep one bit more than the result has, and what is lost below it
    : Wide cut ( wide_shr sum - drop 2 )
    : i kept . cut lo
    : i even >> kept 2
    : i tail & kept 3
    : i up1 ? | == tail 3 & == tail 2 != & even 1 0 1 0
    // a carry out of the significand goes into the exponent
    : i base ? == biased 0 even + << - biased 1 52 even
    ^ | sign + base up1
}

@ fp_fma64 i a i b i c → i {
    ? | ( fp_is_zero a 8 ) ( fp_is_zero b 8 ) { ^ ( fp_add & ^^ a b ( fp_sign_bit 8 ) c 8 ) } {}
    ? ( fp_is_zero c 8 ) { ^ ( fp_mul a b 8 ) } {}
    ? | | ( fp_is_inf a 8 ) ( fp_is_inf b 8 ) ( fp_is_inf c 8 ) {
        ? ( fp_is_inf c 8 ) {
            ? | ( fp_is_inf a 8 ) ( fp_is_inf b 8 ) { ^ ( fp_add ( fp_mul a b 8 ) c 8 ) } {}
            ^ c
        } {}
        ^ ( fp_mul a b 8 )
    } {}
    ? & & ( fp_mid a ) ( fp_mid b ) ( fp_mid c ) {
        ^ ( f64_to_bits ( fp_fma64_mid ( bits_to_f64 a ) ( bits_to_f64 b ) ( bits_to_f64 c ) ) )
    } {}
    ^ ( fp_fma64_any a b c )
}

// c + a * b, rounded once
@ fp_muladd i c i a i b i es → i {
    : b wild | & ( fp_is_inf a es ) ( fp_is_zero b es ) & ( fp_is_zero a es ) ( fp_is_inf b es )
    ? | ( fp_is_nan c es ) ( fp_either_nan a b es ) {
        ? ( fp_is_snan c es ) { ^ ( fp_quiet c es ) } {}
        ? ( fp_is_snan a es ) { ^ ( fp_quiet a es ) } {}
        ? ( fp_is_snan b es ) { ^ ( fp_quiet b es ) } {}
        ? wild { ^ ( fp_nan es ) } {}
        ? ( fp_is_nan c es ) { ^ c } {}
        ^ ( fp_nan_of a b es )
    } {}
    ? wild { ^ ( fp_nan es ) } {}
    ? == es 8 { ^ ( fp_made ( fp_fma64 a b c ) 8 ) } {}
    ^ ( fp_made ( fp_fma32 ( bits_to_f32 a ) ( bits_to_f32 b ) ( bits_to_f32 c ) ) 4 )
}

@ fp_zero_times_inf i a i b i es → b {
    ^ | & ( fp_is_inf a es ) ( fp_is_zero b es ) & ( fp_is_zero a es ) ( fp_is_inf b es )
}

// fmulx: 0 times infinity is 2, with the product's sign
@ fp_mulx i a i b i es → i {
    ? ( fp_zero_times_inf a b es ) {
        ^ | ( fp_bits 2.0 es ) & ^^ a b ( fp_sign_bit es )
    } {}
    ^ ( fp_mul a b es )
}

// the steps of Newton's method: 2 - a * b, and (3 - a * b) / 2
@ fp_recps i a i b i es → i {
    : i n ( fp_neg a es )
    ? ( fp_either_nan n b es ) { ^ ( fp_nan_of n b es ) } {}
    ? ( fp_zero_times_inf a b es ) { ^ ( fp_bits 2.0 es ) } {}
    ^ ( fp_muladd ( fp_bits 2.0 es ) n b es )
}

@ fp_rsqrts i a i b i es → i {
    : i n ( fp_neg a es )
    ? ( fp_either_nan n b es ) { ^ ( fp_nan_of n b es ) } {}
    ? ( fp_zero_times_inf a b es ) { ^ ( fp_bits 1.5 es ) } {}
    : i half ( fp_bits 0.5 es )
    // halve a factor before the sum, so that it overflows no earlier than
    // the result does
    ? > ( fp_abs n es ) ( fp_bits 1.0 es ) { ^ ( fp_muladd ( fp_bits 1.5 es ) ( fp_mul n half es ) b es ) } {}
    ^ ( fp_muladd ( fp_bits 1.5 es ) n ( fp_mul b half es ) es )
}

// 0 unordered, 1 less, 2 equal, 3 greater
@ fp_order i a i b i es → i {
    ? ( fp_either_nan a b es ) { ^ 0 } {}
    : f x ( fp_value a es )
    : f y ( fp_value b es )
    ^ ? < x y 1 ? == x y 2 3
}

// ── to an integer ───────────────────────────────────────────────

// how to round, as the instructions number it
: i FP_TIES_EVEN 0
: i FP_UP 1
: i FP_DOWN 2
: i FP_TO_ZERO 3
: i FP_TIES_AWAY 4

@ fp_whole f x i mode → f {
    : f size ( float_abs x )
    // from 2^52 on every binary64 is a whole number
    ? ! < size 4503599627370496.0 { ^ x } {}
    : i n # i x
    : f t # f n
    : f rest - x t
    : f part ( float_abs rest )
    : b more ?? mode {
        0 → | > part 0.5 & == part 0.5 != & n 1 0
        1 → > rest 0.0
        2 → < rest 0.0
        4 → >= part 0.5
        _ → F
    }
    ? ! more { ^ t } {}
    ^ ? < rest 0.0 - t 1.0 + t 1.0
}

// a value of the same format; a zero keeps the sign of what was rounded
@ fp_rint i a i es i mode → i {
    ? ( fp_is_nan a es ) { ^ ( fp_quiet a es ) } {}
    ? ( fp_is_inf a es ) { ^ a } {}
    : i r ( fp_bits ( fp_whole ( fp_value a es ) mode ) es )
    ^ | ( fp_abs r es ) & a ( fp_sign_bit es )
}

// 2^n, for -1022 <= n <= 1023
inline @ fp_power i n → f { ^ ( bits_to_f64 << + 1023 n 52 ) }

// An integer of `bits` bits (32 or 64) with `frac` of them behind the point:
// what does not fit becomes the nearest that does, a NaN 0.
@ fp_to_int i a i es i mode b unsigned i bits i frac → i {
    ? ( fp_is_nan a es ) { ^ 0 } {}
    : f x ( fp_whole * ( fp_value a es ) ( fp_power frac ) mode )
    ? unsigned {
        ? ! > x 0.0 { ^ 0 } {}
        ? ! < x ( fp_power bits ) { ^ ? == bits 64 -1 0xFFFFFFFF } {}
        ? < x 9223372036854775808.0 { ^ # i x } {}
        ^ ^^ # i - x 9223372036854775808.0 - -9223372036854775807 1
    } {}
    : f top ( fp_power - bits 1 )
    ? ! < x top { ^ ? == bits 64 9223372036854775807 0x7FFFFFFF } {}
    ? < x - 0.0 top { ^ ? == bits 64 - -9223372036854775807 1 0x80000000 } {}
    ^ ? == bits 64 # i x & # i x 0xFFFFFFFF
}

// n is extended to 64 bits already
@ fp_from_int i n b unsigned i es i frac → i {
    ? == es 8 {
        : f x ? unsigned # f # u64 n # f n
        ^ ( f64_to_bits * x ( fp_power - 0 frac ) )
    } {}
    : f32 x ? unsigned # f32 # u64 n # f32 n
    ^ & ( f32_to_bits * x # f32 ( fp_power - 0 frac ) ) 0xFFFFFFFF
}

@ fp_widen i a → i {
    ? ( fp_is_nan a 4 ) {
        ^ | | << & a 0x80000000 32 FP_NAN64 << & a 0x3FFFFF 29
    } {}
    ^ ( f64_to_bits # f ( bits_to_f32 a ) )
}

@ fp_narrow i a → i {
    ? ( fp_is_nan a 8 ) {
        ^ | | & >> a 32 0x80000000 FP_NAN32 & >> a 29 0x3FFFFF
    } {}
    ^ & ( f32_to_bits # f32 ( bits_to_f64 a ) ) 0xFFFFFFFF
}

// round to odd, for a value that is rounded once more afterwards (fcvtxn)
@ fp_narrow_odd i a → i {
    : i r ( fp_narrow a )
    ? | ( fp_is_nan a 8 ) ( fp_is_inf a 8 ) { ^ r } {}
    ? ( fp_is_inf r 4 ) { ^ - r 1 } {}
    : f back ( fp_value ( fp_abs r 4 ) 4 )
    : f size ( fp_value ( fp_abs a 8 ) 8 )
    ? == back size { ^ r } {}
    // to zero, and then the last bit says that something was lost
    ^ | ? > back size - r 1 r 1
}

// ── estimates ───────────────────────────────────────────────────
// The architecture defines them bit by bit: 8 bits out of a small table,
// given as these two formulas.

@ recip_estimate i a → i { ^ / + / 524288 + * a 2 1 1 2 }

@ rsqrt_estimate i x → i {
    : i a ? < x 256 + * x 2 1 * + * / x 2 2 1 2
    : ~ i n 512
    ~ < * a * + n 1 + n 1 268435456 { = n + n 1 }
    ^ / + n 1 2
}

@ fp_recpe i a i es → i {
    ? ( fp_is_nan a es ) { ^ ( fp_quiet a es ) } {}
    : i sign & a ( fp_sign_bit es )
    ? ( fp_is_inf a es ) { ^ sign } {}
    : i m ? == es 8 52 23
    : i size ( fp_abs a es )
    // below 2^-1024 (2^-128) the reciprocal overflows
    ? < size << 1 - m 2 { ^ | sign ( fp_inf es ) } {}
    : ~ i exp >> size m
    : ~ i frac & size - << 1 m 1
    ? == exp 0 {
        ? == & >> frac - m 1 1 0 { = exp -1 = frac << frac 2 } { = frac << frac 1 }
        = frac & frac - << 1 m 1
    } {}
    : i est ( recip_estimate | 256 >> frac - m 8 )
    : ~ i e - ? == es 8 2045 253 exp
    : ~ i f << & est 255 - m 8
    ? == e 0 { = f >> | f << 1 m 1 } {
        ? == e -1 { = f >> | f << 1 m 2 = e 0 } {}
    }
    ^ | sign | << e m f
}

@ fp_rsqrte i a i es → i {
    ? ( fp_is_nan a es ) { ^ ( fp_quiet a es ) } {}
    : i sign & a ( fp_sign_bit es )
    ? ( fp_is_zero a es ) { ^ | sign ( fp_inf es ) } {}
    ? != sign 0 { ^ ( fp_nan es ) } {}
    ? ( fp_is_inf a es ) { ^ 0 } {}
    : i m ? == es 8 52 23
    : ~ i exp >> a m
    : ~ i frac & a - << 1 m 1
    ? == exp 0 {
        ~ == & >> frac - m 1 1 0 { = frac << frac 1 = exp - exp 1 }
        = frac & << frac 1 - << 1 m 1
    } {}
    : i top | 256 >> frac - m 8
    : i est ( rsqrt_estimate ? == & exp 1 0 top >> top 1 )
    : i e / - ? == es 8 3068 380 exp 2
    ^ | << e m << & est 255 - m 8
}

// the exponent turned round, for scaling
@ fp_recpx i a i es → i {
    ? ( fp_is_nan a es ) { ^ ( fp_quiet a es ) } {}
    : i m ? == es 8 52 23
    : i last ? == es 8 2047 255
    : i exp >> ( fp_abs a es ) m
    : i turned ? == exp 0 - last 1 & ~ exp last
    ^ | & a ( fp_sign_bit es ) << turned m
}

// ── half precision: only as a format to store ───────────────────

// The standard library converts numbers; a signalling NaN is made quiet here.
@ fp_half_widen i h → i {
    : i x & ( f16_bits_to_f32_bits h ) 0xFFFFFFFF
    ^ ? ( fp_is_nan x 4 ) ( fp_quiet x 4 ) x
}

@ fp_half i a → i {
    ? ( fp_is_nan a 4 ) { ^ | | & >> a 16 0x8000 0x7E00 & >> a 13 511 } {}
    ^ & ( f32_bits_to_f16_bits a ) 65535
}
