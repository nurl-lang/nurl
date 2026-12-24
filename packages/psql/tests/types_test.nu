// packages/psql/tests/types_test.nu — numeric, interval, arrays, json, enums and
// infinities against a live server: what is sent is what the server has, and
// what it has is what is read. The server is named as in live_test.nu.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/decimal.nu`
$ `stdlib/std/rng.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ env_or s name s dflt → String {
    ?? ( env_get name ) { T v → ^ v F → ^ ( string_from dflt ) }
}

@ said PgError e → v { ( nurl_print `  ` ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `: ` ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) }

// It answered `want`.
@ gave ! i PgError r i want → b {
    ?? r {
        T n → { ? == n want { ^ T } {} ( nurl_print `  got ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_print `\n` ) ^ F }
        F e → { ( said e ) ^ F }
    }
}

// It failed so: the kind, or the SQLSTATE.
@ failed ! i PgError r s how → b {
    ?? r {
        T _ → { ( nurl_print `  it did not fail\n` ) ^ F }
        F e → {
            ? | ( pg_err_is e how ) != 0 ( nurl_str_eq how ( pg_err_name e ) ) { ^ T } {}
            ( said e )
            ^ F
        }
    }
}

@ num PgSession s s sql → i {
    ?? ( pg_query s sql [PgVal |] ) {
        T r → { ^ ?? ( pg_first r ) { T row → ?? ( pg_get_i row 0 ) { T o → ?? o { T x → x F → -1 } F _ → -1 } F → -1 } }
        F e → { ( said e ) ^ -2 }
    }
}

@ sound PgSession s → b { ^ & == ( pg_conn_txn_status . s conn ) 73 == ( num s `SELECT 42` ) 42 }

@ ran PgSession s s sql → b { ^ ?? ( pg_script s sql ) { T _ → T F e → { ( said e ) F } } }

// The first row's first cell is true.
@ yes ! PgResult PgError r → b {
    ?? r {
        T x → { ^ ?? ( pg_first x ) { T w → ?? ( pg_get_b w 0 ) { T o → ?? o { T v → v F → F } F _ → F } F → F } }
        F e → { ( said e ) ^ F }
    }
}

@ text_at PgRow w i col → String {
    ?? ( pg_get_s w col ) {
        T o → { ^ ?? o { T x → x F → ( string_from `<null>` ) } }
        F e → { ( said e ) ^ ( string_from `<error>` ) }
    }
}

@ same String a s b → b { ^ != 0 ( nurl_str_eq ( string_data a ) b ) }

@ refused [A] ! A PgError r → b {
    ^ ?? r { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgBadValue` ) }
}

// ── numeric ───────────────────────────────────────────────────────
@ decimal_of Rng g → String {
    : String t ( string_new )
    ? == ( rng_below g 2 ) 0 { ( string_push_char t 45 ) } {}
    : i whole ( rng_below g 40 )
    : i frac ( rng_below g 40 )
    ( string_push_char t + 49 ( rng_below g 9 ) )
    : ~ i k 0
    ~ < k whole { ( string_push_char t + 48 ( rng_below g 10 ) ) = k + k 1 }
    ? > frac 0 { ( string_push_char t 46 ) } {}
    = k 0
    ~ < k frac { ( string_push_char t + 48 ( rng_below g 10 ) ) = k + k 1 }
    ^ t
}

@ decimals PgSession s → v {
    : Rng g ( rng_seed 4711 )
    : ~ i good 0
    : ~ i k 0
    ~ < k 400 {
        : String t ( decimal_of g )
        ?? ( dec_from_string ( string_data t ) ) {
            T d → {
                ?? ( pg_query s `SELECT $1::numeric, $2::text::numeric = $1::numeric AND ($1::numeric)::text = $2::text` [PgVal | ( pg_dec d ) ( pg_str t )] ) {
                    T r → {
                        : PgRow w ( pg_row r 0 )
                        : b back ?? ( pg_get_dec w 0 ) { T o → ?? o { T x → & == ( dec_cmp x d ) 0 == ( dec_scale x ) ( dec_scale d ) F → F } F e → { ( said e ) F } }
                        ? & back ( same ( text_at w 1 ) `t` ) { = good + good 1 } { ( nurl_print `  ` ) ( nurl_print ( string_data t ) ) ( nurl_print `\n` ) }
                    }
                    F e → { ( said e ) }
                }
            }
            F _ → {}
        }
        = k + k 1
    }
    ( ok `numeric: 400 values there and back, digit for digit` == good 400 )
    ?? ( pg_query s `SELECT 0.00::numeric, 7::int8, NULL::numeric, 'NaN'::numeric, 1.5::float8, 'x'::text, '-0.5'::numeric` [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            ( ok `numeric: zero keeps its scale` ?? ( pg_get_dec w 0 ) { T o → ?? o { T x → & ( dec_is_zero x ) == ( dec_scale x ) 2 F → F } F _ → F } )
            ( ok `numeric: an integer` ?? ( pg_get_dec w 1 ) { T o → ?? o { T x → == ( dec_cmp x ( dec_from_i 7 ) ) 0 F → F } F _ → F } )
            ( ok `numeric: NULL` ?? ( pg_get_dec w 2 ) { T o → ?? o { T _ → F F → T } F _ → F } )
            ( ok `numeric: NaN is no number` ( refused [? Decimal] ( pg_get_dec w 3 ) ) )
            ( ok `numeric: a double is not exact` ( refused [? Decimal] ( pg_get_dec w 4 ) ) )
            ( ok `numeric: a text that is none` ( refused [? Decimal] ( pg_get_dec w 5 ) ) )
            ( ok `numeric: below one` ?? ( pg_get_dec w 6 ) { T o → ?? o { T x → ( same ( dec_to_string x ) `-0.5` ) F → F } F _ → F } )
        }
        F e → { ( said e ) ( ok `numeric: the odd ones` F ) }
    }
}

// ── interval ──────────────────────────────────────────────────────
// Sent, read back, and taken apart by the server.
@ interval_holds PgSession s PgInterval v → b {
    ?? ( pg_query s `SELECT iv, (extract(year FROM iv) * 12 + extract(month FROM iv))::int8, extract(day FROM iv)::int8, (extract(hour FROM iv) * 3600000000 + extract(minute FROM iv) * 60000000 + extract(microseconds FROM iv))::numeric::text FROM (SELECT $1::interval AS iv) x` [PgVal | ( pg_interval v )] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            : b back ?? ( pg_get_interval w 0 ) { T o → ?? o { T x → & & == . x months . v months == . x days . v days == . x us . v us F → F } F e → { ( said e ) F } }
            : b parts & ( same ( text_at w 1 ) ( nurl_str_int . v months ) ) & ( same ( text_at w 2 ) ( nurl_str_int . v days ) ) ( same ( text_at w 3 ) ( nurl_str_int . v us ) )
            ? & back parts { ^ T } {}
            ( nurl_print `  ` ) ( nurl_print ( string_data ( text_at w 0 ) ) ) ( nurl_print ? back `, the server has another` `, read back wrong` ) ( nurl_print `\n` )
            ^ F
        }
        F e → { ( said e ) ^ F }
    }
}

@ around Rng g i n → i { ^ - ( rng_below g + * 2 n 1 ) n }

@ intervals PgSession s → v {
    : Rng g ( rng_seed 1186 )
    : ~ i good 0
    : ~ i k 0
    ~ < k 400 {
        : i size % k 4
        : PgInterval v @ PgInterval { ( around g ? == size 0 2 ? == size 1 0 40000 ) ( around g ? == size 2 0 100000 ) ( around g ? == size 0 3 ? == size 1 90000000 ? == size 2 86400000000 900000000000000 ) }
        ? ( interval_holds s v ) { = good + good 1 } {}
        = k + k 1
    }
    ( ok `interval: 400 there and back, its parts apart` == good 400 )
    ( ok `interval: the longest` & ( interval_holds s @ PgInterval { 0 0 9223372036854775807 } ) ( interval_holds s @ PgInterval { 0 0 -9223372036854775807 } ) )
    ( ok `interval: nothing` ( interval_holds s @ PgInterval { 0 0 0 } ) )
    : b _set ( ran s `SET intervalstyle = sql_standard` )
    ( ok `interval: sent right to a session with another style` ( yes ( pg_query s `SELECT $1::interval = make_interval(months => -14, days => 3, secs => 1.5)` [PgVal | ( pg_interval @ PgInterval { -14 3 1500000 } )] ) ) )
    ( ok `interval: …and not guessed at from it` ?? ( pg_query s `SELECT interval '-1 year 2 days'` [PgVal |] ) { T r → ?? ( pg_get_interval ( pg_row r 0 ) 0 ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgBadValue` ) } F _ → F } )
    : b _back ( ran s `RESET intervalstyle` )
}

// ── arrays ────────────────────────────────────────────────────────
@ vals_clone ( Vec PgVal ) xs → ( Vec PgVal ) {
    : ( Vec PgVal ) out ( vec_with_cap [PgVal] ( vec_len [PgVal] xs ) )
    ~ x xs { ( vec_push [PgVal] out ( val_clone x ) ) }
    ^ out
}

@ val_clone PgVal v → PgVal {
    ^ ?? v {
        PgNull → @ PgVal { PgNull }
        PgInt x → @ PgVal { PgInt x }
        PgFloat x → @ PgVal { PgFloat x }
        PgBool x → @ PgVal { PgBool x }
        PgText t → @ PgVal { PgText ( string_clone t ) }
        PgBytes b → @ PgVal { PgBytes ( vec_clone [u] b ) }
        PgTimestamp x → @ PgVal { PgTimestamp x }
        PgDate x → @ PgVal { PgDate x }
        PgList xs → @ PgVal { PgList ( vals_clone xs ) }
    }
}

// (A '[' right after a function's name would open type arguments.)
@ list i _first sink [PgVal xs → PgVal {
    : ( Vec PgVal ) v ( vec_new [PgVal] )
    ~ x xs { ( vec_push [PgVal] v ( val_clone x ) ) }
    ^ ( pg_array v )
}

@ awkward i k → s {
    ^ ? == k 0 `plain` ? == k 1 `` ? == k 2 `NULL` ? == k 3 `a "b" c` ? == k 4 `back\\slash` ? == k 5 `{1,2}` ? == k 6 ` , ` ? == k 7 `ä€𝄞` `two\nlines\t`
}

@ awkward_array → PgVal {
    : ( Vec PgVal ) xs ( vec_new [PgVal] )
    : ~ i k 0
    ~ < k 9 { ( vec_push [PgVal] xs ( pg_s ( awkward k ) ) ) = k + k 1 }
    ( vec_push [PgVal] xs ( pg_null ) )
    ^ ( pg_array xs )
}

@ got_array PgRow w i col → PgArray {
    ?? ( pg_get_array w col ) {
        T o → { ?? o { T a → { ^ a } F → {} } }
        F e → { ( said e ) }
    }
    ^ @ PgArray { ( vec_new [u] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [PgCol] ) }
}

@ arrays PgSession s → v {
    ?? ( pg_query s `SELECT $1::text[], array_length($1::text[], 1), (SELECT string_agg(coalesce(md5(x), '-'), ',' ORDER BY n) FROM unnest($1::text[]) WITH ORDINALITY AS u(x, n))` [PgVal | ( awkward_array )] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            : PgArray a ( got_array w 0 )
            : PgRow e ( pg_elems a )
            : ~ i good 0
            : ~ i k 0
            ~ < k 9 { ? ( same ( text_at e k ) ( awkward k ) ) { = good + good 1 } {} = k + k 1 }
            ( ok `array: texts with all that needs quotes` & == good 9 == ( pg_array_len a ) 10 )
            ( ok `array: NULL is not the text NULL` & ?? ( pg_is_null e 9 ) { T x → x F _ → F } ?? ( pg_is_null e 2 ) { T x → ! x F _ → F } )
            ( ok `array: …an element that is not there` ( refused [? String] ( pg_get_s e 10 ) ) )
            // The server's own look at each element.
            : ( Vec PgVal ) each ( vec_new [PgVal] )
            : String sums ( string_new )
            = k 0
            ~ < k 9 {
                ?? ( pg_query s `SELECT md5($1::text)` [PgVal | ( pg_s ( awkward k ) )] ) { T m → { ( string_append sums ( text_at ( pg_row m 0 ) 0 ) ) } F _ → {} }
                ( string_push_char sums 44 )
                = k + k 1
            }
            ( string_push_char sums 45 )
            ( ok `array: …the server has the same` ( same sums ( string_data ( text_at w 2 ) ) ) )
        }
        F e → { ( said e ) ( ok `array: texts` F ) }
    }
    ?? ( pg_query s `SELECT '{{1,2,3},{4,NULL,6}}'::int4[], '[0:1][5:6]={{1,2},{3,4}}'::int8[], '{}'::int4[], '{t,f,NULL}'::bool[], '{1.5,NaN}'::float8[], '{12345678901234567890.10}'::numeric[], ARRAY['\\x00ff'::bytea, '\\x'::bytea], '{00112233-4455-6677-8899-aabbccddeeff}'::uuid[], '{2024-02-29,infinity}'::date[], ARRAY['1 mon -2 days'::interval], NULL::int4[], '{(1\\,1),(0\\,0)}'::text[]` [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            : PgArray two ( got_array w 0 )
            : PgRow e ( pg_elems two )
            ( ok `array: two dimensions` & == ( pg_array_ndims two ) 2 & == ( pg_array_dim two 0 ) 2 & == ( pg_array_dim two 1 ) 3 & == ( pg_array_len two ) 6 & ( same ( text_at e 3 ) `4` ) ( same ( text_at e 4 ) `<null>` ) )
            ( ok `array: …as integers` ?? ( pg_get_i e 5 ) { T o → ?? o { T x → == x 6 F → F } F _ → F } )
            : PgArray low ( got_array w 1 )
            ( ok `array: other lower bounds` & == ( pg_array_len low ) 4 ?? ( pg_get_i ( pg_elems low ) 2 ) { T o → ?? o { T x → == x 3 F → F } F _ → F } )
            : PgArray none ( got_array w 2 )
            ( ok `array: empty` & == ( pg_array_len none ) 0 == ( pg_array_ndims none ) 0 )
            : PgArray bools ( got_array w 3 )
            ( ok `array: bools` ?? ( pg_get_b ( pg_elems bools ) 1 ) { T o → ?? o { T x → ! x F → F } F _ → F } )
            : PgArray floats ( got_array w 4 )
            ( ok `array: floats` ?? ( pg_get_f ( pg_elems floats ) 0 ) { T o → ?? o { T x → == x 1.5 F → F } F _ → F } )
            : PgArray nums ( got_array w 5 )
            ( ok `array: numerics` ?? ( pg_get_dec ( pg_elems nums ) 0 ) { T o → ?? o { T x → ( same ( dec_to_string x ) `12345678901234567890.10` ) F → F } F _ → F } )
            : PgArray raw ( got_array w 6 )
            ( ok `array: byteas` ?? ( pg_get_bytes ( pg_elems raw ) 0 ) { T o → ?? o { T x → & == ( vec_len [u] x ) 2 == # i ( vec_at [u] x 1 ) 255 F → F } F _ → F } )
            : PgArray ids ( got_array w 7 )
            ( ok `array: uuids` ?? ( pg_get_bytes ( pg_elems ids ) 0 ) { T o → ?? o { T x → == ( vec_len [u] x ) 16 F → F } F _ → F } )
            : PgArray days ( got_array w 8 )
            ( ok `array: dates` & ?? ( pg_get_date ( pg_elems days ) 0 ) { T o → ?? o { T x → == x 19782 F → F } F _ → F } ?? ( pg_infinity ( pg_elems days ) 1 ) { T x → == x 1 F _ → F } )
            : PgArray spans ( got_array w 9 )
            ( ok `array: intervals` ?? ( pg_get_interval ( pg_elems spans ) 0 ) { T o → ?? o { T x → & == . x months 1 == . x days -2 F → F } F _ → F } )
            ( ok `array: NULL` ?? ( pg_get_array w 10 ) { T o → ?? o { T _ → F F → T } F _ → F } )
        }
        F e → { ( said e ) ( ok `array: of every type` F ) }
    }
    // The farthest dates, and what a float is not, as text and in binary.
    ?? ( pg_query s `SELECT ARRAY['5874897-12-31'::date, '4714-11-24 BC', '-infinity'], '5874897-12-31'::date, '4714-11-24 BC'::date, ARRAY[2.0::float8], 2.0::float8, ARRAY[2.0::float4]` [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            : PgArray far ( got_array w 0 )
            : PgRow e ( pg_elems far )
            ( ok `array: the first and the last date there is` & & == ( day_of e 0 ) ( day_of w 1 ) == ( day_of e 1 ) ( day_of w 2 ) & & > ( day_of w 1 ) 2000000000 < ( day_of w 2 ) -2000000 == ( day_of e 2 ) -1 )
            : PgArray f8 ( got_array w 3 )
            : PgArray f4 ( got_array w 5 )
            ( ok `a float is no decimal and no integer, however it comes` & & & ( refused [? Decimal] ( pg_get_dec ( pg_elems f8 ) 0 ) ) ( refused [? Decimal] ( pg_get_dec w 4 ) ) & ( refused [? Decimal] ( pg_get_dec ( pg_elems f4 ) 0 ) ) ( refused [? i] ( pg_get_i ( pg_elems f8 ) 0 ) ) ( refused [? i] ( pg_get_i w 4 ) ) )
        }
        F e → { ( said e ) ( ok `array: the first and the last date there is` F ) }
    }
    // Bytes for a uuid, and a date for a timestamptz: as when they are sent alone.
    : ( Vec PgVal ) uuids ( vec_new [PgVal] )
    ( vec_push [PgVal] uuids ( pg_bytes ( vec_zeroed [u] 16 ) ) )
    : ( Vec PgVal ) moments ( vec_new [PgVal] )
    ( vec_push [PgVal] moments ( pg_date 0 ) )
    ( vec_push [PgVal] moments ( pg_ts 0 ) )
    ?? ( pg_script s `SET timezone = 'Asia/Tokyo'` ) { T _ → {} F e → { ( said e ) } }
    ?? ( pg_query s `SELECT ($1::uuid[])[1] = $2::uuid AND ($3::timestamptz[])[1] = $4::timestamptz AND ($3::timestamptz[])[2] = $4::timestamptz` [PgVal | ( pg_array uuids ) ( pg_bytes ( vec_zeroed [u] 16 ) ) ( pg_array moments ) ( pg_date 0 )] ) {
        T r → { ( ok `array: a uuid by its bytes, and a date as a time, whatever the zone` ?? ( pg_get_b ( pg_row r 0 ) 0 ) { T o → ?? o { T x → x F → F } F _ → F } ) }
        F e → { ( said e ) ( ok `array: a uuid by its bytes, and a date as a time` F ) }
    }
    // The same through COPY, as text, which a numeric makes of it.
    : !i PgError copied ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i _made \ ( pg_exec t `CREATE TEMP TABLE nurl_zone (n numeric, at timestamptz, ats timestamptz[], ids uuid[]) ON COMMIT DROP` [PgVal |] )
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_zone` `n, at, ats, ids` )
        ( pg_put_s c `1` ) ( pg_put_date c 0 )
        : ( Vec PgVal ) day ( vec_new [PgVal] )
        ( vec_push [PgVal] day ( pg_date 0 ) )
        ( pg_put c ( pg_array day ) )
        : ( Vec PgVal ) id ( vec_new [PgVal] )
        ( vec_push [PgVal] id ( pg_bytes ( vec_zeroed [u] 16 ) ) )
        ( pg_put c ( pg_array id ) )
        \ ( pg_row_end c )
        : i _n \ ( pg_copy_end c )
        : PgResult r \ ( pg_query t `SELECT count(*) FROM nurl_zone WHERE at = 'epoch' AND ats = ARRAY['epoch'::timestamptz] AND ids = ARRAY['00000000-0000-0000-0000-000000000000'::uuid]` [PgVal |] )
        ^ @ !i PgError { T ?? \ ( pg_get_i ( pg_row r 0 ) 0 ) { T x → x F → 0 } }
    } )
    ( ok `COPY as text: a date as a time, alone and in an array, and uuids by their bytes` ( gave copied 1 ) )
    ?? ( pg_script s `RESET timezone` ) { T _ → {} F e → { ( said e ) } }
    ?? ( pg_query s `SELECT '{(1,1),(0,0)}'::box[], '{}'::json, '{a}'::text, 5::int4, '{[1,5),[7,9)}'::int4multirange, '{1,2,3}'::line` [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            ( ok `array: a box[] has another separator, and json, text, a multirange and a line are none` & & & & ( refused [? PgArray] ( pg_get_array w 5 ) ) ( refused [? PgArray] ( pg_get_array w 4 ) ) ( refused [? PgArray] ( pg_get_array w 0 ) ) ( refused [? PgArray] ( pg_get_array w 1 ) ) & ( refused [? PgArray] ( pg_get_array w 2 ) ) ( refused [? PgArray] ( pg_get_array w 3 ) ) )
        }
        F e → { ( said e ) ( ok `array: what is none` F ) }
    }
    ( ok `array: ANY of integers` ?? ( pg_query s `SELECT g FROM generate_series(1, 100) g WHERE g = ANY($1) ORDER BY g` [PgVal | ( list 0 [PgVal | ( pg_i 7 ) ( pg_i 70 ) ( pg_i 700 )] )] ) { T r → == ( pg_result_nrows r ) 2 F e → { ( said e ) F } } )
    : PgVal row1 ( list 0 [PgVal | ( pg_i 1 ) ( pg_null )] )
    : PgVal row2 ( list 0 [PgVal | ( pg_i -3 ) ( pg_i 4 )] )
    ( ok `array: nested, sent` ( yes ( pg_query s `SELECT $1::int8[] IS NOT DISTINCT FROM '{{1,NULL},{-3,4}}'::int8[]` [PgVal | ( list 0 [PgVal | row1 row2] )] ) ) )
    ( ok `array: empty, sent` ( yes ( pg_query s `SELECT $1::int8[] = '{}'` [PgVal | ( pg_array ( vec_new [PgVal] ) )] ) ) )
    : ( Vec u ) raw ( vec_new [u] )
    ( vec_push [u] raw # u 0 ) ( vec_push [u] raw # u 92 )
    ( ok `array: other elements, sent` ( yes ( pg_query s `SELECT $1::bytea[] = ARRAY['\\x005c'::bytea] AND $2::bool[] = '{t,f}' AND $3::float8[] = '{0.1}' AND $4::date[] = '{2024-02-29}'` [PgVal | ( list 0 [PgVal | ( pg_bytes raw )] ) ( list 0 [PgVal | ( pg_b T ) ( pg_b F )] ) ( list 0 [PgVal | ( pg_f 0.1 )] ) ( list 0 [PgVal | ( pg_date 19782 )] )] ) ) )
    : b _set ( ran s `SET timezone = 'Asia/Tokyo'` )
    ( ok `array: times are the same moment in any zone` ( yes ( pg_query s `SELECT ($1::timestamptz[])[1] = to_timestamp(1704067200) AND ($2::timestamp[])[1] = '2024-01-01 00:00:00'` [PgVal | ( list 0 [PgVal | ( pg_ts 1704067200000000 )] ) ( list 0 [PgVal | ( pg_ts 1704067200000000 )] )] ) ) )
}

// ── enum, domain, json, a type not known here ─────────────────────
@ others PgSession s → v {
    ( ok `types of its own` ( ran s `CREATE TYPE nurl_mood AS ENUM ('sad', 'so so'); CREATE DOMAIN nurl_dom AS int4 CHECK (VALUE > 0); CREATE TABLE nurl_t (m nurl_mood, d nurl_dom, j json, b jsonb, ms nurl_mood[], p point, r int4range)` ) )
    ( ok `…written` ?? ( pg_exec s `INSERT INTO nurl_t VALUES ($1, $2, $3, $4, $5, $6, $7)` [PgVal | ( pg_s `so so` ) ( pg_i 5 ) ( pg_s `{"a": [1, null]}` ) ( pg_s `{"b":  "ä"}` ) ( list 0 [PgVal | ( pg_s `sad` ) ( pg_s `so so` )] ) ( pg_s `(1,2)` ) ( pg_s `[1,5)` )] ) { T n → == n 1 F e → { ( said e ) F } } )
    ?? ( pg_query s `SELECT * FROM nurl_t` [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            ( ok `enum` ( same ( text_at w 0 ) `so so` ) )
            ( ok `domain: as its type` ?? ( pg_get_i w 1 ) { T o → ?? o { T x → == x 5 F → F } F _ → F } )
            ( ok `json: as it was written` ( same ( text_at w 2 ) `{"a": [1, null]}` ) )
            ( ok `jsonb` ( same ( text_at w 3 ) `{"b": "ä"}` ) )
            ( ok `json: in place` ?? ( pg_get_view w 3 ) { T o → ?? o { T x → == ( slice_len [u] x ) 11 F → F } F _ → F } )
            : PgArray moods ( got_array w 4 )
            ( ok `enum: an array` & == ( pg_array_len moods ) 2 ( same ( text_at ( pg_elems moods ) 1 ) `so so` ) )
            ( ok `a type not known here: its text and its OID` & & ( same ( text_at w 5 ) `(1,2)` ) == ( pg_result_col_type r 5 ) 600 & ( same ( text_at w 6 ) `[1,5)` ) == ( pg_result_col_type r 6 ) 3904 )
            ( ok `…is no integer` ( refused [? i] ( pg_get_i w 5 ) ) )
        }
        F e → { ( said e ) ( ok `types: read` F ) }
    }
}

// Its days, -1 for none.
@ day_of PgRow w i col → i { ^ ?? ( pg_get_date w col ) { T o → ?? o { T x → x F → -1 } F _ → -1 } }

@ inf PgRow w i col → i { ^ ?? ( pg_infinity w col ) { T x → x F _ → 9 } }

@ infinities PgSession s → v {
    : s all `SELECT 'infinity'::date, '-infinity'::timestamptz, 'infinity'::timestamp, '-Infinity'::float8, 'Infinity'::float4, 'NaN'::float8, date '2024-01-01', NULL::date, 'infinity'::text`
    ?? ( pg_query s all [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            ( ok `infinity: read from binary` & & == ( inf w 0 ) 1 == ( inf w 1 ) -1 & & == ( inf w 2 ) 1 == ( inf w 3 ) -1 == ( inf w 4 ) 1 )
            ( ok `infinity: the others are none` & & == ( inf w 5 ) 0 == ( inf w 6 ) 0 & == ( inf w 7 ) 0 == ( inf w 8 ) 9 )
            ( ok `infinity: no number of days or microseconds` & ( refused [? i] ( pg_get_date w 0 ) ) ( refused [? i] ( pg_get_ts w 1 ) ) )
        }
        F e → { ( said e ) ( ok `infinity: binary` F ) }
    }
    ?? ( pg_script s all ) {
        T r → { : PgRow w ( pg_row r 0 ) ( ok `infinity: read from text` & & == ( inf w 0 ) 1 == ( inf w 1 ) -1 & & == ( inf w 2 ) 1 == ( inf w 3 ) -1 & == ( inf w 4 ) 1 == ( inf w 6 ) 0 ) }
        F e → { ( said e ) ( ok `infinity: text` F ) }
    }
    ( ok `infinity: sent` ( yes ( pg_query s `SELECT $1::date = 'infinity' AND $2::timestamptz = '-infinity'` [PgVal | ( pg_s `infinity` ) ( pg_s `-infinity` )] ) ) )
}

@ copies PgSession s → v {
    // (the session's zone is still Tokyo's)
    ( ok `copy: a table` ( ran s `CREATE TABLE nurl_tc (n numeric, iv interval, a text[], t timestamptz)` ) )
    ( ok `copy: numeric, interval, array and time` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_tc` `n, iv, a, t` )
        ?? ( dec_from_string `-1234567890123456789.05` ) { T d → { ( pg_put c ( pg_dec d ) ) } F _ → {} }
        ( pg_put c ( pg_interval @ PgInterval { 1 -2 3000001 } ) )
        ( pg_put c ( awkward_array ) )
        ( pg_put_ts c 1704067200000000 )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) 1 ) )
    ( ok `copy: …all as sent` ( yes ( pg_query s `SELECT n = -1234567890123456789.05 AND iv = '1 mon -2 days 3.000001 secs' AND a IS NOT DISTINCT FROM $1::text[] AND t = to_timestamp(1704067200) FROM nurl_tc` [PgVal | ( awkward_array )] ) ) )
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode # PgSslMode PgSslRequire
    ?? ( pg_session cfg ) {
        T s → {
            : b _drop ( ran s `DROP TABLE IF EXISTS nurl_t, nurl_tc; DROP DOMAIN IF EXISTS nurl_dom; DROP TYPE IF EXISTS nurl_mood` )
            ( decimals s )
            ( intervals s )
            ( arrays s )
            ( others s )
            ( infinities s )
            ( copies s )
            ( ok `clean up` ( ran s `DROP TABLE IF EXISTS nurl_t, nurl_tc; DROP DOMAIN IF EXISTS nurl_dom; DROP TYPE IF EXISTS nurl_mood` ) )
        }
        F e → { ( said e ) ( ok `a session` F ) }
    }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `types: all passed\n` )
    ^ 0
}
