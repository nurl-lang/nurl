// stdlib/std/decimal.nu — arbitrary-precision fixed-point decimal.
//
// A `Decimal` is an exact base-10 number: an arbitrary-precision integer
// coefficient (`BigInt`, from std/bigint.nu) times a power of ten given
// by an explicit non-negative `scale`:
//
//     value = coeff × 10^(-scale)        e.g.  12345 × 10^-2 = 123.45
//
// This is what money math needs — `0.1 + 0.2` is exactly `0.3`, never the
// binary-float `0.30000000000000004` — and it never overflows, since the
// coefficient grows as large as the value demands. Division (the only
// inexact operation) takes an explicit result scale and rounds
// **half-to-even** (banker's rounding), the IEEE 754 / financial default
// that avoids the upward bias of round-half-up.
//
// Ownership: a Decimal owns its BigInt coefficient and is dropped by its
// owner (`dec_free` releases it early). Every operation returns a fresh
// owned Decimal; inputs are borrowed and untouched.
//
//   ( dec_from_i n )                  → Decimal          n × 10^0
//   ( dec_from_string s )             → !Decimal ParseErr "-12.340", ".5", "42"
//   ( dec_zero )                      → Decimal
//   ( dec_clone d ) / ( dec_free d )
//   ( dec_scale d )                   → i                fractional digit count
//   ( dec_is_zero d )                 → b
//   ( dec_neg d )                     → Decimal
//   ( dec_add a b ) ( dec_sub a b ) ( dec_mul a b ) → Decimal   (exact)
//   ( dec_div a b scale )             → !Decimal DecErr  banker's-rounded
//   ( dec_cmp a b )                   → i                -1 / 0 / 1, scale-agnostic
//   ( dec_round d places )            → Decimal          half-to-even to `places`
//   ( dec_rescale d scale )           → Decimal          change scale (round if fewer)
//   ( dec_normalize d )               → Decimal          drop trailing fractional zeros
//   ( dec_to_string d )               → String

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/std/bigint.nu`

: Decimal { BigInt coeff i scale }

: | DecErr { DecDivZero }

// Let go of `d` now rather than at the end of its owner's scope.
@ dec_free sink Decimal d → v {}

@ dec_clone Decimal d → Decimal { ^ @ Decimal { ( bigint_clone . d coeff ) . d scale } }

@ dec_scale Decimal d → i { ^ . d scale }

@ dec_is_zero Decimal d → b { ^ ( bigint_is_zero . d coeff ) }

@ dec_zero → Decimal { ^ @ Decimal { ( bigint_zero ) 0 } }

@ dec_from_i i n → Decimal { ^ @ Decimal { ( bigint_from_i n ) 0 } }

@ dec_neg Decimal d → Decimal { ^ @ Decimal { ( bigint_neg . d coeff ) . d scale } }

// ── internal bigint helpers ─────────────────────────────────────────

// `c × 10^delta` as a fresh BigInt.
@ __dec_scaleup BigInt c i delta → BigInt {
    ? <= delta 0 { ^ ( bigint_clone c ) } {}
    ^ ( bigint_mul c ( bigint_pow10 delta ) )
}

// num / den rounded half to even, for a den that is not 0.
@ __dec_round_div BigInt num BigInt den → BigInt {
    : BigDivRem d ( bigint_divrem num den )
    ? ( bigint_is_zero . d rem ) { ^ . d quot } {}
    // 2·|rem| against |den|: the two are taken from each other, and what is
    // left has the sign of the remainder when that was the larger. Above a
    // half goes away from zero, a half does when the quotient is odd.
    : BigInt twice ( bigint_add . d rem . d rem )
    : b same == . num neg . den neg
    : BigInt past ? same ( bigint_sub twice den ) ( bigint_add twice den )
    : b up ? ( bigint_is_zero past ) & ! ( bigint_is_zero . d quot ) == 0 ( bigint_trailing_zero_bits . d quot ) == . past neg . num neg
    ? up { ^ ( bigint_add . d quot ( bigint_from_i ? same 1 -1 ) ) } {}
    ^ . d quot
}

// ── add / sub / mul / cmp ───────────────────────────────────────────

// (A coefficient is scaled up only when the scales differ: the other one is
// used where it is.)
@ dec_add Decimal a Decimal b → Decimal {
    : i up - . b scale . a scale
    ? > up 0 { ^ @ Decimal { ( bigint_add ( __dec_scaleup . a coeff up ) . b coeff ) . b scale } } {}
    ? < up 0 { ^ @ Decimal { ( bigint_add . a coeff ( __dec_scaleup . b coeff - 0 up ) ) . a scale } } {}
    ^ @ Decimal { ( bigint_add . a coeff . b coeff ) . a scale }
}

@ dec_sub Decimal a Decimal b → Decimal {
    : i up - . b scale . a scale
    ? > up 0 { ^ @ Decimal { ( bigint_sub ( __dec_scaleup . a coeff up ) . b coeff ) . b scale } } {}
    ? < up 0 { ^ @ Decimal { ( bigint_sub . a coeff ( __dec_scaleup . b coeff - 0 up ) ) . a scale } } {}
    ^ @ Decimal { ( bigint_sub . a coeff . b coeff ) . a scale }
}

@ dec_mul Decimal a Decimal b → Decimal {
    ^ @ Decimal { ( bigint_mul . a coeff . b coeff ) + . a scale . b scale }
}

@ dec_cmp Decimal a Decimal b → i {
    : i up - . b scale . a scale
    ? > up 0 { ^ ( bigint_cmp ( __dec_scaleup . a coeff up ) . b coeff ) } {}
    ? < up 0 { ^ ( bigint_cmp . a coeff ( __dec_scaleup . b coeff - 0 up ) ) } {}
    ^ ( bigint_cmp . a coeff . b coeff )
}

// ── rescale / round / normalize ─────────────────────────────────────

@ dec_rescale Decimal d i target → Decimal {
    : i drop - . d scale target
    ? <= drop 0 { ^ @ Decimal { ( __dec_scaleup . d coeff - 0 drop ) target } } {}
    // fewer digits: drop them with banker's rounding.
    ^ @ Decimal { ( __dec_round_div . d coeff ( bigint_pow10 drop ) ) target }
}

@ dec_round Decimal d i places → Decimal { ^ ( dec_rescale d places ) }

@ dec_normalize Decimal d → Decimal {
    ? ( bigint_is_zero . d coeff ) { ^ ( dec_zero ) } {}
    : ~ BigInt c ( bigint_clone . d coeff )
    : ~ i s . d scale
    // 10^k divides only what 2^k divides, so there are no more zeros to drop
    // than `c` has zero bits at its low end; how many there are is found by
    // its binary digits, from the top.
    : i bits ( bigint_trailing_zero_bits c )
    : i most ? < bits s bits s
    : ~ i step ? > most 0 << 1 - 63 ( nurl_clz most ) 0
    ~ > step 0 {
        ? <= step s {
            : BigDivRem p ( bigint_divrem c ( bigint_pow10 step ) )
            ? ( bigint_is_zero . p rem ) {
                = c . p quot
                = s - s step
            } {}
        } {}
        = step / step 2
    }
    ^ @ Decimal { c s }
}

// ── division (banker's rounding to `scale` places) ──────────────────

@ dec_div Decimal a Decimal b i scale → !Decimal DecErr {
    ? ( bigint_is_zero . b coeff ) { ^ @ !Decimal DecErr { F DecDivZero } } {}
    // result = a.coeff·10^(scale + b.scale − a.scale) / b.coeff
    : i up - + scale . b scale . a scale
    : BigInt q ? >= up 0 ( __dec_round_div ( __dec_scaleup . a coeff up ) . b coeff ) ( __dec_round_div . a coeff ( __dec_scaleup . b coeff - 0 up ) )
    ^ @ !Decimal DecErr { T @ Decimal { q scale } }
}

// ── string I/O ──────────────────────────────────────────────────────

@ dec_to_string Decimal d → String {
    : String signed ( bigint_to_string . d coeff )
    : i scale . d scale
    ? == scale 0 { ^ signed } {}
    : ( Slice u ) t ( string_bytes signed )
    : i n ( slice_len [u] t )
    : i start ? . . d coeff neg 1 0
    : i whole - - n start scale  // how many digits stand before the point
    : String out ( string_with_cap + n ? > whole 0 1 - 2 whole )
    ? > whole 0 {
        ( string_push_window out t 0 + start whole )
        ( string_push_char out 46 )  // '.'
        ( string_push_window out t + start whole scale )
        ^ out
    } {}
    // |value| < 1: "0." then the zeros down to the first digit
    ? == start 1 { ( string_push_char out 45 ) } {}
    ( string_push_str out `0.` )
    : ~ i z whole
    ~ < z 0 { ( string_push_char out 48 ) = z + z 1 }
    ( string_push_window out t start - n start )
    ^ out
}

@ dec_from_string s str → !Decimal ParseErr {
    : i n ( nurl_str_len str )
    ? == n 0 { ^ @ !Decimal ParseErr { F @ ParseErr { Empty } } } {}
    : ~ i pos 0
    : String digits ( string_with_cap + n 1 )  // sign + all coefficient digits
    : i c0 ( nurl_str_at str n 0 )
    ? | == c0 45 == c0 43 {
        ? == c0 45 { ( string_push_char digits 45 ) } {}
        = pos 1
    } {}
    : ~ i int_digits 0
    : ~ i frac_digits 0
    : ~ b seen_dot F
    : ~ b bad F
    ~ & < pos n ! bad {
        : i c ( nurl_str_at str n pos )
        ? & >= c 48 <= c 57 {
            ( string_push_char digits c )
            ? seen_dot { = frac_digits + frac_digits 1 } { = int_digits + int_digits 1 }
        } {
            ? & == c 46 ! seen_dot { = seen_dot T } { = bad T }
        }
        = pos + pos 1
    }
    ? bad { ^ @ !Decimal ParseErr { F @ ParseErr { BadFormat } } } {}
    ? == 0 + int_digits frac_digits { ^ @ !Decimal ParseErr { F @ ParseErr { Empty } } } {}
    : !BigInt ParseErr cr ( bigint_from_string ( string_data digits ) )
    ^ ?? cr {
        T coeff → @ !Decimal ParseErr { T @ Decimal { coeff frac_digits } }
        F e → @ !Decimal ParseErr { F e }
    }
}
