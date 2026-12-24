// packages/psql/src/login.nu — making a connection: the startup message, the login,
// pg_connect.

$ `state.nu`
$ `line.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/hash_md5.nu`
$ `stdlib/std/random.nu`
$ `err.nu`
$ `config.nu`
$ `cancel.nu`
$ `saslprep.nu`
$ `scram.nu`
$ `pgwire.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`

// ── byte helpers ──────────────────────────────────────────────────
@ __rd32 ( Vec u ) v i off → i {
    : ~ i acc 0
    : ~ i k 0
    ~ < k 4 { = acc | << acc 8 ( _bget v + off k ) = k + k 1 }
    ^ acc
}

@ __push_raw ( Vec u ) v s raw → v { ( pgw_put_raw v raw ) }

@ __push_cstr ( Vec u ) v s raw → v { ( pgw_put_cstr v raw ) }

@ __push_strv ( Vec u ) v String s → v { ( pgw_put_slice v ( string_bytes s ) ) }

// Bytes [from,to) of a Vec u as a heap String.
@ __slice_str ( Vec u ) v i from i to → String {
    : ( Slice u ) b ( slice_from_vec [u] v )
    : i n ? > to from - to from 0
    : String out ( string_with_cap n )
    ? > n 0 { ( string_push_window out b from n ) } {}
    ^ out
}

// StartupMessage, but for its length: protocol 3.0 and the session's settings.
@ _pg_startup PgConfig cfg s database → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ( pgw_put32 out 196608 )  // protocol 3.0
    ( __push_cstr out `user` )
    ( __push_cstr out ( string_data . cfg user ) )
    ( __push_cstr out `database` )
    ( __push_cstr out database )
    ? > ( string_len . cfg options ) 0 {
        ( __push_cstr out `options` )
        ( __push_cstr out ( string_data . cfg options ) )
    } {}
    ? > ( string_len . cfg application_name ) 0 {
        ( __push_cstr out `application_name` )
        ( __push_cstr out ( string_data . cfg application_name ) )
    } {}
    ( __push_cstr out `client_encoding` )
    ( __push_cstr out `UTF8` )
    ( vec_push [u] out # u 0 )  // trailing terminator
    ^ out
}

// The next whole message during startup, its payload copied out.
: PgMsg {
    i mtype
    ( Vec u ) payload
}

@ __pg_next inout PgConnImpl c → !PgMsg PgError {
    ~ T {
        : i n ( pgw_frame . c rxbuf . c rpos )
        ? < n 0 { = . c broken T ^ @ !PgMsg PgError { F ( pg_error # PgErrKind PgProtocol ) } } {}
        ? > n 0 {
            : i at . c rpos
            : i mtype ( _bget . c rxbuf at )
            : ( Vec u ) payload ( bytes_slice . c rxbuf + at 5 + at n )
            = . c rpos + at n
            ^ @ !PgMsg PgError { T @ PgMsg { mtype payload } }
        } {}
        ? ! ( _pg_fill c ) { ^ @ !PgMsg PgError { F ( pg_error_text # PgErrKind PgConnFail `the server hung up during the login` ) } } {}
    }
}

// Frame and send a typed frontend message (authentication).
@ __pg_send_typed inout PgConnImpl c i mtype ( Vec u ) payload → i {
    : i at ( pgw_begin . c txbuf mtype )
    ( bytes_extend_bytes . c txbuf payload )
    ( pgw_end . c txbuf at )
    ^ ? ( _pg_flush c ) 1 0
}

// ── authentication ────────────────────────────────────────────────
// MD5: "md5" + md5_hex( md5_hex(password ++ user) ++ salt )
@ __pg_md5_auth inout PgConnImpl c s user s password ( Vec u ) salt → i {
    : ( Vec u ) inner ( vec_new [u] )
    ( __push_raw inner password )
    ( __push_raw inner user )
    : ( Vec u ) inner_d ( md5_pure inner )
    : String inner_hex ( bytes_to_hex inner_d )

    : ( Vec u ) outer ( vec_new [u] )
    ( __push_strv outer inner_hex )
    ( bytes_extend_bytes outer salt )
    : ( Vec u ) outer_d ( md5_pure outer )
    : String outer_hex ( bytes_to_hex outer_d )

    : ( Vec u ) payload ( vec_new [u] )
    ( __push_raw payload `md5` )
    ( __push_strv payload outer_hex )
    ( vec_push [u] payload # u 0 )
    : i ok ( __pg_send_typed c 112 payload )

    ^ ok
}

// Run the whole startup→auth→ReadyForQuery sequence. `plain_fallback`:
// sslmode=prefer found no TLS — a password goes only through SCRAM. `bound` is
// what a login can be bound to (scram.nu); with `must` no other login will do.
@ __pg_authenticate inout PgConnImpl c s user s password b plain_fallback ( Vec u ) bound b must → !v PgError {
    : String nonce ( rand_hex_str 18 )
    : ~ ? PgScram scram @ ?PgScram { F }
    : ~ String expected ( string_new )

    // The steps come in order: SASL (1), Continue (2), Final (3), whose
    // signature is the server's proof that it knows the password, and only
    // then AuthenticationOk; ReadyForQuery only after that.
    : ~ i sasl 0
    : ~ b authed F
    : ~ i done 0
    : ~ i rc 0
    ~ == done 0 {
        : !PgMsg PgError mr ( __pg_next c )
        : PgMsg m ?? mr {
            T x → x
            F e → {
                ?? . e kind { PgConnFail → { ^ @ !v PgError { F e } } _ → {} }
                = done 1
                = rc 1
                @ PgMsg { 0 ( vec_new [u] ) }
            }
        }
        ? == done 1 {} {
            : i t . m mtype
            : ( Vec u ) pl . m payload
            ? == t 82 {
                // AuthenticationRequest
                // (One without its code asks for nothing known: it is no Ok.)
                : i sub ? < ( vec_len [u] pl ) 4 -1 ( __rd32 pl 0 )
                // Nothing is asked after AuthenticationOk, and no other method
                // once SCRAM has begun: what the login proved would not be
                // what it ended with.
                ? | authed & != sasl 0 | == sub 3 == sub 5 { = done 1 = rc 2 = authed F } {
                    ? == sub 0 {
                        // AuthenticationOk: keep reading until Z.
                        ? | & == sasl 0 ! must == sasl 3 { = authed T } { = done 1 = rc 2 }
                    } {}
                    ? | == sub 3 == sub 5 {
                        // Cleartext (3) and MD5 (5) hand whoever asks the
                        // password, or a hash of it to crack offline: never
                        // to a server reached by falling back from TLS.
                        ? plain_fallback { = done 1 = rc 5 } {}
                        ? & must == done 0 { = done 1 = rc 6 } {}
                    } {}
                    ? & == sub 3 == done 0 {
                        ? == ( nurl_str_len password ) 0 { = done 1 = rc 4 } {
                            : ( Vec u ) pw ( vec_new [u] )
                            ( __push_cstr pw password )
                            : i _o ( __pg_send_typed c 112 pw )
                        }
                    } {}
                    ? & == sub 5 == done 0 {
                        ? == ( nurl_str_len password ) 0 { = done 1 = rc 4 } {
                            : ( Vec u ) salt ( bytes_slice pl 4 ( vec_len [u] pl ) )
                            : i _o ( __pg_md5_auth c user password salt )
                        }
                    } {}
                    ? == sub 10 {
                        ? == ( nurl_str_len password ) 0 { = done 1 = rc 4 } {
                            ? != sasl 0 { = done 1 = rc 2 } {
                                = sasl 1
                                : ( Slice u ) list ( slice_from_vec [u] pl )
                                : i n ( slice_len [u] list )
                                = scram ( pg_scram_choose ? > n 4 ( slice_window [u] list 4 - n 4 ) list bound must )
                                ?? scram {
                                    T x → {
                                        : String first ( pg_scram_first x ( string_data nonce ) )
                                        : ( Vec u ) payload ( vec_new [u] )
                                        ( __push_cstr payload . x mechanism )
                                        ( pgw_put32 payload ( string_len first ) )
                                        ( __push_strv payload first )
                                        : i _o ( __pg_send_typed c 112 payload )
                                    }
                                    F → { = done 1 = rc ? must 6 2 }
                                }
                            }
                        }
                    } {}
                    ? & == sub 11 != sasl 1 { = done 1 = rc 2 } {}
                    ? & == sub 11 == sasl 1 {
                        = sasl 2
                        // SASLContinue: payload is the server-first message
                        : String sf ( __slice_str pl 4 ( vec_len [u] pl ) )
                        : ?PgProof answer ?? scram {
                            T x → ( pg_scram_final x ( _pg_saslprep password ) ( string_data nonce ) sf )
                            F → @ ?PgProof { F }
                        }
                        ?? answer {
                            T p → {
                                : ( Vec u ) cf ( vec_new [u] )
                                ( __push_strv cf . p message )
                                : i _o ( __pg_send_typed c 112 cf )
                                = expected ( string_clone . p expected )
                            }
                            F → { = done 1 = rc 2 }
                        }
                    } {}
                    ? == sub 12 {
                        // SASLFinal: the server's own proof.
                        : String got ( __slice_str pl 4 ( vec_len [u] pl ) )
                        ? & == sasl 2 ( string_eq got expected ) { = sasl 3 } { = done 1 = rc 2 }
                    } {}
                    ? & & & & != sub 0 != sub 3 != sub 5 != sub 10 & != sub 11 != sub 12 {
                        = done 1 = rc ? > sub 0 7 2
                    } {}
                }
            } {
                ? == t 69 {
                    = . c err ( pgw_notice pl 0 ( vec_len [u] pl ) )
                    = done 1 = rc 3
                } {
                    ? == t 83 {
                        // ParameterStatus: key\0 value\0 — keep server_version.
                        : i pn ( vec_len [u] pl )
                        : ~ i e 0
                        ~ & < e pn != ( _bget pl e ) 0 { = e + e 1 }
                        : String key ( __slice_str pl 0 e )
                        ? ( nurl_str_eq ( string_data key ) `server_version` ) {
                            : i vs + e 1
                            : ~ i ve vs
                            ~ & < ve pn != ( _bget pl ve ) 0 { = ve + ve 1 }
                            = . c srv_ver ( __slice_str pl vs ve )
                        } {}
                        ? ( pgw_other_text pl 0 pn ) { = done 1 = rc 8 } {}
                    } {}
                    ? == t 75 {
                        = . c key ( vec_clone [u] pl )
                    } {}
                    ? == t 78 {} {}  // NoticeResponse
                    ? == t 90 { = . c txn ( _bget pl 0 ) = done 1 = rc ? authed 0 1 } {}  // ReadyForQuery
                }
            }
        }
    }
    ? == rc 0 { ^ @ !v PgError { T 0 } } {}
    ? == rc 4 { ^ @ !v PgError { F ( pg_error # PgErrKind PgNeedPassword ) } } {}
    ? == rc 5 { ^ @ !v PgError { F ( pg_error # PgErrKind PgInsecureAuth ) } } {}
    ? == rc 6 { ^ @ !v PgError { F ( pg_error_text # PgErrKind PgAuth `the login cannot be bound to the TLS connection, and channel_binding is require` ) } } {}
    ? == rc 7 { ^ @ !v PgError { F ( pg_error_text # PgErrKind PgAuth `the server asks for a login of a kind that this client does not have (GSSAPI, SSPI or another)` ) } } {}
    ? == rc 8 { ^ @ !v PgError { F ( pg_error_text # PgErrKind PgProtocol `the server does not send text as UTF-8, though it was asked to` ) } } {}
    ? == rc 3 { ^ @ !v PgError { F ( pg_error_server . c err ) } } {}
    ? == rc 1 { ^ @ !v PgError { F ( pg_error # PgErrKind PgProtocol ) } } {}
    ^ @ !v PgError { F ( pg_error # PgErrKind PgAuth ) }
}

// `e`, or, when it is only the consequence of a time limit that has passed
// (at_ms, monotonic; 0 none), the limit.
@ __pg_late i at_ms PgError e → PgError {
    ? & > at_ms 0 >= ( monotonic_ms ) at_ms {
        ?? . e kind {
            PgConnFail → { ^ ( pg_error_text # PgErrKind PgConnFail `not connected within connect_ms` ) }
            PgTls → { ^ ( pg_error_text # PgErrKind PgConnFail `not connected within connect_ms` ) }
            _ → {}
        }
    } {}
    ^ e
}

// …for whoever wants the bare connection, which any number of fibers may use
// at a time. A limit is for one that has it alone.
@ pg_connect PgConfig cfg → !PgConn PgError {
    ? > . cfg query_ms 0 { ^ @ !PgConn PgError { F ( pg_error_text # PgErrKind PgBadConfig `query_ms is for a pool or a session: use pg_pool or pg_session` ) } } {}
    ^ ( _pg_connect cfg )
}

@ _pg_connect PgConfig cfg → !PgConn PgError {
    : s wrong ( pgc_wrong cfg )
    ? > ( nurl_str_len wrong ) 0 { ^ @ !PgConn PgError { F ( pg_error_text # PgErrKind PgBadConfig wrong ) } } {}
    : i at_ms ? > . cfg connect_ms 0 + ( monotonic_ms ) . cfg connect_ms 0
    : ~ i got_tls 0
    : TcpConn conn ?? ( _pg_dial cfg ( string_data . cfg host ) at_ms got_tls ) {
        T x → x
        F e → { ^ @ !PgConn PgError { F ( __pg_late at_ms e ) } }
    }
    : b tls == got_tls 1
    : b plain_fallback == got_tls 2
    : b must ?? . cfg binding { PgBindRequire → T _ → F }
    : b bind & tls ?? . cfg binding { PgBindDisable → F _ → T }
    : ( Vec u ) bound ? bind ( pg_scram_bound ( tcp_tls_peer_cert conn ) ) ( vec_new [u] )
    : ~ PgConfig way ( pg_config_clone cfg )
    = . way password ( string_new )
    : String peer ( _pg_peer cfg conn )
    // The server names the database after the user when none is given; the
    // connection says which one it is, so the choice is made here.
    : String database ? > ( string_len . cfg database ) 0 ( string_clone . cfg database ) ( string_clone . cfg user )
    // The state now: every early return below lets go of it, and its drop
    // closes the connection.
    : ~ PgConnImpl c @ PgConnImpl {
        conn
        tls
        ( vec_with_cap [u] 65536 )
        0
        ( vec_with_cap [u] 1024 )
        ( pgw_notice_empty )
        ( vec_new [u] )
        ( arc_new [PgReach] @ PgReach { way peer } )
        0
        0
        F
        ( pg_stop_new )
        0
        0
        0
        0
        F
        ( string_new )
        0
        F
        0
        ( vec_with_cap [PgCollect] 1 )
    }

    // ── StartupMessage ──
    : ( Vec u ) startup ( _pg_startup cfg ( string_data database ) )

    ( pgw_put32 . c txbuf + 4 ( vec_len [u] startup ) )
    ( bytes_extend_bytes . c txbuf startup )
    = . c started 1
    ? ! ( _pg_flush c ) { ^ @ !PgConn PgError { F ( __pg_late at_ms ( pg_error # PgErrKind PgConnFail ) ) } } {}

    // Authentication failed: the connection is let go with the error (the
    // caller only inspects the PgError).
    ?? ( __pg_authenticate c ( string_data . cfg user ) ( string_data . cfg password ) plain_fallback bound must ) {
        T _ → {}
        F e → { ^ @ !PgConn PgError { F ( __pg_late at_ms e ) } }
    }
    ? > at_ms 0 {
        ( tcp_set_read_deadline . c conn 0 )
        ( tcp_set_write_deadline . c conn 0 )
    } {}
    // Ready: the send side starts empty, with what startup learned.
    : PgTx t @ PgTx {
        ( vec_with_cap [u] 1024 )
        ( vec_new [PgSlot] )
        0
        0
        F
        F
        F  // copying
        F
        F
        . c txn
        ( vec_new [PgStmt] )
        . cfg stmt_cache
        0
        0
        tls
        ( string_clone . c srv_ver )
        database
        ( string_clone . cfg user )
        ( string_clone . cfg host )
        ( arc_new [PgLimits] ( _pg_limits . cfg query_ms ) )
        0
        0
        2
        ( arc_new [( Vec PgCol )] ( vec_new [PgCol] ) )
    }
    ^ @ !PgConn PgError { T @ PgConn { ( locked_new [PgTx] t ) ( locked_new [PgConnImpl] c ) } }
}
