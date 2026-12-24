// pool_test.nu — the pool looks after its connections, against a real server:
// one the server closed while it was idle, one too old, the end of a program,
// and the settings every session starts with. PSQL_TEST_PORT and the rest as in
// live_test.nu.

$ `stdlib/ext/env.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/pool.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

: ~ i g_bad 0

@ ok s label b good → v {
    ( nurl_print ? good `ok   ` `FAIL ` ) ( nurl_print label ) ( nurl_print `\n` )
    ? good {} { = g_bad + g_bad 1 }
}

@ env_or s name s other → String { ^ ?? ( env_get name ) { T v → v F → ( string_from other ) } }

@ number ! PgResult PgError r → i {
    ?? r {
        T x → { ^ ?? ( pg_first x ) { T row → ?? ( pg_get_i row 0 ) { T o → ?? o { T n → n F → -1 } F _ → -1 } F → -1 } }
        F e → { ( nurl_print ( string_data ( pg_err_text e ) ) ) ( nurl_print `\n` ) ^ -2 }
    }
}

@ pid PgPool p → i { ^ ( number ( pg_query p `SELECT pg_backend_pid()` [PgVal |] ) ) }

// The server closes every idle connection of the pools under test.
@ cut PgSession s → i {
    : i n ?? ( pg_exec s `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'nurl_pool' AND state = 'idle'` [PgVal |] ) { T x → x F _ → -1 }
    ( sleep_ms 200 )
    ^ n
}

@ probed PgConfig cfg PgSession s → v {
    : PgPool plain ( pg_pool_tended cfg @ PoolCfg { 0 4 5000 60000 } @ PoolCare { -1 0 } )
    : i first ( pid plain )
    ( ok `not looked after: the same connection again` & > first 0 == ( pid plain ) first )
    ( ok `…the server closes it` == ( cut s ) 1 )
    ( ok `…which the next query finds` ?? ( pg_query plain `SELECT 1` [PgVal |] ) { T _ → F F _ → T } )
    ( ok `…and the one after it does not` == ( number ( pg_query plain `SELECT 1` [PgVal |] ) ) 1 )
    ( pg_pool_close plain )

    : PgPool p ( pg_pool_tended cfg @ PoolCfg { 3 4 5000 60000 } @ PoolCare { 100 0 } )
    ( ok `looked after: three connections` ?? ( pg_pool_fill p ) { T _ → == ( pg_pool_idle p ) 3 F _ → F } )
    : i one ( pid p )
    ( sleep_ms 150 )
    ( ok `…one that lives is kept` == ( pid p ) one )
    ( ok `…the server closes all three` == ( cut s ) 3 )
    ( ok `…and no query notices` == ( number ( pg_query p `SELECT 1` [PgVal |] ) ) 1 )
    ( ok `…they are gone` & == ( pg_pool_live p ) 1 == ( pg_pool_idle p ) 1 )
}

@ aged PgConfig cfg → v {
    : PgPool p ( pg_pool_tended cfg @ PoolCfg { 0 1 5000 60000 } @ PoolCare { -1 300 } )
    : i first ( pid p )
    ( ok `young: the same connection` & > first 0 == ( pid p ) first )
    ( sleep_ms 350 )
    : i second ( pid p )
    ( ok `old: another one` & > second 0 != second first )
}

@ drained PgConfig cfg → v {
    : PgPool p ( pg_pool cfg @ PoolCfg { 0 2 5000 60000 } )
    : Atomic went ( atomic_new 0 )
    : Atomic out ( atomic_new 0 )
    : Thread th ?? ( thread_spawn \ → v {
        ( atomic_store went 1 )
        ? == ( number ( pg_query p `SELECT 1 FROM pg_sleep(0.6)` [PgVal |] ) ) 1 { ( atomic_store out 1 ) } {}
    } ) { T x → x F _ → { ( ok `a thread` F ) ^ } }
    ~ | == ( atomic_load went ) 0 == ( pg_pool_live p ) 0 { ( sleep_ms 1 ) }
    ( sleep_ms 200 )
    ( ok `drain: not in 50 ms` ! ( pg_pool_drain p 50 ) )
    ( ok `…no new query` ?? ( pg_query p `SELECT 1` [PgVal |] ) { T _ → F F e → != 0 ( nurl_str_eq ( pg_err_name e ) `PgPoolClosed` ) } )
    ( ok `…all back in time` ( pg_pool_drain p 10000 ) )
    ( thread_join th )
    ( ok `…and the query had its answer` == ( atomic_load out ) 1 )
}

@ optioned PgConfig cfg → v {
    : ~ PgConfig c ( pg_config_clone cfg )
    = . c options ( string_from `-c statement_timeout=4321 -c DateStyle=ISO,\\ DMY` )
    : PgPool p ( pg_pool c @ PoolCfg { 0 1 5000 60000 } )
    : s ask `SELECT count(*) FROM (SELECT 1 WHERE current_setting('statement_timeout') = '4321ms' AND current_setting('DateStyle') = 'ISO, DMY') q`
    ( ok `options: set from the start` == ( number ( pg_query p ask [PgVal |] ) ) 1 )
    ?? ( pg_session p ) {
        T s → { ( ok `…changed by a session` ?? ( pg_script s `SET statement_timeout = 0; SET DateStyle = SQL` ) { T _ → T F _ → F } ) }
        F _ → { ( ok `…a session` F ) }
    }
    ( ok `…and there again for the next one` == ( number ( pg_query p ask [PgVal |] ) ) 1 )
}

@ main → i {
    : String port ( env_or `PSQL_TEST_PORT` `` )
    ? == ( string_len port ) 0 { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } {}
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int port ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    ?? ( pg_session cfg ) {
        T s → {
            = . cfg application_name ( string_from `nurl_pool` )
            ( probed cfg s )
            ( aged cfg )
            ( drained cfg )
            ( optioned cfg )
        }
        F e → { ( ok ( string_data ( pg_err_text e ) ) F ) }
    }
    ^ ? == g_bad 0 0 1
}
