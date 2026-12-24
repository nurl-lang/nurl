// packages/psql/src/types.nu — numeric, interval and arrays.
//
//   ?? \ ( pg_get_dec row 0 ) { T price → … F → … }          a std/decimal.nu Decimal, exact
//   ?? \ ( pg_get_interval row 1 ) { T v → … . v months …  F → … }
//   ?? \ ( pg_get_array row 2 ) { T tags → {
//       : PgRow e ( pg_elems tags )
//       … \ ( pg_get_s e k ) …                                 each as a column of a row
//   } F → … }
//
//   : ( Vec PgVal ) ids ( vec_new [PgVal] )
//   ( vec_push [PgVal] ids ( pg_i 1 ) )
//   ( pg_query db `SELECT … WHERE id = ANY($1) AND price < $2`
//       [ PgVal | ( pg_array ids ) ( pg_dec limit ) ] )
//
// These travel as text, which PostgreSQL writes and reads without loss. A json
// or jsonb cell is a text, too: pg_get_s, or pg_get_view for its bytes in
// place, and pg_s to send one.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/decimal.nu`
$ `err.nu`
$ `pgwire.nu`
$ `row.nu`

// ── numeric ───────────────────────────────────────────────────────
@ pg_dec Decimal d → PgVal { ^ @ PgVal { PgText ( dec_to_string d ) } }

// A numeric or an integer, exactly. NaN, an infinity and a double are errors:
// none of them is a decimal number of so many digits.
@ pg_get_dec PgRow w i col → !?Decimal PgError {
    ? \ ( pg_is_null w col ) { ^ @ !?Decimal PgError { T @ ?Decimal { F } } } {}
    ? == ( _pg_cell_fmt w col ) 1 {
        ?? ( pg_get_i w col ) {
            T o → { ?? o { T x → { ^ @ !?Decimal PgError { T @ ?Decimal { T ( dec_from_i x ) } } } F → {} } }
            F _ → {}
        }
    } {
        : ( Slice u ) b ( _pg_cell w col )
        : i oid ( _pg_cell_oid w col )
        ? & & != oid PG_FLOAT8 != oid PG_FLOAT4 ( __pg_plain_number b ) {
            : String t ( string_with_cap ( slice_len [u] b ) )
            ( string_push_window t b 0 ( slice_len [u] b ) )
            ?? ( dec_from_string ( string_data t ) ) { T d → { ^ @ !?Decimal PgError { T @ ?Decimal { T d } } } F _ → {} }
        } {}
    }
    ^ @ !?Decimal PgError { F ( _pg_not w col `a decimal number` ) }
}

// -?digits[.digits], as the server writes a numeric.
@ __pg_plain_number ( Slice u ) b → b {
    : i n ( slice_len [u] b )
    : ~ i k ? & > n 0 == ( slice_byte b 0 ) 45 1 0
    : ~ i digits 0
    : ~ i dots 0
    ~ < k n {
        : i c ( slice_byte b k )
        ? & >= c 48 <= c 57 { = digits + digits 1 } {
            ? | != c 46 | == digits 0 == k - n 1 { ^ F } {}
            = dots + dots 1
        }
        = k + k 1
    }
    ^ & > digits 0 <= dots 1
}

// ── interval ──────────────────────────────────────────────────────
// PostgreSQL keeps the three apart: a month has no fixed number of days, nor a
// day of hours.
: PgInterval {
    i months
    i days
    i us
}

@ pg_interval PgInterval v → PgVal {
    // A sign on each part: without one, a session with intervalstyle
    // sql_standard has a leading minus count for them all.
    : String t ( string_with_cap 48 )
    ( __pg_push_signed t . v months )
    ( string_push_str t ` mons ` )
    ( __pg_push_signed t . v days )
    ( string_push_str t ` days ` )
    : i s / . v us 1000000
    : i f % . v us 1000000
    ( string_push_char t ? < . v us 0 45 43 )
    ( string_push_int t ? < s 0 - 0 s s )
    ( string_push_char t 46 )
    : String frac ( string_from ( nurl_str_int + 1000000 ? < f 0 - 0 f f ) )
    ( string_push_window t ( string_bytes frac ) 1 6 )
    ( string_push_str t ` secs` )
    ^ @ PgVal { PgText t }
}

@ __pg_push_signed String t i x → v {
    ? >= x 0 { ( string_push_char t 43 ) } {}
    ( string_push_int t x )
}

// An interval as the server writes it with intervalstyle postgres, which is
// its default: `1 year 2 mons -3 days +04:05:06.789`. In another style the
// text is an error here, not a guess; so is an infinite one (pg_infinity).
@ pg_get_interval PgRow w i col → !?PgInterval PgError {
    ? \ ( pg_is_null w col ) { ^ @ !?PgInterval PgError { T @ ?PgInterval { F } } } {}
    ? == ( _pg_cell_fmt w col ) 0 {
        ?? ( pgw_parse_interval ( _pg_cell w col ) ) { T v → { ^ @ !?PgInterval PgError { T @ ?PgInterval { T v } } } F → {} }
    } {}
    ^ @ !?PgInterval PgError { F ( _pg_not w col `an interval in the style postgres` ) }
}

@ pgw_parse_interval ( Slice u ) b → ?PgInterval {
    : i n ( slice_len [u] b )
    : ~ i months 0
    : ~ i days 0
    : ~ i us 0
    // The parts come in this order, each once at most: 1 years, 2 months,
    // 3 days, 4 the time.
    : ~ i last 0
    : ~ i k 0
    ? == n 0 { ^ @ ?PgInterval { F } } {}
    ~ < k n {
        ? > last 0 { ? != ( slice_byte b k ) 32 { ^ @ ?PgInterval { F } } {} = k + k 1 } {}
        : b neg & < k n == ( slice_byte b k ) 45
        ? & < k n | neg == ( slice_byte b k ) 43 { = k + k 1 } {}
        : i from k
        : ~ i x 0
        ~ & & < k n < - k from 12 & >= ( slice_byte b k ) 48 <= ( slice_byte b k ) 57 { = x + * x 10 - ( slice_byte b k ) 48 = k + k 1 }
        ? | == k from >= k n { ^ @ ?PgInterval { F } } {}
        ? == ( slice_byte b k ) 58 {
            ? >= last 4 { ^ @ ?PgInterval { F } } {}
            = last 4
            : i m ( __pg_two b + k 1 )
            : i s ( __pg_two b + k 4 )
            ? | | < m 0 < s 0 | | > m 59 > s 59 | > x 2562047788 != ( _pg_byte b + k 3 ) 58 { ^ @ ?PgInterval { F } } {}
            = k + k 6
            : ~ i f 0
            ? == ( _pg_byte b k ) 46 {
                = k + k 1
                : ~ i place 100000
                : i first k
                ~ & < k n & >= ( slice_byte b k ) 48 <= ( slice_byte b k ) 57 {
                    ? == place 0 { ^ @ ?PgInterval { F } } {}
                    = f + f * place - ( slice_byte b k ) 48
                    = place / place 10
                    = k + k 1
                }
                ? == k first { ^ @ ?PgInterval { F } } {}
            } {}
            // Counted below zero, where there is room for one more.
            : i whole - 0 + * + * x 60 m 60 s
            ? | < whole -9223372036854 & == whole -9223372036854 > f ? neg 775808 775807 { ^ @ ?PgInterval { F } } {}
            : i low - * whole 1000000 f
            = us ? neg low - 0 low
        } {
            ? != ( slice_byte b k ) 32 { ^ @ ?PgInterval { F } } {}
            = k + k 1
            : i word k
            ~ & < k n != ( slice_byte b k ) 32 { = k + k 1 }
            : ( Slice u ) unit ( slice_window [u] b word - k word )
            : i v ? neg - 0 x x
            : i part ? ( __pg_unit unit `year` ) 1 ? ( __pg_unit unit `mon` ) 2 ? ( __pg_unit unit `day` ) 3 0
            ? | == part 0 <= part last { ^ @ ?PgInterval { F } } {}
            = last part
            ? == part 1 { = months * v 12 } {}
            ? == part 2 { = months + months v } {}
            ? == part 3 { = days v } {}
        }
    }
    ^ @ ?PgInterval { T @ PgInterval { months days us } }
}

@ __pg_unit ( Slice u ) t s name → b {
    : i n ( nurl_str_len name )
    : i have ( slice_len [u] t )
    ? | < have n > have + n 1 { ^ F } {}
    ? & > have n != ( slice_byte t n ) 115 { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] t 0 n ) ( slice_of_str name ) )
}

// The byte at `k`, 0 past the end.
@ _pg_byte ( Slice u ) b i k → i { ^ ? < k ( slice_len [u] b ) ( slice_byte b k ) 0 }

@ __pg_two ( Slice u ) b i k → i {
    : i a - ( _pg_byte b k ) 48
    : i z - ( _pg_byte b + k 1 ) 48
    ? | | < a 0 > a 9 | < z 0 > z 9 { ^ -1 } {}
    ^ + * a 10 z
}

// ── infinity ──────────────────────────────────────────────────────
// 1 for `infinity`, -1 for `-infinity`, 0 for any other value and for NULL: of
// a date, a timestamp, an interval, a numeric or a float. pg_get_ts and its
// kin give an error for these, as no number of days or microseconds is one.
// To send one: ( pg_s `infinity` ).
@ pg_infinity PgRow w i col → !i PgError {
    ? \ ( pg_is_null w col ) { ^ @ !i PgError { T 0 } } {}
    : i oid ( _pg_cell_oid w col )
    ? ! | | | == oid PG_DATE == oid PG_TIMESTAMP | == oid PG_TIMESTAMPTZ == oid PG_INTERVAL | | == oid PG_NUMERIC == oid PG_FLOAT4 == oid PG_FLOAT8 {
        ^ @ !i PgError { F ( _pg_not w col `a type that has an infinity` ) }
    } {}
    : ( Slice u ) b ( _pg_cell w col )
    ? == ( _pg_cell_fmt w col ) 1 {
        ? != ( slice_len [u] b ) ? | == oid PG_DATE == oid PG_FLOAT4 4 8 { ^ @ !i PgError { F ( _pg_not w col `as long as its type is` ) } } {}
        ? == oid PG_DATE {
            : i d ( pgw_i32 b 0 )
            ^ @ !i PgError { T ? == d 2147483647 1 ? == d -2147483648 -1 0 }
        } {}
        ? | == oid PG_TIMESTAMP == oid PG_TIMESTAMPTZ {
            : i us ( pgw_i64 b 0 )
            ^ @ !i PgError { T ? == us 9223372036854775807 1 ? == us - -9223372036854775807 1 -1 0 }
        } {}
        // 0x7f800000 and 0x7ff0000000000000, the sign apart.
        ? == oid PG_FLOAT4 {
            : i bits ( pgw_u32 b 0 )
            ^ @ !i PgError { T ? == bits 2139095040 1 ? == bits 4286578688 -1 0 }
        } {}
        : i bits ( pgw_i64 b 0 )
        ^ @ !i PgError { T ? == bits 9218868437227405312 1 ? == bits -4503599627370496 -1 0 }
    } {}
    ? | ( slice_bytes_eq b ( slice_of_str `infinity` ) ) ( slice_bytes_eq b ( slice_of_str `Infinity` ) ) { ^ @ !i PgError { T 1 } } {}
    ? | ( slice_bytes_eq b ( slice_of_str `-infinity` ) ) ( slice_bytes_eq b ( slice_of_str `-Infinity` ) ) { ^ @ !i PgError { T -1 } } {}
    ^ @ !i PgError { T 0 }
}

// ── arrays ────────────────────────────────────────────────────────
// An array of any depth: its elements one after another, the last dimension
// the fastest, as in memory. Where PostgreSQL's own subscripts begin is not
// kept; here they are counted from 0.
: PgArray {
    ( Vec u ) data
    ( Vec i ) spans
    ( Vec i ) dims
    ( Vec PgCol ) cols  // one: the elements' type
}

// To send one, for a parameter of an array type. Elements can be pg_null and
// arrays themselves, all of one shape then.
@ pg_array sink ( Vec PgVal ) values → PgVal { ^ @ PgVal { PgList values } }

@ pg_array_len PgArray a → i { ^ / ( vec_len [i] . a spans ) 2 }

// How many dimensions, 0 for an empty array, and the length of each.
@ pg_array_ndims PgArray a → i { ^ ( vec_len [i] . a dims ) }

@ pg_array_dim PgArray a i d → i { ^ ?? ( vec_get [i] . a dims d ) { T x → x F → 0 } }

// The elements as the columns of one row, for pg_get_i and its kin.
@ pg_elems PgArray a → PgRow {
    ^ @ PgRow { ( slice_from_vec [u] . a data ) ( slice_from_vec [i] . a spans ) ( slice_from_vec [PgCol] . a cols ) T }
}

@ pg_get_array PgRow w i col → !?PgArray PgError {
    ? \ ( pg_is_null w col ) { ^ @ !?PgArray PgError { T @ ?PgArray { F } } } {}
    : i elem ( __pg_elem_oid ( _pg_cell_oid w col ) )
    ? & == ( _pg_cell_fmt w col ) 0 >= elem 0 {
        ?? ( pgw_parse_array ( _pg_cell w col ) elem ) { T a → { ^ @ !?PgArray PgError { T @ ?PgArray { T a } } } F → {} }
    } {}
    ^ @ !?PgArray PgError { F ( _pg_not w col `an array` ) }
}

// The type of an array's elements; 0 for one not known here, whose elements
// then read as text; -1 for a type that is no array, or one written with
// another separator (box). A line, `{1,2,3}`, only looks like one.
@ __pg_elem_oid i oid → i {
    ? == oid 1000 { ^ PG_BOOL } {}
    ? == oid 1001 { ^ PG_BYTEA } {}
    ? == oid 1005 { ^ PG_INT2 } {}
    ? == oid 1007 { ^ PG_INT4 } {}
    ? == oid 1009 { ^ PG_TEXT } {}
    ? == oid 1015 { ^ PG_VARCHAR } {}
    ? == oid 1016 { ^ PG_INT8 } {}
    ? == oid 1021 { ^ PG_FLOAT4 } {}
    ? == oid 1022 { ^ PG_FLOAT8 } {}
    ? == oid 1028 { ^ PG_OID } {}
    ? == oid 1115 { ^ PG_TIMESTAMP } {}
    ? == oid 1182 { ^ PG_DATE } {}
    ? == oid 1183 { ^ PG_TIME } {}
    ? == oid PG_TIMESTAMPTZS { ^ PG_TIMESTAMPTZ } {}
    ? == oid 1187 { ^ PG_INTERVAL } {}
    ? == oid 1231 { ^ PG_NUMERIC } {}
    ? == oid PG_UUIDS { ^ PG_UUID } {}
    ? == oid 3807 { ^ PG_JSONB } {}
    ? | | | | == oid 628 == oid 1020 == oid 114 | == oid PG_JSONB == oid PG_TEXT | | == oid PG_VARCHAR == oid 1042 == oid 705 { ^ -1 } {}
    ^ 0
}

// `[0:1][5:6]={{a,"b c"},{NULL,d}}`. F for anything that is not one.
@ pgw_parse_array ( Slice u ) b i elem → ?PgArray {
    : i n ( slice_len [u] b )
    : ( Vec u ) data ( vec_with_cap [u] n )
    : ( Vec i ) spans ( vec_new [i] )
    : ( Vec i ) dims ( vec_new [i] )
    : ( Vec i ) counts ( vec_new [i] )
    : ~ i k 0
    ? == ( _pg_byte b 0 ) 91 {
        ~ & < k n != ( slice_byte b k ) 61 {
            : i c ( slice_byte b k )
            ? ! | & >= c 48 <= c 58 | == c 91 | == c 93 == c 45 { ^ @ ?PgArray { F } } {}
            = k + k 1
        }
        = k + k 1
    } {}
    ? != ( _pg_byte b k ) 123 { ^ @ ?PgArray { F } } {}
    : ( Vec PgCol ) cols ( vec_with_cap [PgCol] 1 )
    ( vec_push [PgCol] cols @ PgCol { ( string_from `element` ) elem 0 } )
    ? & == ( _pg_byte b + k 1 ) 125 == + k 2 n { ^ @ ?PgArray { T @ PgArray { data spans dims cols } } } {}
    : ~ i depth 0
    : ~ i leaf 0  // how deep the elements are, once one was read
    : ~ b item T  // an element or a `{` is to come; else a `,` or a `}`
    ~ < k n {
        : i c ( slice_byte b k )
        ? item {
            ? == c 123 {
                ? | & > leaf 0 >= depth leaf >= depth 6 { ^ @ ?PgArray { F } } {}
                = depth + depth 1
                ? > depth ( vec_len [i] counts ) { ( vec_push [i] counts 0 ) ( vec_push [i] dims -1 ) } { : b _s ( vec_set [i] counts - depth 1 0 ) }
                = k + k 1
            } {
                ? == leaf 0 { = leaf depth } {}
                ? != leaf depth { ^ @ ?PgArray { F } } {}
                : i at ( vec_len [u] data )
                ? == c 34 {
                    = k + k 1
                    ~ & < k n != ( slice_byte b k ) 34 {
                        ? == ( slice_byte b k ) 92 { = k + k 1 } {}
                        ? >= k n { ^ @ ?PgArray { F } } {}
                        ( vec_push [u] data # u ( slice_byte b k ) )
                        = k + k 1
                    }
                    ? >= k n { ^ @ ?PgArray { F } } {}
                    = k + k 1
                    ( vec_push [i] spans at )
                    ( vec_push [i] spans - ( vec_len [u] data ) at )
                } {
                    // `{[1,5),[7,9)}` is a multirange: an array's element
                    // with a comma would have quotes.
                    ? & == elem 0 | == c 91 == c 40 { ^ @ ?PgArray { F } } {}
                    : i from k
                    ~ & < k n & != ( slice_byte b k ) 44 != ( slice_byte b k ) 125 {
                        : i ch ( slice_byte b k )
                        ? | | == ch 34 == ch 92 == ch 123 { ^ @ ?PgArray { F } } {}
                        = k + k 1
                    }
                    ? == k from { ^ @ ?PgArray { F } } {}
                    : ( Slice u ) one ( slice_window [u] b from - k from )
                    ( vec_push [i] spans at )
                    ? ( slice_bytes_eq one ( slice_of_str `NULL` ) ) { ( vec_push [i] spans -1 ) } {
                        ( pgw_put_slice data one )
                        ( vec_push [i] spans - k from )
                    }
                }
                ( __pg_count counts depth )
                = item F
            }
        } {
            ? == c 44 { = item T } {
                ? != c 125 { ^ @ ?PgArray { F } } {}
                : i have ( vec_at [i] counts - depth 1 )
                : i want ( vec_at [i] dims - depth 1 )
                ? & >= want 0 != want have { ^ @ ?PgArray { F } } {}
                : b _s ( vec_set [i] dims - depth 1 have )
                = depth - depth 1
                ? == depth 0 {
                    ? != k - n 1 { ^ @ ?PgArray { F } } {}
                    ^ @ ?PgArray { T @ PgArray { data spans dims cols } }
                } {}
                ( __pg_count counts depth )
            }
            = k + k 1
        }
    }
    ^ @ ?PgArray { F }
}

@ __pg_count ( Vec i ) counts i depth → v { : b _s ( vec_set [i] counts - depth 1 + 1 ( vec_at [i] counts - depth 1 ) ) }
