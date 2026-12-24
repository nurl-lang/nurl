// number.nu — Lua's numbers as text: reading numerals, and writing
// floats the way C's `%g`, `%e`, `%f` and `%a` do.

$ `stdlib/core/char.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`

: | Numeral { NoNum IntNum i FltNum f }

// The integer a float stands for, when it is one an i64 holds.
@ float_as_int f x → ?i {
    ? & >= x -9223372036854775808.0 < x 9223372036854775808.0 {
        : i n # i x
        ? == # f n x { ^ @ ?i { T n } } {}
    } {}
    ^ @ ?i { F }
}

// (std's `is_digit` and the like answer an `i`.)
@ ch_space i c → b { ^ != 0 ( is_space c ) }

@ ch_digit i c → b { ^ & >= c 48 <= c 57 }

@ ch_alpha i c → b { ^ != 0 ( is_alpha c ) }

@ push_hex String o i x i width b upper → v {
    : ( Slice u ) digits ( slice_of_str ? upper `0123456789ABCDEF` `0123456789abcdef` )
    : ~ i n width
    ~ & < n 16 != 0 >> # u64 x * 4 n { = n + n 1 }
    ~ > n 0 {
        = n - n 1
        ( string_push_char o ( slice_byte digits & 15 # i >> # u64 x * 4 n ) )
    }
}

// ── Reading ─────────────────────────────────────────────────────────

// A whole text as a numeral, spaces around it allowed.
@ parse_num ( Slice u ) b → Numeral {
    : ~ i p 0
    : ~ i e ( slice_len [u] b )
    ~ & < p e ( ch_space ( slice_byte b p ) ) { = p + p 1 }
    ~ & < p e ( ch_space ( slice_byte b - e 1 ) ) { = e - e 1 }
    ? >= p e { ^ @ Numeral { NoNum } } {}
    : i start p
    : ~ b neg F
    : i c0 ( slice_byte b p )
    ? | == c0 45 == c0 43 { = neg == c0 45 = p + p 1 } {}
    ? >= p e { ^ @ Numeral { NoNum } } {}
    ? & < + p 1 e & == ( slice_byte b p ) 48 == | ( slice_byte b + p 1 ) 32 120 {
        ^ ( __parse_hex b + p 2 e neg )
    } {}
    // Digits that may fit an integer.
    : ~ i n 0
    : ~ i k p
    : ~ b fits T
    ~ & < k e ( ch_digit ( slice_byte b k ) ) {
        : i d - ( slice_byte b k ) 48
        ? | > n 922337203685477580 & == n 922337203685477580 > d ? neg 8 7 { = fits F } {}
        = n + * n 10 d
        = k + k 1
    }
    ? & & fits == k e > k p { ^ @ Numeral { IntNum ? neg - 0 n n } } {}
    // A float: digits [. digits] [e [+-] digits].
    : ~ i digits - k p
    ? & < k e == ( slice_byte b k ) 46 {
        = k + k 1
        ~ & < k e ( ch_digit ( slice_byte b k ) ) { = k + k 1 = digits + digits 1 }
    } {}
    ? == digits 0 { ^ @ Numeral { NoNum } } {}
    ? & < k e == | ( slice_byte b k ) 32 101 {
        = k + k 1
        ? & < k e | == ( slice_byte b k ) 45 == ( slice_byte b k ) 43 { = k + k 1 } {}
        : i from k
        ~ & < k e ( ch_digit ( slice_byte b k ) ) { = k + k 1 }
        ? == k from { ^ @ Numeral { NoNum } } {}
    } {}
    ? < k e { ^ @ Numeral { NoNum } } {}
    ^ @ Numeral { FltNum ( slice_parse_float ( slice_window [u] b start - e start ) ) }
}

@ __parse_hex ( Slice u ) b i from i e b neg → Numeral {
    : ~ i k from
    : ~ i n 0
    // The float's significant digits, and the power of two they need.
    : ~ f m 0.0
    : ~ i sig 0
    : ~ i exp 0
    : ~ i digits 0
    : ~ b dot F
    : ~ b flt F
    ~ < k e {
        : i c ( slice_byte b k )
        : i d ( hex_val c )
        ? >= d 0 {
            = digits + digits 1
            = n + * n 16 d
            ? | > sig 0 > d 0 { = sig + sig 1 } {}
            ? <= sig 30 { = m + * m 16.0 # f d } { = exp + exp 4 }
            ? dot { = exp - exp 4 } {}
        } {
            ? & == c 46 ! dot { = dot T = flt T } { break }
        }
        = k + k 1
    }
    ? == digits 0 { ^ @ Numeral { NoNum } } {}
    ? & < k e == | ( slice_byte b k ) 32 112 {
        = flt T
        = k + k 1
        : ~ b eneg F
        ? & < k e | == ( slice_byte b k ) 45 == ( slice_byte b k ) 43 {
            = eneg == ( slice_byte b k ) 45
            = k + k 1
        } {}
        : i st k
        : ~ i x 0
        ~ & < k e ( ch_digit ( slice_byte b k ) ) {
            ? < x 100000 { = x + * x 10 - ( slice_byte b k ) 48 } {}
            = k + k 1
        }
        ? == k st { ^ @ Numeral { NoNum } } {}
        = exp ? eneg - exp x + exp x
    } {}
    ? < k e { ^ @ Numeral { NoNum } } {}
    ? ! flt { ^ @ Numeral { IntNum ? neg - 0 n n } } {}
    : f r ( scale2 m exp )
    ^ @ Numeral { FltNum ? neg - 0.0 r r }
}

// x * 2^n.
@ scale2 f x i n → f {
    : ~ f r x
    : ~ i k n
    ~ & > k 1000 != r 0.0 { = r * r ( bits_to_f64 << 2046 52 ) = k - k 1023 ? ( float_is_inf r ) { ^ r } {} }
    ~ & < k -1000 != r 0.0 { = r * r ( bits_to_f64 << 23 52 ) = k + k 1000 }
    ? == r 0.0 { ^ r } {}
    ^ * r ( bits_to_f64 << + k 1023 52 )
}

// ── Writing ─────────────────────────────────────────────────────────

// A positive finite float as its decimal digits: 0.d1d2d3… * 10^exp.
: Decimal {
    ( Vec u ) digits
    i exp
}

// Every digit, exact. The value is m * 2^e; limbs of 9 decimal digits,
// least significant first.
@ __exact f x → Decimal {
    : i bits ( f64_to_bits x )
    : i be & >> bits 52 2047
    : i frac & bits 0xFFFFFFFFFFFFF
    : ~ i m ? == be 0 frac | frac 0x10000000000000
    : ~ i e - ? == be 0 1 be 1075
    ~ & < e 0 == 0 & m 1 { = m >> m 1 = e + e 1 }
    : ( Vec i ) limbs ( vec_new [i] )
    ~ > m 0 { ( vec_push [i] limbs % m 1000000000 ) = m / m 1000000000 }
    // m * 2^e for e > 0; m * 5^-e / 10^-e otherwise.
    : i times ? > e 0 e - 0 e
    : i base ? > e 0 2 5
    : ~ i left times
    ~ > left 0 {
        : ~ i step ? > base 2 12 29
        ? > step left { = step left } {}
        : ~ i mul 1
        : ~ i k 0
        ~ < k step { = mul * mul base = k + k 1 }
        : ~ i carry 0
        = k 0
        ~ < k ( vec_len [i] limbs ) {
            : i v + * ( vec_at [i] limbs k ) mul carry
            ( vec_put [i] limbs k % v 1000000000 )
            = carry / v 1000000000
            = k + k 1
        }
        ? > carry 0 { ( vec_push [i] limbs carry ) } {}
        = left - left step
    }
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k - ( vec_len [i] limbs ) 1
    ~ >= k 0 {
        : ~ i p 100000000
        : ~ i v ( vec_at [i] limbs k )
        ~ > p 0 {
            : i d / v p
            ? | > d 0 > ( vec_len [u] out ) 0 { ( vec_push [u] out # u d ) } {}
            = v % v p
            = p / p 10
        }
        = k - k 1
    }
    : i exp ? > e 0 ( vec_len [u] out ) + ( vec_len [u] out ) e
    ^ @ Decimal { out exp }
}

// The shortest digits that read back as x.
@ __shortest f x → Decimal {
    : s t ( nurl_str_float x )
    : ( Slice u ) b ( slice_of_str t )
    : ( Vec u ) out ( vec_new [u] )
    : ~ i exp 0
    : ~ b dot F
    : ~ i k 0
    : i n ( slice_len [u] b )
    ~ < k n {
        : i c ( slice_byte b k )
        ? ( ch_digit c ) {
            ? | > c 48 > ( vec_len [u] out ) 0 {
                ( vec_push [u] out # u - c 48 )
                ? ! dot { = exp + exp 1 } {}
            } { ? dot { = exp - exp 1 } {} }
        } {
            ? == c 46 { = dot T } {
                : ~ i q + k 1
                : ~ b neg F
                ? | == ( slice_byte b q ) 45 == ( slice_byte b q ) 43 { = neg == ( slice_byte b q ) 45 = q + q 1 } {}
                : ~ i v 0
                ~ < q n { = v + * v 10 - ( slice_byte b q ) 48 = q + q 1 }
                = exp ? neg - exp v + exp v
                break
            }
        }
        = k + k 1
    }
    ^ @ Decimal { out exp }
}

@ __trim_zeros ( Vec u ) d → v {
    ~ & > ( vec_len [u] d ) 0 == 0 # i ( vec_at [u] d - ( vec_len [u] d ) 1 ) {
        ( vec_truncate [u] d - ( vec_len [u] d ) 1 )
    }
}

// Round to n digits (half to even, on the exact value).
@ __round_to inout Decimal d i n → v {
    : i len ( vec_len [u] . d digits )
    ? >= n len { ^ } {}
    ? < n 0 { ( vec_clear [u] . d digits ) ^ } {}
    : i c # i ( vec_at [u] . d digits n )
    : ~ b up > c 5
    ? == c 5 {
        : ~ b rest F
        : ~ i k + n 1
        ~ < k len { ? != 0 # i ( vec_at [u] . d digits k ) { = rest T } {} = k + k 1 }
        = up | rest & > n 0 == 1 & 1 # i ( vec_at [u] . d digits - n ? > n 0 1 0 )
    } {}
    ( vec_truncate [u] . d digits n )
    ? up {
        : ~ i k - n 1
        ~ & >= k 0 == 9 # i ( vec_at [u] . d digits k ) {
            ( vec_put [u] . d digits k # u 0 )
            = k - k 1
        }
        ? >= k 0 {
            ( vec_put [u] . d digits k # u + 1 # i ( vec_at [u] . d digits k ) )
        } {
            ( vec_insert [u] . d digits 0 # u 1 )
            ? > n 0 { ( vec_truncate [u] . d digits n ) } {}
            = . d exp + . d exp 1
        }
    } {}
}

@ __decimal f x i need → Decimal {
    ? == x 0.0 { ^ @ Decimal { ( vec_new [u] ) 1 } } {}
    // Up to 15 digits, rounding the shortest digits is rounding the value,
    // except when what is cut off is exactly a half. (Not where the numbers
    // are so small that they have fewer digits than that.)
    ? & & > need 0 <= need 15 | >= x 2.2250738585072014e-308 <= x -2.2250738585072014e-308 {
        : Decimal d ( __shortest x )
        : i len ( vec_len [u] . d digits )
        ? | <= len need ! & == len + need 1 == 5 # i ( vec_at [u] . d digits need ) { ^ d } {}
    } {}
    ^ ( __exact x )
}

@ __digit Decimal d i k → i {
    ? & >= k 0 < k ( vec_len [u] . d digits ) { ^ + 48 # i ( vec_at [u] . d digits k ) } {}
    ^ 48
}

@ __push_exp String o i e i least b upper → v {
    ( string_push_char o ? upper 69 101 )
    ( string_push_char o ? < e 0 45 43 )
    : i a ? < e 0 - 0 e e
    ? & < a 10 > least 1 { ( string_push_char o 48 ) } {}
    ( string_push_int o a )
}

@ __special String o f x b upper → b {
    ? ( float_is_nan x ) { ( string_push_str o ? upper `NAN` `nan` ) ^ T } {}
    ? ( float_is_inf x ) { ( string_push_str o ? upper `INF` `inf` ) ^ T } {}
    ^ F
}

// The digits of |x| as `%.{prec}f`. The sign is the caller's, here and
// below.
@ push_f String o f x i prec b alt → v {
    ? ( __special o x F ) { ^ } {}
    : ~ Decimal d ? == x 0.0 @ Decimal { ( vec_new [u] ) 0 } ( __exact x )
    ( __round_to d + . d exp prec )
    ? <= . d exp 0 { ( string_push_char o 48 ) } {}
    : ~ i k 0
    ~ < k . d exp { ( string_push_char o ( __digit d k ) ) = k + k 1 }
    ? | > prec 0 alt { ( string_push_char o 46 ) } {}
    = k 0
    ~ < k prec { ( string_push_char o ( __digit d + . d exp k ) ) = k + k 1 }
}

@ push_e String o f x i prec b alt b upper → v {
    ? ( __special o x upper ) { ^ } {}
    : ~ Decimal d ( __decimal x + prec 1 )
    ( __round_to d + prec 1 )
    ( string_push_char o ( __digit d 0 ) )
    ? | > prec 0 alt { ( string_push_char o 46 ) } {}
    : ~ i k 1
    ~ <= k prec { ( string_push_char o ( __digit d k ) ) = k + k 1 }
    ( __push_exp o - . d exp 1 2 upper )
}

@ push_g String o f x i prec0 b alt b upper → v {
    ? ( __special o x upper ) { ^ } {}
    : i prec ? == prec0 0 1 prec0
    : ~ Decimal d ( __decimal x prec )
    ( __round_to d prec )
    ( __trim_zeros . d digits )
    : i e - . d exp 1
    : i have ( vec_len [u] . d digits )
    ? & >= e -4 < e prec {
        // Fixed: prec - 1 - e places, no trailing zeros.
        ? < e 0 { ( string_push_char o 48 ) } {}
        : ~ i k 0
        ~ <= k e { ( string_push_char o ( __digit d k ) ) = k + k 1 }
        : ~ i places ? alt - - prec 1 e - have + e 1
        ? | > places 0 alt { ( string_push_char o 46 ) } {}
        = k 1
        ~ <= k places { ( string_push_char o ( __digit d + e k ) ) = k + k 1 }
    } {
        ( string_push_char o ( __digit d 0 ) )
        : i places ? alt - prec 1 - have 1
        ? | > places 0 alt { ( string_push_char o 46 ) } {}
        : ~ i k 1
        ~ <= k places { ( string_push_char o ( __digit d k ) ) = k + k 1 }
        ( __push_exp o e 2 upper )
    }
}

// `%a`; a negative prec writes the digits that are needed.
@ push_a String o f x i prec b alt b upper → v {
    ? ( __special o x upper ) { ^ } {}
    ( string_push_str o ? upper `0X` `0x` )
    : i bits ( f64_to_bits x )
    : i be & >> bits 52 2047
    : ~ i frac & bits 0xFFFFFFFFFFFFF
    : ~ i lead ? == be 0 0 1
    : ~ i exp ? == x 0.0 0 ? == be 0 -1022 - be 1023
    ? & >= prec 0 < prec 13 {
        : i cut * 4 - 13 prec
        : i whole | frac << lead 52
        : i low & whole - << 1 cut 1
        : i half << 1 - cut 1
        : ~ i r >> whole cut
        ? | > low half & == low half == 1 & r 1 { = r + r 1 } {}
        = r << r cut
        = lead >> r 52
        = frac & r 0xFFFFFFFFFFFFF
    } {}
    ( string_push_char o + 48 lead )
    : ~ i places prec
    ? < prec 0 {
        = places 13
        : ~ i t frac
        ~ & > places 0 == 0 & t 15 { = t >> t 4 = places - places 1 }
    } {}
    ? | > places 0 alt { ( string_push_char o 46 ) } {}
    : ( Slice u ) digits ( slice_of_str ? upper `0123456789ABCDEF` `0123456789abcdef` )
    : ~ i k 0
    ~ < k places {
        : i d ? < k 13 & 15 >> frac * 4 - 12 k 0
        ( string_push_char o ( slice_byte digits d ) )
        = k + k 1
    }
    ( string_push_char o ? upper 80 112 )
    ( string_push_char o ? < exp 0 45 43 )
    ( string_push_int o ? < exp 0 - 0 exp exp )
}

@ is_neg f x → b { ^ < ( f64_to_bits x ) 0 }

// `tostring` of a float: `%.14g`, with `.0` when it would read as an
// integer.
@ num_text f x → String {
    : String o ( string_new )
    ? ( is_neg x ) { ( string_push_char o 45 ) } {}
    ( push_g o ( float_abs x ) 14 F F )
    : ( Slice u ) b ( string_bytes o )
    : ~ i k 0
    : ~ b plain T
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? ! | ( ch_digit c ) == c 45 { = plain F } {}
        = k + k 1
    }
    ? plain { ( string_push_str o `.0` ) } {}
    ^ o
}
