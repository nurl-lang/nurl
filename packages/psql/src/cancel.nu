// packages/psql/src/cancel.nu — making a connection's socket, and asking the
// server over a second one to stop what the first is running.
//
//   : PgStop stop ( pg_stop_new )
//   ( pg_set_stop s stop )          what `s` runs from now on ends when…
//   ( pg_stop stop )                …this is called, from any fiber or thread
//   ( pg_set_timeout s 500 )        …or after so many milliseconds
//
// PostgreSQL takes a cancel request for a connection, not for a query: it
// stops whatever that connection runs when the request gets there. So one
// goes out only while an answer is waited for, and nothing else is sent until
// the server has closed the second connection, which it does when the signal
// has been given. A cancel that ended in any other way may still be on its
// way: the first connection is not used again then.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/time.nu`
$ `config.nu`
$ `err.nu`
$ `pgwire.nu`

// Says once, for good, that whatever it was given to is to stop.
: PgStop { Atomic said }

@ PgStop_share PgStop s → PgStop { ^ @ PgStop { ( Atomic_share . s said ) } }

@ PgStop_drop sink PgStop s → v {}

@ pg_stop_new → PgStop { ^ @ PgStop { ( atomic_new 0 ) } }

@ pg_stop PgStop s → v { ( atomic_store . s said 1 ) }

@ pg_stopped PgStop s → b { ^ != 0 ( atomic_load . s said ) }

// What a connection's requests are held to.
: PgLimits {
    i ms  // for each request, 0 none
    b watched  // `stop` was given by the caller
    PgStop stop
    i own_ms  // `ms` as the configuration has it
}

@ _pg_limits i ms → PgLimits { ^ @ PgLimits { ms F ( pg_stop_new ) ms } }

@ _pg_limits_clone PgLimits l → PgLimits { ^ @ PgLimits { . l ms . l watched ( PgStop_share . l stop ) . l own_ms } }

// Why a request was cut short: 1 its time was up, 2 it was told to stop.
@ _pg_cut_kind i cut → PgErrKind { ^ ? == cut 1 # PgErrKind PgTimeout # PgErrKind PgCancelled }

// The server's answer to an SSLRequest: 83 'S', 78 'N', -1 none.
@ __pg_ssl_request TcpConn conn → i {
    : ( Vec u ) req ( vec_new [u] )
    ( pgw_put32 req 8 )
    ( pgw_put32 req 80877103 )
    ?? ( tcp_write_all conn req ) { T _ → {} F _ → { ^ -1 } }
    // One byte and no more: what follows it belongs to the handshake.
    ?? ( tcp_read_chunk conn 1 ) {
        T one → { ? == ( vec_len [u] one ) 0 { ^ -1 } {} ^ ( slice_byte ( slice_from_vec [u] one ) 0 ) }
        F _ → { ^ -1 }
    }
}

// A socket to `addr` with the TLS `cfg` asks for, all of it by the monotonic
// time `at_ms` (0: no limit), which stays the connection's deadline. `tls` is
// then 1 with TLS, 0 without, 2 when it was asked for and the server has none.
@ _pg_dial PgConfig cfg s addr i at_ms inout i tls → !TcpConn PgError {
    = tls 0
    : i left ? > at_ms 0 - at_ms ( monotonic_ms ) 0
    ? & > at_ms 0 <= left 0 { ^ @ !TcpConn PgError { F ( pg_error # PgErrKind PgConnFail ) } } {}
    // The dialer connects the socket: the kernel's, or a node's of a
    // simulated network (std/net_sim.nu's netsim_dialer). The client runs
    // over either unchanged, TLS included.
    : TcpConn conn ?? ( net_dial . cfg dialer addr . cfg port left ) {
        T c → c
        F _ → { ^ @ !TcpConn PgError { F ( pg_error # PgErrKind PgConnFail ) } }
    }
    ? > at_ms 0 {
        ( tcp_set_read_deadline conn at_ms )
        ( tcp_set_write_deadline conn * at_ms 1000000 )
    } {}
    ?? . cfg sslmode { PgSslDisable → { ^ @ !TcpConn PgError { T conn } } _ → {} }
    : i answer ? . cfg direct_tls 83 ( __pg_ssl_request conn )
    ? == answer 83 {
        : TlsClient how ( __pg_tls_terms cfg )
        ?? ( tcp_starttls_with conn ( string_data . cfg host ) how * at_ms 1000000 ) {
            T _ → {}
            F _ → {
                ^ @ !TcpConn PgError { F ( pg_error_text # PgErrKind PgTls ? ?? . how check { TlsCheckNone → F _ → T }
                    `the TLS handshake failed, or the server's certificate is not one to trust` `the TLS handshake failed` ) }
            }
        }
        // A server that names a protocol names this one, and one that was not
        // asked first has to: another service would read the login as its own.
        : String speaks ( tcp_alpn_protocol conn )
        ? | & . cfg direct_tls == ( string_len speaks ) 0 & > ( string_len speaks ) 0 == 0 ( nurl_str_eq ( string_data speaks ) `postgresql` ) {
            ^ @ !TcpConn PgError { F ( pg_error_text # PgErrKind PgTls `the server at the other end of TLS does not say that it is PostgreSQL` ) }
        } {}
        = tls 1
        ^ @ !TcpConn PgError { T conn }
    } {}
    ? < answer 0 { ^ @ !TcpConn PgError { F ( pg_error # PgErrKind PgConnFail ) } } {}
    ?? . cfg sslmode { PgSslPrefer → {} _ → { ^ @ !TcpConn PgError { F ( pg_error_text # PgErrKind PgTls `the server does not offer TLS` ) } } }
    = tls 2
    ^ @ !TcpConn PgError { T conn }
}

// What `cfg` says about TLS, in std/tls's terms.
@ __pg_tls_terms PgConfig cfg → TlsClient {
    : ~ TlsClient how ( tls_client_new )
    = . how alpn ( string_from `postgresql` )
    = . how check # TlsCheck TlsCheckNone
    ?? . cfg roots {
        T r → { = . how roots @ ?TlsRoots { T ( TlsRoots_share r ) } = . how check # TlsCheck TlsCheckChain }
        F → {}
    }
    ?? . cfg sslmode {
        PgSslVerifyFull → { = . how check # TlsCheck TlsCheckName }
        PgSslVerifyCa → { = . how check # TlsCheck TlsCheckChain }
        _ → {}
    }
    ?? . cfg ident { T id → { ( tls_client_show how id ) } F → {} }
    ^ how
}

// The address of the server at the other end, without its port: a name can
// stand for several servers, and only this one knows the connection.
@ _pg_peer PgConfig cfg TcpConn conn → String {
    ? ! ( net_dialer_is_kernel . cfg dialer ) { ^ ( string_clone . cfg host ) } {}
    : String all ( string_from ( tcp_peer_addr conn ) )
    : ( Slice u ) b ( string_bytes all )
    : ~ i end ( slice_len [u] b )
    ~ & > end 0 != ( slice_byte b end ) 58 { = end - end 1 }
    ? <= end 0 { ^ ( string_clone . cfg host ) } {}
    ? & == ( slice_byte b 0 ) 91 == ( slice_byte b - end 1 ) 93 { ^ ( string_substr all 1 - end 1 ) } {}
    ^ ( string_substr all 0 end )
}

// Ask the server at `addr` to stop what the connection with this `key` (its
// BackendKeyData) runs, by `at_ms`. 1: it was asked, and is done with it. 0:
// it was not asked. -1: it may have been, and may still act on it.
//
// `tls`: the connection has TLS, and this one gets it, too, or is not made:
// the key would let anybody who reads it cancel.
@ _pg_ask_cancel PgConfig cfg s addr b tls ( Vec u ) key i at_ms → i {
    ? == ( vec_len [u] key ) 0 { ^ 0 } {}
    : ~ PgConfig way ( pg_config_clone cfg )
    ? ! tls { = . way sslmode # PgSslMode PgSslDisable } {
        ?? . way sslmode { PgSslPrefer → { = . way sslmode # PgSslMode PgSslRequire } _ → {} }
    }
    : ~ i got_tls 0
    : TcpConn conn ?? ( _pg_dial way addr at_ms got_tls ) { T x → x F _ → { ^ 0 } }
    : ( Vec u ) ask ( vec_with_cap [u] + 8 ( vec_len [u] key ) )
    ( pgw_put32 ask + 8 ( vec_len [u] key ) )
    ( pgw_put32 ask 80877102 )
    ( bytes_extend_bytes ask key )
    ?? ( tcp_write_all conn ask ) { T _ → {} F _ → { ^ -1 } }
    ^ ?? ( tcp_read_chunk conn 1 ) {
        T got → ? == ( vec_len [u] got ) 0 1 -1
        F e → ?? e { NetClosed → 1 _ → -1 }
    }
}
