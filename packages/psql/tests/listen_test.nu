// packages/psql/tests/listen_test.nu — notifications from a live server: that
// each is heard once and in order, and that what may have been missed is said.
// The server is named as in live_test.nu.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/async.nu`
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

// Milliseconds since `t0`, and whether they are within bounds.
@ took i t0 i least i most → b {
    : i ms - ( monotonic_ms ) t0
    ? & >= ms least <= ms most { ^ T } {}
    ( nurl_print `  it took ` ) ( nurl_print ( nurl_str_int ms ) ) ( nurl_print ` ms\n` )
    ^ F
}

// What a wait came to, as one text.
@ next inout PgListener l i ms → String {
    ?? ( pg_wait l ms ) {
        T ev → {
            ?? ev {
                PgNotify n → {
                    : String t ( string_clone . n channel )
                    ( string_push_char t 61 )
                    ( string_append t . n payload )
                    ^ t
                }
                PgMissed → { ^ ( string_from `missed` ) }
                PgQuiet → { ^ ( string_from `quiet` ) }
            }
        }
        F e → { ^ ( string_from ( pg_err_name e ) ) }
    }
}

@ is String got s want → b {
    ? != 0 ( nurl_str_eq ( string_data got ) want ) { ^ T } {}
    ( nurl_print `  got ` ) ( nurl_print ( string_data got ) ) ( nurl_print `\n` )
    ^ F
}

@ tell PgPool db s channel s payload → v {
    ?? ( pg_exec db `SELECT pg_notify($1, $2)` [PgVal | ( pg_s channel ) ( pg_s payload )] ) { T _ → {} F e → { ( said e ) ( ok `a notification sent` F ) } }
}

// End the listeners' server processes. How many there were.
@ cut PgPool db → i {
    ?? ( pg_exec db `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'nurl_listen' AND query LIKE 'LISTEN%'` [PgVal |] ) { T n → { ^ n } F e → { ( said e ) ^ -1 } }
}

@ hears PgPool db PgConfig cfg → v {
    ?? ( pg_listen cfg [s | `jobs` `Jobs` `we"ird; x`] ) {
        T l0 → {
            : ~ PgListener l l0
            ( ok `the first event says to look` ( is ( next l 5000 ) `missed` ) )
            : i t0 ( monotonic_ms )
            ( ok `quiet` & ( is ( next l 60 ) `quiet` ) ( took t0 60 2000 ) )
            ( ok `quiet, not waiting at all` ( is ( next l 0 ) `quiet` ) )
            ( tell db `jobs` `42` ) ( tell db `Jobs` `` ) ( tell db `we"ird; x` `ä 😀 '"\\` ) ( tell db `other` `no` )
            ( ok `heard` ( is ( next l 5000 ) `jobs=42` ) )
            ( ok `…with an empty payload, and a name's case kept` ( is ( next l 5000 ) `Jobs=` ) )
            ( ok `…on a channel with an odd name` ( is ( next l 5000 ) `we"ird; x=ä 😀 '"\\` ) )
            ( ok `…and no other channel's` ( is ( next l 100 ) `quiet` ) )
            // Sent while the listener waits, from another thread.
            : PgPool db2 ( PgPool_share db )
            : i t1 ( monotonic_ms )
            ?? ( thread_spawn \ → v { ( sleep_ms 200 ) ( tell db2 `jobs` `late` ) } ) {
                T th → {
                    ( ok `heard while it waits` & ( is ( next l -1 ) `jobs=late` ) ( took t1 190 3000 ) )
                    ( thread_join th )
                }
                F _ → { ( ok `a thread` F ) }
            }
            ?? ( pg_exec db `SELECT pg_notify('jobs', g || repeat('x', 100)) FROM generate_series(1, 5000) g` [PgVal |] ) { T _ → {} F e → { ( said e ) } }
            : ~ i good 0
            : ~ i k 1
            ~ <= k 5000 {
                ?? ( pg_wait l 5000 ) {
                    T ev → { ?? ev { PgNotify n → { ? & == ( atoi_of . n payload ) k > . n pid 0 { = good + good 1 } {} } PgMissed → {} PgQuiet → { = k 5000 } } }
                    F _ → { = k 5000 }
                }
                = k + k 1
            }
            ( ok `5000 at once, all in order` == good 5000 )
            : String big ( string_new )
            = k 0
            ~ < k 7999 { ( string_push_char big 122 ) = k + k 1 }
            ( tell db `jobs` ( string_data big ) )
            ?? ( pg_wait l 5000 ) { T ev → { ?? ev { PgNotify n → { ( ok `the longest payload` ( string_eq . n payload big ) ) } _ → { ( ok `the longest payload` F ) } } } F e → { ( said e ) } }
        }
        F e → { ( said e ) ( ok `a listener` F ) }
    }
}

@ atoi_of String t → i {
    : ( Slice u ) b ( string_bytes t )
    : ~ i n 0
    : ~ i k 0
    ~ & < k ( slice_len [u] b ) & >= ( slice_byte b k ) 48 <= ( slice_byte b k ) 57 { = n + * n 10 - ( slice_byte b k ) 48 = k + k 1 }
    ^ n
}

@ lost PgPool db PgConfig cfg → v {
    ?? ( pg_listen cfg [s | `jobs`] ) {
        T l0 → {
            : ~ PgListener l l0
            ( ok `lost: a listener` ( is ( next l 5000 ) `missed` ) )
            ( tell db `jobs` `before` )
            ( sleep_ms 100 )
            ( ok `lost: its server process ends` == ( cut db ) 1 )
            ( sleep_ms 100 )
            ( tell db `jobs` `nobody hears` )
            ( ok `lost: what came before is not` ( is ( next l 5000 ) `jobs=before` ) )
            ( ok `lost: connected again, and says that something may be missing` ( is ( next l 5000 ) `missed` ) )
            ( tell db `jobs` `after` )
            ( ok `lost: …and listens again` ( is ( next l 5000 ) `jobs=after` ) )
            // Now the server is not to be reached.
            : i port . . l cfg port
            = . . l cfg port 1
            ( ok `gone: the server process ends` == ( cut db ) 1 )
            ( sleep_ms 100 )
            ( ok `gone: the failed attempt is told` ( is ( next l 5000 ) `PgConnFail` ) )
            : i t0 ( monotonic_ms )
            ( ok `gone: the next is not due yet` & ( is ( next l 20 ) `PgConnFail` ) ( took t0 20 500 ) )
            ( ok `gone: …then made after its pause` & ( is ( next l 5000 ) `PgConnFail` ) ( took t0 80 3000 ) )
            = . . l cfg port port
            ( ok `gone: there again` ( is ( next l 5000 ) `missed` ) )
            ( tell db `jobs` `back` )
            ( ok `gone: …and heard` ( is ( next l 5000 ) `jobs=back` ) )
        }
        F e → { ( said e ) ( ok `lost: a listener` F ) }
    }
}

@ full PgPool db PgConfig cfg → v {
    ?? ( pg_listen cfg [s | `jobs`] ) {
        T l0 → {
            : ~ PgListener l l0
            = . l most 10000
            ( ok `full: a listener` ( is ( next l 5000 ) `missed` ) )
            ?? ( pg_exec db `SELECT pg_notify('jobs', g || repeat('x', 1000)) FROM generate_series(1, 100) g` [PgVal |] ) { T _ → {} F e → { ( said e ) } }
            ( sleep_ms 300 )
            : ~ i kept 0
            : ~ b going T
            : ~ b said_so F
            ~ going {
                ?? ( pg_wait l 1000 ) {
                    T ev → { ?? ev { PgNotify _ → { = kept + kept 1 } PgMissed → { = said_so T = going F } PgQuiet → { = going F } } }
                    F _ → { = going F }
                }
            }
            ( ok `full: the first ones are kept, and the rest is said to be missing` & said_so & > kept 5 < kept 10 )
            ( tell db `jobs` `again` )
            ( ok `full: …then as before` ( is ( next l 5000 ) `jobs=again` ) )
        }
        F e → { ( said e ) ( ok `full: a listener` F ) }
    }
}

@ kind_of ! PgListener PgError r → s { ^ ?? r { T _ → `none` F e → ( pg_err_name e ) } }

@ refusals PgPool db PgConfig cfg → v {
    ?? ( pg_session db ) {
        T s → {
            ( ok `LISTEN as a query is refused, where nobody would hear` & ( failed ( pg_exec s `LISTEN jobs` [PgVal |] ) `PgMisuse` ) ( failed ( pg_exec db `LISTEN jobs` [PgVal |] ) `PgMisuse` ) )
            ( ok `…in a transaction too` ( failed ( pg_transaction [i] s \ PgTxn t → !i PgError { ^ ( pg_exec t `LISTEN jobs` [PgVal |] ) } ) `PgMisuse` ) )
        }
        F e → { ( said e ) ( ok `a session` F ) }
    }
    : !PgListener PgError none ( pg_listen cfg [s |] )
    : !PgListener PgError long ( pg_listen cfg [s | `a123456789b123456789c123456789d123456789e123456789f123456789g123`] )
    : !PgListener PgError blank ( pg_listen cfg [s | `jobs` ``] )
    ( ok `no channel, one too long, one without a name` & & != 0 ( nurl_str_eq ( kind_of none ) `PgMisuse` ) != 0 ( nurl_str_eq ( kind_of long ) `PgMisuse` ) != 0 ( nurl_str_eq ( kind_of blank ) `PgMisuse` ) )
    : ~ PgConfig away ( pg_config_clone cfg )
    = . away port 1
    : !PgListener PgError nobody ( pg_listen away [s | `jobs`] )
    ( ok `no server` != 0 ( nurl_str_eq ( kind_of nobody ) `PgConnFail` ) )
}

// Many listeners on two workers, each hearing its own. Without TLS, which NURL
// 0.105.0 does not survive on several threads at once (README, Limitations).
@ on_fibers PgPool db PgConfig cfg → v {
    ( runtime_init 2 )
    : Atomic heard ( atomic_new 0 )
    : Atomic ready ( atomic_new 0 )
    : ~ i k 0
    ~ < k 8 {
        : PgConfig mine ( pg_config_clone cfg )
        : Atomic h ( Atomic_share heard )
        : Atomic r ( Atomic_share ready )
        ( spawn \ → v {
            ?? ( pg_listen mine [s | `fib`] ) {
                T l0 → {
                    : ~ PgListener l l0
                    ? ( is ( next l 5000 ) `missed` ) { : i _r ( atomic_add r 1 ) } {}
                    : ~ i got 0
                    ~ < got 50 {
                        ? ( is ( next l 5000 ) `fib=x` ) { : i _h ( atomic_add h 1 ) = got + got 1 } { = got 99 }
                    }
                }
                F e → { ( said e ) }
            }
        } )
        = k + k 1
    }
    : PgPool db2 ( PgPool_share db )
    ( spawn \ → v {
        : ~ i tries 0
        ~ & < ( atomic_load ready ) 8 < tries 500 { ( sleep_ms 10 ) = tries + tries 1 }
        = tries 0
        ~ < tries 50 { ( tell db2 `fib` `x` ) = tries + tries 1 }
    } )
    ( runtime_run )
    ( runtime_shutdown )
    ( ok `eight fibers listen, each hears all` == ( atomic_load heard ) 400 )
}

@ with PgConfig base PgSslMode mode → v {
    : ~ PgConfig cfg ( pg_config_clone base )
    = . cfg sslmode mode
    : ~ PgConfig other ( pg_config_clone cfg )
    = . other application_name ( string_from `nurl_tell` )
    : PgPool db ( pg_pool other @ PoolCfg { 0 4 5000 60000 } )
    ( hears db cfg )
    ( lost db cfg )
    ( full db cfg )
    ( refusals db cfg )
    ?? mode { PgSslDisable → { ( on_fibers db cfg ) } _ → {} }
}

@ main → i {
    ?? ( env_get `PSQL_TEST_PORT` ) { T _ → {} F → { ( nurl_print `skipped (set PSQL_TEST_PORT)\n` ) ^ 0 } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( env_or `PSQL_TEST_HOST` `127.0.0.1` )
    = . cfg port ?? ( string_to_int ( env_or `PSQL_TEST_PORT` `5432` ) ) { T x → x F _ → 5432 }
    = . cfg user ( env_or `PSQL_TEST_USER` `postgres` )
    = . cfg password ( env_or `PSQL_TEST_PASSWORD` `` )
    = . cfg database ( env_or `PSQL_TEST_DB` `postgres` )
    = . cfg application_name ( string_from `nurl_listen` )
    ( with cfg # PgSslMode PgSslDisable )
    ( with cfg # PgSslMode PgSslRequire )
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `listen: all passed\n` )
    ^ 0
}
