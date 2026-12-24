// packages/psql/src/text.nu — the server's text forms, read and written: numbers,
// bytes, dates and times.

$ `frame.nu`
$ `err.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `floattext.nu`
$ `stdlib/std/arc.nu`

// ── text forms ────────────────────────────────────────────────────
// A whole view that is a decimal integer (an optional sign, digits) of 64
// bits. F for any other, one that does not fit included.
@ pgw_parse_int ( Slice u ) b → ?i {
    : i n ( slice_len [u] b )
    : ~ i k 0
    ? & > n 0 | == ( slice_byte b 0 ) 45 == ( slice_byte b 0 ) 43 { = k 1 } {}
    ? >= k n { ^ @ ?i { F 0 } } {}
    : b neg == ( slice_byte b 0 ) 45
    // Summed below zero, where the range is one longer. The last digit -(2^63)
    // / 10 leaves room for is 8 below zero, and 7 above it.
    : i last ? neg 8 7
    : ~ i x 0
    : ~ i j k
    ~ < j n {
        : i d - ( slice_byte b j ) 48
        ? | < d 0 > d 9 { ^ @ ?i { F 0 } } {}
        ? | < x -922337203685477580 & == x -922337203685477580 > d last { ^ @ ?i { F 0 } } {}
        = x - * x 10 d
        = j + j 1
    }
    ^ @ ?i { T ? neg x - 0 x }
}

// How many decimal digits stand at `k`.
@ __pgw_digit_run ( Slice u ) b i k → i {
    : i n ( slice_len [u] b )
    : ~ i j k
    ~ & < j n & >= ( slice_byte b j ) 48 <= ( slice_byte b j ) 57 { = j + j 1 }
    ^ - j k
}

// A whole view that is a number: a sign, digits with an optional point, an
// exponent; or NaN, Infinity, -Infinity as PostgreSQL spells them. F for
// any other, and for a number too large for a double.
@ pgw_parse_float ( Slice u ) b → ?f {
    : i n ( slice_len [u] b )
    : ~ i k 0
    ? & > n 0 | == ( slice_byte b 0 ) 45 == ( slice_byte b 0 ) 43 { = k 1 } {}
    : ( Slice u ) rest ( slice_window [u] b k - n k )
    ? | ( slice_bytes_eq rest ( slice_of_str `Infinity` ) ) & == k 0 ( slice_bytes_eq rest ( slice_of_str `NaN` ) ) { ^ @ ?f { T ( slice_parse_float b ) } } {}
    : i whole ( __pgw_digit_run b k )
    = k + k whole
    : ~ i part 0
    ? & < k n == ( slice_byte b k ) 46 {
        = part ( __pgw_digit_run b + k 1 )
        = k + + k 1 part
    } {}
    ? == + whole part 0 { ^ @ ?f { F 0.0 } } {}
    ? & < k n | == ( slice_byte b k ) 101 == ( slice_byte b k ) 69 {
        = k + k 1
        ? & < k n | == ( slice_byte b k ) 45 == ( slice_byte b k ) 43 { = k + k 1 } {}
        : i e ( __pgw_digit_run b k )
        ? == e 0 { ^ @ ?f { F 0.0 } } {}
        = k + k e
    } {}
    ? < k n { ^ @ ?f { F 0.0 } } {}
    : f x ( slice_parse_float b )
    ? | > x 1.7976931348623157e308 < x -1.7976931348623157e308 { ^ @ ?f { F 0.0 } } {}
    ^ @ ?f { T x }
}

// Bytes from hex digits: a bytea as `\\x…`, or a uuid with its dashes.
@ pgw_parse_hex ( Slice u ) b b uuid → ?( Vec u ) {
    : i n ( slice_len [u] b )
    ? & ! uuid | < n 2 | != ( slice_byte b 0 ) 92 != ( slice_byte b 1 ) 120 { ^ @ ?( Vec u ) { F } } {}
    ? & uuid != n 36 { ^ @ ?( Vec u ) { F } } {}
    : ( Vec u ) out ( vec_with_cap [u] / n 2 )
    : ~ i k ? uuid 0 2
    ~ < k n {
        ? & uuid | | == k 8 == k 13 | == k 18 == k 23 {
            ? != ( slice_byte b k ) 45 { ^ @ ?( Vec u ) { F } } {}
            = k + k 1
        } {}
        ? >= + k 1 n { ^ @ ?( Vec u ) { F } } {}
        : i hi ( __pgw_unhex ( slice_byte b k ) )
        : i lo ( __pgw_unhex ( slice_byte b + k 1 ) )
        ? | < hi 0 < lo 0 { ^ @ ?( Vec u ) { F } } {}
        ( vec_push [u] out # u | << hi 4 lo )
        = k + k 2
    }
    ^ @ ?( Vec u ) { T out }
}

// `x` in `n` digits or more (zero-padded).
@ __pgw_push_digits String out i x i n → v {
    : ~ i d 1
    : ~ i k 1
    ~ | < k n >= / x d 10 { = d * d 10 = k + k 1 }
    : ~ i v x
    ~ > d 0 {
        ( string_push_char out + 48 / v d )
        = v % v d
        = d / d 10
    }
}

// The civil date of `days` since 2000-01-01 (H. Hinnant's algorithm,
// proleptic Gregorian): year, month, day.
: PgCivil { i y i m i d }

@ pgw_civil i days → PgCivil {
    : i z + days + PG_EPOCH_DAYS 719468
    : i era / ? >= z 0 z - z 146096 146097
    : i doe - z * era 146097
    : i yoe / - - + doe / doe 36524 / doe 1460 / doe 146096 365
    : i doy - doe - + * 365 yoe / yoe 4 / yoe 100
    : i mp / + * 5 doy 2 153
    : i d + - doy / + * 153 mp 2 5 1
    : i m ? < mp 10 + mp 3 - mp 9
    : i y + + yoe * era 400 ? <= m 2 1 0
    ^ @ PgCivil { y m d }
}

// Days since 2000-01-01 of a civil date.
@ pgw_days_from_civil i y0 i m i d → i {
    : i y - y0 ? <= m 2 1 0
    : i era / ? >= y 0 y - y 399 400
    : i yoe - y * era 400
    : i mp ? > m 2 - m 3 + m 9
    : i doy - + / + * 153 mp 2 5 d 1
    : i doe - + + * yoe 365 / yoe 4 doy / yoe 100
    ^ - - + * era 146097 doe 719468 PG_EPOCH_DAYS
}

// YYYY-MM-DD (a year before 1 as PostgreSQL writes it: `… BC`).
@ pgw_push_date String out i pgdays → v {
    : PgCivil c ( pgw_civil pgdays )
    : b bc <= . c y 0
    ( __pgw_push_digits out ? bc - 1 . c y . c y 4 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c m 2 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c d 2 )
    ? bc { ( string_push_str out ` BC` ) } {}
}

// HH:MM:SS[.ffffff] (trailing zeros of the fraction dropped).
@ pgw_push_time String out i us0 → v {
    : i us % us0 86400000000
    : i secs / us 1000000
    : i frac % us 1000000
    ( __pgw_push_digits out / secs 3600 2 )
    ( string_push_char out 58 )
    ( __pgw_push_digits out % / secs 60 60 2 )
    ( string_push_char out 58 )
    ( __pgw_push_digits out % secs 60 2 )
    ? > frac 0 {
        ( string_push_char out 46 )
        : ~ i f frac
        : ~ i w 6
        ~ == % f 10 0 { = f / f 10 = w - w 1 }
        ( __pgw_push_digits out f w )
    } {}
}

// A timestamp, `us` since 2000-01-01: date and time, `+00` for a
// timestamptz; ±infinity as PostgreSQL writes them.
@ pgw_push_timestamp String out i us b tz → v {
    ? == us 9223372036854775807 { ( string_push_str out `infinity` ) ^ } {}
    ? == us - -9223372036854775807 1 { ( string_push_str out `-infinity` ) ^ } {}
    : i days ( pgw_floor_div us 86400000000 )
    ( _pgw_push_moment out days - us * days 86400000000 tz )
}

// The day (since 2000-01-01), and the time of it in microseconds.
@ _pgw_push_moment String out i days i rest b tz → v {
    : PgCivil c ( pgw_civil days )
    : b bc <= . c y 0
    ( __pgw_push_digits out ? bc - 1 . c y . c y 4 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c m 2 )
    ( string_push_char out 45 )
    ( __pgw_push_digits out . c d 2 )
    ( string_push_char out 32 )
    ( pgw_push_time out rest )
    ? tz { ( string_push_str out `+00` ) } {}
    ? bc { ( string_push_str out ` BC` ) } {}
}

// `n` decimal digits at `k`, or -1.
@ __pgw_digits_at ( Slice u ) b i k i n → i {
    ? > + k n ( slice_len [u] b ) { ^ -1 } {}
    : ~ i v 0
    : ~ i j 0
    ~ < j n {
        : i ch ( slice_byte b + k j )
        ? | < ch 48 > ch 57 { ^ -1 } {}
        = v + * v 10 - ch 48
        = j + j 1
    }
    ^ v
}

// `:NN` at `k` with NN below 60: NN, or -1.
@ __pgw_sixty ( Slice u ) b i k → i {
    ? | >= k ( slice_len [u] b ) != ( slice_byte b k ) 58 { ^ -1 } {}
    : i v ( __pgw_digits_at b + k 1 2 )
    ^ ? > v 59 -1 v
}

// YYYY-MM-DD[ BC] → days since 1970, for all the days PostgreSQL has: more than
// 64 bits of microseconds hold. F for `infinity`.
@ pgw_parse_date ( Slice u ) b → ?i {
    : ~ i n ( slice_len [u] b )
    : b bc & > n 3 ( slice_bytes_eq ( slice_window [u] b - n 3 3 ) ( slice_of_str ` BC` ) )
    ? bc { = n - n 3 } {}
    : i yd ( __pgw_digit_run b 0 )
    ? | < yd 4 | > yd 7 != n + yd 6 { ^ @ ?i { F 0 } } {}
    : i yr ( __pgw_digits_at b 0 yd )
    : i mo ( __pgw_digits_at b + yd 1 2 )
    : i d ( __pgw_digits_at b + yd 4 2 )
    ? | | != ( slice_byte b yd ) 45 != ( slice_byte b + yd 3 ) 45 | < yr 1 | < mo 1 < d 1 { ^ @ ?i { F 0 } } {}
    : i y ? bc - 1 yr yr
    : i days ( pgw_days_from_civil y mo d )
    : PgCivil back ( pgw_civil days )
    ? | != . back y y | != . back m mo != . back d d { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T + days PG_EPOCH_DAYS }
}

// YYYY-MM-DD[( |T)HH:MM[:SS[.ffffff]][Z|±HH[:MM[:SS]]]][ BC], the server's
// ISO style, → µs since 1970 UTC. All of the view has to be the time: F for
// anything else, `infinity` and a time past 64 bits included.
@ pgw_parse_timestamp ( Slice u ) b → ?i {
    : ?i bad @ ?i { F 0 }
    : ~ i n ( slice_len [u] b )
    : b bc & > n 3 ( slice_bytes_eq ( slice_window [u] b - n 3 3 ) ( slice_of_str ` BC` ) )
    ? bc { = n - n 3 } {}
    : i yd ( __pgw_digit_run b 0 )
    ? | < yd 4 | > yd 6 < n + yd 6 { ^ bad } {}
    : i yr ( __pgw_digits_at b 0 yd )
    : i mo ( __pgw_digits_at b + yd 1 2 )
    : i d ( __pgw_digits_at b + yd 4 2 )
    ? | != ( slice_byte b yd ) 45 != ( slice_byte b + yd 3 ) 45 { ^ bad } {}
    ? | < yr 1 | < mo 1 < d 1 { ^ bad } {}
    : i y ? bc - 1 yr yr
    : i pgdays ( pgw_days_from_civil y mo d )
    // A day that is not in the calendar comes back as another one.
    : PgCivil back ( pgw_civil pgdays )
    ? | != . back y y | != . back m mo != . back d d { ^ bad } {}
    : i days + pgdays PG_EPOCH_DAYS
    // (The first day has no midnight in 64 bits, but a part of it is there.)
    ? | < days - -1 PGW_MAX_DAYS > days PGW_MAX_DAYS { ^ bad } {}
    // A midnight, UTC, and what comes on top: before 1970 the midnight is the
    // one after the day.
    : i day * ? < days 0 + days 1 days 86400000000
    : ~ i us ? < days 0 -86400000000 0
    : ~ i k + yd 6
    ? == k n { ^ ( __pgw_sum day us ) } {}
    ? & != ( slice_byte b k ) 32 != ( slice_byte b k ) 84 { ^ bad } {}
    : i hh ( __pgw_digits_at b + k 1 2 )
    : i mi ( __pgw_sixty b + k 3 )
    ? | | < hh 0 > hh 23 < mi 0 { ^ bad } {}
    = us + us * + * hh 60 mi 60000000
    = k + k 6
    ? & < k n == ( slice_byte b k ) 58 {
        : i ss ( __pgw_sixty b k )
        ? < ss 0 { ^ bad } {}
        = us + us * ss 1000000
        = k + k 3
        ? & < k n == ( slice_byte b k ) 46 {
            : i fd ( __pgw_digit_run b + k 1 )
            ? | == fd 0 > fd 6 { ^ bad } {}
            : ~ i frac ( __pgw_digits_at b + k 1 fd )
            : ~ i w fd
            ~ < w 6 { = frac * frac 10 = w + w 1 }
            = us + us frac
            = k + + k 1 fd
        } {}
    } {}
    ? < k n {
        : i sg ( slice_byte b k )
        ? == sg 90 { = k + k 1 } {
            ? & != sg 43 != sg 45 { ^ bad } {}
            : i oh ( __pgw_digits_at b + k 1 2 )
            // (The server's own bound is 15:59:59.)
            ? | < oh 0 > oh 15 { ^ bad } {}
            = k + k 3
            : ~ i shift * oh 3600
            ? & < k n == ( slice_byte b k ) 58 {
                : i om ( __pgw_sixty b k )
                ? < om 0 { ^ bad } {}
                = shift + shift * om 60
                = k + k 3
                ? & < k n == ( slice_byte b k ) 58 {
                    : i os ( __pgw_sixty b k )
                    ? < os 0 { ^ bad } {}
                    = shift + shift os
                    = k + k 3
                } {}
            } {}
            = us ? == sg 43 - us * shift 1000000 + us * shift 1000000
        }
    } {}
    ? != k n { ^ bad } {}
    ^ ( __pgw_sum day us )
}

// The two together, if 64 bits hold them.
@ __pgw_sum i a i b → ?i {
    ? | & > b 0 > a - 9223372036854775807 b & < b 0 < a - - -9223372036854775807 1 b { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T + a b }
}

@ __pgw_hex i nib → i { ^ ? < nib 10 + 48 nib + 87 nib }

@ __pgw_unhex i ch → i {
    ? & >= ch 48 <= ch 57 { ^ - ch 48 } {}
    ? & >= ch 97 <= ch 102 { ^ - ch 87 } {}
    ? & >= ch 65 <= ch 70 { ^ - ch 55 } {}
    ^ -1
}

// A binary cell of type `oid` in PostgreSQL's text form.
@ pgw_render i oid ( Slice u ) b → String {
    : i n ( slice_len [u] b )
    : String out ( string_with_cap 32 )
    ? & == oid PG_BOOL == n 1 { ( string_push_str out ? != 0 ( slice_byte b 0 ) `t` `f` ) ^ out } {}
    ? & == oid PG_INT2 == n 2 { ( string_push_int out ( pgw_i16 b 0 ) ) ^ out } {}
    ? & == oid PG_INT4 == n 4 { ( string_push_int out ( pgw_i32 b 0 ) ) ^ out } {}
    ? & == oid PG_OID == n 4 { ( string_push_int out ( pgw_u32 b 0 ) ) ^ out } {}
    ? & == oid PG_INT8 == n 8 { ( string_push_int out ( pgw_i64 b 0 ) ) ^ out } {}
    ? & == oid PG_FLOAT8 == n 8 { ^ ( pgw_float_text ( bits_to_f64 ( pgw_i64 b 0 ) ) ) } {}
    ? & == oid PG_FLOAT4 == n 4 { ^ ( _pgw_float4_text ( pgw_u32 b 0 ) ) } {}
    ? & == oid PG_DATE == n 4 {
        : i d ( pgw_i32 b 0 )
        ? == d 2147483647 { ( string_push_str out `infinity` ) ^ out } {}
        ? == d -2147483648 { ( string_push_str out `-infinity` ) ^ out } {}
        ( pgw_push_date out d ) ^ out
    } {}
    ? & == oid PG_TIMESTAMP == n 8 { ( pgw_push_timestamp out ( pgw_i64 b 0 ) F ) ^ out } {}
    ? & == oid PG_TIMESTAMPTZ == n 8 { ( pgw_push_timestamp out ( pgw_i64 b 0 ) T ) ^ out } {}
    ? & == oid PG_TIME == n 8 { ( pgw_push_time out ( pgw_i64 b 0 ) ) ^ out } {}
    ? & == oid PG_UUID == n 16 {
        : ~ i k 0
        ~ < k 16 {
            ? | | | == k 4 == k 6 == k 8 == k 10 { ( string_push_char out 45 ) } {}
            : i x ( slice_byte b k )
            ( string_push_char out ( __pgw_hex >> x 4 ) )
            ( string_push_char out ( __pgw_hex & x 15 ) )
            = k + k 1
        }
        ^ out
    } {}
    ? == oid PG_BYTEA {
        ( string_push_str out `\\x` )
        : ~ i k 0
        ~ < k n {
            : i x ( slice_byte b k )
            ( string_push_char out ( __pgw_hex >> x 4 ) )
            ( string_push_char out ( __pgw_hex & x 15 ) )
            = k + k 1
        }
        ^ out
    } {}
    // (A type this codec requests in text never comes binary; its bytes as they are.)
    ? > n 0 { ( string_push_window out b 0 n ) } {}
    ^ out
}

// The result format to ask for a column of type `oid`: binary for the
// fixed-width types decoded here, text for the rest.
@ pgw_result_fmt i oid → i {
    ? | | | == oid PG_INT2 == oid PG_INT4 == oid PG_INT8 == oid PG_OID { ^ 1 } {}
    ? | | | == oid PG_FLOAT4 == oid PG_FLOAT8 == oid PG_BOOL == oid PG_UUID { ^ 1 } {}
    ? | | | | == oid PG_DATE == oid PG_TIME == oid PG_TIMESTAMP == oid PG_TIMESTAMPTZ == oid PG_BYTEA { ^ 1 } {}
    ^ 0
}

// Days (since 1970) holding the instant `us` (µs since 1970): floor.
@ pgw_floor_div i a i b → i {
    : i q / a b
    ^ ? & != * q b a < a 0 - q 1 q
}
