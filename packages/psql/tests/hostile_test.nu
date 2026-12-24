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
$ `stdlib/std/tls.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/x509_gen.nu`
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

// A row wider than its description. The error's name, then what a request after
// it gets.
@ wide_row → String {
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` ) ( ready hello )
    : ( Vec u ) rows ( vec_new [u] )
    : i d ( pgw_begin rows 84 )
    ( pgw_put16 rows 1 ) ( pgw_put_cstr rows `a` ) ( pgw_put32 rows 0 ) ( pgw_put16 rows 0 ) ( pgw_put32 rows 25 )
    ( pgw_put16 rows -1 ) ( pgw_put32 rows -1 ) ( pgw_put16 rows 0 )
    ( pgw_end rows d )
    : i r ( pgw_begin rows 68 )
    ( pgw_put16 rows 2 ) ( pgw_put32 rows 1 ) ( pgw_put_raw rows `x` ) ( pgw_put32 rows 1 ) ( pgw_put_raw rows `y` )
    ( pgw_end rows r )
    : i tag ( pgw_begin rows 67 )
    ( pgw_put_cstr rows `SELECT 1` )
    ( pgw_end rows tag )
    ( ready rows )
    : ( Vec u ) again ( vec_clone [u] rows )
    : String out ( string_new )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ out } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) { T c → { ( play c hello ) ( play c rows ) ( play c again ) } F _ → {} }
    } ) { T x → x F _ → { ^ out } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_session cfg ) {
        T c → {
            : ~ i k 0
            ~ < k 2 {
                : !PgResult PgError got ( pg_script c `TABLE t` )
                ( string_push_str out ?? got { T _ → `answered ` F e → ( pg_err_name e ) } )
                ? == k 0 { ( string_push_str out `, ` ) } {}
                = k + k 1
            }
        }
        F e → { ( string_push_str out ( pg_err_name e ) ) }
    }
    ( thread_join th )
    ^ out
}

// Take what the client sends, and answer with that.
@ play TcpConn c ( Vec u ) answer → v {
    ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
    ?? ( tcp_write_all c answer ) { T _ → {} F _ → {} }
}

// A session with a timeout whose query is not answered. `way` is what becomes
// of the cancel request: 0 taken and done with, and the query is answered; 1
// the same, and the query is not; 2 nobody hangs up; 3 nobody listens. The
// error's name, then the retry advice, then what a request after it gets.
@ cut_short i way → String {
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` )
    : i key ( pgw_begin hello 75 )
    ( pgw_put32 hello 4711 ) ( pgw_put32 hello -559038737 )
    ( pgw_end hello key )
    ( ready hello )
    : ( Vec u ) ended ( vec_new [u] )
    : i bad ( pgw_begin ended 69 )
    ( pgw_put_cstr ended `SERROR` ) ( pgw_put_cstr ended `C57014` ) ( pgw_put_cstr ended `Mcanceling statement` )
    ( vec_push [u] ended # u 0 )
    ( pgw_end ended bad )
    ( ready ended )
    : ( Vec u ) empty ( vec_new [u] )
    ( msg empty 73 `` ) ( ready empty )
    : String out ( string_new )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ out } }
    : i port ( port_of l )
    : Atomic over ( atomic_new 0 )
    : Atomic right ( atomic_new 0 )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ( play c hello )
                ?? ( tcp_read_chunk c 4096 ) { T _ → {} F _ → {} }
                ? == way 3 { ( tcp_close_listener l ) } {
                    ?? ( tcp_accept l ) {
                        T k → {
                            ?? ( tcp_read_chunk k 64 ) {
                                T ask → {
                                    : ( Slice u ) b ( slice_from_vec [u] ask )
                                    ? & & == ( slice_len [u] b ) 16 == ( pgw_i32 b 4 ) 80877102 & == ( pgw_i32 b 8 ) 4711 == ( pgw_i32 b 12 ) -559038737 { ( atomic_store right 1 ) } {}
                                }
                                F _ → {}
                            }
                            ? == way 2 {
                                ( sleep_ms 100 )
                                ?? ( tcp_write_all c ended ) { T _ → {} F _ → {} }
                                ~ == ( atomic_load over ) 0 { ( sleep_ms 10 ) }
                            } {}
                        }
                        F _ → {}
                    }
                }
                ? == way 0 { ?? ( tcp_write_all c ended ) { T _ → {} F _ → {} } ( play c empty ) } {}
                ~ == ( atomic_load over ) 0 { ( sleep_ms 10 ) }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ out } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_session cfg ) {
        T s → {
            ( pg_set_timeout s 100 )
            ?? ( pg_script s `SELECT 1` ) {
                T _ → { ( string_push_str out `answered` ) }
                F e → {
                    ( string_push_str out ( pg_err_name e ) )
                    ( string_push_str out ?? ( pg_err_retry e ) { PgRetrySafe → ` safe, ` PgRetryUnknown → ` unknown, ` PgRetryNo → ` no, ` } )
                }
            }
            ( pg_set_timeout s 0 )
            : !PgResult PgError next ( pg_script s `` )
            ( string_push_str out ?? next { T _ → `goes on` F e → ( pg_err_name e ) } )
        }
        F e → { ( string_push_str out ( pg_err_name e ) ) }
    }
    ( atomic_store over 1 )
    ( thread_join th )
    ? & < way 3 == ( atomic_load right ) 0 { ( string_push_str out `, a wrong cancel request` ) } {}
    ^ out
}

// A listener whose server sends `what` after the LISTEN and then says nothing
// more, and what two waits came to. `answers`: it answers when it is asked
// whether it is there, once.
@ listens ( Vec u ) what b answers → String {
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` ) ( ready hello )
    : ( Vec u ) taken ( vec_new [u] )
    : i tag ( pgw_begin taken 67 )
    ( pgw_put_cstr taken `LISTEN` )
    ( pgw_end taken tag )
    ( ready taken )
    ( bytes_extend_bytes taken what )
    : ( Vec u ) empty ( vec_new [u] )
    ( msg empty 73 `` ) ( ready empty )
    : String out ( string_new )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ out } }
    : i port ( port_of l )
    : Atomic over ( atomic_new 0 )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ( play c hello ) ( play c taken )
                ? answers { ( play c empty ) } {}
                ~ == ( atomic_load over ) 0 { ( sleep_ms 5 ) }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ out } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_listen cfg [s | `a`] ) {
        T l0 → {
            : ~ PgListener q l0
            = . q idle_ms 100
            : ~ i k 0
            ~ < k 2 {
                // (A connection that is given up is not to be made again.)
                ? == k 1 { = . . q cfg port 1 } {}
                ?? ( pg_wait q 5000 ) {
                    T ev → { ( string_push_str out ?? ev { PgNotify _ → `note ` PgMissed → `missed ` PgQuiet → `quiet ` } ) }
                    F e → { ( string_push_str out ( pg_err_name e ) ) ( string_push_str out ` ` ) }
                }
                = k + k 1
            }
        }
        F e → { ( string_push_str out ( pg_err_name e ) ) }
    }
    ( atomic_store over 1 )
    ( thread_join th )
    ^ out
}

@ stray → ( Vec u ) { : ( Vec u ) out ( vec_new [u] ) ( msg out 68 `xx` ) ^ out }

// A NotificationResponse whose body, after the process, is `rest`.
@ note_msg s rest i zeros → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : i at ( pgw_begin out 65 )
    ( pgw_put32 out 7 )
    ( pgw_put_raw out rest )
    : ~ i k 0
    ~ < k zeros { ( vec_push [u] out # u 0 ) = k + k 1 }
    ( pgw_end out at )
    ^ out
}

// It ended with the connection given up, after `least` milliseconds or later:
// 100 of silence before it is asked and 100 for the answer, and 100 more when
// an answer came.
@ heard_as s name sink ( Vec u ) what b answers i least → v {
    : i t0 ( monotonic_ms )
    : String got ( listens what answers )
    ( ok name & ( is ( string_data got ) `missed PgConnFail ` ) >= - ( monotonic_ms ) t0 least )
}

// The server's end of a connection, for std/tls to run over: that way a test
// has the TlsConn, which can change its key.
: Wire { ( Locked TcpConn ) c }

% TlsTransport Wire {
    @ tt_read Wire self ( Vec u ) buf i max b wait → i {
        ^ ( locked_apply [TcpConn i] . self c \ inout TcpConn c → i {
            : !i NetErr r ? wait ( tcp_read_into c buf max ) ( tcp_try_read_into c buf max )
            ?? r {
                T n → { ^ ? | wait > n 0 n -3 }
                F e → { ^ ?? e { NetClosed → 0 _ → -1 } }
            }
        } )
    }
    @ tt_write Wire self ( Vec u ) bytes → b {
        ^ ( locked_apply [TcpConn b] . self c \ inout TcpConn c → b { ^ ?? ( tcp_write_all c bytes ) { T _ → T F _ → F } } )
    }
    // (A trait of a newer std/tls asks for these four as well.)
    @ tt_try_write Wire self ( Vec u ) bytes i off → i {
        ^ ( locked_apply [TcpConn i] . self c \ inout TcpConn c → i { ^ ?? ( tcp_try_write_wire c bytes off ) { T n → n F _ → -1 } } )
    }
    @ tt_wait_io Wire self b readable b writable i timeout_ms → i {
        ^ ( locked_apply [TcpConn i] . self c \ inout TcpConn c → i { ^ ( tcp_wait_io c readable writable timeout_ms ) } )
    }
    @ tt_write_deadline Wire self → i { ^ 0 }
    @ tt_shutdown Wire self b both → v { ( tt_close self ) }
    @ tt_set_timeout Wire self i ms → v {}
    @ tt_timeout_ms Wire self → i { ^ 0 }
    @ tt_set_write_deadline Wire self i ns → v {}
    @ tt_close Wire self → v { ( locked_with [TcpConn] . self c \ TcpConn c → v { ( tcp_close_conn c ) } ) }
    @ tt_peer Wire self → s { ^ `` }
}

// Over TLS: take what the client sends, and answer with that.
@ tls_play TlsConn t ( Vec u ) answer → v {
    : ( Vec u ) got ( vec_new [u] )
    ?? ( tls_server_read_into t got 4096 ) { T _ → {} F _ → {} }
    ?? ( tls_server_write t answer ) { T _ → {} F _ → {} }
}

// A server that changes its TLS key in the middle of a query and asks the
// client to do the same. The session can be told to stop, and is not.
@ new_key → s {
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) { T x → x F _ → { ^ `no identity` } }
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` ) ( ready hello )
    : ( Vec u ) empty ( vec_new [u] )
    ( msg empty 73 `` ) ( ready empty )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ `no listener` } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ( play c ( bytes_from_str `S` ) )
                ?? ( tls_accept_over ( dyn TlsTransport @ Wire { ( locked_new [TcpConn] c ) } ) id ( vec_new [u] ) ) {
                    T t → {
                        ( tls_play t hello )
                        : ( Vec u ) got ( vec_new [u] )
                        ?? ( tls_server_read_into t got 4096 ) { T _ → {} F _ → {} }
                        ?? ( tls_key_update t T ) { T _ → {} F _ → {} }
                        ( sleep_ms 100 )
                        ?? ( tls_server_write t empty ) { T _ → {} F _ → {} }
                        // Under the new keys, both ways.
                        ( tls_play t empty )
                        ?? ( tls_server_read_into t got 4096 ) { T _ → {} F _ → {} }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ `no thread` } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslRequire
    : ~ s how `both answered`
    ?? ( pg_session cfg ) {
        T s → {
            ( pg_set_stop s ( pg_stop_new ) )
            ?? ( pg_script s `` ) { T _ → {} F e → { = how ( pg_err_name e ) } }
            ?? ( pg_script s `` ) { T _ → {} F e → { = how ( pg_err_name e ) } }
        }
        F e → { = how ( pg_err_name e ) }
    }
    ( thread_join th )
    ^ how
}

// The same while a listener waits: a notification comes after the new key.
@ heard_after_new_key → s {
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) { T x → x F _ → { ^ `no identity` } }
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` ) ( ready hello )
    : ( Vec u ) empty ( vec_new [u] )
    ( msg empty 73 `` ) ( ready empty )
    : ( Vec u ) note ( vec_new [u] )
    : i at ( pgw_begin note 65 )
    ( pgw_put32 note 7 ) ( pgw_put_cstr note `jobs` ) ( pgw_put_cstr note `42` )
    ( pgw_end note at )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ `no listener` } }
    : i port ( port_of l )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ( play c ( bytes_from_str `S` ) )
                ?? ( tls_accept_over ( dyn TlsTransport @ Wire { ( locked_new [TcpConn] c ) } ) id ( vec_new [u] ) ) {
                    T t → {
                        ( tls_play t hello )
                        ( tls_play t empty )
                        ?? ( tls_key_update t T ) { T _ → {} F _ → {} }
                        ( sleep_ms 100 )
                        ?? ( tls_server_write t note ) { T _ → {} F _ → {} }
                        : ( Vec u ) got ( vec_new [u] )
                        ?? ( tls_server_read_into t got 4096 ) { T _ → {} F _ → {} }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ `no thread` } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslRequire
    : ~ s how `nothing`
    ?? ( pg_listen cfg [s | `jobs`] ) {
        T made → {
            : ~ PgListener l made
            : ~ i k 0
            ~ < k 2 {
                ?? ( pg_wait l 2000 ) {
                    T ev → ?? ev { PgNotify _ → { = how `heard` } PgMissed → {} PgQuiet → {} }
                    F e → { = how ( pg_err_name e ) }
                }
                = k + k 1
            }
        }
        F e → { = how ( pg_err_name e ) }
    }
    ( thread_join th )
    ^ how
}

// A COPY under a timeout, on a server that does not end it. `way` 0: data that
// goes on and on; 1: rows are taken, and their end is not answered; 2: the same
// as 0, and every cancel request is taken, slowly (the others name no key to
// cancel with). The error, and whether it came in time.
@ copy_cut i way → String {
    : ( Vec u ) hello ( vec_new [u] )
    ( auth hello 0 `` )
    ? == way 2 {
        : i key ( pgw_begin hello 75 )
        ( pgw_put32 hello 4711 ) ( pgw_put32 hello 7 )
        ( pgw_end hello key )
    } {}
    ( ready hello )
    : ( Vec u ) begun ( vec_new [u] )
    : i tag ( pgw_begin begun 67 )
    ( pgw_put_cstr begun `BEGIN` )
    ( pgw_end begun tag )
    : i rdy ( pgw_begin begun 90 )
    ( vec_push [u] begun # u 84 )
    ( pgw_end begun rdy )
    : ( Vec u ) open ( vec_new [u] )
    ( msg open 49 `` ) ( msg open 50 `` )
    : i way_in ( pgw_begin open ? == way 1 71 72 )
    ( vec_push [u] open # u 0 ) ( pgw_put16 open 0 )
    ( pgw_end open way_in )
    : ( Vec u ) row ( vec_new [u] )
    ( msg row 100 `1\n` )
    : String out ( string_new )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ out } }
    : i port ( port_of l )
    : TcpListener asks ( TcpListener_share l )
    : Atomic over ( atomic_new 0 )
    : Atomic ended ( Atomic_share over )
    : Atomic up ( atomic_new 0 )
    : Atomic is_up ( Atomic_share up )
    : Thread th ?? ( thread_spawn \ → v {
        ?? ( tcp_accept l ) {
            T c → {
                ( atomic_store up 1 )
                ( play c hello ) ( play c begun ) ( play c open )
                // (The first row is late, and none after it: for 2 there is always
                // something to read.)
                ( sleep_ms 300 )
                : i t0 ( monotonic_ms )
                ~ & != way 1 & < - ( monotonic_ms ) t0 12000 == ( atomic_load ended ) 0 {
                    ?? ( tcp_write_all c row ) { T _ → {} F _ → { break } }
                    ? == way 0 { ( sleep_ms 10 ) } {}
                }
                ~ == ( atomic_load ended ) 0 { ( sleep_ms 10 ) }
            }
            F _ → {}
        }
    } ) { T x → x F _ → { ^ out } }
    : Atomic done ( Atomic_share over )
    : ?Thread asked ? != way 2 @ ?Thread { F } ?? ( thread_spawn \ → v {
        // (The first to connect is the session.)
        ~ == ( atomic_load is_up ) 0 { ( sleep_ms 1 ) }
        ~ == ( atomic_load done ) 0 { ?? ( tcp_accept asks ) { T _ask → { ( sleep_ms 400 ) } F _ → { break } } }
    } ) { T x → @ ?Thread { T x } F _ → @ ?Thread { F } }
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `127.0.0.1` )
    = . cfg port port
    = . cfg sslmode # PgSslMode PgSslDisable
    ?? ( pg_session cfg ) {
        T s → {
            : i t0 ( monotonic_ms )
            : !i PgError r ( pg_transaction [i] s \ PgTxn t → !i PgError {
                ( pg_set_timeout t 100 )
                ? == way 1 {
                    : ~ PgCopyIn c \ ( pg_copy_in t `COPY t FROM STDIN` )
                    \ ( pg_copy_write c ( slice_of_str `1\n` ) )
                    ^ ( pg_copy_end c )
                } {}
                : ~ PgCopyOut o \ ( pg_copy_out t `COPY t TO STDOUT` )
                ~ \ ( pg_copy_next o ) {}
                ^ @ !i PgError { T 0 }
            } )
            ( string_push_str out ?? r { T _ → `ended` F e → ( pg_err_name e ) } )
            : i ms - ( monotonic_ms ) t0
            ( string_push_str out ? & > ms 4000 < ms 9000 ` in time` ` not in time` )
        }
        F e → { ( string_push_str out ( pg_err_name e ) ) }
    }
    ( atomic_store over 1 )
    // (A server that waits for the next cancel request sees that it is over.)
    ?? asked {
        T x → {
            ?? ( tcp_connect `127.0.0.1` port ) { T _ → {} F _ → {} }
            ( thread_join x )
        }
        F → {}
    }
    ( thread_join th )
    ^ out
}

@ main → i {
    // Each of these waits out the five seconds a server has, so they run
    // beside each other.
    : Atomic good ( atomic_new 0 )
    : ~ i k 0
    : ~ ( Vec Thread ) beside ( vec_new [Thread] )
    ~ < k 3 {
        : Atomic mine ( Atomic_share good )
        : i way k
        ?? ( thread_spawn \ → v {
            : i bit << 1 way
            ? ( is ( string_data ( copy_cut way ) ) `PgTimeout in time` ) { : i _was ( atomic_add mine bit ) } {}
        } ) { T th → { ( vec_push [Thread] beside th ) } F _ → {} }
        = k + k 1
    }
    ~ > ( vec_len [Thread] beside ) 0 { ?? ( vec_pop [Thread] beside ) { T th → { ( thread_join th ) } F → {} } }
    : i which ( atomic_load good )
    ( ok `copy out: a server that goes on sending is given up` != & which 1 0 )
    ( ok `copy in: its end is never answered` != & which 2 0 )
    ( ok `copy out: the cancel requests take their time` != & which 4 0 )
    ( ok `TLS: a new key while a listener waits` ( is ( heard_after_new_key ) `heard` ) )
    ( ok `TLS: a new key in the middle of a query` ( is ( new_key ) `both answered` ) )
    ( heard_as `listen: a server gone without a word` ( vec_new [u] ) F 200 )
    ( heard_as `listen: one that says it is there, and is then gone` ( vec_new [u] ) T 300 )
    ( heard_as `listen: a notification without its payload` ( note_msg `a` 1 ) F 0 )
    ( heard_as `listen: …with nothing in it` ( note_msg `` 0 ) F 0 )
    ( heard_as `listen: …with more than it has` ( note_msg `a` 3 ) F 0 )
    ( heard_as `listen: rows that nobody asked for` ( stray ) F 0 )
    ( ok `cancel: taken, and the query ends` ( is ( string_data ( cut_short 0 ) ) `PgTimeout safe, goes on` ) )
    ( ok `cancel: taken, and the query does not end` ( is ( string_data ( cut_short 1 ) ) `PgTimeout unknown, PgConnFail` ) )
    ( ok `cancel: perhaps still on its way, so nothing follows` ( is ( string_data ( cut_short 2 ) ) `PgTimeout safe, PgConnFail` ) )
    ( ok `cancel: nobody takes it` ( is ( string_data ( cut_short 3 ) ) `PgTimeout unknown, PgConnFail` ) )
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

    : ( Vec u ) short ( vec_new [u] )
    ( msg short 82 `` ) ( ready short )
    ( ok `a login message without its code is no Ok` ( is ( login short ) `PgAuth` ) )
    : ( Vec u ) gss ( vec_new [u] )
    ( auth gss 7 `` ) ( ready gss )
    ( ok `a kind of login that the client does not have` ( is ( login gss ) `PgAuth` ) )
    ( ok `a row wider than its description ends the connection` ( is ( string_data ( wide_row ) ) `PgConnLost, PgConnFail` ) )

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
