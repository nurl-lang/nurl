// packages/psql/tests/codec_test.nu — random values of every scalar type.
//
// Each goes to the server as a parameter and comes back twice: as the value and
// as the server's own text of it (its output function, as psql shows it). The value has to be the one sent, and what the
// client writes for it (pg_get_s) the server's text, letter by letter. numeric,
// interval and arrays have the same in types_test.nu.
//
// PSQL_CODEC_SEED and PSQL_CODEC_ROUNDS (of 500 values a type) ask for others,
// and more.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/rng.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ env_or s name s dflt → String { ^ ?? ( env_get name ) { T v → v F → ( string_from dflt ) } }

@ env_int s name i dflt → i { ^ ?? ( env_get name ) { T v → ?? ( string_to_int v ) { T x → x F _ → dflt } F → dflt } }

: | Kind { Int2 Int4 Int8 Float4 Float8 Boolean Text Bytea Uuid Date Stamp StampTz }

@ sql_type Kind k → s {
    ^ ?? k {
        Int2 → `int2`
        Int4 → `int4`
        Int8 → `int8`
        Float4 → `float4`
        Float8 → `float8`
        Boolean → `bool`
        Text → `text`
        Bytea → `bytea`
        Uuid → `uuid`
        Date → `date`
        Stamp → `timestamp`
        StampTz → `timestamptz`
    }
}

// A whole number of up to `bits` bits: half of them near a power of two, where
// the widths and signs change.
@ whole Rng g i bits → i {
    : i width ( rng_below g bits )
    : i top << 1 width
    : i x ? == 0 ( rng_below g 2 ) ( rng_below g top ) - top ( rng_below g 3 )
    : i most - << 1 - bits 1 1
    : i y ? > x most most ? < x 0 0 x
    ^ ? == 0 ( rng_below g 2 ) y - -1 y
}

@ bits64 Rng g → i { ^ | << ( rng_below g 4294967296 ) 32 ( rng_below g 4294967296 ) }

// Any double, but one in four an ordinary number.
@ double Rng g → f {
    ? == 0 ( rng_below g 4 ) { ^ / # f ( whole g 40 ) 1000.0 } {}
    // Whole numbers past 2^53, where the shortest digits can be half way.
    ? == 0 ( rng_below g 3 ) { ^ ( bits_to_f64 + << + 1076 ( rng_below g 60 ) 52 ( rng_below g 4503599627370496 ) ) } {}
    ^ ( bits_to_f64 ( bits64 g ) )
}

@ text_of Rng g → String {
    : String t ( string_new )
    : i n ( rng_below g 40 )
    : ~ i k 0
    ~ < k n {
        : i c ?? ( rng_below g 5 ) {
            0 → + 1 ( rng_below g 127 )
            1 → + 128 ( rng_below g 1920 )
            2 → + 2048 ( rng_below g 53248 )
            3 → + 65536 ( rng_below g 1048576 )
            _ → + 32 ( rng_below g 95 )
        }
        ( push_code t c )
        = k + k 1
    }
    ^ t
}

@ push_code String t i c → v {
    ? < c 128 { ( string_push_char t c ) ^ } {}
    ? < c 2048 { ( string_push_char t | 192 >> c 6 ) } {
        ? < c 65536 { ( string_push_char t | 224 >> c 12 ) } {
            ( string_push_char t | 240 >> c 18 )
            ( string_push_char t | 128 & 63 >> c 12 )
        }
        ( string_push_char t | 128 & 63 >> c 6 )
    }
    ( string_push_char t | 128 & 63 c )
}

@ bytes_of Rng g i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u ( rng_below g 256 ) ) = k + k 1 }
    ^ v
}

// Days from 4713 BC to 294276 AD, half of them of our times.
@ day Rng g → i { ^ ? == 0 ( rng_below g 2 ) - ( rng_below g 40000 ) 10000 - ( rng_below g 109203528 ) 2440588 }

@ stamp Rng g → i {
    : i d ( day g )
    : i d2 ? > d 106751000 106751000 ? < d -2440580 -2440580 d
    : i part ?? ( rng_below g 4 ) { 0 → 0 1 → * 1000000 ( rng_below g 86400 ) 2 → * 1000 ( rng_below g 86400000 ) _ → ( rng_below g 86400000000 ) }
    ^ + * d2 86400000000 part
}

@ value Rng g Kind k → PgVal {
    ^ ?? k {
        Int2 → ( pg_i ( whole g 16 ) )
        Int4 → ( pg_i ( whole g 32 ) )
        Int8 → ( pg_i ( whole g 63 ) )
        Float4 → ( pg_f # f ( bits_to_f32 ( rng_below g 4294967296 ) ) )
        Float8 → ( pg_f ( double g ) )
        Boolean → ( pg_b == 0 ( rng_below g 2 ) )
        Text → ( pg_str ( text_of g ) )
        Bytea → ( pg_bytes ( bytes_of g ( rng_below g 50 ) ) )
        Uuid → ( pg_bytes ( bytes_of g 16 ) )
        Date → ( pg_date ( day g ) )
        Stamp → ( pg_ts ( stamp g ) )
        StampTz → ( pg_ts ( stamp g ) )
    }
}

@ same_f f a f b2 → b {
    ? != a a { ^ != b2 b2 } {}
    ^ == ( f64_to_bits a ) ( f64_to_bits b2 )
}

@ is_i ! ? i PgError r i want → b { ^ ?? r { T o → ?? o { T x → == x want F → F } F _ → F } }

// Is the first cell the value that was sent?
@ came_back PgRow w PgVal sent Kind k → b {
    ^ ?? sent {
        PgInt x → ( is_i ( pg_get_i w 0 ) x )
        PgDate x → ( is_i ( pg_get_date w 0 ) x )
        PgTimestamp x → ( is_i ( pg_get_ts w 0 ) x )
        PgFloat x → ?? ( pg_get_f w 0 ) { T o → ?? o { T y → ( same_f x y ) F → F } F _ → F }
        PgBool x → ?? ( pg_get_b w 0 ) { T o → ?? o { T y → == x y F → F } F _ → F }
        PgText x → ?? ( pg_get_s w 0 ) { T o → ?? o { T y → ( string_eq x y ) F → F } F _ → F }
        PgBytes x → ?? ( pg_get_bytes w 0 ) { T o → ?? o { T y → ( slice_bytes_eq ( slice_from_vec [u] x ) ( slice_from_vec [u] y ) ) F → F } F _ → F }
        _ → F
    }
}

@ again PgVal v → PgVal {
    ^ ?? v {
        PgInt x → ( pg_i x )
        PgDate x → ( pg_date x )
        PgTimestamp x → ( pg_ts x )
        PgFloat x → ( pg_f x )
        PgBool x → ( pg_b x )
        PgText x → ( pg_str ( string_clone x ) )
        PgBytes x → ( pg_bytes ( vec_clone [u] x ) )
        _ → @ PgVal { PgNull }
    }
}

@ cell_text PgRow w i col → String { ^ ?? ( pg_get_s w col ) { T o → ?? o { T x → x F → ( string_from `NULL` ) } F e → ( pg_err_text e ) } }

@ show s what String t → v { ( nurl_print what ) ( nurl_print ( string_data t ) ) ( nurl_print `\n` ) }

@ holds PgSession s Rng g Kind k i rounds → b {
    : String sql ( string_from `SELECT v, format('%s', v) FROM (SELECT $1::` )
    ( string_push_str sql ( sql_type k ) )
    ( string_push_str sql ` AS v) x` )
    : ~ i bad 0
    : ~ i round 0
    ~ < round rounds {
        : ( Vec PgVal ) sent ( vec_new [PgVal] )
        : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
        : ~ i n 0
        ~ < n 500 {
            : PgVal v ( value g k )
            : ( Vec PgVal ) one ( vec_new [PgVal] )
            ( vec_push [PgVal] one ( again v ) )
            ( vec_push [( Vec PgVal )] sets one )
            ( vec_push [PgVal] sent v )
            = n + n 1
        }
        ?? ( pg_query_many s ( string_data sql ) sets ) {
            F e → { ( show `  ` ( pg_err_text e ) ) ^ F }
            T rs → {
                : ~ i at 0
                ~ r rs {
                    : PgRow w ( pg_row r 0 )
                    : String mine ( cell_text w 0 )
                    : String server ( cell_text w 1 )
                    ? & ( came_back w ( vec_at [PgVal] sent at ) k ) ( string_eq mine server ) {} {
                        = bad + bad 1
                        ? < bad 4 { ( show `  the client: ` mine ) ( show `  the server: ` server ) } {}
                    }
                    = at + at 1
                }
                ? != at 500 { ^ F } {}
            }
        }
        = round + round 1
    }
    ^ == bad 0
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ( env_int `PSQL_TEST_PORT` 5432 )
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode # PgSslMode PgSslDisable
    // (pg_get_s writes a timestamptz in UTC.)
    = . cfg options ( string_from `-c timezone=UTC` )
    : PgSession s ?? ( pg_session cfg ) { T x → x F e → { ( show `  ` ( pg_err_text e ) ) ( ok `connect` F ) ^ 1 } }
    : Rng g ( rng_seed ( env_int `PSQL_CODEC_SEED` 1 ) )
    : i rounds ( env_int `PSQL_CODEC_ROUNDS` 4 )
    : ( Vec Kind ) all ( vec_new [Kind] )
    ( vec_push [Kind] all # Kind Int2 ) ( vec_push [Kind] all # Kind Int4 ) ( vec_push [Kind] all # Kind Int8 )
    ( vec_push [Kind] all # Kind Float4 ) ( vec_push [Kind] all # Kind Float8 ) ( vec_push [Kind] all # Kind Boolean )
    ( vec_push [Kind] all # Kind Text ) ( vec_push [Kind] all # Kind Bytea ) ( vec_push [Kind] all # Kind Uuid )
    ( vec_push [Kind] all # Kind Date ) ( vec_push [Kind] all # Kind Stamp ) ( vec_push [Kind] all # Kind StampTz )
    ~ k all { ( ok ( sql_type k ) ( holds s g k rounds ) ) }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `codec: all passed\n` )
    ^ 0
}
