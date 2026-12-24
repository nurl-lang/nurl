// src/softfloat.nu — IEEE 754 arithmetic in integers, exactly as RISC-V
// defines it: every rounding mode, the five exception flags, tininess
// detected after rounding, and one canonical NaN for every NaN result.
//
// A format is named by the bits of its fraction: 52 for binary64, 23 for
// binary32. A finite number is taken apart into a sign, an exponent and a
// 62-bit significand whose top bit is set, so its value is
// m / 2^61 · 2^e; bits an operation could not keep are folded into the
// lowest one, which is all that rounding needs to know about them.
//
// Values are bit patterns in an `i`. Flags go to the hart's fcsr.

$ `raw.nu`
$ `layout.nu`

: i FL_NX 1
: i FL_UF 2
: i FL_OF 4
: i FL_DZ 8
: i FL_NV 16

// rounding modes, as the instructions encode them
: i RM_RNE 0
: i RM_RTZ 1
: i RM_RDN 2
: i RM_RUP 3
: i RM_RMM 4

: i K_ZERO 0
: i K_FINITE 1
: i K_INF 2
: i K_QNAN 3
: i K_SNAN 4

: Fu { i k b neg i e i m }

@ fp_flag Hart h i fl → v { ( hs h H_FCSR | ( hg h H_FCSR ) fl ) }

inline @ fp_ebits i fmt → i { ^ ? == fmt 52 11 8 }

inline @ fp_bias i fmt → i { ^ ? == fmt 52 1023 127 }

@ fp_nan i fmt → i { ^ ? == fmt 52 9221120237041090560 2143289344 }

@ fp_inf i fmt b neg → i {
    : i eb ( fp_ebits fmt )
    ^ | << # i neg + eb fmt << - << 1 eb 1 fmt
}

@ fp_zero i fmt b neg → i { ^ << # i neg + ( fp_ebits fmt ) fmt }

// x shifted right by n ≥ 0, what falls off folded into the lowest bit
@ shr_jam i x i n → i {
    ? == n 0 { ^ x } {}
    ? > n 63 { ^ # i != x 0 } {}
    ^ | # i >> # u64 x n # i != & x - << 1 n 1 0
}

@ fp_unpack i x i fmt → Fu {
    : i eb ( fp_ebits fmt )
    : b neg != & >> x + eb fmt 1 0
    : i ef & >> x fmt - << 1 eb 1
    : i fr & x - << 1 fmt 1
    ? == ef - << 1 eb 1 {
        ? == fr 0 { ^ @ Fu { K_INF neg 0 0 } } {}
        ^ @ Fu { ? != & fr << 1 - fmt 1 0 K_QNAN K_SNAN neg 0 0 }
    } {}
    ? == ef 0 {
        ? == fr 0 { ^ @ Fu { K_ZERO neg 0 0 } } {}
        : i up - ( nurl_clz fr ) 2
        ^ @ Fu { K_FINITE neg - - 62 ( fp_bias fmt ) + fmt up << fr up }
    } {}
    ^ @ Fu { K_FINITE neg - ef ( fp_bias fmt ) << | fr << 1 fmt - 61 fmt }
}

// Does a significand whose dropped bits are `rem` out of 2^n round up?
@ fp_up i rm b neg b odd i rem i half → b {
    ^ ?? rm {
        0 → | > rem half & == rem half odd
        2 → & neg != rem 0
        3 → & ! neg != rem 0
        4 → >= rem half
        _ → F
    }
}

// Round m / 2^61 · 2^e (m normalised, its lowest bit sticky) to the format.
@ fp_round Hart h i fmt i rm b neg i e i m → i {
    : i n - 61 fmt
    : i low - << 1 n 1
    : i half << 1 - n 1
    : i emin - 1 ( fp_bias fmt )
    : i eb ( fp_ebits fmt )
    : i sign << # i neg + eb fmt
    ? >= e emin {
        : i rem & m low
        : ~ i q >> m n
        : ~ i ex e
        ? ( fp_up rm neg != & q 1 0 rem half ) { = q + q 1 ? == q << 1 + fmt 1 { = q >> q 1 = ex + ex 1 } {} } {}
        ? > ex ( fp_bias fmt ) {
            ( fp_flag h | FL_OF FL_NX )
            : b to_inf ?? rm { 1 → F 2 → neg 3 → ! neg _ → T }
            ^ ? to_inf ( fp_inf fmt neg ) - ( fp_inf fmt neg ) 1
        } {}
        ? != rem 0 { ( fp_flag h FL_NX ) } {}
        ^ | sign | << + ex ( fp_bias fmt ) fmt & q - << 1 fmt 1
    } {}
    // below the normal range: fewer bits of significand
    : i sub ( shr_jam m - emin e )
    : i rem & sub low
    : ~ i q >> sub n
    ? ( fp_up rm neg != & q 1 0 rem half ) { = q + q 1 } {}
    ? != rem 0 {
        ( fp_flag h FL_NX )
        // tiny after rounding: unless a full-width rounding reaches the
        // smallest normal number
        : i qf >> m n
        : b reaches & == e - emin 1 & == qf - << 1 + fmt 1 1 ( fp_up rm neg T & m low half )
        ? ! reaches { ( fp_flag h FL_UF ) } {}
    } {}
    ^ | sign q
}

@ fp_isnan Fu a → b { ^ >= . a k K_QNAN }

// the result of an operation with a NaN operand
@ fp_nan2 Hart h i fmt Fu a Fu c → i {
    ? | == . a k K_SNAN == . c k K_SNAN { ( fp_flag h FL_NV ) } {}
    ^ ( fp_nan fmt )
}

@ fp_invalid Hart h i fmt → i { ( fp_flag h FL_NV ) ^ ( fp_nan fmt ) }

// ── add, subtract ───────────────────────────────────────────────

@ sf_add Hart h i fmt i rm i x i y b sub → i {
    : Fu a ( fp_unpack x fmt )
    : Fu c ( fp_unpack y fmt )
    ? | ( fp_isnan a ) ( fp_isnan c ) { ^ ( fp_nan2 h fmt a c ) } {}
    : b cn ^^ . c neg sub
    ? == . a k K_INF {
        ? & == . c k K_INF != . a neg cn { ^ ( fp_invalid h fmt ) } {}
        ^ ( fp_inf fmt . a neg )
    } {}
    ? == . c k K_INF { ^ ( fp_inf fmt cn ) } {}
    ? & == . a k K_ZERO == . c k K_ZERO {
        ^ ( fp_zero fmt ? == . a neg cn cn == rm RM_RDN )
    } {}
    ? == . a k K_ZERO { ^ ( fp_round h fmt rm cn . c e . c m ) } {}
    ? == . c k K_ZERO { ^ x } {}
    ^ ( fp_sum h fmt rm . a neg . a e . a m cn . c e . c m )
}

@ fp_sum Hart h i fmt i rm b n1 i e1 i m1 b n2 i e2 i m2 → i {
    ? | < e1 e2 & == e1 e2 < m1 m2 { ^ ( fp_sum h fmt rm n2 e2 m2 n1 e1 m1 ) } {}
    : i low ( shr_jam m2 - e1 e2 )
    ? == n1 n2 {
        : i m + m1 low
        ? >= m << 1 62 { ^ ( fp_round h fmt rm n1 + e1 1 ( shr_jam m 1 ) ) } {}
        ^ ( fp_round h fmt rm n1 e1 m )
    } {}
    : i m - m1 low
    ? == m 0 { ^ ( fp_zero fmt == rm RM_RDN ) } {}
    : i up - ( nurl_clz m ) 2
    ^ ( fp_round h fmt rm n1 - e1 up << m up )
}

// ── multiply ────────────────────────────────────────────────────

@ sf_mul Hart h i fmt i rm i x i y → i {
    : Fu a ( fp_unpack x fmt )
    : Fu c ( fp_unpack y fmt )
    ? | ( fp_isnan a ) ( fp_isnan c ) { ^ ( fp_nan2 h fmt a c ) } {}
    : b neg != . a neg . c neg
    ? | == . a k K_INF == . c k K_INF {
        ? | == . a k K_ZERO == . c k K_ZERO { ^ ( fp_invalid h fmt ) } {}
        ^ ( fp_inf fmt neg )
    } {}
    ? | == . a k K_ZERO == . c k K_ZERO { ^ ( fp_zero fmt neg ) } {}
    // the product of the doubled significands lies in [2^124, 2^126)
    : i p << . a m 1
    : i q << . c m 1
    : i hi ( nurl_umulhi p q )
    : i lo * p q
    : i e + . a e . c e
    ? >= hi << 1 61 { ^ ( fp_round h fmt rm neg + e 1 | hi # i != lo 0 ) } {}
    ^ ( fp_round h fmt rm neg e | | << hi 1 # i >> # u64 lo 63 # i != << lo 1 0 )
}

// ── divide, square root ─────────────────────────────────────────

@ sf_div Hart h i fmt i rm i x i y → i {
    : Fu a ( fp_unpack x fmt )
    : Fu c ( fp_unpack y fmt )
    ? | ( fp_isnan a ) ( fp_isnan c ) { ^ ( fp_nan2 h fmt a c ) } {}
    : b neg != . a neg . c neg
    ? == . a k K_INF {
        ? == . c k K_INF { ^ ( fp_invalid h fmt ) } {}
        ^ ( fp_inf fmt neg )
    } {}
    ? == . c k K_INF { ^ ( fp_zero fmt neg ) } {}
    ? == . c k K_ZERO {
        ? == . a k K_ZERO { ^ ( fp_invalid h fmt ) } {}
        ( fp_flag h FL_DZ )
        ^ ( fp_inf fmt neg )
    } {}
    ? == . a k K_ZERO { ^ ( fp_zero fmt neg ) } {}
    : ~ i rem . a m
    : ~ i e - . a e . c e
    ? < rem . c m { = rem << rem 1 = e - e 1 } {}
    = rem - rem . c m
    : ~ i q 1
    : ~ i k 0
    ~ < k 61 {
        = rem << rem 1
        = q << q 1
        ? >= rem . c m { = rem - rem . c m = q | q 1 } {}
        = k + k 1
    }
    ^ ( fp_round h fmt rm neg e | q # i != rem 0 )
}

@ sf_sqrt Hart h i fmt i rm i x → i {
    : Fu a ( fp_unpack x fmt )
    ? ( fp_isnan a ) { ^ ( fp_nan2 h fmt a a ) } {}
    ? == . a k K_ZERO { ^ x } {}
    ? . a neg { ^ ( fp_invalid h fmt ) } {}
    ? == . a k K_INF { ^ x } {}
    // an even exponent, the significand then in [1, 4); its root bit by
    // bit, two bits of the number for each
    : i odd & . a e 1
    : ~ i bits << . a m + odd 1
    : ~ i rem 0
    : ~ i r 0
    : ~ i k 0
    ~ < k 57 {
        = rem | << rem 2 # i >> # u64 bits 62
        = bits << bits 2
        : i trial | << r 2 1
        = r << r 1
        ? >= rem trial { = rem - rem trial = r | r 1 } {}
        = k + k 1
    }
    ^ ( fp_round h fmt rm F >> - . a e odd 1 | << r 5 # i != rem 0 )
}

// ── fused multiply-add: ±(x·y) ± z in one rounding ──────────────

// a 128-bit number as two words
: W2 { i hi i lo }

@ w2_shr_jam W2 a i n → W2 {
    ? == n 0 { ^ a } {}
    ? > n 127 { ^ @ W2 { 0 # i != | . a hi . a lo 0 } } {}
    ? > n 63 {
        : i s - n 64
        : i lost | . a lo ? == s 0 0 << . a hi - 64 s
        ^ @ W2 { 0 | # i >> # u64 . a hi s # i != lost 0 }
    } {}
    : i lost << . a lo - 64 n
    ^ @ W2 { # i >> # u64 . a hi n | | # i >> # u64 . a lo n << . a hi - 64 n # i != lost 0 }
}

@ w2_add W2 a W2 c → W2 {
    : i lo + . a lo . c lo
    ^ @ W2 { + + . a hi . c hi # i < # u64 lo # u64 . a lo lo }
}

@ w2_sub W2 a W2 c → W2 {
    ^ @ W2 { - - . a hi . c hi # i < # u64 . a lo # u64 . c lo - . a lo . c lo }
}

@ w2_less W2 a W2 c → b { ^ | < # u64 . a hi # u64 . c hi & == . a hi . c hi < # u64 . a lo # u64 . c lo }

@ sf_fma Hart h i fmt i rm i x i y i z b np b nz → i {
    : Fu a ( fp_unpack x fmt )
    : Fu c ( fp_unpack y fmt )
    : Fu d ( fp_unpack z fmt )
    : b pinf | == . a k K_INF == . c k K_INF
    : b pzero | == . a k K_ZERO == . c k K_ZERO
    ? | | ( fp_isnan a ) ( fp_isnan c ) ( fp_isnan d ) {
        // infinity times zero is invalid even when the addend is a NaN
        ? | | | == . a k K_SNAN == . c k K_SNAN == . d k K_SNAN & pinf pzero { ( fp_flag h FL_NV ) } {}
        ^ ( fp_nan fmt )
    } {}
    ? & pinf pzero { ^ ( fp_invalid h fmt ) } {}
    : b pn ^^ != . a neg . c neg np
    : b dn ^^ . d neg nz
    ? pinf {
        ? & == . d k K_INF != pn dn { ^ ( fp_invalid h fmt ) } {}
        ^ ( fp_inf fmt pn )
    } {}
    ? == . d k K_INF { ^ ( fp_inf fmt dn ) } {}
    ? pzero {
        ? == . d k K_ZERO { ^ ( fp_zero fmt ? == pn dn pn == rm RM_RDN ) } {}
        ^ ( fp_round h fmt rm dn . d e . d m )
    } {}
    // both sides as value / 2^124 · 2^e
    : i p << . a m 1
    : i q << . c m 1
    : ~ W2 prod @ W2 { ( nurl_umulhi p q ) * p q }
    : ~ i e + . a e . c e
    ? == . d k K_ZERO { ^ ( fp_round_w2 h fmt rm pn e prod ) } {}
    : ~ W2 add @ W2 { >> . d m 1 << . d m 63 }
    : i gap - e . d e
    ? >= gap 0 { = add ( w2_shr_jam add gap ) } { = prod ( w2_shr_jam prod - 0 gap ) = e . d e }
    ? == pn dn { ^ ( fp_round_w2 h fmt rm pn e ( w2_add prod add ) ) } {}
    ? ( w2_less prod add ) { ^ ( fp_round_w2 h fmt rm dn e ( w2_sub add prod ) ) } {}
    : W2 left ( w2_sub prod add )
    ? & == . left hi 0 == . left lo 0 { ^ ( fp_zero fmt == rm RM_RDN ) } {}
    ^ ( fp_round_w2 h fmt rm pn e left )
}

// round w / 2^124 · 2^e, w not zero
@ fp_round_w2 Hart h i fmt i rm b neg i e W2 w → i {
    : i top ? != . w hi 0 - 127 ( nurl_clz . w hi ) - 63 ( nurl_clz . w lo )
    : i at - top 61
    : i ex + e - top 124
    ? >= at 0 {
        : W2 m ( w2_shr_jam w at )
        ^ ( fp_round h fmt rm neg ex . m lo )
    } {}
    ^ ( fp_round h fmt rm neg ex << . w lo - 0 at )
}

// ── conversions ─────────────────────────────────────────────────

@ sf_f32_from_f64 Hart h i rm i x → i {
    : Fu a ( fp_unpack x 52 )
    ? ( fp_isnan a ) { ^ ( fp_nan2 h 23 a a ) } {}
    ? == . a k K_INF { ^ ( fp_inf 23 . a neg ) } {}
    ? == . a k K_ZERO { ^ ( fp_zero 23 . a neg ) } {}
    ^ ( fp_round h 23 rm . a neg . a e . a m )
}

@ sf_f64_from_f32 Hart h i x → i {
    : Fu a ( fp_unpack x 23 )
    ? ( fp_isnan a ) { ^ ( fp_nan2 h 52 a a ) } {}
    ? == . a k K_INF { ^ ( fp_inf 52 . a neg ) } {}
    ? == . a k K_ZERO { ^ ( fp_zero 52 . a neg ) } {}
    ^ ( fp_round h 52 0 . a neg . a e . a m )
}

// an integer's magnitude (unsigned) and sign to a float
@ sf_from_int Hart h i fmt i rm b neg i mag → i {
    ? == mag 0 { ^ 0 } {}
    : i top - 63 ( nurl_clz mag )
    ^ ( fp_round h fmt rm neg top ? > top 61 ( shr_jam mag - top 61 ) << mag - 61 top )
}

// A float to an integer of `bits` bits. Out of range and NaN give the
// nearest end of the range (a NaN the top one) and the invalid flag.
@ sf_to_int Hart h i fmt i rm i x i bits b signed → i {
    : Fu a ( fp_unpack x fmt )
    : i top ? signed - << 1 - bits 1 1 ? == bits 64 -1 - << 1 bits 1
    : i bottom ? signed - 0 << 1 - bits 1 0
    ? ( fp_isnan a ) { ( fp_flag h FL_NV ) ^ top } {}
    ? == . a k K_ZERO { ^ 0 } {}
    : i end ? . a neg bottom top
    ? | == . a k K_INF > . a e 63 { ( fp_flag h FL_NV ) ^ end } {}
    : ~ i q 0
    : ~ i rem 0
    ? >= . a e 61 { = q << . a m - . a e 61 } {
        : i s - 61 . a e
        ? > s 62 {
            // less than a half: rounds up only towards an end
            = q # i ( fp_up rm . a neg F 1 2 )
            = rem 1
        } {
            = q >> . a m s
            = rem & . a m - << 1 s 1
            ? ( fp_up rm . a neg != & q 1 0 rem << 1 - s 1 ) { = q + q 1 } {}
        }
    }
    : b over ? . a neg > # u64 q # u64 - 0 bottom > # u64 q # u64 top
    ? over { ( fp_flag h FL_NV ) ^ end } {}
    ? != rem 0 { ( fp_flag h FL_NX ) } {}
    ^ ? . a neg - 0 q q
}

// ── comparisons ─────────────────────────────────────────────────

// -1, 0 or 1 for two numbers that are not NaN
@ fp_order i x i y i fmt → i {
    : i sbit << 1 + ( fp_ebits fmt ) fmt
    : i ax & x - sbit 1
    : i ay & y - sbit 1
    ? & == ax 0 == ay 0 { ^ 0 } {}
    : i vx ? != & x sbit 0 - 0 ax ax
    : i vy ? != & y sbit 0 - 0 ay ay
    ^ ? < vx vy -1 # i > vx vy
}

@ sf_eq Hart h i fmt i x i y → i {
    : Fu a ( fp_unpack x fmt )
    : Fu c ( fp_unpack y fmt )
    ? | ( fp_isnan a ) ( fp_isnan c ) { ( fp_nan2 h fmt a c ) ^ 0 } {}
    ^ # i == ( fp_order x y fmt ) 0
}

// x < y, or x <= y; any NaN is invalid here
@ sf_less Hart h i fmt i x i y b or_eq → i {
    ? | ( fp_isnan ( fp_unpack x fmt ) ) ( fp_isnan ( fp_unpack y fmt ) ) { ( fp_flag h FL_NV ) ^ 0 } {}
    : i o ( fp_order x y fmt )
    ^ # i | < o 0 & or_eq == o 0
}

// The smaller (or larger) operand; a NaN loses to a number, and -0 is
// smaller than +0.
@ sf_minmax Hart h i fmt i x i y b max → i {
    : Fu a ( fp_unpack x fmt )
    : Fu c ( fp_unpack y fmt )
    : i none ? | ( fp_isnan a ) ( fp_isnan c ) ( fp_nan2 h fmt a c ) 0
    ? ( fp_isnan a ) { ^ ? ( fp_isnan c ) none y } {}
    ? ( fp_isnan c ) { ^ x } {}
    : i o ( fp_order x y fmt )
    ? == o 0 { ^ ? == . a neg max y x } {}
    ^ ? == < o 0 max y x
}

@ sf_class i fmt i x → i {
    : Fu a ( fp_unpack x fmt )
    : b normal >= . a e - 1 ( fp_bias fmt )
    ^ ?? . a k {
        0 → ? . a neg 8 16
        1 → ? . a neg ? normal 2 4 ? normal 64 32
        2 → ? . a neg 1 128
        3 → 512
        _ → 256
    }
}
