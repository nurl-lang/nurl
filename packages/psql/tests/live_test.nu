// packages/psql/tests/live_test.nu — the client against a live server:
// SCRAM over plaintext and TLS, sslmode's verdicts, the simple and the
// extended protocol, typed parameters and binary cells round-tripped
// through real columns, the statement cache (its bound, its eviction, a
// statement gone stale under it), errors and transactions, and pg_pool
// shared by fibers and threads. Releases nothing by hand; runs clean under
// AddressSanitizer.
//
// Needs a server: PSQL_TEST_PORT (and PSQL_TEST_HOST, _USER, _PASSWORD,
// _DB; defaults 127.0.0.1, postgres, empty, postgres) — `tests/run.sh live`
// starts a cluster of its own and sets them. Without PSQL_TEST_PORT it
// prints `skipped` and exits 0. The server's certificate is expected to be
// self-signed (verify-full must refuse it).
//
//   PSQL_TEST_PORT=5432 NURL_SAN=1 nurl tests/live_test.nu /tmp/plt && /tmp/plt

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

: Dsn { String host i port String user String password String db }

@ env_or s name s dflt → String {
    ?? ( env_get name ) { T v → ^ v F → ^ ( string_from dflt ) }
}

@ config Dsn d PgSslMode mode → PgConfig {
    : ~ PgConfig c ( pg_config_new )
    = . c host ( string_clone . d host )
    = . c port . d port
    = . c user ( string_clone . d user )
    = . c password ( string_clone . d password )
    = . c database ( string_clone . d db )
    = . c sslmode mode
    ^ c
}

@ connect Dsn d PgSslMode mode → !PgConn PgError { ^ ( pg_connect ( config d mode ) ) }

@ connect_url s url → !PgConn PgError {
    : PgConfig cfg \ ( pg_config url )
    ^ ( pg_connect cfg )
}

// The DSN as a postgres:// URI, user and password percent-encoded.
@ dsn_url Dsn d s sslmode → String {
    : String u ( string_from `postgres://` )
    ( string_append u ( url_percent_encode ( string_data . d user ) ) )
    ( string_push_str u `:` )
    ( string_append u ( url_percent_encode ( string_data . d password ) ) )
    ( string_push_str u `@` )
    ( string_append u . d host )
    ( string_push_str u `:` )
    ( string_push_int u . d port )
    ( string_push_str u `/` )
    ( string_append u ( url_percent_encode ( string_data . d db ) ) )
    ( string_push_str u `?sslmode=` )
    ( string_push_str u sslmode )
    ^ u
}

@ q PgConn c s sql → b {
    ?? ( _pg_script c sql ) {
        T _ → { ^ T }
        F e → { ( nurl_print `  ` ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) ^ F }
    }
}

@ str_is String a s want → b { ^ != 0 ( nurl_str_eq ( string_data a ) want ) }

// T when a checkout fails with an error of this name (`` for one that
// succeeds).
@ refused_as PgPool pool s name → b {
    ?? ( pg_session pool ) {
        T _ → { ^ == ( nurl_str_len name ) 0 }
        F e → { ^ != 0 ( nurl_str_eq ( pg_err_name e ) name ) }
    }
}

// T when the request failed with this SQLSTATE.
@ fails_with ! PgResult PgError r s sqlstate → b { ^ ?? r { T _ → F F e → ( pg_err_is e sqlstate ) } }

@ opt_i_is ? i o i want → b { ?? o { T x → { ^ == x want } F → { ^ F } } }

@ opt_s_is ? String o s want → b {
    ?? o { T s → { ^ != 0 ( nurl_str_eq ( string_data s ) want ) } F → { ^ F } }
}

@ ival i n → PgVal { ^ @ PgVal { PgInt n } }

@ tval s t → PgVal { ^ @ PgVal { PgText ( string_from t ) } }

@ bytes_of s x → ( Vec u ) { : ( Vec u ) v ( vec_new [u] ) ( pgw_put_raw v x ) ^ v }

@ params1 PgVal a → ( Vec PgVal ) {
    : ( Vec PgVal ) v ( vec_new [PgVal] )
    ( vec_push [PgVal] v a )
    ^ v
}

@ params2 PgVal a PgVal b → ( Vec PgVal ) {
    : ( Vec PgVal ) v ( vec_new [PgVal] )
    ( vec_push [PgVal] v a )
    ( vec_push [PgVal] v b )
    ^ v
}

// Parameter sets {start}, {start+1}, … — n of them, one integer each.
@ int_sets i start i n → ( Vec ( Vec PgVal ) ) {
    : ( Vec ( Vec PgVal ) ) sets ( vec_with_cap [( Vec PgVal )] n )
    : ~ i k 0
    ~ < k n { ( vec_push [( Vec PgVal )] sets ( params1 ( ival + start k ) ) ) = k + k 1 }
    ^ sets
}

@ is_kind PgError e s name → b { ^ != 0 ( nurl_str_eq ( pg_err_name e ) name ) }

// The retry advice of an error with SQLSTATE 40001: 0 safe, 1 unknown.
@ retry_is [A] ! A PgError r i want → b { ^ ( advice_is [A] r `40001` want ) }

// …of any error: 2 no.
@ advice_is [A] ! A PgError r s sqlstate i want → b {
    ?? r {
        T _ → { ^ F }
        F e → { ^ & ( pg_err_is e sqlstate ) == want ?? ( pg_err_retry e ) { PgRetrySafe → 0 PgRetryUnknown → 1 PgRetryNo → 2 } }
    }
}

// A cell, with NULL and an error both F (a row that is not there too).
@ cell_i PgResult r i row i col → ?i {
    ? >= row . r nrows { ^ @ ?i { F 0 } } {}
    ^ ?? ( pg_get_i ( pg_row r row ) col ) { T o → o F _ → @ ?i { F 0 } }
}

@ cell_f PgResult r i row i col → ?f {
    ? >= row . r nrows { ^ @ ?f { F 0.0 } } {}
    ^ ?? ( pg_get_f ( pg_row r row ) col ) { T o → o F _ → @ ?f { F 0.0 } }
}

@ cell_b PgResult r i row i col → ?b {
    ? >= row . r nrows { ^ @ ?b { F F } } {}
    ^ ?? ( pg_get_b ( pg_row r row ) col ) { T o → o F _ → @ ?b { F F } }
}

@ cell_s PgResult r i row i col → ?String {
    ? >= row . r nrows { ^ @ ?String { F } } {}
    ^ ?? ( pg_get_s ( pg_row r row ) col ) { T o → o F _ → @ ?String { F } }
}

@ cell_bytes PgResult r i row i col → ?( Vec u ) {
    ? >= row . r nrows { ^ @ ?( Vec u ) { F } } {}
    ^ ?? ( pg_get_bytes ( pg_row r row ) col ) { T o → o F _ → @ ?( Vec u ) { F } }
}

@ cell_ts PgResult r i row i col → ?i {
    ? >= row . r nrows { ^ @ ?i { F 0 } } {}
    ^ ?? ( pg_get_ts ( pg_row r row ) col ) { T o → o F _ → @ ?i { F 0 } }
}

@ cell_date PgResult r i row i col → ?i {
    ? >= row . r nrows { ^ @ ?i { F 0 } } {}
    ^ ?? ( pg_get_date ( pg_row r row ) col ) { T o → o F _ → @ ?i { F 0 } }
}

@ null_at PgResult r i row i col → b { ^ ?? ( pg_is_null ( pg_row r row ) col ) { T x → x F _ → F } }

@ is_bad [A] ! ? A PgError r → b { ^ ?? r { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgBadValue` ) } }

// How many rows hold a time, its microseconds, a date and its days that agree.
@ times_right PgResult r → i {
    : ~ i good 0
    : ~ i k 0
    ~ < k . r nrows {
        : i us ?? ( cell_i r k 1 ) { T x → x F → -1 }
        : i day ?? ( cell_i r k 3 ) { T x → x F → -1 }
        ? & ( opt_i_is ( cell_ts r k 0 ) us ) ( opt_i_is ( cell_date r k 2 ) day ) { = good + good 1 } {}
        = k + k 1
    }
    ^ good
}

// How many of `rs` hold (start + k) * f, k their place: every one when
// each result is its own run's, in order.
@ count_times ( Vec PgResult ) rs i start i f → i {
    : i n ( vec_len [PgResult] rs )
    : ~ i good 0
    : ~ i k 0
    ~ < k n {
        ? ( opt_i_is ( cell_i ( vec_at [PgResult] rs k ) 0 0 ) * + start k f ) { = good + good 1 } {}
        = k + k 1
    }
    ^ good
}

// The value of a one-cell query, as an integer (-1 on failure).
@ one_int PgConn c s sql sink ( Vec PgVal ) ps → i {
    ?? ( pg_query_vec c sql ps ) {
        T r → { ?? ( cell_i r 0 0 ) { T x → ^ x F → ^ -1 } }
        F e → { ( nurl_print `  ` ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) ^ -1 }
    }
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : Dsn d @ Dsn {
        ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
        ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
        ( env_or `PSQL_TEST_USER` `postgres` )
        ( env_or `PSQL_TEST_PASSWORD` `` )
        ( env_or `PSQL_TEST_DB` `postgres` )
    }

    // ── connection URI ──
    ?? ( connect_url ( string_data ( dsn_url d `require` ) ) ) {
        T c → { ( ok `url: a postgres:// URI connects, sslmode=require over TLS` & ( pg_conn_tls c ) == ( one_int c `SELECT 7` ( vec_new [PgVal] ) ) 7 ) }
        F e → { ( ok `url: a postgres:// URI connects, sslmode=require over TLS` F ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `\n` ) }
    }
    ?? ( connect_url ( string_data ( dsn_url d `disable` ) ) ) {
        T c → { ( ok `url: sslmode=disable stays plaintext` ! ( pg_conn_tls c ) ) }
        F e → { ( ok `url: sslmode=disable stays plaintext` F ) }
    }
    : ~ PgConfig named ( config d # PgSslMode PgSslRequire )
    = . named application_name ( string_from `nurl test` )
    ?? ( pg_connect named ) {
        T c → { ( ok `application_name reaches the server` ?? ( _pg_script c `SELECT application_name FROM pg_stat_activity WHERE pid = pg_backend_pid()` ) { T r → ( opt_s_is ( cell_s r 0 0 ) `nurl test` ) F _ → F } ) }
        F _ → { ( ok `application_name reaches the server` F ) }
    }

    // ── sslmode, SCRAM ──
    ?? ( connect d # PgSslMode PgSslDisable ) {
        T c → { ( ok `disable: plaintext SCRAM login` ! ( pg_conn_tls c ) ) }
        F e → { ( ok `disable: plaintext SCRAM login` F ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `\n` ) }
    }
    ?? ( connect d # PgSslMode PgSslRequire ) {
        T c → { ( ok `require: TLS` ( pg_conn_tls c ) ) }
        F e → { ( ok `require: TLS` F ) }
    }
    ?? ( connect d # PgSslMode PgSslPrefer ) {
        T c → { ( ok `prefer: TLS when offered` ( pg_conn_tls c ) ) }
        F e → { ( ok `prefer: TLS when offered` F ) }
    }
    ?? ( connect d # PgSslMode PgSslVerifyFull ) {
        T c → { ( ok `verify-full refuses a self-signed certificate` F ) }
        F e → { ( ok `verify-full refuses a self-signed certificate` ?? . e kind { PgTls → T _ → F } ) }
    }
    : Dsn bad @ Dsn { ( string_clone . d host ) . d port ( string_clone . d user ) ( string_from `wrong password` ) ( string_clone . d db ) }
    ?? ( connect bad # PgSslMode PgSslRequire ) {
        T c → { ( ok `a wrong password is refused` F ) }
        F e → { ( ok `a wrong password is refused` ?? . e kind { PgServerError → T PgAuth → T _ → F } ) }
    }

    : PgConn c ?? ( connect d # PgSslMode PgSslRequire ) { T x → x F e → { ( nurl_print `connect failed\n` ) ^ 1 } }

    // ── the simple protocol: a script ──
    ( ok `script` ( q c `DROP TABLE IF EXISTS nurl_t; CREATE TABLE nurl_t (id int4 PRIMARY KEY, small int2, big int8, name text, score float8, ratio float4, flag bool, born date, seen timestamptz, at timestamp, uid uuid, blob bytea, amount numeric, note varchar(40))` ) )
    ?? ( _pg_script c `SELECT 1 AS a; SELECT 2 AS b, 'x' AS c` ) {
        T r → { ( ok `script: the last statement's rows` & == . r ncols 2 ( opt_s_is ( cell_s r 0 1 ) `x` ) ) }
        F _ → { ( ok `script: the last statement's rows` F ) }
    }
    ?? ( _pg_script c `SELECT 42::int8 AS n, NULL::text AS z, true AS t` ) {
        T r → {
            ( ok `simple: text cells decode as integers` ( opt_i_is ( cell_i r 0 0 ) 42 ) )
            ( ok `simple: NULL` ( null_at r 0 1 ) )
            ( ok `simple: bool from t` ?? ( cell_b r 0 2 ) { T x → x F → F } )
        }
        F _ → { ( ok `simple select` F ) }
    }

    // ── typed parameters into every column, binary cells back ──
    : ( Vec PgVal ) row ( vec_new [PgVal] )
    ( vec_push [PgVal] row ( ival 1 ) )
    ( vec_push [PgVal] row ( ival -32768 ) )
    ( vec_push [PgVal] row ( ival 9007199254740993 ) )
    ( vec_push [PgVal] row ( tval `O'Brien'); DROP TABLE nurl_t; --` ) )
    ( vec_push [PgVal] row @ PgVal { PgFloat 2.5 } )
    ( vec_push [PgVal] row @ PgVal { PgFloat 0.1 } )
    ( vec_push [PgVal] row @ PgVal { PgBool T } )
    ( vec_push [PgVal] row @ PgVal { PgDate 19782 } )
    ( vec_push [PgVal] row @ PgVal { PgTimestamp 1709210096500000 } )
    ( vec_push [PgVal] row ( tval `1999-12-31 23:59:59.999999` ) )
    ( vec_push [PgVal] row ( tval `01234567-89ab-cdef-fedc-ba9876543210` ) )
    : ( Vec u ) blob ( vec_new [u] )
    ( vec_push [u] blob # u 0 ) ( vec_push [u] blob # u 255 ) ( vec_push [u] blob # u 10 )
    ( vec_push [PgVal] row @ PgVal { PgBytes blob } )
    ( vec_push [PgVal] row ( ival 12345678901234 ) )
    ( vec_push [PgVal] row @ PgVal { PgNull } )
    ?? ( pg_query_vec c `INSERT INTO nurl_t VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)` row ) {
        T r → { ( ok `insert with typed parameters` == ( pg_result_affected r ) 1 ) }
        F e → { ( ok `insert with typed parameters` F ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) }
    }
    ?? ( pg_query_vec c `SELECT id, small, big, name, score, ratio, flag, born, seen, at, uid, blob, amount, note FROM nurl_t WHERE id = $1` ( params1 ( ival 1 ) ) ) {
        T r → {
            ( ok `one row back` == . r nrows 1 )
            ( ok `int4` ( opt_i_is ( cell_i r 0 0 ) 1 ) )
            ( ok `int2 at its minimum` ( opt_i_is ( cell_i r 0 1 ) -32768 ) )
            ( ok `int8 past 2^53` ( opt_i_is ( cell_i r 0 2 ) 9007199254740993 ) )
            ( ok `text stored verbatim (no interpolation)` ( opt_s_is ( cell_s r 0 3 ) `O'Brien'); DROP TABLE nurl_t; --` ) )
            ( ok `float8` ?? ( cell_f r 0 4 ) { T x → == x 2.5 F → F } )
            ( ok `float4 renders shortest` ( opt_s_is ( cell_s r 0 5 ) `0.1` ) )
            ( ok `bool` ?? ( cell_b r 0 6 ) { T x → x F → F } )
            ( ok `date` ( opt_i_is ( cell_date r 0 7 ) 19782 ) )
            ( ok `date renders` ( opt_s_is ( cell_s r 0 7 ) `2024-02-29` ) )
            ( ok `timestamptz` ( opt_i_is ( cell_ts r 0 8 ) 1709210096500000 ) )
            ( ok `timestamptz renders in UTC` ( opt_s_is ( cell_s r 0 8 ) `2024-02-29 12:34:56.5+00` ) )
            ( ok `timestamp from text` ( opt_s_is ( cell_s r 0 9 ) `1999-12-31 23:59:59.999999` ) )
            ( ok `uuid` ( opt_s_is ( cell_s r 0 10 ) `01234567-89ab-cdef-fedc-ba9876543210` ) )
            ( ok `bytea binary` ?? ( cell_bytes r 0 11 ) { T v → & == ( vec_len [u] v ) 3 == # i ( vec_at [u] v 1 ) 255 F → F } )
            ( ok `numeric comes as text` ( opt_s_is ( cell_s r 0 12 ) `12345678901234` ) )
            ( ok `numeric as a float` ?? ( cell_f r 0 12 ) { T x → == x 12345678901234.0 F → F } )
            ( ok `NULL varchar` ( null_at r 0 13 ) )
            ( ok `binary formats were asked for` & == ( pg_result_col_type r 0 ) PG_INT4 == ( pg_result_col_fmt r 0 ) 1 )
            ( ok `text format for numeric` == ( pg_result_col_fmt r 12 ) 0 )
        }
        F e → { ( ok `select with a parameter` F ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) }
    }
    // The server infers each parameter's type; a value is sent the way that type takes it.
    ( ok `int into a numeric expression` == ( one_int c `SELECT ($1::numeric * 2)::int8` ( params1 ( ival 21 ) ) ) 42 )
    ( ok `text into an int4` == ( one_int c `SELECT $1::int4 + 1` ( params1 ( tval `41` ) ) ) 42 )
    ( ok `int2 out of range is the server's error` ( fails_with ( pg_query_vec c `SELECT $1::int2` ( params1 ( ival 70000 ) ) ) `22003` ) )
    ( ok `the connection is still usable` == ( one_int c `SELECT $1::int8` ( params1 ( ival 7 ) ) ) 7 )

    // ── the statement cache ──
    : i n0 ( pg_conn_stmt_count c )
    ( ok `cached: the same SQL again` == ( one_int c `SELECT $1::int8` ( params1 ( ival 8 ) ) ) 8 )
    ( ok `…prepared once` == ( pg_conn_stmt_count c ) n0 )
    ( pg_conn_set_stmt_cache c 2 )
    ( ok `bounded: a` == ( one_int c `SELECT $1::int8 + 100` ( params1 ( ival 1 ) ) ) 101 )
    ( ok `bounded: b` == ( one_int c `SELECT $1::int8 + 200` ( params1 ( ival 1 ) ) ) 201 )
    ( ok `bounded: c` == ( one_int c `SELECT $1::int8 + 300` ( params1 ( ival 1 ) ) ) 301 )
    ( ok `bounded: at most 2 kept` <= ( pg_conn_stmt_count c ) 2 )
    ?? ( _pg_script c `SELECT count(*) FROM pg_prepared_statements` ) {
        T r → { ( ok `bounded: the evicted ones closed on the server` <= ?? ( cell_i r 0 0 ) { T x → x F → 99 } 2 ) }
        F _ → { ( ok `prepared statements` F ) }
    }
    ( ok `evicted, then needed again` == ( one_int c `SELECT $1::int8 + 100` ( params1 ( ival 2 ) ) ) 102 )
    // A table changing shape under a cached statement: prepared again.
    ( ok `stale: setup` ( q c `DROP TABLE IF EXISTS nurl_s; CREATE TABLE nurl_s (a int4); INSERT INTO nurl_s VALUES (5)` ) )
    ?? ( pg_query_vec c `SELECT * FROM nurl_s WHERE a = $1` ( params1 ( ival 5 ) ) ) { T r → { ( ok `stale: first run` == . r ncols 1 ) } F _ → { ( ok `stale: first run` F ) } }
    ( ok `stale: alter` ( q c `ALTER TABLE nurl_s ADD COLUMN b text DEFAULT 'x'` ) )
    ?? ( pg_query_vec c `SELECT * FROM nurl_s WHERE a = $1` ( params1 ( ival 5 ) ) ) {
        T r → { ( ok `stale: re-prepared, new shape` & == . r ncols 2 ( opt_s_is ( cell_s r 0 1 ) `x` ) ) }
        F e → { ( ok `stale: re-prepared, new shape` F ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) }
    }
    // The same for a batch: every run of the stale statement failed alike,
    // so the batch is prepared afresh and run again, whole.
    ?? ( pg_query_many c `SELECT * FROM nurl_s WHERE a = $1` ( int_sets 5 2 ) ) {
        T rs → { ( ok `stale many: first batch` & == ( vec_len [PgResult] rs ) 2 == . ( vec_at [PgResult] rs 0 ) ncols 2 ) }
        F _ → { ( ok `stale many: first batch` F ) }
    }
    ( ok `stale many: alter` ( q c `ALTER TABLE nurl_s ADD COLUMN c int4 DEFAULT 9` ) )
    ?? ( pg_query_many c `SELECT * FROM nurl_s WHERE a = $1` ( int_sets 5 2 ) ) {
        T rs → { ( ok `stale many: re-prepared, new shape` & == ( vec_len [PgResult] rs ) 2 & == . ( vec_at [PgResult] rs 0 ) ncols 3 ( opt_i_is ( cell_i ( vec_at [PgResult] rs 0 ) 0 2 ) 9 ) ) }
        F e → { ( ok `stale many: re-prepared, new shape` F ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) }
    }
    // A function's own error with the code of a stale statement: run once.
    ( ok `not stale: setup` ( q c `CREATE SEQUENCE nurl_ran; CREATE FUNCTION nurl_0a(n int8) RETURNS int8 LANGUAGE plpgsql AS $$ BEGIN PERFORM nextval('nurl_ran'); IF n > 1 THEN RAISE EXCEPTION 'no' USING ERRCODE = '0A000'; END IF; RETURN n; END $$` ) )
    ( ok `not stale: cached` == ( one_int c `SELECT nurl_0a($1)` ( params1 ( ival 1 ) ) ) 1 )
    ( ok `not stale: the function's error` ?? ( pg_query_vec c `SELECT nurl_0a($1)` ( params1 ( ival 2 ) ) ) { T _ → F F e → ( pg_err_is e `0A000` ) } )
    ( ok `not stale: …in a batch` ?? ( pg_query_many c `SELECT nurl_0a($1)` ( int_sets 2 1 ) ) { T _ → F F e → ( pg_err_is e `0A000` ) } )
    ( ok `not stale: it ran three times, not five` == ( one_int c `SELECT last_value FROM nurl_ran` ( vec_new [PgVal] ) ) 3 )
    // …and with a domain's check, which runs before the statement does.
    ( ok `not stale: a domain` ( q c `CREATE FUNCTION nurl_0b(n int8) RETURNS bool LANGUAGE plpgsql AS $$ BEGIN PERFORM nurl_0a(n); RETURN true; END $$; CREATE DOMAIN nurl_d AS int8 CHECK (nurl_0b(VALUE)); SELECT setval('nurl_ran', 1)` ) )
    ( ok `not stale: …cached` == ( one_int c `SELECT $1::nurl_d` ( params1 ( ival 1 ) ) ) 1 )
    : i ran ( one_int c `SELECT last_value FROM nurl_ran` ( vec_new [PgVal] ) )
    ( ok `not stale: …its error` ?? ( pg_query_vec c `SELECT $1::nurl_d` ( params1 ( ival 2 ) ) ) { T _ → F F e → ( pg_err_is e `0A000` ) } )
    ( ok `not stale: …in a batch` ?? ( pg_query_many c `SELECT $1::nurl_d` ( int_sets 2 1 ) ) { T _ → F F e → ( pg_err_is e `0A000` ) } )
    ( ok `not stale: …once each` == ( one_int c `SELECT last_value FROM nurl_ran` ( vec_new [PgVal] ) ) + ran 2 )
    ( ok `not stale: clean up` ( q c `DROP DOMAIN nurl_d; DROP FUNCTION nurl_0b(int8); DROP FUNCTION nurl_0a(int8); DROP SEQUENCE nurl_ran` ) )
    ( ok `DEALLOCATE ALL under the cache` ( q c `DEALLOCATE ALL` ) )
    ( ok `…prepared again` == ( one_int c `SELECT $1::int8 + 100` ( params1 ( ival 3 ) ) ) 103 )
    ( pg_conn_set_stmt_cache c 0 )
    ( ok `no cache: unnamed statements` == ( one_int c `SELECT $1::int8 * 3` ( params1 ( ival 3 ) ) ) 9 )
    ( ok `no cache: none kept` == ( pg_conn_stmt_count c ) 0 )
    ( pg_conn_set_stmt_cache c 64 )

    // ── errors and transactions ──
    ?? ( pg_query_vec c `SELEKT 1` ( vec_new [PgVal] ) ) {
        T _ → { ( ok `syntax error` F ) }
        F e → { ( ok `syntax error` & & ?? . e kind { PgServerError → T _ → F } ( pg_err_is e `42601` ) == . ( pg_err_info e ) position 1 ) }
    }
    // What a violated constraint says of itself.
    ( ok `errors: setup` ( q c `DROP TABLE IF EXISTS nurl_e; CREATE TABLE nurl_e (a int4 CONSTRAINT nurl_e_once UNIQUE, b int4 NOT NULL); INSERT INTO nurl_e VALUES (1, 1)` ) )
    ?? ( pg_query_vec c `INSERT INTO nurl_e VALUES ($1, 1)` ( params1 ( ival 1 ) ) ) {
        T _ → { ( ok `errors: a unique violation` F ) }
        F e → {
            : PgNotice n ( pg_err_info e )
            ( ok `errors: a unique violation` ( pg_err_is e `23505` ) )
            ( ok `errors: …names its constraint and table` & & ( str_is . n constraint `nurl_e_once` ) ( str_is . n table `nurl_e` ) ( str_is . n schema `public` ) )
            ( ok `errors: …and the values, in the detail` ?? ( string_index_of . n detail `(a)=(1)` ) { T _ → T F → F } )
            ( ok `errors: …and doing it again is no use` ?? ( pg_err_retry e ) { PgRetryNo → T _ → F } )
        }
    }
    ?? ( pg_query_vec c `INSERT INTO nurl_e VALUES ($1, NULL)` ( params1 ( ival 2 ) ) ) {
        T _ → { ( ok `errors: a NULL names its column` F ) }
        F e → { ( ok `errors: a NULL names its column` & ( pg_err_is e `23502` ) ( str_is . ( pg_err_info e ) column `b` ) ) }
    }
    // Whether the whole request may be done again, when a part of it may have
    // been committed. nurl_fail(2) fails as a serialization failure does.
    ( ok `retry: setup` ( q c `CREATE OR REPLACE FUNCTION nurl_fail(x int4) RETURNS int4 LANGUAGE plpgsql AS $$ BEGIN IF x = 2 THEN RAISE EXCEPTION 'again' USING ERRCODE = '40001'; END IF; RETURN x; END $$; CREATE OR REPLACE PROCEDURE nurl_part() LANGUAGE plpgsql AS $$ BEGIN DELETE FROM nurl_e; COMMIT; PERFORM nurl_fail(2); END $$` ) )
    ( ok `retry: one statement` ( retry_is [PgResult] ( pg_query_vec c `SELECT nurl_fail($1)` ( params1 ( ival 2 ) ) ) 0 ) )
    ( ok `retry: a script that committed nothing` & ( retry_is [PgResult] ( _pg_script c ` select nurl_fail(2)` ) 0 ) ( retry_is [PgResult] ( _pg_script c `INSERT INTO nurl_e VALUES (20, 1); SELECT nurl_fail(2)` ) 0 ) )
    ( ok `retry: a script that committed a part` & ( retry_is [PgResult] ( _pg_script c `BEGIN; INSERT INTO nurl_e VALUES (21, 1); COMMIT; SELECT nurl_fail(2)` ) 1 ) == ( one_int c `SELECT count(*) FROM nurl_e WHERE a = 21` ( vec_new [PgVal] ) ) 1 )
    ( ok `retry: …also when it fails inside its next transaction` & ( retry_is [PgResult] ( _pg_script c `BEGIN; COMMIT; BEGIN; SELECT nurl_fail(2)` ) 1 ) ( q c `ROLLBACK` ) )
    ( ok `retry: a procedure that committed a part` & ( retry_is [PgResult] ( pg_query_vec c `CALL nurl_part()` ( vec_new [PgVal] ) ) 1 ) == ( one_int c `SELECT count(*) FROM nurl_e` ( vec_new [PgVal] ) ) 0 )
    ( ok `retry: …the same as a script` ( retry_is [PgResult] ( _pg_script c `CALL nurl_part()` ) 1 ) )
    ( ok `retry: a DO that committed a part` ( retry_is [PgResult] ( _pg_script c `DO $$ BEGIN COMMIT; PERFORM nurl_fail(2); END $$` ) 1 ) )
    : ( Vec ( Vec PgVal ) ) mixed ( vec_new [( Vec PgVal )] )
    ( vec_push [( Vec PgVal )] mixed ( params1 ( ival 30 ) ) ) ( vec_push [( Vec PgVal )] mixed ( params1 ( ival 2 ) ) ) ( vec_push [( Vec PgVal )] mixed ( params1 ( ival 31 ) ) )
    ( ok `retry: a batch, of which the other runs were committed` & ( retry_is [( Vec PgResult )] ( pg_query_many c `INSERT INTO nurl_e VALUES (nurl_fail($1), 1)` mixed ) 1 ) == ( one_int c `SELECT count(*) FROM nurl_e` ( vec_new [PgVal] ) ) 2 )
    : ( Vec ( Vec PgVal ) ) none ( vec_new [( Vec PgVal )] )
    ( vec_push [( Vec PgVal )] none ( params1 ( ival 2 ) ) ) ( vec_push [( Vec PgVal )] none ( params1 ( ival 2 ) ) )
    ( ok `retry: a batch of which nothing ran` ( retry_is [( Vec PgResult )] ( pg_query_many c `INSERT INTO nurl_e VALUES (nurl_fail($1), 1)` none ) 0 ) )
    ( ok `retry: begin` & ( q c `DELETE FROM nurl_e` ) ( q c `BEGIN` ) )
    ( ok `retry: a batch in a transaction` ( retry_is [( Vec PgResult )] ( pg_query_many c `INSERT INTO nurl_e VALUES (nurl_fail($1), 1)` mixed ) 0 ) )
    ( ok `retry: …left nothing` & ( q c `ROLLBACK` ) == ( one_int c `SELECT count(*) FROM nurl_e` ( vec_new [PgVal] ) ) 0 )
    // An error that would come again, after a part was committed.
    ( ok `retry: a script that committed a part, and an error that stays` & ( advice_is [PgResult] ( _pg_script c `BEGIN; INSERT INTO nurl_e VALUES (50, 1); COMMIT; SELECT 1/0` ) `22012` 1 ) ( advice_is [PgResult] ( _pg_script c `INSERT INTO nurl_e VALUES (51, 1); SELECT 1/0` ) `22012` 2 ) )
    : ( Vec ( Vec PgVal ) ) again ( vec_new [( Vec PgVal )] )
    ( vec_push [( Vec PgVal )] again ( params1 ( ival 50 ) ) ) ( vec_push [( Vec PgVal )] again ( params1 ( ival 52 ) ) )
    ( ok `retry: a batch that committed a part, and an error that stays` ( advice_is [( Vec PgResult )] ( pg_query_many c `INSERT INTO nurl_e VALUES ($1, 1)` again ) `23505` 1 ) )
    ( ok `retry: …and once nothing of it was` ( advice_is [( Vec PgResult )] ( pg_query_many c `INSERT INTO nurl_e VALUES ($1, 1)` again ) `23505` 2 ) )
    ( ok `retry: a table that is there already` & ( advice_is [PgResult] ( _pg_script c `CREATE TABLE nurl_e (a int4)` ) `42P07` 2 ) ( advice_is [PgResult] ( _pg_script c `CREATE TABLE nurl_e2 (a int4); CREATE TABLE nurl_e (a int4)` ) `42P07` 2 ) )
    ( ok `retry: …behind a comment` ( advice_is [PgResult] ( _pg_script c `-- why\n/* a /* nested */ one */ ; DO $$ BEGIN COMMIT; PERFORM 1/0; END $$` ) `22012` 1 ) )
    : String cr ( string_from `-- why` )
    ( string_push_char cr 13 )
    ( string_push_str cr `DO $$ BEGIN\nINSERT INTO nurl_e VALUES (30, 1); COMMIT; PERFORM nurl_fail(2); END $$` )
    ( ok `retry: …behind one that a carriage return ends` ( retry_is [PgResult] ( _pg_script c ( string_data cr ) ) 1 ) )
    ( ok `retry: …with parameters` ( advice_is [PgResult] ( pg_query c `/* trace */ DO $$ BEGIN COMMIT; PERFORM 1/0; END $$` [PgVal |] ) `22012` 1 ) )
    ( ok `retry: a script that left a prepared statement` ( retry_is [PgResult] ( _pg_script c `PREPARE nurl_ps AS SELECT 1; SELECT nurl_fail(2)` ) 1 ) )
    ( ok `retry: …and one that dropped it` ( retry_is [PgResult] ( _pg_script c `DEALLOCATE nurl_ps; SELECT nurl_fail(2)` ) 1 ) )
    ( ok `retry: a DO that committed a part, and an error that stays` ( advice_is [PgResult] ( _pg_script c `DO $$ BEGIN COMMIT; PERFORM 1/0; END $$` ) `22012` 1 ) )
    ( ok `retry: empty again` ( q c `DELETE FROM nurl_e` ) )
    // A transaction that fails as it commits: at the Sync, or at its COMMIT.
    ( ok `retry: a deferred check` ( q c `CREATE OR REPLACE FUNCTION nurl_late() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM nurl_fail(2); RETURN NULL; END $$; CREATE CONSTRAINT TRIGGER nurl_late AFTER INSERT ON nurl_e DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION nurl_late()` ) )
    ( ok `retry: failed as it committed` ( retry_is [PgResult] ( pg_query_vec c `INSERT INTO nurl_e VALUES ($1, 1)` ( params1 ( ival 40 ) ) ) 0 ) )
    ( ok `retry: failed at COMMIT` & & ( q c `BEGIN` ) ( q c `INSERT INTO nurl_e VALUES (41, 1)` ) ( retry_is [PgResult] ( _pg_script c `COMMIT` ) 0 ) )
    ( ok `retry: …and nothing is there` & == ( pg_conn_txn_status c ) 73 == ( one_int c `SELECT count(*) FROM nurl_e` ( vec_new [PgVal] ) ) 0 )
    ( ok `retry: clean up` ( q c `DROP TRIGGER nurl_late ON nurl_e; DROP FUNCTION nurl_late(); DROP PROCEDURE nurl_part(); DROP FUNCTION nurl_fail(int4)` ) )

    ( ok `begin` ( q c `BEGIN` ) )
    ( ok `in a transaction` == ( pg_conn_txn_status c ) 84 )
    ( ok `an error inside it` ! ( q c `SELECT 1/0` ) )
    ( ok `…fails the transaction` == ( pg_conn_txn_status c ) 69 )
    ( ok `rollback` ( q c `ROLLBACK` ) )
    ( ok `idle again` == ( pg_conn_txn_status c ) 73 )

    // ── many rows, both protocols ──
    ?? ( pg_query_vec c `SELECT g, g * 2 FROM generate_series(1, $1::int4) g` ( params1 ( ival 50000 ) ) ) {
        T r → {
            : ~ i sum 0
            : ~ i k 0
            ~ < k . r nrows { = sum + sum ?? ( cell_i r k 1 ) { T x → x F → 0 } = k + k 1 }
            ( ok `50000 binary rows` & == . r nrows 50000 == sum 2500050000 )
        }
        F _ → { ( ok `50000 binary rows` F ) }
    }
    ?? ( _pg_script c `SELECT g FROM generate_series(1, 50000) g` ) {
        T r → {
            : ~ i sum 0
            : ~ i k 0
            ~ < k . r nrows { = sum + sum ?? ( cell_i r k 0 ) { T x → x F → 0 } = k + k 1 }
            ( ok `50000 text rows` == sum 1250025000 )
        }
        F _ → { ( ok `50000 text rows` F ) }
    }

    // ── the pool: fibers ──
    // Without TLS: the pool grows from several workers at once, which NURL
    // 0.105.0 does not survive with it (README, Limitations).
    : PgPool pool ( pg_pool ( config d # PgSslMode PgSslDisable ) @ PoolCfg { 1 3 10000 60000 } )
    ( ok `pool fill` ?? ( pg_pool_fill pool ) { T _ → T F _ → F } )
    : Atomic good ( atomic_new 0 )
    : Atomic most ( atomic_new 0 )
    ( runtime_init 4 )
    : ~ i f 0
    ~ < f 12 {
        : i me f
        ( spawn \ → v {
            : ~ i k 0
            ~ < k 20 {
                ?? ( pg_session pool ) {
                    T s → {
                        ? == ( one_int . s conn `SELECT $1::int8 + $2::int8` ( params2 ( ival me ) ( ival k ) ) ) + me k { ( atomic_add good 1 ) } {}
                        ( atomic_max most ( pg_pool_live pool ) )
                    }
                    F _ → {}
                }
                = k + k 1
            }
        } )
        = f + f 1
    }
    ( runtime_run )
    ( ok `pool on fibers: every query` == ( atomic_load good ) 240 )
    ( ok `pool on fibers: never more than max` <= ( atomic_load most ) 3 )

    // ── the pool: threads ──
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i t 0
    ~ < t 4 {
        : i me + t 100
        ?? ( thread_spawn \ → v {
            : ~ i k 0
            ~ < k 10 {
                ?? ( pg_session pool ) {
                    T s → {
                        ? == ( one_int . s conn `SELECT $1::int8 + $2::int8` ( params2 ( ival me ) ( ival k ) ) ) + me k { ( atomic_add good 1 ) } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
        } ) { T th → { ( vec_push [Thread] ts th ) } F _ → {} }
        = t + t 1
    }
    ~ th ts { ( thread_join th ) }
    ( ok `pool on threads: every query` == ( atomic_load good ) 280 )
    ( ok `pool: never more than max` <= ( pg_pool_live pool ) 3 )

    // ── values written where they are used ──
    ?? ( pg_query c `SELECT $1::int8 + 1, $2::text, $3::bool, $4::float8, $5::text, $6::date, $7::timestamptz, $8::bytea` [PgVal | ( pg_i 41 ) ( pg_s `O'Brien; DROP TABLE nurl_t` ) ( pg_b T ) ( pg_f 2.5 ) ( pg_null ) ( pg_date 0 ) ( pg_ts 1000000 ) ( pg_bytes ( bytes_of `raw` ) )] ) {
        T r → {
            ( ok `values: integer, text, bool, float` & & & ( opt_i_is ( cell_i r 0 0 ) 42 ) ( opt_s_is ( cell_s r 0 1 ) `O'Brien; DROP TABLE nurl_t` ) ( opt_s_is ( cell_s r 0 2 ) `t` ) ( opt_s_is ( cell_s r 0 3 ) `2.5` ) )
            ( ok `values: NULL, date, timestamptz, bytea` & & & ( null_at r 0 4 ) ( opt_s_is ( cell_s r 0 5 ) `1970-01-01` ) ( opt_i_is ( cell_ts r 0 6 ) 1000000 ) ( opt_s_is ( cell_s r 0 7 ) `\\x726177` ) )
        }
        F e → { ( ok `values: every constructor` F ) ( nurl_print ( string_data ( pg_err_text e ) ) ) }
    }
    ( ok `no values` ?? ( pg_query c `SELECT 5::int8` [PgVal |] ) { T r → ( opt_i_is ( cell_i r 0 0 ) 5 ) F _ → F } )
    ( ok `pg_exec: the rows changed` ?? ( pg_exec c `INSERT INTO nurl_s (a) SELECT g FROM generate_series(1000, $1::int4) g` [PgVal | ( pg_i 1006 )] ) { T n → == n 7 F _ → F } )
    ( ok `pg_exec: the error` ?? ( pg_exec c `SELECT 1 / $1::int4` [PgVal | ( pg_i 0 )] ) { T _ → F F e → ( pg_err_is e `22012` ) } )
    ( ok `pg_exec: a statement that changes no rows` ?? ( pg_exec c `CREATE TABLE IF NOT EXISTS nurl_t (a int4)` [PgVal |] ) { T n → == n 0 F _ → F } )
    ( ok `too few values is the server's error` ?? ( pg_query c `SELECT $1::int4 + $2::int4` [PgVal | ( pg_i 1 )] ) { T _ → F F e → ( pg_err_is e `08P01` ) } )
    ( ok `two statements in one query are the server's error` ?? ( pg_query c `SELECT 1; SELECT 2` [PgVal |] ) { T _ → F F e → ( pg_err_is e `42601` ) } )

    // ── a value, NULL and an error are three answers ──
    ?? ( pg_query c `SELECT 'x'::text AS word, NULL::int4, 'infinity'::timestamptz, '-infinity'::date, 1e30::numeric, 'tango'::text, '294276-12-31'::timestamp, 7::int4, '2024-01-01'::date` [PgVal |] ) {
        T r → {
            : PgRow row ( pg_row r 0 )
            ( ok `row: a word is no integer, and the error names the column, not the value` ?? ( pg_get_i row 0 ) {
                T _ → F
                F e → & ( str_is ( string_from ( pg_err_name e ) ) `PgBadValue` ) ( str_is ( pg_err_text e ) `column 0 ("word", type 25) does not hold an integer of 64 bits` )
            } )
            ( ok `row: NULL is no error` ?? ( pg_get_i row 1 ) { T o → ?? o { T _ → F F → T } F _ → F } )
            ( ok `row: a column that is not there` & ( is_bad [i] ( pg_get_i row 9 ) ) & ( is_bad [i] ( pg_get_i row -1 ) ) ?? ( pg_is_null row 9 ) { T _ → F F _ → T } )
            ( ok `row: infinity is no number` & ( is_bad [i] ( pg_get_ts row 2 ) ) & ( is_bad [i] ( pg_get_date row 3 ) ) ( is_bad [i] ( pg_get_ts row 3 ) ) )
            ( ok `row: infinity as text` & ( opt_s_is ( cell_s r 0 2 ) `infinity` ) ( opt_s_is ( cell_s r 0 3 ) `-infinity` ) )
            ( ok `row: a numeric past 64 bits is no integer, and is a float` & ( is_bad [i] ( pg_get_i row 4 ) ) ?? ( cell_f r 0 4 ) { T x → == x 1.0e30 F → F } )
            ( ok `row: a word with a t is no bool` ( is_bad [b] ( pg_get_b row 5 ) ) )
            ( ok `row: a time past 64 bits of microseconds` ( is_bad [i] ( pg_get_ts row 6 ) ) )
            ( ok `row: an integer is no bool, no bytes and no view` & ( is_bad [b] ( pg_get_b row 7 ) ) & ( is_bad [( Vec u )] ( pg_get_bytes row 7 ) ) ?? ( pg_get_view row 7 ) { T _ → F F _ → T } )
            ( ok `row: a text in place` ?? ( pg_get_view row 5 ) { T o → ?? o { T v → ( slice_bytes_eq v ( slice_of_str `tango` ) ) F → F } F _ → F } )
        }
        F e → { ( ok `row: the query` F ) ( nurl_print ( string_data ( pg_err_text e ) ) ) }
    }
    ( ok `row: no first row` ?? ( pg_query c `SELECT 1 WHERE false` [PgVal |] ) { T r → ?? ( pg_first r ) { T _ → F F → T } F _ → F } )

    // ── times, against the server's own arithmetic ──
    // 20000 times from 4700 BC past the year 10000: the binary form, and the
    // text form in two time zones, one with seconds in its old offsets.
    : s times `SELECT t, (extract(epoch FROM t) * 1000000)::int8, t::date, t::date - date '1970-01-01' FROM (SELECT timestamptz '4700-01-01 00:00:00+00 BC' + g * interval '317 days 3 hours 17 minutes 5.000123 seconds' AS t FROM generate_series(1, 20000) g) x`
    ( ok `times: binary, UTC` ( q c `SET TimeZone = 'UTC'` ) )
    ( ok `times: 20000 in binary` ?? ( pg_query c times [PgVal |] ) { T r → == ( times_right r ) 20000 F _ → F } )
    ( ok `times: 20000 as text` ?? ( _pg_script c times ) { T r → == ( times_right r ) 20000 F _ → F } )
    ( ok `times: Amsterdam` ( q c `SET TimeZone = 'Europe/Amsterdam'` ) )
    ?? ( pg_query c `SELECT ($1::text)::timestamptz = to_timestamp(1704067200), ($1::text)::timestamp = '2024-01-01 00:00:00'` [PgVal | ( pg_ts 1704067200000000 )] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            : b zoned ?? ( pg_get_b w 0 ) { T o → ?? o { T x → x F → F } F _ → F }
            : b plain ?? ( pg_get_b w 1 ) { T o → ?? o { T x → x F → F } F _ → F }
            ( ok `times: sent as text, the same moment in any zone` & zoned plain )
        }
        F _ → { ( ok `times: sent as text, the same moment in any zone` F ) }
    }
    ( ok `times: 20000 as text with offsets` ?? ( _pg_script c times ) { T r → == ( times_right r ) 20000 F _ → F } )
    ( ok `times: back` ( q c `RESET TimeZone` ) )

    // ── more parameters than the protocol can count ──
    : ( Vec PgVal ) flood ( vec_with_cap [PgVal] 65537 )
    : ~ i fk 0
    ~ < fk 65537 { ( vec_push [PgVal] flood ( ival fk ) ) = fk + fk 1 }
    ( ok `65537 parameters are refused before anything is sent` ?? ( pg_query_vec c `SELECT $1::int8` ( mem_dup flood ) ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgMisuse` ) } )
    : ( Vec ( Vec PgVal ) ) floods ( vec_new [( Vec PgVal )] )
    ( vec_push [( Vec PgVal )] floods ( params1 ( ival 1 ) ) )
    ( vec_push [( Vec PgVal )] floods flood )
    ( ok `and in one set of many` ?? ( pg_query_many c `SELECT $1::int8` floods ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgMisuse` ) } )
    ( ok `and the connection goes on` == ( one_int c `SELECT $1::int8` ( params1 ( ival 5 ) ) ) 5 )

    // ── pipelining: one connection, many fibers at once ──
    // Every fiber's answers are its own, an error stays with the request
    // that caused it, and a lost stream fails every request on its way.
    : PgConn shared ?? ( connect d # PgSslMode PgSslRequire ) {
        T x → x
        F _ → { ( nurl_print `connect failed\n` ) ^ 1 }
    }
    : Atomic mine_ok ( atomic_new 0 )
    : ~ i pf 0
    ~ < pf 16 {
        : i me + pf 1000
        : PgConn sc ( PgConn_share shared )
        : Atomic mo ( Atomic_share mine_ok )
        ( spawn \ → v {
            : ~ i k 0
            ~ < k 25 {
                : i x + * me 100 k
                ? == ( one_int sc `SELECT $1::int8 * 2` ( params1 ( ival x ) ) ) * x 2 { ( atomic_add mo 1 ) } {}
                = k + k 1
            }
        } )
        = pf + pf 1
    }
    ( runtime_run )
    ( ok `pipeline: 16 fibers on one connection, every answer its own` == ( atomic_load mine_ok ) 400 )

    : Atomic good_ok ( atomic_new 0 )
    : Atomic bad_failed ( atomic_new 0 )
    = pf 0
    ~ < pf 8 {
        : i me pf
        : PgConn sc ( PgConn_share shared )
        : Atomic go ( Atomic_share good_ok )
        : Atomic bf ( Atomic_share bad_failed )
        ( spawn \ → v {
            : ~ i k 0
            ~ < k 10 {
                ? == ( one_int sc `SELECT $1::int8 + 1` ( params1 ( ival + * me 10 k ) ) ) + + * me 10 k 1 { ( atomic_add go 1 ) } {}
                ?? ( _pg_script sc `SELECT 1 / 0` ) { T _ → {} F e → { ? != 0 ( nurl_str_eq ( pg_err_name e ) `PgServerError` ) { ( atomic_add bf 1 ) } {} } }
                = k + k 1
            }
        } )
        = pf + pf 1
    }
    ( runtime_run )
    ( ok `pipeline: interleaved with errors, every good query answered` == ( atomic_load good_ok ) 80 )
    ( ok `pipeline: every failing query fails alone` == ( atomic_load bad_failed ) 80 )
    ( ok `pipeline: the connection is still fine` & ( pg_conn_ok shared ) == ( one_int shared `SELECT $1::int8` ( params1 ( ival 7 ) ) ) 7 )

    // ── many runs of one statement, pipelined ──
    ?? ( pg_query_many shared `SELECT $1::int8 * 3` ( int_sets 0 50 ) ) {
        T rs → { ( ok `many: 50 runs, 50 results in order` & == ( vec_len [PgResult] rs ) 50 == ( count_times rs 0 3 ) 50 ) }
        F _ → { ( ok `many: 50 runs, 50 results in order` F ) }
    }
    ?? ( pg_query_many shared `SELECT $1::int8 * 3` ( vec_new [( Vec PgVal )] ) ) {
        T rs → { ( ok `many: no sets, no results` == ( vec_len [PgResult] rs ) 0 ) }
        F _ → { ( ok `many: no sets, no results` F ) }
    }
    // -2 … 2: the third run divides by zero.
    ?? ( pg_query_many shared `SELECT 10 / $1::int4` ( int_sets -2 5 ) ) {
        T _ → { ( ok `many: a failing run fails the call` F ) }
        F e → { ( ok `many: a failing run fails the call` != 0 ( nurl_str_eq ( pg_err_name e ) `PgServerError` ) ) }
    }
    ( ok `many: the connection is still fine` == ( one_int shared `SELECT $1::int8` ( params1 ( ival 5 ) ) ) 5 )
    : Atomic many_ok ( atomic_new 0 )
    = pf 0
    ~ < pf 8 {
        : i base * pf 100
        : PgConn sc ( PgConn_share shared )
        : Atomic mk ( Atomic_share many_ok )
        ( spawn \ → v {
            ?? ( pg_query_many sc `SELECT $1::int8 * 3` ( int_sets base 20 ) ) {
                T rs → { : i _n ( atomic_add mk ( count_times rs base 3 ) ) }
                F _ → {}
            }
        } )
        = pf + pf 1
    }
    ( runtime_run )
    ( ok `many: 8 fibers x 20 runs at once, every result its own` == ( atomic_load many_ok ) 160 )
    // With the cache off: prepared, run, and closed by the last run — and
    // what the cache held closed with it (the server's own count).
    ( pg_conn_set_stmt_cache shared 0 )
    ?? ( pg_query_many shared `SELECT $1::int8 + 100` ( int_sets 0 10 ) ) {
        T rs → { ( ok `many: no cache — prepared, run, closed` & == ( vec_len [PgResult] rs ) 10 == ( count_times rs 100 1 ) 10 ) }
        F _ → { ( ok `many: no cache — prepared, run, closed` F ) }
    }
    ?? ( _pg_script shared `SELECT count(*) FROM pg_prepared_statements` ) {
        T r → { ( ok `many: no cache — nothing left prepared on the server` ( opt_i_is ( cell_i r 0 0 ) 0 ) ) }
        F _ → { ( ok `many: no cache — nothing left prepared on the server` F ) }
    }
    ( pg_conn_set_stmt_cache shared 64 )

    // Every failed request has its own error, whoever else fails meanwhile.
    : Atomic own ( atomic_new 0 )
    = pf 0
    ~ < pf 16 {
        : b div == % pf 2 0
        : PgConn sc ( PgConn_share shared )
        : Atomic mine ( Atomic_share own )
        ( spawn \ → v {
            : ~ i k 0
            ~ < k 200 {
                ? ( fails_with ( _pg_script sc ? div `SELECT 1/0` `SELECT 'x'::int` ) ? div `22012` `22P02` ) { ( atomic_add mine 1 ) } {}
                = k + k 1
            }
        } )
        = pf + pf 1
    }
    ( runtime_run )
    ( ok `pipeline: 3200 failures, every error its own` == ( atomic_load own ) 3200 )

    // The server ends the session while requests are queued on it.
    : i victim ( one_int shared `SELECT pg_backend_pid()::int8` ( vec_new [PgVal] ) )
    : Atomic lost_n ( atomic_new 0 )
    : Atomic unsure_n ( atomic_new 0 )
    = pf 0
    ~ < pf 6 {
        : PgConn sc ( PgConn_share shared )
        : Atomic ln ( Atomic_share lost_n )
        : Atomic un ( Atomic_share unsure_n )
        ( spawn \ → v {
            // (The one that ran is told why; of the others some were sent and
            // may have run, and some were not.)
            ?? ( _pg_script sc `SELECT pg_sleep(0.3)` ) { T _ → {} F e → { ?? ( pg_err_retry e ) { PgRetryUnknown → { ( atomic_add ln 1 ) ( atomic_add un 1 ) } PgRetrySafe → { ? ( is_kind e `PgConnFail` ) { ( atomic_add ln 1 ) } {} } PgRetryNo → {} } } }
        } )
        = pf + pf 1
    }
    : PgConn killer ( PgConn_share c )
    ( spawn \ → v {
        ( sleep_ms 100 )
        : ( Vec PgVal ) kp ( params1 ( ival victim ) )
        ?? ( pg_query_vec killer `SELECT pg_terminate_backend($1::int4)` kp ) { T _ → {} F _ → {} }
    } )
    ( runtime_run )
    ( ok `pipeline: a lost stream fails every request on it, as unknown or as never sent` & == ( atomic_load lost_n ) 6 >= ( atomic_load unsure_n ) 1 )
    ( ok `pipeline: and the connection says so` ! ( pg_conn_ok shared ) )
    ( ok `pipeline: a request after it fails at once` ?? ( _pg_script shared `SELECT 1` ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgConnFail` ) } )

    // The pool's own errors, more than once each.
    : PgPool one ( pg_pool ( config d # PgSslMode PgSslRequire ) @ PoolCfg { 0 1 10 60000 } )
    ?? ( pg_session one ) {
        T s → {
            ( ok `pool: none free in time` & ( refused_as one `PgPoolTimeout` ) ( refused_as one `PgPoolTimeout` ) )
        }
        F _ → { ( ok `pool: none free in time` F ) }
    }
    ( ok `pool: and the connection came back` ( refused_as one `` ) )
    ( pg_pool_close one )
    ( ok `pool: closed` & ( refused_as one `PgPoolClosed` ) ( refused_as one `PgPoolClosed` ) )

    // A connection given back inside a transaction is rolled back.
    ?? ( pg_session pool ) {
        T s → { ( ok `pool: begin and leave` ( q . s conn `BEGIN` ) ) }
        F _ → {}
    }
    ?? ( pg_session pool ) {
        T s → { ( ok `pool: the next borrower is idle` == ( pg_conn_txn_status . s conn ) 73 ) }
        F _ → {}
    }
    ( runtime_shutdown )

    ( ok `cleanup` ( q c `DROP TABLE nurl_t; DROP TABLE nurl_s` ) )
    ? > g_fail 0 {
        ( nurl_print ( nurl_str_int g_fail ) ) ( nurl_print ` FAILED\n` )
        ^ 1
    } {}
    ( nurl_print `all passed\n` )
    ^ 0
}
