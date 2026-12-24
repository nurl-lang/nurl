// packages/psql/tests/sim_test.nu — the client over a network that is not the
// kernel's: a dialer of std/net_sim, chosen in the configuration, reaches a small
// PostgreSQL in this process, in plaintext and over TLS.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/net_sim.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/tls_ident.nu`
$ `stdlib/std/x509_gen.nu`
$ `src/pg.nu`

: ~ i g_fail 0

@ check s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

// ── node 2: a minimal PostgreSQL server ───────────────────────────────

// The big-endian integer of `n` bytes at `at`.
@ be_int ( Vec u ) b i at i n → i {
    : ~ i v 0
    : ~ i k 0
    ~ < k n { = v | << v 8 # i ( vec_at [u] b + at k ) = k + k 1 }
    ^ v
}

// The end (exclusive) of the C string at `at`.
@ cstr_end ( Vec u ) b i at → i {
    : ~ i k at
    ~ & < k ( vec_len [u] b ) != 0 # i ( vec_at [u] b k ) { = k + k 1 }
    ^ k
}

// A backend message: its type, then its length and payload.
@ be_msg ( Vec u ) out i mtype ( Vec u ) payload → v {
    ( vec_push [u] out # u mtype )
    ( pgw_put32 out + 4 ( vec_len [u] payload ) )
    ( bytes_extend_bytes out payload )
}

@ be_ready ( Vec u ) out → v {
    : ( Vec u ) z ( vec_new [u] )
    ( vec_push [u] z # u 73 )
    ( be_msg out 90 z )
}

// One text column called "v".
@ be_row_desc ( Vec u ) out → v {
    : ( Vec u ) t ( vec_new [u] )
    ( pgw_put16 t 1 )
    ( pgw_put_cstr t `v` )
    ( pgw_put32 t 0 ) ( pgw_put16 t 0 ) ( pgw_put32 t 25 ) ( pgw_put16 t -1 ) ( pgw_put32 t -1 ) ( pgw_put16 t 0 )
    ( be_msg out 84 t )
}

@ be_data_row ( Vec u ) out ( Vec u ) value → v {
    : ( Vec u ) d ( vec_new [u] )
    ( pgw_put16 d 1 )
    ( pgw_put32 d ( vec_len [u] value ) )
    ( bytes_extend_bytes d value )
    ( be_msg out 68 d )
}

@ be_complete ( Vec u ) out → v {
    : ( Vec u ) c ( vec_new [u] )
    ( pgw_put_cstr c `SELECT 1` )
    ( be_msg out 67 c )
}

@ be_empty ( Vec u ) out i mtype → v { ( be_msg out mtype ( vec_new [u] ) ) }

// Serve one client until it says Terminate: answers go out at each Sync
// (and after a simple Query), as PostgreSQL flushes them. Counts the
// statements it was asked to parse and the SSL requests it saw. With an
// identity it accepts an SSLRequest and upgrades the connection in place.
@ pg_fake TcpConn c Atomic parses Atomic ssl_asks ? ( Arc TlsIdent ) tls → v {
    : ~ b upgrade F
    : ( Vec u ) in ( vec_new [u] )
    : ( Vec u ) out ( vec_new [u] )
    : ( Vec u ) value ( vec_new [u] )
    : ~ b started F
    : ~ i at 0
    ~ T {
        // Every whole message already in.
        : ~ b more T
        ~ more {
            : i have - ( vec_len [u] in ) at
            ? ! started {
                ? < have 8 { = more F } {
                    : i len ( be_int in at 4 )
                    ? < have len { = more F } {
                        : i code ( be_int in + at 4 4 )
                        ? == code 80877103 {
                            : i _n ( atomic_add ssl_asks 1 )
                            ?? tls {
                                T _ → {
                                    ( vec_push [u] out # u 83 )
                                    = upgrade T
                                }
                                F → { ( vec_push [u] out # u 78 ) }
                            }
                        } {
                            = started T
                            : ( Vec u ) auth ( vec_new [u] )
                            ( pgw_put32 auth 0 )
                            ( be_msg out 82 auth )
                            : ( Vec u ) ps ( vec_new [u] )
                            ( pgw_put_cstr ps `server_version` ) ( pgw_put_cstr ps `16.0-sim` )
                            ( be_msg out 83 ps )
                            : ( Vec u ) key ( vec_new [u] )
                            ( pgw_put32 key 4242 ) ( pgw_put32 key 7 )
                            ( be_msg out 75 key )
                            ( be_ready out )
                        }
                        = at + at len
                        ?? ( tcp_write_all c out ) { T _ → {} F _ → { ^ v } }
                        ( vec_clear [u] out )
                        ? upgrade {
                            = upgrade F
                            ?? tls {
                                T id → {
                                    ?? ( tcp_starttls_server c ( arc_clone [TlsIdent] id ) ( vec_new [u] ) ) {
                                        T _ → {}
                                        F _ → { ^ v }
                                    }
                                }
                                F → {}
                            }
                        } {}
                    }
                }
            } {
                ? < have 5 { = more F } {
                    : i mtype # i ( vec_at [u] in at )
                    : i len + 1 ( be_int in + at 1 4 )
                    ? < have len { = more F } {
                        : i body + at 5
                        ? == mtype 80 {  // Parse
                            : i _n ( atomic_add parses 1 )
                            ( be_empty out 49 )
                        } {}
                        ? == mtype 68 {  // Describe: one text parameter, one text column
                            : ( Vec u ) pd ( vec_new [u] )
                            ( pgw_put16 pd 1 ) ( pgw_put32 pd 25 )
                            ( be_msg out 116 pd )
                            ( be_row_desc out )
                        } {}
                        ? == mtype 66 {  // Bind: keep the first parameter's bytes
                            : ~ i p ( cstr_end in body )
                            = p ( cstr_end in + p 1 )
                            = p + p 1
                            : i nfmt ( be_int in p 2 )
                            = p + + p 2 * 2 nfmt
                            : i nparams ( be_int in p 2 )
                            = p + p 2
                            ( vec_clear [u] value )
                            ? > nparams 0 {
                                : i plen ( be_int in p 4 )
                                ? > plen 0 { ( vec_extend_range [u] value in + p 4 plen ) } {}
                            } {}
                            ( be_empty out 50 )
                        } {}
                        ? == mtype 69 {  // Execute
                            ( be_data_row out value )
                            ( be_complete out )
                        } {}
                        ? == mtype 67 { ( be_empty out 51 ) } {}  // Close
                        ? == mtype 83 {  // Sync
                            ( be_ready out )
                            ?? ( tcp_write_all c out ) { T _ → {} F _ → { ^ v } }
                            ( vec_clear [u] out )
                        } {}
                        ? == mtype 81 {  // simple Query
                            ( be_row_desc out )
                            : ( Vec u ) ok ( vec_new [u] )
                            ( bytes_extend_str ok `ok` )
                            ( be_data_row out ok )
                            ( be_complete out )
                            ( be_ready out )
                            ?? ( tcp_write_all c out ) { T _ → {} F _ → { ^ v } }
                            ( vec_clear [u] out )
                        } {}
                        ? == mtype 88 { ^ v } {}  // Terminate
                        = at + at len
                    }
                }
            }
        }
        ?? ( tcp_read_into c in 4096 ) { T _ → {} F _ → { ^ v } }
    }
}

@ pg_cell_is PgResult r s want → b { ^ ?? ( pg_get_s ( pg_row r 0 ) 0 ) { T o → ( pg_opt_is o want ) F _ → F } }

@ pg_opt_is ? String o s want → b {
    ?? o { T x → { ^ == 0 ( nurl_str_cmp ( string_data x ) want ) } F → { ^ F } }
}

@ sim_connect NetSim net i port PgSslMode mode → !PgConn PgError {
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `10.0.0.3` )
    = . cfg port port
    = . cfg user ( string_from `u` )
    = . cfg database ( string_from `d` )
    = . cfg sslmode mode
    = . cfg dialer ( netsim_dialer net 0 )
    ^ ( pg_connect cfg )
}

@ main → i {
    : NetSim net ( netsim_new 3 11 0 1 0 )
    : TcpListener pl ?? ( netsim_listen net 2 5432 ) { T x → x F _ → { ( check `listen on node 2` F ) ^ 1 } }
    : Atomic parses ( atomic_new 0 )
    : Atomic ssl_asks ( atomic_new 0 )
    : Atomic p2 ( Atomic_share parses )
    : Atomic s2 ( Atomic_share ssl_asks )
    // Two connections: sslmode prefer (declined: plaintext) and require
    // (declined: PgTls).
    : !Thread ThreadErr psrv ( thread_spawn \ → v {
        : ~ i n 0
        ~ < n 2 {
            ?? ( tcp_accept ( TcpListener_share pl ) ) {
                T c → { ( pg_fake c ( Atomic_share p2 ) ( Atomic_share s2 ) @ ?( Arc TlsIdent ) { F } ) }
                F _ → {}
            }
            = n + n 1
        }
    } )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) {
        T x → x
        F _ → {
            ( check `a TLS identity` F )
            ^ 1
        }
    }
    : TcpListener ptl ?? ( netsim_listen net 2 5433 ) {
        T x → x
        F _ → {
            ( check `listen on node 2, 5433` F )
            ^ 1
        }
    }
    : Atomic tparses ( atomic_new 0 )
    : Atomic tasks ( atomic_new 0 )
    : Atomic tp2 ( Atomic_share tparses )
    : Atomic ts2 ( Atomic_share tasks )
    : ( Arc TlsIdent ) pid ( arc_clone [TlsIdent] id )
    : !Thread ThreadErr ptsrv ( thread_spawn \ → v {
        ?? ( tcp_accept ( TcpListener_share ptl ) ) {
            T c → { ( pg_fake c ( Atomic_share tp2 ) ( Atomic_share ts2 ) @ ?( Arc TlsIdent ) { T ( arc_clone [TlsIdent] pid ) } ) }
            F _ → {}
        }
    } )

    // ── psql from node 0 ──
    ?? ( sim_connect net 5432 # PgSslMode PgSslPrefer ) {
        T c → {
            ( check `psql connects over the sim, plaintext` ! ( pg_conn_tls c ) )
            ( check `sslmode prefer asked, the server declined` == ( atomic_load ssl_asks ) 1 )
            : ( Vec PgVal ) ps ( vec_new [PgVal] )
            ( vec_push [PgVal] ps @ PgVal { PgText ( string_from `hello` ) } )
            ?? ( pg_query_vec c `SELECT $1::text` ps ) {
                T r → { ( check `pg_query_params over the sim` ( pg_cell_is r `hello` ) ) }
                F e → { ( check `pg_query_params over the sim` F ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `\n` ) }
            }
            : ( Vec ( Vec PgVal ) ) sets ( vec_new [( Vec PgVal )] )
            : ~ i k 0
            ~ < k 3 {
                : ( Vec PgVal ) one ( vec_new [PgVal] )
                : String v ( string_from `v` )
                ( string_push_int v k )
                ( vec_push [PgVal] one @ PgVal { PgText v } )
                ( vec_push [( Vec PgVal )] sets one )
                = k + k 1
            }
            ?? ( pg_query_many c `SELECT $1::text` sets ) {
                T rs → {
                    : b all & & == ( vec_len [PgResult] rs ) 3 ( pg_cell_is ( vec_at [PgResult] rs 0 ) `v0` ) & ( pg_cell_is ( vec_at [PgResult] rs 1 ) `v1` ) ( pg_cell_is ( vec_at [PgResult] rs 2 ) `v2` )
                    ( check `pg_query_many over the sim, in order` all )
                }
                F _ → { ( check `pg_query_many over the sim, in order` F ) }
            }
            ( check `the statement was parsed once (the cache)` == ( atomic_load parses ) 1 )
            ?? ( _pg_script c `SELECT 1` ) {
                T r → { ( check `a simple query over the sim` ( pg_cell_is r `ok` ) ) }
                F _ → { ( check `a simple query over the sim` F ) }
            }
        }
        F e → { ( check `psql connects over the sim, plaintext` F ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `\n` ) }
    }
    ?? ( sim_connect net 5432 # PgSslMode PgSslRequire ) {
        T _ → { ( check `sslmode require, the server declined: PgTls` F ) }
        F e → { ( check `sslmode require, the server declined: PgTls` == 0 ( nurl_str_cmp ( pg_err_name e ) `PgTls` ) ) }
    }
    ?? ( sim_connect net 5433 # PgSslMode PgSslRequire ) {
        T c → {
            ( check `sslmode require over the sim: TLS` ( pg_conn_tls c ) )
            : ( Vec PgVal ) ps ( vec_new [PgVal] )
            ( vec_push [PgVal] ps @ PgVal { PgText ( string_from `over tls` ) } )
            ?? ( pg_query_vec c `SELECT $1::text` ps ) {
                T r → { ( check `a query over TLS over the sim` ( pg_cell_is r `over tls` ) ) }
                F e → { ( check `a query over TLS over the sim` F ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `\n` ) }
            }
        }
        F e → { ( check `sslmode require over the sim: TLS` F ) ( nurl_print ( pg_err_name e ) ) ( nurl_print `\n` ) }
    }

    ?? psrv { T t → { ( thread_join t ) } F _ → { ( check `pg server thread` F ) } }
    ?? ptsrv { T t → { ( thread_join t ) } F _ → { ( check `pg TLS server thread` F ) } }
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `sim: all passed\n` )
    ^ 0
}
