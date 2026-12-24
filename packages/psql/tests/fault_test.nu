// packages/psql/tests/fault_test.nu — what goes wrong on a real server while
// many work at once.
//
// 200 fibers write through one shared connection and a pool, each row with a
// number of its own, while the connections are ended under them one after
// another, and the server itself is started anew (when PSQL_TEST_RESTART holds
// the command for it). Every fiber notes what it was told; the table is asked at
// the end: an answer means one row, an error that is safe to do again none, an
// unknown one none or one. Then: large values both ways at once, a reader that
// takes its time, a panic with a transaction open.
//
// The server is named as in live_test.nu.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/pool.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ say s what i n → v { ( nurl_print `  ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_print what ) ( nurl_print `\n` ) }

@ env_or s name s dflt → String { ^ ?? ( env_get name ) { T v → v F → ( string_from dflt ) } }

@ num ! PgResult PgError r → i {
    ^ ?? r {
        T x → ?? ( pg_get_i ( pg_row x 0 ) 0 ) { T o → ?? o { T n → n F → -1 } F _ → -1 }
        F _ → -1
    }
}

// ── many writers while connections and the server go away ─────────
: Tally { Atomic done Atomic safe Atomic unknown Atomic odd Atomic disagree Atomic until }

@ tally_share Tally t → Tally {
    ^ @ Tally { ( Atomic_share . t done ) ( Atomic_share . t safe ) ( Atomic_share . t unknown ) ( Atomic_share . t odd ) ( Atomic_share . t disagree ) ( Atomic_share . t until ) }
}

: i DONE 1

: i SAFE 2

: i UNKNOWN 3

: i ODD 4

@ verdict ! i PgError r → i {
    ?? r {
        T n → { ^ ? == n 1 DONE ODD }
        F e → {
            ?? ( pg_err_retry e ) {
                PgRetrySafe → { ^ SAFE }
                PgRetryUnknown → { ^ UNKNOWN }
                PgRetryNo → {
                    ( nurl_print `  ` ) ( nurl_print ( pg_err_name e ) ) ( nurl_print ` ` ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` )
                    ^ ODD
                }
            }
        }
    }
}

// The shared connection, made anew by whoever finds it lost.
@ line_of ( Locked ( Vec PgConn ) ) lines i at PgConfig cfg → !PgConn PgError {
    : PgConn now ( locked_apply [( Vec PgConn ) PgConn] lines \ inout ( Vec PgConn ) v → PgConn { ^ ( PgConn_share ( vec_at [PgConn] v at ) ) } )
    ? ( pg_conn_ok now ) { ^ @ !PgConn PgError { T now } } {}
    : PgConn fresh \ ( pg_connect cfg )
    : PgConn mine ( PgConn_share fresh )
    ( locked_update [( Vec PgConn )] lines \ inout ( Vec PgConn ) v → v {
        ? ( pg_conn_ok ( vec_at [PgConn] v at ) ) {} { : b _s ( vec_set [PgConn] v at ( PgConn_share mine ) ) }
    } )
    ^ @ !PgConn PgError { T fresh }
}

: s PUT `INSERT INTO nurl_fault VALUES ($1, $2)`

@ in_transaction PgPool pool i who i x → !i PgError {
    : PgSession s \ ( pg_session pool )
    ^ ( pg_transaction [i] s \ PgTxn t → !i PgError {
        : i n \ ( pg_exec t PUT [PgVal | ( pg_i who ) ( pg_i x )] )
        : i m \ ( pg_exec t `UPDATE nurl_fault SET x = x WHERE who = $1 AND x = $2` [PgVal | ( pg_i who ) ( pg_i x )] )
        ^ @ !i PgError { T * n m }
    } )
}

@ writer ( Locked ( Vec PgConn ) ) lines PgPool pool PgConfig cfg Tally t i who → v {
    : ( Vec i ) told ( vec_new [i] )
    ~ < ( monotonic_ms ) ( atomic_load . t until ) {
        : i x ( vec_len [i] told )
        : !i PgError r ?? % + who x 3 {
            0 → ?? ( line_of lines % who 4 cfg ) { T c → ( pg_exec c PUT [PgVal | ( pg_i who ) ( pg_i x )] ) F e → @ !i PgError { F e } }
            1 → ( pg_exec pool PUT [PgVal | ( pg_i who ) ( pg_i x )] )
            _ → ( in_transaction pool who x )
        }
        : i v ( verdict r )
        ( vec_push [i] told v )
        : i _n ( atomic_add ?? v { 1 → . t done 2 → . t safe 3 → . t unknown _ → . t odd } 1 )
        ? != v DONE { ( sleep_ms 10 ) } {}
    }
    // What is there now, against what was told.
    : ( Vec i ) there ( vec_new [i] )
    ~ v told { ( vec_push [i] there 0 ) }
    ?? ( pg_query pool `SELECT x FROM nurl_fault WHERE who = $1` [PgVal | ( pg_i who )] ) {
        F _ → { : i _d ( atomic_add . t disagree 1 ) ^ }
        T r → {
            : ~ i k 0
            ~ < k ( pg_result_nrows r ) {
                : i x ?? ( pg_get_i ( pg_row r k ) 0 ) { T o → ?? o { T n → n F → 0 } F _ → 0 }
                : b _s ( vec_set [i] there x + 1 ( vec_at [i] there x ) )
                = k + k 1
            }
        }
    }
    : ~ i k 0
    ~ v told {
        : i n ( vec_at [i] there k )
        : b fits ?? v { 1 → == n 1 2 → == n 0 3 → <= n 1 _ → F }
        ? fits {} { : i _d ( atomic_add . t disagree 1 ) }
        = k + k 1
    }
}

@ storms PgConfig cfg → v {
    // As many statements as there are, to be ended under them from a thread of
    // its own, with a connection of its own.
    : ~ PgConfig named ( pg_config_clone cfg )
    = . named application_name ( string_from `nurl_fault` )
    : PgPool pool ( pg_pool named @ PoolCfg { 0 8 20000 60000 } )
    : ( Vec PgConn ) first ( vec_new [PgConn] )
    : ~ i k 0
    ~ < k 4 {
        ?? ( pg_connect named ) { T c → { ( vec_push [PgConn] first c ) } F _ → { ( ok `four connections` F ) ^ } }
        = k + k 1
    }
    : ( Locked ( Vec PgConn ) ) lines ( locked_new [( Vec PgConn )] first )
    : Tally t @ Tally { ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new + ( monotonic_ms ) 9000 ) }
    = k 0
    ~ < k 200 {
        : ( Locked ( Vec PgConn ) ) l2 ( Locked_share [( Vec PgConn )] lines )
        : PgPool p2 ( PgPool_share pool )
        : PgConfig c2 ( pg_config_clone named )
        : Tally t2 ( tally_share t )
        : i who k
        ( spawn \ → v { ( writer l2 p2 c2 t2 who ) } )
        = k + k 1
    }
    : PgConfig killer ( pg_config_clone cfg )
    : Atomic killed ( atomic_new 0 )
    : Atomic anew ( atomic_new 0 )
    : i end ( atomic_load . t until )
    : Thread th ?? ( thread_spawn \ → v {
        : ~ i turn 0
        ~ < ( monotonic_ms ) - end 2500 {
            ( sleep_ms 40 )
            ? == turn 60 {
                ?? ( env_get `PSQL_TEST_RESTART` ) {
                    T cmd → { ?? ( process_run_shell ( string_data cmd ) ) { T o → { ? ( output_success o ) { ( atomic_store anew 1 ) } {} } F _ → {} } }
                    F → {}
                }
            } {
                ?? ( pg_connect killer ) {
                    T c → { : i _k ( atomic_add killed ?? ( pg_exec c `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'nurl_fault' ORDER BY random() LIMIT 1` [PgVal |] ) { T n → n F _ → 0 } ) }
                    F _ → {}
                }
            }
            = turn + turn 1
        }
    } ) { T x → x F _ → { ( ok `a thread` F ) ^ } }
    ( runtime_run )
    ( thread_join th )
    ( say ` connections ended by the server` ( atomic_load killed ) )
    ( say ` rows written` ( atomic_load . t done ) )
    ( say ` refused, safe to do again` ( atomic_load . t safe ) )
    ( say ` unknown` ( atomic_load . t unknown ) )
    ( ok `storm: connections were lost` & > ( atomic_load killed ) 20 > + ( atomic_load . t safe ) ( atomic_load . t unknown ) 20 )
    ? ?? ( env_get `PSQL_TEST_RESTART` ) { T _ → T F → F } { ( ok `storm: the server was started anew` == ( atomic_load anew ) 1 ) } {}
    ( ok `storm: every answer fits its question` == ( atomic_load . t odd ) 0 )
    ( ok `storm: the table agrees with every one` == ( atomic_load . t disagree ) 0 )
    ( ok `storm: work goes on after it` == ( num ( pg_query pool `SELECT 42` [PgVal |] ) ) 42 )
    ( ok `storm: the pool drains` ( pg_pool_drain pool 5000 ) )
}

// ── large values both ways at once ────────────────────────────────
// Each side has more to say than the buffers between them hold: a client that
// only writes until it is done waits for ever for a server that does the same.
@ both_ways PgConfig cfg → v {
    : PgConn c ?? ( pg_connect cfg ) { T x → x F _ → { ( ok `both ways: connect` F ) ^ } }
    : Atomic good ( atomic_new 0 )
    : ~ i k 0
    ~ < k 24 {
        : PgConn mine ( PgConn_share c )
        : i ch + 97 k
        ( spawn \ → v {
            : String big ( string_with_cap 3000000 )
            : ~ i n 0
            ~ < n 3000000 { ( string_push_char big ch ) = n + n 1 }
            ?? ( pg_query mine `SELECT $1::text` [PgVal | ( pg_str ( string_clone big ) )] ) {
                T r → { ?? ( pg_get_s ( pg_row r 0 ) 0 ) { T o → { ?? o { T back → { ? ( string_eq back big ) { : i _g ( atomic_add good 1 ) } {} } F → {} } } F _ → {} } }
                F _ → {}
            }
        } )
        = k + k 1
    }
    ( runtime_run )
    ( ok `both ways: 24 values of 3 MB up and down one connection` == ( atomic_load good ) 24 )
}

// ── a reader that takes its time ──────────────────────────────────
// 30 MB in rows of 10 kB, a pause every hundred: the server has to wait, and the
// others, on connections of their own, do not.
@ slow_reader PgConfig cfg → v {
    : PgPool pool ( pg_pool cfg @ PoolCfg { 0 2 5000 60000 } )
    : PgPool p2 ( PgPool_share pool )
    : Atomic seen ( atomic_new 0 )
    : Atomic others ( atomic_new 0 )
    : Atomic worst ( atomic_new 0 )
    ( spawn \ → v {
        : PgSession s ?? ( pg_session p2 ) { T x → x F _ → { ^ } }
        : !v PgError _r ( pg_transaction [v] s \ PgTxn t → !v PgError {
            : ~ PgRows rs \ ( pg_stream t `SELECT g, repeat('x', 10000) FROM generate_series(1, 3000) g` [PgVal |] )
            ~ \ ( pg_next rs ) {
                : i n ( atomic_add seen 1 )
                ? == % n 100 0 { ( sleep_ms 20 ) } {}
            }
            ^ @ !v PgError { T 0 }
        } )
        ( atomic_store seen + ( atomic_load seen ) 1000000 )
    } )
    ( spawn \ → v {
        ~ < ( atomic_load seen ) 1000000 {
            : i t0 ( monotonic_ms )
            ? == ( num ( pg_query pool `SELECT 1` [PgVal |] ) ) 1 { : i _o ( atomic_add others 1 ) } {}
            ( atomic_max worst - ( monotonic_ms ) t0 )
            ( sleep_ms 1 )
        }
    } )
    ( runtime_run )
    ( ok `a slow reader: gets every row` == ( atomic_load seen ) 1003000 )
    ( ok `…and nobody else waits for it` & > ( atomic_load others ) 50 < ( atomic_load worst ) 500 )
}

// ── a panic with work under way ───────────────────────────────────
@ panics PgConfig cfg → v {
    : PgPool pool ( pg_pool cfg @ PoolCfg { 0 2 5000 60000 } )
    : Atomic caught ( atomic_new 0 )
    : ~ i k 0
    ~ < k 40 {
        : PgPool p2 ( PgPool_share pool )
        : i me k
        ( spawn \ → v {
            : ( @ v ) work \ → v {
                ?? ( pg_session p2 ) {
                    F _ → {}
                    T s → {
                        : !v PgError _r ( pg_transaction [v] s \ PgTxn t → !v PgError {
                            : i _i \ ( pg_exec t PUT [PgVal | ( pg_i 1000 ) ( pg_i me )] )
                            ?? % me 4 {
                                0 → { : ~ PgRows rs \ ( pg_stream t `SELECT generate_series(1, 100000)` [PgVal |] ) : b _n \ ( pg_next rs ) ( nurl_panic `mid stream` ) }
                                1 → { : ~ PgCopyIn in \ ( pg_copy_rows t `nurl_fault` `who, x` ) ( pg_put_i in 1000 ) ( nurl_panic `mid row` ) }
                                2 → { : ~ PgCopyOut out \ ( pg_copy_out t `COPY (SELECT generate_series(1, 100000)) TO STDOUT` ) : b _n \ ( pg_copy_next out ) ( nurl_panic `mid copy` ) }
                                _ → { ( nurl_panic `after a statement` ) }
                            }
                            ^ @ !v PgError { T 0 }
                        } )
                    }
                }
            }
            ?? ( recover work ) { T _ → {} F _ → { : i _c ( atomic_add caught 1 ) } }
        } )
        = k + k 1
    }
    ( runtime_run )
    ( ok `panics: each went on to its catcher` == ( atomic_load caught ) 40 )
    ( ok `…nothing of them was committed` == ( num ( pg_query pool `SELECT count(*) FROM nurl_fault WHERE who = 1000` [PgVal |] ) ) 0 )
    ( ok `…no connection is stuck in its transaction` == ( num ( pg_query pool `SELECT count(*) FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE c.relname = 'nurl_fault' AND l.mode = 'RowExclusiveLock'` [PgVal |] ) ) 0 )
    ( ok `…and the pool drains` ( pg_pool_drain pool 5000 ) )
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_session cfg ) {
        T s → { ( ok `a table` ?? ( pg_script s `DROP TABLE IF EXISTS nurl_fault; CREATE TABLE nurl_fault (who int8, x int8); CREATE INDEX ON nurl_fault (who)` ) { T _ → T F _ → F } ) }
        F e → { ( nurl_print ( string_data ( pg_err_text e ) ) ) ( ok `connect` F ) ^ 1 }
    }
    ( runtime_init 4 )
    ( storms cfg )
    ( both_ways cfg )
    ( slow_reader cfg )
    ( panics cfg )
    ?? ( pg_session cfg ) { T s → { ( ok `clean up` ?? ( pg_script s `DROP TABLE nurl_fault` ) { T _ → T F _ → F } ) } F _ → { ( ok `clean up` F ) } }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `fault: all passed\n` )
    ^ 0
}
