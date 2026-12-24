// tests/hostile_test.nu — servers that do not keep to the protocol, played
// by a thread on the loopback: the client answers each with an error. No
// PostgreSQL needed.
//
//   nurl tests/hostile_test.nu /tmp/hostile && /tmp/hostile

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/time.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    ^ ?? ( string_index_of a `:` ) {
        T at → ?? ( pgw_parse_int ( string_bytes ( string_substr a + at 1 ( string_len a ) ) ) ) { T x → x F → 0 }
        F → 0
    }
}

// An AuthenticationRequest: its code, then `rest`.
@ auth ( Vec u ) out i code s rest → v {
    : i at ( pgw_begin out 82 )
    ( pgw_put32 out code )
    ( pgw_put_raw out rest )
    ( pgw_end out at )
}

@ sasl ( Vec u ) out → v {
    : i at ( pgw_begin out 82 )
    ( pgw_put32 out 10 )
    ( pgw_put_cstr out `SCRAM-SHA-256` )
    ( vec_push [u] out # u 0 )
    ( pgw_end out at )
}

@ ready ( Vec u ) out → v {
    : i at ( pgw_begin out 90 )
    ( vec_push [u] out # u 73 )
    ( pgw_end out at )
}

// Connect and hang up again: the name of the error, or `connected`.
@ outcome i port PgSslMode mode i connect_ms → s {
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg password ( string_from `secret` )
    = . cfg sslmode mode
    = . cfg connect_ms connect_ms
    ?? ( pg_connect cfg ) {
        T _ → { ^ `connected` }
        F e → { ^ ( pg_err_name e ) }
    }
}

// Log in to a server that answers the startup message with `script`, all of
// it at once, and say how it went.
@ login ( Vec u ) script → s { ^ ( login_with script # PgSslMode PgSslDisable 0 ) }

@ login_with ( Vec u ) script PgSslMode mode i connect_ms → s {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ `no listener` } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
                ?? ( tcp_write_all c script ) { T _ → {} F _ → {} }
                // Whatever the client still says, until it hangs up.
                ~ T {
                    ?? ( tcp_read_chunk c 4096 ) { T v → { ? == ( vec_len [u] v ) 0 { break } {} } F _ → { break } }
                }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ `no thread` } }
    : s got ( outcome port mode connect_ms )
    ( thread_join th )
    ^ got
}

@ is s got s want → b {
    ? != 0 ( nurl_str_eq got want ) { ^ T } {}
    ( nurl_print `  got ` ) ( nurl_print got ) ( nurl_print `\n` )
    ^ F
}

// A server that takes the first message and hangs up.
@ hangs_up PgSslMode mode → s {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ `no listener` } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) { T c → { ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} } } F _ → {} }
    } ) { T x → x F _ → { ^ `no thread` } }
    : s got ( outcome port mode 0 )
    ( thread_join th )
    ^ got
}

// Two requests on one connection: the server reads the first and hangs up
// while the second waits in this side's buffer. The first may have run, the
// second has not.
@ unsent → v {
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` ) ( ready hello )
    : Atomic asked ( atomic_new 0 )
    : Atomic queued ( atomic_new 0 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( ok `unsent: a listener` F ) ^ } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
                ?? ( tcp_write_all c hello ) { T _ → {} F _ → {} }
                ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
                ( atomic_store asked 1 )
                ~ == ( atomic_load queued ) 0 { ( sleep_ms 5 ) }
                ( sleep_ms 200 )
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ( ok `unsent: a thread` F ) ^ } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_connect cfg ) {
        T c → {
            : PgConn c2 ( PgConn_share c )
            : Atomic first ( atomic_new 0 )
            ?? ( thread_spawn \ → v {
                ?? ( _pg_script c2 `UPDATE t SET a = a + 1` ) { T _ → {} F e → { ? & ( is ( pg_err_name e ) `PgConnLost` ) ?? ( pg_err_retry e ) { PgRetryUnknown → T _ → F } { ( atomic_store first 1 ) } {} } }
            } ) {
                T one → {
                    ~ == ( atomic_load asked ) 0 { ( sleep_ms 5 ) }
                    ( atomic_store queued 1 )
                    ?? ( _pg_script c `UPDATE t SET a = a + 1` ) {
                        T _ → { ( ok `unsent: the second fails` F ) }
                        F e → { ( ok `unsent: the second was never sent` & ( is ( pg_err_name e ) `PgConnFail` ) ?? ( pg_err_retry e ) { PgRetrySafe → T _ → F } ) }
                    }
                    ( thread_join one )
                    ( ok `unsent: the first may have run` == ( atomic_load first ) 1 )
                }
                F _ → { ( atomic_store queued 1 ) ( ok `unsent: a thread` F ) }
            }
        }
        F _ → { ( atomic_store asked 1 ) ( atomic_store queued 1 ) ( ok `unsent: connects` F ) }
    }
    ( thread_join th )
}

// A message that is a type and a text of it.
@ msg ( Vec u ) out i kind s body → v {
    : i at ( pgw_begin out kind )
    ( pgw_put_raw out body )
    ( pgw_end out at )
}

// A batch on a cached statement: its first run fails because the table has
// changed, its second one has been committed. The batch must not run again.
@ stale_batch → v {
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` ) ( ready hello )
    : ( Vec u ) prepared ( vec_new [u] )
    ( msg prepared 49 `` )
    : i at ( pgw_begin prepared 116 )
    ( pgw_put16 prepared 0 )
    ( pgw_end prepared at )
    ( msg prepared 110 `` ) ( ready prepared )
    : ( Vec u ) ran ( vec_new [u] )
    ( msg ran 50 `` )
    : i tag ( pgw_begin ran 67 )
    ( pgw_put_cstr ran `INSERT 0 1` )
    ( pgw_end ran tag )
    ( ready ran )
    : ( Vec u ) half ( vec_new [u] )
    : i bad ( pgw_begin half 69 )
    ( pgw_put_cstr half `SERROR` ) ( pgw_put_cstr half `C0A000` ) ( pgw_put_cstr half `Mcached plan must not change result type` ) ( pgw_put_cstr half `RRevalidateCachedQuery` )
    ( vec_push [u] half # u 0 )
    ( pgw_end half bad )
    ( ready half )
    ( bytes_extend_bytes half ran )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( ok `stale batch: a listener` F ) ^ } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ( play c hello ) ( play c prepared ) ( play c ran ) ( play c half )
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ( ok `stale batch: a thread` F ) ^ } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg user ( string_from `nurl` )
    = . cfg database ( string_from `postgres` )
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_connect cfg ) {
        T c → {
            : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
            ( vec_push [( Vec PgVal )] sets ( vec_new [PgVal] ) )
            ?? ( pg_query_many c `INSERT INTO t DEFAULT VALUES` sets ) { T _ → {} F e → { ( ok `stale batch: the first call` F ) } }
            ( vec_push [( Vec PgVal )] sets ( vec_new [PgVal] ) )
            ?? ( pg_query_many c `INSERT INTO t DEFAULT VALUES` sets ) {
                T _ → { ( ok `stale batch: one run committed, so it is not run again` F ) }
                F e → { ( ok `stale batch: one run committed, so it is not run again` & ( pg_err_is e `0A000` ) ?? ( pg_err_retry e ) { PgRetryUnknown → T _ → F } ) }
            }
        }
        F _ → { ( ok `stale batch: connects` F ) }
    }
    ( thread_join th )
}

// Take what the client sends, and answer with that.
@ play TcpConn c ( Vec u ) answer → v {
    ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
    ?? ( tcp_write_all c answer ) { T _ → {} F _ → {} }
}

@ main → i {
    : ( Vec u ) trust ( vec_new [u] )
    ( auth trust 0 `` ) ( ready trust )
    ( ok `a server that asks for nothing connects` ( is ( login trust ) `connected` ) )

    : ( Vec u ) skip ( vec_new [u] )
    ( sasl skip ) ( auth skip 0 `` ) ( ready skip )
    ( ok `SCRAM begun, and no proof from the server` ( is ( login skip ) `PgAuth` ) )

    : ( Vec u ) empty ( vec_new [u] )
    ( sasl empty ) ( auth empty 12 `v=` ) ( auth empty 0 `` ) ( ready empty )
    ( ok `an empty server signature before the exchange` ( is ( login empty ) `PgAuth` ) )

    : ( Vec u ) twice ( vec_new [u] )
    ( sasl twice ) ( sasl twice ) ( auth twice 0 `` ) ( ready twice )
    ( ok `SCRAM begun twice` ( is ( login twice ) `PgAuth` ) )

    : ( Vec u ) cont ( vec_new [u] )
    ( auth cont 11 `r=x,s=AAAA,i=4096` ) ( auth cont 0 `` ) ( ready cont )
    ( ok `SCRAM continued that was never begun` ( is ( login cont ) `PgAuth` ) )

    : ( Vec u ) early ( vec_new [u] )
    ( ready early )
    ( ok `ready before the login is done` ( is ( login early ) `PgProtocol` ) )

    // The login taken as done, and then SCRAM begun: the proof never came.
    : ( Vec u ) after ( vec_new [u] )
    ( auth after 0 `` ) ( sasl after ) ( ready after )
    ( ok `SCRAM begun after the login was taken` ( is ( login after ) `PgAuth` ) )

    : ( Vec u ) down ( vec_new [u] )
    ( sasl down ) ( auth down 3 `` ) ( auth down 0 `` ) ( ready down )
    ( ok `the password asked for in the clear once SCRAM has begun` ( is ( login down ) `PgAuth` ) )

    // A server that hangs up on the SSLRequest refused no TLS.
    ( ok `hung up on the request for TLS, prefer` ( is ( hangs_up # PgSslMode PgSslPrefer ) `PgConnFail` ) )
    ( ok `hung up on the request for TLS, require` ( is ( hangs_up # PgSslMode PgSslRequire ) `PgConnFail` ) )
    ( ok `hung up on the request for TLS, verify-full` ( is ( hangs_up # PgSslMode PgSslVerifyFull ) `PgConnFail` ) )
    ( unsent )
    ( stale_batch )

    // What a server sends cannot leave its line.
    : ~ PgNotice bad ( pgw_notice_empty )
    = . bad code ( string_from `28\n00` )
    : String msg ( string_from `no\r\n[ok]` )
    ( string_push_char msg 27 ) ( string_push_str msg `[2J` ) ( string_push_char msg 127 )
    // U+009B, which some terminals take for ESC [.
    ( string_push_char msg 194 ) ( string_push_char msg 155 ) ( string_push_str msg `2J äö` )
    = . bad message ( string_clone msg )
    : PgError be ( pg_error_server bad )
    ( ok `an error's text is one line without control characters` ( is ( string_data ( pg_err_text be ) ) `[28 00] no  [ok] [2J  2J äö` ) )
    ( ok `…and its message is there as it came` ( string_eq . ( pg_err_info be ) message msg ) )
    // Servers that never finish: connect_ms ends the wait at every stage.
    : i t0 ( monotonic_ms )
    ( ok `silent after the startup message: the time limit` ( is ( login_with ( vec_new [u] ) # PgSslMode PgSslDisable 300 ) `PgConnFail` ) )
    ( ok `silent after the TLS request: the time limit` ( is ( login_with ( vec_new [u] ) # PgSslMode PgSslPrefer 300 ) `PgConnFail` ) )
    : ( Vec u ) yes ( vec_new [u] )
    ( vec_push [u] yes # u 83 )
    ( ok `silent in the TLS handshake: the time limit` ( is ( login_with yes # PgSslMode PgSslRequire 300 ) `PgConnFail` ) )
    : ( Vec u ) half ( vec_new [u] )
    ( auth half 0 `` )
    ( ok `silent before it is ready: the time limit` ( is ( login_with half # PgSslMode PgSslDisable 300 ) `PgConnFail` ) )
    : i took - ( monotonic_ms ) t0
    ( ok `and none of them waited much longer` & >= took 1200 < took 4000 )
    : ( Vec u ) no ( vec_new [u] )
    ( vec_push [u] no # u 78 )
    ( ok `TLS required and declined` ( is ( login_with no # PgSslMode PgSslRequire 2000 ) `PgTls` ) )

    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `all passed\n` )
    ^ 0
}
