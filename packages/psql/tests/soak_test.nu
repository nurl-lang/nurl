// packages/psql/tests/soak_test.nu — thousands of fibers on a few connections.
//
// 2000 fibers share four pipelined connections, and a pool of eight for work of
// one's own: queries, batches, errors in between, transactions that commit or roll
// back, COPY both ways, streams, and requests given up by their timeout. Every
// answer carries what was asked and a text that the asker can check byte by byte;
// at the end the table holds what was committed and nothing else, and the program
// needs no more memory than after its first quarter.
//
// PSQL_SOAK_SECONDS says how long (10), PSQL_SOAK_FIBERS how many, and
// PSQL_SOAK_STMT_CACHE the statements that a connection keeps. The server is named
// as in live_test.nu, and may be a PgBouncer.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pool.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ say s what i n → v { ( nurl_print `  ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_print what ) ( nurl_print `\n` ) }

@ env_or s name s dflt → String { ^ ?? ( env_get name ) { T v → v F → ( string_from dflt ) } }

@ env_int s name i dflt → i { ^ ?? ( env_get name ) { T v → ?? ( string_to_int v ) { T x → x F _ → dflt } F → dflt } }

@ rnd inout i state i n → i {
    = state & + * state 1103515245 12345 2147483647
    ^ % >> state 8 n
}

// The memory in use, in KiB; 0 where there is no /proc.
@ rss_kib → i {
    : String all ?? ( read_file `/proc/self/status` ) { T x → x F _ → { ^ 0 } }
    ?? ( string_index_of all `VmRSS:` ) {
        F → { ^ 0 }
        T at → {
            : ~ i n 0
            : ~ i k + at 6
            ~ != ( string_get all k ) 107 {
                : i c ( string_get all k )
                ? & >= c 48 <= c 57 { = n + * n 10 - c 48 } {}
                = k + k 1
            }
            ^ n
        }
    }
}

: Count { Atomic done Atomic wrong Atomic lost Atomic rows Atomic gave_up Atomic until }

@ count_share Count c → Count {
    ^ @ Count { ( Atomic_share . c done ) ( Atomic_share . c wrong ) ( Atomic_share . c lost ) ( Atomic_share . c rows ) ( Atomic_share . c gave_up ) ( Atomic_share . c until ) }
}

// Is this row's answer the one to (x, n): the number, and n letters of its own?
@ right PgRow w i x i n → b {
    ? != ?? ( pg_get_i w 0 ) { T o → ?? o { T v → v F → -1 } F _ → -1 } x { ^ F } {}
    ^ ?? ( pg_get_view w 1 ) {
        T o → ?? o { T b2 → ( all_are b2 + 97 % x 26 n ) F → F }
        F _ → F
    }
}

@ all_are ( Slice u ) b2 i c i n → b {
    ? != ( slice_len [u] b2 ) n { ^ F } {}
    : ~ i k 0
    ~ < k n { ? != ( slice_byte b2 k ) c { ^ F } {} = k + k 1 }
    ^ T
}

: s ASK `SELECT $1::int8, repeat(chr(97 + ($1::int8 % 26)::int4), $2::int4)`

@ failed Count c PgError e → v {
    : i _l ( atomic_add . c lost 1 )
    ? < ( atomic_load . c lost ) 5 { ( nurl_print `  ` ) ( nurl_print ( pg_err_name e ) ) ( nurl_print ` ` ) ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) } {}
}

@ judge Count c s what b good → v {
    ? good { ^ } {}
    ? < ( atomic_add . c wrong 1 ) 5 { ( nurl_print `  wrong: ` ) ( nurl_print what ) ( nurl_print `\n` ) } {}
}

@ ask PgConn conn Count c i x i n → v {
    ?? ( pg_query conn ASK [PgVal | ( pg_i x ) ( pg_i n )] ) {
        T r → { ( judge c `a query` & == ( pg_result_nrows r ) 1 ( right ( pg_row r 0 ) x n ) ) }
        F e → { ( failed c e ) }
    }
}

@ ask_many PgConn conn Count c i x → v {
    : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
    : ~ i k 0
    ~ < k 5 {
        : ( Vec PgVal ) one ( vec_new [PgVal] )
        ( vec_push [PgVal] one ( pg_i + x k ) )
        ( vec_push [PgVal] one ( pg_i * k 7 ) )
        ( vec_push [( Vec PgVal )] sets one )
        = k + k 1
    }
    ?? ( pg_query_many conn ASK sets ) {
        T rs → {
            : ~ i at 0
            ~ r rs { ( judge c `a batch` & == ( pg_result_nrows r ) 1 ( right ( pg_row r 0 ) + x at * at 7 ) ) = at + at 1 }
            ( judge c `a batch` == at 5 )
        }
        F e → { ( failed c e ) }
    }
}

// An error of its own, with its number in it.
@ ask_wrong PgConn conn Count c i x → v {
    ?? ( pg_query conn `SELECT ('x' || $1::int8)::int4` [PgVal | ( pg_i x )] ) {
        T _ → { ( judge c `an error of its own` F ) }
        F e → {
            : String want ( string_from `"x` )
            ( string_push_int want x )
            ( string_push_str want `"` )
            ( judge c `an error of its own` & ( pg_err_is e `22P02` ) ?? ( string_index_of ( pg_err_text e ) ( string_data want ) ) { T _ → T F → F } )
        }
    }
}

// Three rows, committed or rolled back.
@ write_some PgPool pool Count c i x b keep → v {
    ?? ( pg_session pool ) {
        F e → { ( failed c e ) }
        T s → {
            : !v PgError did ( pg_transaction [v] s \ PgTxn t → !v PgError {
                : ~ PgCopyIn in \ ( pg_copy_rows t `nurl_soak` `x, keep` )
                : ~ i k 0
                ~ < k 3 { ( pg_put_i in + x k ) ( pg_put_b in keep ) \ ( pg_row_end in ) = k + k 1 }
                : i _n \ ( pg_copy_end in )
                ? keep {} { : i _z \ ( pg_exec t `SELECT 1/0` [PgVal |] ) }
                ^ @ !v PgError { T 0 }
            } )
            ?? did {
                T _ → { ( judge c `a transaction` keep ) : i _r ( atomic_add . c rows 3 ) }
                F e → { ? keep { ( failed c e ) } { ( judge c `a transaction` ( pg_err_is e `22012` ) ) } }
            }
        }
    }
}

// A stream and a COPY of 200 numbers, summed.
@ read_some PgPool pool Count c i x → v {
    ?? ( pg_session pool ) {
        F e → { ( failed c e ) }
        T s → {
            : !i PgError got ( pg_transaction [i] s \ PgTxn t → !i PgError {
                : ~ i sum 0
                : ~ PgRows rs \ ( pg_stream t `SELECT $1::int8 + g, repeat('z', 100) FROM generate_series(1, 200) g` [PgVal | ( pg_i x )] )
                ~ \ ( pg_next rs ) { = sum + sum ?? ( pg_get_i ( pg_current rs ) 0 ) { T o → ?? o { T v → v F → 0 } F _ → 0 } }
                : ~ PgCopyOut out \ ( pg_copy_out t `COPY (SELECT g FROM generate_series(1, 200) g) TO STDOUT` )
                : ~ i n 0
                ~ \ ( pg_copy_next out ) {
                    : ( Slice u ) d ( pg_copy_data out )
                    : ~ i at 0
                    ~ < at ( slice_len [u] d ) {
                        : i ch ( slice_byte d at )
                        ? == ch 10 { = sum + sum n = n 0 } { = n + * n 10 - ch 48 }
                        = at + at 1
                    }
                }
                ^ @ !i PgError { T sum }
            } )
            ?? got { T sum → { ( judge c `a stream and a COPY` == sum + * 200 x 40200 ) } F e → { ( failed c e ) } }
        }
    }
}

// A request that takes too long, and the one after it on the same connection,
// which the cancel must not hit. On a busy machine the answer may come first.
@ give_up PgPool pool Count c i x → v {
    ?? ( pg_session pool ) {
        F e → { ( failed c e ) }
        T s → {
            ( pg_set_timeout s 5 )
            ?? ( pg_query s `SELECT pg_sleep(0.05)` [PgVal |] ) {
                T r → { ( judge c `a timeout, answered` == ( pg_result_nrows r ) 1 ) }
                F e → { ( judge c `a timeout` == 0 ( nurl_str_cmp ( pg_err_name e ) `PgTimeout` ) ) : i _g ( atomic_add . c gave_up 1 ) }
            }
            ( pg_set_timeout s 0 )
            ? ( pg_conn_ok . s conn ) { ( ask . s conn c x 9 ) } {}
        }
    }
}

@ one_fiber PgConn conn PgPool pool Count c i me → v {
    : ~ i r + * me 7919 17
    : ~ i turn 0
    ~ < ( monotonic_ms ) ( atomic_load . c until ) {
        // (No two requests ask for the same.)
        : i x + * me 10000000 * turn 10
        : i what ( rnd r 1000 )
        ? < what 700 { ( ask conn c x ( rnd r ? < what 20 20000 200 ) ) } {
            ? < what 850 { ( ask_many conn c x ) } {
                ? < what 950 { ( ask_wrong conn c x ) } {
                    ? < what 975 { ( write_some pool c x T ) } {
                        ? < what 985 { ( write_some pool c x F ) } {
                            ? < what 998 { ( read_some pool c x ) } { ( give_up pool c x ) }
                        }
                    }
                }
            }
        }
        : i _d ( atomic_add . c done 1 )
        = turn + turn 1
    }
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
    = . cfg stmt_cache ( env_int `PSQL_SOAK_STMT_CACHE` . cfg stmt_cache )
    : i seconds ( env_int `PSQL_SOAK_SECONDS` 10 )
    : i fibers ( env_int `PSQL_SOAK_FIBERS` 2000 )
    : PgPool pool ( pg_pool cfg @ PoolCfg { 0 8 -1 60000 } )
    {
        : PgSession s ?? ( pg_session cfg ) { T x → x F e → { ( nurl_print ( string_data ( pg_err_text e ) ) ) ( ok `connect` F ) ^ 1 } }
        ( ok `a table` ?? ( pg_script s `DROP TABLE IF EXISTS nurl_soak; CREATE UNLOGGED TABLE nurl_soak (x int8, keep bool)` ) { T _ → T F _ → F } )
    }
    : Count c @ Count { ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new + ( monotonic_ms ) * seconds 1000 ) }
    ( runtime_init 4 )
    : ( Vec PgConn ) lines ( vec_new [PgConn] )
    : ~ i k 0
    ~ < k 4 {
        ?? ( pg_connect cfg ) { T x → { ( vec_push [PgConn] lines x ) } F _ → { ( ok `four connections` F ) ^ 1 } }
        = k + k 1
    }
    = k 0
    ~ < k fibers {
        : PgConn mine ( PgConn_share ( vec_at [PgConn] lines % k 4 ) )
        : PgPool p2 ( PgPool_share pool )
        : Count c2 ( count_share c )
        : i me + k 1
        ( spawn \ → v { ( one_fiber mine p2 c2 me ) } )
        = k + k 1
    }
    : Atomic early ( atomic_new 0 )
    : Atomic late ( atomic_new 0 )
    ( spawn \ → v {
        ( sleep_ms * seconds 250 )
        ( atomic_store early ( rss_kib ) )
        ( sleep_ms * seconds 700 )
        ( atomic_store late ( rss_kib ) )
    } )
    ( runtime_run )
    ( say ` turns` ( atomic_load . c done ) )
    ( say ` rows committed` ( atomic_load . c rows ) )
    ( say ` given up in time` ( atomic_load . c gave_up ) )
    ( say ` KiB after a quarter` ( atomic_load early ) )
    ( say ` KiB near the end` ( atomic_load late ) )
    ( ok `every answer was the asker's own` == ( atomic_load . c wrong ) 0 )
    ( ok `every request was answered` & == ( atomic_load . c lost ) 0 >= ( atomic_load . c done ) fibers )
    // (A short run still warms up: stacks and buffers, 2000 of each.)
    ( ok `the memory is flat` <= ( atomic_load late ) + 16384 ( atomic_load early ) )
    ?? ( pg_query pool `SELECT count(*), count(DISTINCT x), count(*) FILTER (WHERE NOT keep) FROM nurl_soak` [PgVal |] ) {
        T r → {
            : PgRow w ( pg_row r 0 )
            : i n ?? ( pg_get_i w 0 ) { T o → ?? o { T v → v F → -1 } F _ → -1 }
            : i d ?? ( pg_get_i w 1 ) { T o → ?? o { T v → v F → -1 } F _ → -1 }
            : i bad ?? ( pg_get_i w 2 ) { T o → ?? o { T v → v F → -1 } F _ → -1 }
            ( ok `the table has what was committed, once` & & == n ( atomic_load . c rows ) == d n == bad 0 )
        }
        F _ → { ( ok `the table has what was committed, once` F ) }
    }
    ( ok `the pool drains` ( pg_pool_drain pool 5000 ) )
    ?? ( pg_session cfg ) { T s → { ?? ( pg_script s `DROP TABLE nurl_soak` ) { T _ → {} F _ → {} } } F _ → {} }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `soak: all passed\n` )
    ^ 0
}
