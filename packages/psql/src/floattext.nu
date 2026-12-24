// src/floattext.nu — float4 and float8 written as PostgreSQL writes them: the
// shortest digits that read back as the same number, `1e+15` from 15 digits
// before the point on (float4: 6), NaN, Infinity and -0.

$ `stdlib/core/string.nu`
$ `stdlib/std/bigint.nu`
$ `stdlib/std/floatbits.nu`

// digits * 10^exp; the last digit is not 0, unless it is all there is.
: PgDigits { i digits i exp }

@ __pg_digits i digits i exp → PgDigits {
    : ~ i d digits
    : ~ i e exp
    ~ & != d 0 == % d 10 0 { = d / d 10 = e + e 1 }
    ^ @ PgDigits { d e }
}

// The shortest digits of a finite double above 0, read off std's own text.
@ __pg_shortest f x → PgDigits {
    : String t ( string_with_cap 24 )
    ( string_push_float t x )
    : i n ( string_len t )
    : ~ i digits 0
    : ~ i exp 0
    : ~ b after F
    : ~ i k 0
    ~ & < k n != ( string_get t k ) 101 {
        : i c ( string_get t k )
        ? == c 46 { = after T } {
            = digits + * digits 10 - c 48
            ? after { = exp - exp 1 } {}
        }
        = k + k 1
    }
    ? < k n {
        : b down == ( string_get t + k 1 ) 45
        : ~ i e 0
        = k + k 2
        ~ < k n { = e + * e 10 - ( string_get t k ) 48 = k + k 1 }
        = exp ? down - exp e + exp e
    } {}
    ^ ( __pg_digits digits exp )
}

@ __pg_power i base i n → BigInt {
    : BigInt b ( bigint_from_i base )
    : ~ BigInt p ( bigint_from_i 1 )
    : ~ i k 0
    ~ < k n { = p ( bigint_mul p b ) = k + k 1 }
    ^ p
}

// The server's digits of a double above 0. They are std's, unless those lie
// exactly half way to the next double: a reader that keeps to the standard gets
// the right one of the two, and the server does not count on it. It takes some
// 17 digits at most to be so exact, and that is possible for whole numbers
// between 2^53 and 10^40 alone.
@ __pg_shortest8 f x → PgDigits {
    : PgDigits d ( __pg_shortest x )
    ? | | < . d exp 0 < x 9007199254740992.0 > x 1.0e40 { ^ d } {}
    : i bits ( f64_to_bits x )
    // Everything twice as large, so that half way is a whole number too.
    : BigInt half ( __pg_power 2 - >> bits 52 1075 )
    : BigInt exact ( bigint_mul ( bigint_from_i * 2 | & bits 4503599627370495 4503599627370496 ) half )
    ? ( __pg_inside d exact half ) { ^ d } {}
    : ~ i n + 1 ( __pg_count . d digits )
    ~ <= n 17 {
        : i drop - ( __pg_len10 exact ) n
        : BigInt unit ( bigint_mul ( __pg_power 10 drop ) ( bigint_from_i 2 ) )
        : i low ( __pg_small ( bigint_div exact unit ) )
        : ~ PgDigits near @ PgDigits { low drop }
        : BigInt twice ( bigint_mul ( bigint_rem exact unit ) ( bigint_from_i 2 ) )
        ? >= ( bigint_cmp twice unit ) 0 { = near @ PgDigits { + low 1 drop } } {}
        ? ( __pg_inside near exact half ) { ^ ( __pg_digits . near digits . near exp ) } {}
        = n + n 1
    }
    ^ d
}

// How many digits the number has that `twice` is the double of.
@ __pg_len10 BigInt twice → i { ^ ( string_len ( bigint_to_string ( bigint_div twice ( bigint_from_i 2 ) ) ) ) }

@ __pg_small BigInt n → i { ^ ?? ( string_to_int ( bigint_to_string n ) ) { T x → x F _ → 0 } }

// Is `d`, doubled, less than `half` away from `exact`?
@ __pg_inside PgDigits d BigInt exact BigInt half → b {
    : BigInt twice ( bigint_mul ( bigint_from_i * 2 . d digits ) ( __pg_power 10 . d exp ) )
    : BigInt off ? < ( bigint_cmp twice exact ) 0 ( bigint_sub exact twice ) ( bigint_sub twice exact )
    ^ < ( bigint_cmp off half ) 0
}

@ __pg_count i digits → i {
    : ~ i n 1
    : ~ i d / digits 10
    ~ > d 0 { = n + n 1 = d / d 10 }
    ^ n
}

@ __pg_reads_as i digits i exp i bits → b {
    : String t ( string_with_cap 24 )
    ( string_push_int t digits )
    ( string_push_char t 101 )
    ( string_push_int t exp )
    : f y ?? ( string_to_float t ) { T v → v F → { ^ F } }
    ? != ( f32_to_bits # f32 y ) bits { ^ F } {}
    // Half way to a neighbour is not near enough, as readers round it either
    // way; the server does not write such digits.
    : f x # f ( bits_to_f32 bits )
    : f above # f ( bits_to_f32 + bits 1 )
    : f under # f ( bits_to_f32 - bits 1 )
    ^ & != - y x - above y != - x y - y under
}

// The shortest digits that read back as this float4, above 0; of several, the
// nearest. The digits of the double it is are exact enough to round from.
@ __pg_shortest4 f x i bits → PgDigits {
    : PgDigits all ( __pg_shortest x )
    : i n ( __pg_count . all digits )
    : ~ i drop - n 1
    : ~ i pow 1
    : ~ i k 0
    ~ < k drop { = pow * pow 10 = k + k 1 }
    ~ > drop 0 {
        : i low / . all digits pow
        : i rest * 2 % . all digits pow
        : i exp + . all exp drop
        : b up | > rest pow & == rest pow == % low 2 1
        : i near ? up + low 1 low
        : i far ? up low + low 1
        ? ( __pg_reads_as near exp bits ) { ^ ( __pg_digits near exp ) } {}
        ? ( __pg_reads_as far exp bits ) { ^ ( __pg_digits far exp ) } {}
        = drop - drop 1
        = pow / pow 10
    }
    ^ all
}

@ __pg_zeros String out i n → v {
    : ~ i k 0
    ~ < k n { ( string_push_char out 48 ) = k + k 1 }
}

// `most`: from so many digits before the point on, with an exponent.
@ __pg_spell String out PgDigits d i most → v {
    : String t ( string_with_cap 24 )
    ( string_push_int t . d digits )
    : i n ( string_len t )
    : i e - + . d exp n 1
    : i before ? | < e -4 >= e most 1 + e 1
    ? < before 1 {
        ( string_push_str out `0.` )
        ( __pg_zeros out - 0 before )
        ( string_push_str out ( string_data t ) )
        ^
    } {}
    : ~ i k 0
    ~ < k ? > n before n before {
        ? == k before { ( string_push_char out 46 ) } {}
        ( string_push_char out ? < k n ( string_get t k ) 48 )
        = k + k 1
    }
    ? & >= e -4 < e most { ^ } {}
    ( string_push_str out ? < e 0 `e-` `e+` )
    : i size ? < e 0 - 0 e e
    ? < size 10 { ( string_push_char out 48 ) } {}
    ( string_push_int out size )
}

// NaN, the infinities, the sign and 0: T when that was all.
@ __pg_float_head String out f x → b {
    ? != x x { ( string_push_str out `NaN` ) ^ T } {}
    ? < ( f64_to_bits x ) 0 { ( string_push_char out 45 ) } {}
    ? | > x 1.7976931348623157e308 < x -1.7976931348623157e308 { ( string_push_str out `Infinity` ) ^ T } {}
    ? == x 0.0 { ( string_push_char out 48 ) ^ T } {}
    ^ F
}

@ pgw_float_text f x → String {
    : String out ( string_with_cap 24 )
    ? ( __pg_float_head out x ) { ^ out } {}
    ( __pg_spell out ( __pg_shortest8 ? < x 0.0 - 0.0 x x ) 15 )
    ^ out
}

@ _pgw_float4_text i bits → String {
    : String out ( string_with_cap 24 )
    : f x # f ( bits_to_f32 bits )
    ? ( __pg_float_head out x ) { ^ out } {}
    ( __pg_spell out ( __pg_shortest4 ? < x 0.0 - 0.0 x x & bits 2147483647 ) 6 )
    ^ out
}
