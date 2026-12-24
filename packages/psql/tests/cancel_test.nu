// packages/psql/tests/cancel_test.nu — timeouts and stops against a live
// server: that they end what they are for, and never anything else. The server
// is named as in live_test.nu.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/pool.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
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

// Milliseconds since `t0`, and whether they are within bounds.
@ took i t0 i least i most → b {
    : i ms - ( monotonic_ms ) t0
    ? & >= ms least <= ms most { ^ T } {}
    ( nurl_print `  it took ` ) ( nurl_print ( nurl_str_int ms ) ) ( nurl_print ` ms\n` )
    ^ F
}

@ ran PgSession s s sql → !i PgError { ^ ( pg_exec s sql [PgVal |] ) }

@ safe ! i PgError r → b { ^ ?? r { T _ → F F e → ?? ( pg_err_retry e ) { PgRetrySafe → T _ → F } } }

// Use `stop` after `ms`, from another thread.
@ later PgStop stop i ms → v {
    : PgStop mine ( PgStop_share stop )
    ?? ( thread_spawn \ → v { ( sleep_ms ms ) ( pg_stop mine ) } ) { T h → ( thread_detach h ) F _ → ( ok `a thread` F ) }
}

@ timeouts PgSession s → v {
    : i pid ( num s `SELECT pg_backend_pid()` )
    ( pg_set_timeout s 200 )
    : i t0 ( monotonic_ms )
    : !i PgError r ( ran s `SELECT pg_sleep(20)` )
    ( ok `timeout: a query` & ( took t0 190 3000 ) ( failed r `PgTimeout` ) )
    ( ok `timeout: …with the server's code` ( failed ( ran s `SELECT pg_sleep(20)` ) `57014` ) )
    ( ok `timeout: …safe to do again` ( safe ( ran s `SELECT pg_sleep(20)` ) ) )
    ( ok `timeout: …a CALL is not` ! ( safe ( ran s `DO $$ BEGIN PERFORM pg_sleep(20); END $$` ) ) )
    ( ok `timeout: the connection goes on` & ( sound s ) == ( num s `SELECT pg_backend_pid()` ) pid )
    ( ok `timeout: a quick query has its answer` ( gave ( ran s `SELECT 1` ) 1 ) )
    ( ok `timeout: a script` ?? ( pg_script s `SELECT 1; SELECT pg_sleep(20); SELECT 2` ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgTimeout` ) } )
    : i t2 ( monotonic_ms )
    ( ok `timeout: a result that never pauses` & ( failed ( ran s `SELECT g FROM generate_series(1, 200000000) g` ) `PgTimeout` ) ( took t2 190 4000 ) )
    // Three of four runs sleep: each has to be ended.
    : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
    : ~ i k 0
    ~ < k 4 {
        : ( Vec PgVal ) one ( vec_new [PgVal] )
        ( vec_push [PgVal] one ( pg_f ? == k 0 0.0 20.0 ) )
        ( vec_push [( Vec PgVal )] sets one )
        = k + k 1
    }
    : i t1 ( monotonic_ms )
    : b many ?? ( pg_query_many s `SELECT pg_sleep($1)` sets ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgTimeout` ) }
    ( ok `timeout: a batch` & many ( took t1 190 4000 ) )
    ( ok `timeout: …the connection goes on` ( sound s ) )
    ( pg_set_timeout s 0 )
    ( ok `timeout: none again` ( gave ( ran s `SELECT pg_sleep(0.4)` ) 1 ) )
}

// The one that matters: requests that end at about the moment their time is
// up, each followed by one without a limit. A cancel that came late would end
// that one. How long they run follows the machine: longer after one that
// finished, shorter after one that was cut, so that both go on happening.
@ races PgSession s → v {
    : ~ i cut 0
    : ~ i done 0
    : ~ i hit 0
    : ~ f nap 0.002
    : ~ i k 0
    ~ < k 400 {
        ( pg_set_timeout s + 1 % k 3 )
        ?? ( pg_exec s `SELECT pg_sleep($1)` [PgVal | ( pg_f nap )] ) {
            T _ → { = done + done 1 = nap * nap 1.05 }
            F e → { ? != 0 ( nurl_str_eq ( pg_err_name e ) `PgTimeout` ) { = cut + cut 1 = nap * nap 0.95 } { ( said e ) = hit + hit 1 } }
        }
        ( pg_set_timeout s 0 )
        ?? ( ran s `SELECT pg_sleep(0.001)` ) { T _ → {} F e → { ( said e ) = hit + hit 1 } }
        = k + k 1
    }
    ( nurl_print `  cut short ` ) ( nurl_print ( nurl_str_int cut ) ) ( nurl_print `, finished ` ) ( nurl_print ( nurl_str_int done ) ) ( nurl_print `\n` )
    ( ok `races: some were cut short, some finished` & > cut 20 > done 20 )
    ( ok `races: no cancel hit the next request` & == hit 0 ( sound s ) )
}

@ stops PgSession s → v {
    : PgStop stop ( pg_stop_new )
    ( pg_set_stop s stop )
    ( ok `stop: not used, nothing changes` ( gave ( ran s `SELECT 1` ) 1 ) )
    ( later stop 200 )
    : i t0 ( monotonic_ms )
    : !i PgError r ( ran s `SELECT pg_sleep(20)` )
    ( ok `stop: a query` & ( took t0 150 3000 ) ( failed r `PgCancelled` ) )
    : i t1 ( monotonic_ms )
    : !i PgError after ( ran s `SELECT pg_sleep(20)` )
    ( ok `stop: what comes after is refused` & ( took t1 0 100 ) ( failed after `PgCancelled` ) )
    ( ok `stop: …safe to do again` ( safe after ) )
    ( pg_unset_stop s )
    ( ok `stop: without it, as before` ( sound s ) )
}

@ scopes PgSession s → v {
    ( ok `transaction: a timeout ends it` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i _a \ ( pg_exec t `INSERT INTO nurl_cn VALUES (1)` [PgVal |] )
        ( pg_set_timeout t 100 )
        ^ ( pg_exec t `SELECT pg_sleep(20)` [PgVal |] )
    } ) `PgTimeout` ) )
    ( ok `transaction: …nothing is kept, and the limit went with it` & == ( num s `SELECT count(*) FROM nurl_cn` ) 0 ( gave ( ran s `SELECT pg_sleep(0.3)` ) 1 ) )
    ( ok `savepoint: a timeout ends the part` ( gave ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i _a \ ( pg_exec t `INSERT INTO nurl_cn VALUES (2)` [PgVal |] )
        : !i PgError part ( pg_savepoint [i] t \ PgTxn u → !i PgError {
            : i _b \ ( pg_exec u `INSERT INTO nurl_cn VALUES (3)` [PgVal |] )
            ( pg_set_timeout u 100 )
            ^ ( pg_exec u `SELECT pg_sleep(20)` [PgVal |] )
        } )
        ( ok `savepoint: …with its error` ( failed part `PgTimeout` ) )
        ^ ( pg_exec t `INSERT INTO nurl_cn SELECT 4 FROM pg_sleep(0.3)` [PgVal |] )
    } ) 1 ) )
    ( ok `savepoint: …the rest is kept` == ( num s `SELECT sum(a) FROM nurl_cn` ) 6 )
    // A stop used when all is done but the COMMIT: the server decides.
    : PgStop stop ( pg_stop_new )
    ( pg_set_stop s stop )
    : !i PgError last ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i n \ ( pg_exec t `INSERT INTO nurl_cn VALUES (100)` [PgVal |] )
        ( pg_stop stop )
        ^ @ !i PgError { T n }
    } )
    ( pg_unset_stop s )
    : i there ( num s `SELECT count(*) FROM nurl_cn WHERE a = 100` )
    ( ok `stop: at COMMIT, the answer and the table agree` ?? last { T _ → == there 1 F e → { ( said e ) == there 0 } } )
    : PgStop used ( pg_stop_new )
    ( pg_set_stop s used )
    : !i PgError undone ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i _n \ ( pg_exec t `INSERT INTO nurl_cn VALUES (200)` [PgVal |] )
        ( pg_stop used )
        ^ ( pg_exec t `SELECT 1` [PgVal |] )
    } )
    ( ok `stop: in a transaction, the rollback still runs` & ( failed undone `PgCancelled` ) == ( pg_conn_txn_status . s conn ) 73 )
    ( pg_unset_stop s )
    ( ok `stop: …nothing is kept` == ( num s `SELECT count(*) FROM nurl_cn WHERE a = 200` ) 0 )
}

// A COPY that is told to stop, and a script with a COPY that has no data.
@ stopped_copies PgSession s → v {
    : PgStop stop ( pg_stop_new )
    ( pg_set_stop s stop )
    : Atomic sent ( atomic_new 0 )
    : Atomic count ( Atomic_share sent )
    : i t0 ( monotonic_ms )
    : !i PgError r ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_in t `COPY nurl_cn FROM STDIN` )
        : String lines ( string_new )
        : ~ i k 0
        ~ < k 50000 { ( string_push_str lines `300\n` ) = k + k 1 }
        = k 0
        ~ < k 40 {
            \ ( pg_copy_write c ( string_bytes lines ) )
            : i n ( atomic_add count 1 )
            ? == k 2 { ( pg_stop stop ) } {}
            // Long enough for the server to take it all, so that no write waits.
            ( sleep_ms 25 )
            = k + k 1
        }
        ^ ( pg_copy_end c )
    } )
    ( ok `stop: a copy in, between two writes` & ( failed r `PgCancelled` ) ( took t0 0 3000 ) )
    ( ok `stop: …at the next one` == ( atomic_load sent ) 3 )
    ( pg_unset_stop s )
    ( ok `stop: …nothing is kept, the connection goes on` & ( sound s ) == ( num s `SELECT count(*) FROM nurl_cn WHERE a = 300` ) 0 )
    : PgStop end ( pg_stop_new )
    ( pg_set_stop s end )
    : !i PgError last ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_cn` `a` )
        ( pg_put_i c 301 )
        \ ( pg_row_end c )
        ( pg_stop end )
        ^ ( pg_copy_end c )
    } )
    ( pg_unset_stop s )
    ( ok `stop: a copy in, before its end` & ( failed last `PgCancelled` ) ( sound s ) )
    // The closure looks away from the error: nothing is committed all the same.
    : PgStop early ( pg_stop_new )
    ( pg_set_stop s early )
    : !i PgError hidden ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i _n \ ( pg_exec t `INSERT INTO nurl_cn VALUES (302)` [PgVal |] )
        ( pg_stop early )
        ?? ( pg_copy_rows t `nurl_cn` `a` ) { T _ → {} F _ → {} }
        ( pg_unset_stop t )
        ^ @ !i PgError { T 1 }
    } )
    ( pg_unset_stop s )
    ( ok `stop: a copy that did not begin fails its transaction` & ?? hidden { T _ → F F _ → T } == ( num s `SELECT count(*) FROM nurl_cn WHERE a > 299` ) 0 )
    : PgStop idle ( pg_stop_new )
    ( pg_set_stop s idle )
    : i t1 ( monotonic_ms )
    : b said ?? ( pg_script s `SELECT 1; COPY nurl_cn FROM STDIN; SELECT 2` ) { T _ → F F e → ( pg_err_is e `57014` ) }
    ( ok `stop: not used, a script's COPY without data ends` & said ( took t1 0 3000 ) )
    ( pg_unset_stop s )
    ( pg_set_timeout s 5000 )
    : i t2 ( monotonic_ms )
    : b told ?? ( pg_script s `COPY nurl_cn FROM STDIN` ) { T _ → F F e → ( pg_err_is e `57014` ) }
    ( ok `timeout: …at once, too` & told ( took t2 0 3000 ) )
    ( pg_set_timeout s 0 )
    ( ok `stop: …the connection goes on` ( sound s ) )
}

@ long_ones PgSession s → v {
    ( ok `stream: a timeout` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ( pg_set_timeout t 200 )
        : ~ PgRows rows \ ( pg_stream t `SELECT g, pg_sleep(CASE WHEN g > 600 THEN 20 ELSE 0 END) FROM generate_series(1, 1000) g` [PgVal |] )
        : ~ i n 0
        ~ \ ( pg_next rows ) { = n + n 1 }
        ^ @ !i PgError { T n }
    } ) `PgTimeout` ) )
    ( ok `stream: …the connection goes on` ( sound s ) )
    ( ok `copy out: a timeout` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ( pg_set_timeout t 200 )
        : ~ PgCopyOut o \ ( pg_copy_out t `COPY (SELECT g, pg_sleep(CASE WHEN g > 600 THEN 20 ELSE 0 END) FROM generate_series(1, 1000) g) TO STDOUT` )
        : ~ i n 0
        ~ \ ( pg_copy_next o ) { = n + n 1 }
        ^ @ !i PgError { T n }
    } ) `PgTimeout` ) )
    ( ok `copy out: …the connection goes on` ( sound s ) )
    ( ok `copy in: a timeout at its end` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ( pg_set_timeout t 200 )
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_slow` `a` )
        ( pg_put_i c 1 )
        \ ( pg_row_end c )
        ^ ( pg_copy_end c )
    } ) `PgTimeout` ) )
    ( ok `copy in: a timeout while it writes` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError {
        ( pg_set_timeout t 200 )
        : ~ PgCopyIn c \ ( pg_copy_rows t `nurl_slow` `a` )
        : ~ i k 0
        ~ < k 5000000 { ( pg_put_i c k ) \ ( pg_row_end c ) = k + k 1 }
        ^ ( pg_copy_end c )
    } ) `PgTimeout` ) )
    ( ok `copy in: …nothing is kept, the connection goes on` & ( sound s ) == ( num s `SELECT count(*) FROM nurl_slow` ) 0 )
}

@ pools PgConfig base → v {
    : ~ PgConfig cfg ( pg_config_clone base )
    = . cfg query_ms 200
    : PgPool p ( pg_pool cfg @ PoolCfg { 1 1 5000 60000 } )
    : i pid ?? ( pg_session p ) { T s → ( num s `SELECT pg_backend_pid()` ) F _ → -1 }
    ( ok `pool: query_ms holds for each query` ( failed ( pg_exec p `SELECT pg_sleep(20)` [PgVal |] ) `PgTimeout` ) )
    ?? ( pg_session p ) {
        T s → {
            ( ok `pool: the same connection after it` == ( num s `SELECT pg_backend_pid()` ) pid )
            ( pg_set_timeout s 0 )
            ( ok `pool: a session has its own` ( gave ( ran s `SELECT pg_sleep(0.4)` ) 1 ) )
        }
        F e → { ( said e ) ( ok `pool: a session` F ) }
    }
    ( ok `pool: …which goes with it` ( failed ( pg_exec p `SELECT pg_sleep(20)` [PgVal |] ) `PgTimeout` ) )
    ( ok `pool: a bare connection takes no query_ms` ?? ( pg_connect cfg ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgBadConfig` ) } )
}

@ with PgConfig base PgSslMode mode → v {
    : ~ PgConfig cfg ( pg_config_clone base )
    = . cfg sslmode mode
    ?? ( pg_session cfg ) {
        T s → {
            ( ok `tables` ?? ( pg_script s `DROP TABLE IF EXISTS nurl_cn, nurl_slow; CREATE TABLE nurl_cn (a int4); CREATE TABLE nurl_slow (a int4); CREATE OR REPLACE FUNCTION nurl_wait() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_sleep(20); RETURN NEW; END'; CREATE TRIGGER wait BEFORE INSERT ON nurl_slow FOR EACH ROW EXECUTE FUNCTION nurl_wait();` ) { T _ → T F e → { ( said e ) F } } )
            ( timeouts s )
            ( races s )
            ( stops s )
            ( scopes s )
            ( stopped_copies s )
            ( long_ones s )
            ( pools cfg )
            ( ok `clean up` ?? ( pg_script s `DROP TABLE nurl_cn, nurl_slow; DROP FUNCTION nurl_wait()` ) { T _ → T F e → { ( said e ) F } } )
        }
        F e → { ( said e ) ( ok `a session` F ) }
    }
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    ( with cfg # PgSslMode PgSslDisable )
    ( with cfg # PgSslMode PgSslRequire )
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `cancel: all passed\n` )
    ^ 0
}
