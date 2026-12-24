// net_starttls_threads.nu — connections upgraded in place (tcp_starttls)
// from several threads at the same time each keep their own TLS state:
// every echo comes back to the connection that sent it, and closing one
// connection leaves the others alone.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/x509_gen.nu`

// Client threads, connections each makes, echoes on each connection.
@ threads → i { ^ 4 }

@ conns → i { ^ 24 }

@ echoes → i { ^ 12 }

// Read exactly `n` bytes; F when the connection ends or fails first.
@ read_n TcpConn c ( Vec u ) buf i n → b {
    ( vec_clear [u] buf )
    ~ < ( vec_len [u] buf ) n {
        ?? ( tcp_read_into c buf - n ( vec_len [u] buf ) ) {
            T k → { ? == k 0 { ^ F } {} }
            F _ → { ^ F }
        }
    }
    ^ T
}

// The port `l` listens on.
@ port_of TcpListener l → i {
    : String address ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len address ) {
        : i ch ( string_get address k )
        ? == ch 58 { = port 0 } { ? & >= ch 48 <= ch 57 { = port + * port 10 - ch 48 } {} }
        = k + k 1
    }
    ^ port
}

// Upgrade each accepted connection and send every 8 bytes back.
@ serve TcpListener l ( Arc TlsIdent ) id i count → v {
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i k 0
    ~ < k count {
        ?? ( tcp_accept l ) {
            T c → {
                ( tcp_set_timeout c 10000 )
                ?? ( tcp_starttls_server c ( arc_clone [TlsIdent] id ) ( vec_new [u] ) ) {
                    T _ → {
                        : ~ b on T
                        ~ on {
                            = on ( read_n c buf 8 )
                            ? on { ?? ( tcp_write_all c buf ) { T _ → {} F _ → { = on F } } } {}
                        }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
        = k + k 1
    }
}

// One connection: upgraded, then `echoes` messages no other one sends.
// The number of echoes that came back as sent.
@ one_conn i port i tag → i {
    : TcpConn c ?? ( tcp_connect `127.0.0.1` port ) { T x → x F _ → { ^ 0 } }
    ( tcp_set_timeout c 10000 )
    ?? ( tcp_starttls c `localhost` F ) { T _ → {} F _ → { ^ 0 } }
    : ( Vec u ) out ( vec_new [u] )
    : ( Vec u ) in ( vec_new [u] )
    : ~ i good 0
    : ~ i k 0
    ~ < k ( echoes ) {
        ( vec_clear [u] out )
        ( bytes_push_u32_be out # u32 tag )
        ( bytes_push_u32_be out # u32 k )
        ?? ( tcp_write_all c out ) { T _ → {} F _ → { ^ good } }
        ? ! ( read_n c in 8 ) { ^ good } {}
        ? ( bytes_eq in out ) { = good + good 1 } {}
        = k + k 1
    }
    ^ good
}

@ main → i {
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) {
        T x → x
        F _ → { ^ 1 }
    }
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ 2 } }
    : i port ( port_of l )
    : Atomic good ( atomic_new 0 )
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i t 0
    ~ < t ( threads ) {
        : TcpListener tl ( TcpListener_share l )
        : ( Arc TlsIdent ) tid ( arc_clone [TlsIdent] id )
        ?? ( thread_spawn_owned \ → v { ( serve tl tid ( conns ) ) } ) { T h → { ( vec_push [Thread] ts h ) } F _ → { ^ 3 } }
        : Atomic g ( Atomic_share good )
        : i me t
        ?? ( thread_spawn_owned \ → v {
            : ~ i k 0
            ~ < k ( conns ) {
                : i _n ( atomic_add g ( one_conn port + * me 1000 k ) )
                = k + k 1
            }
        } ) { T h → { ( vec_push [Thread] ts h ) } F _ → { ^ 3 } }
        = t + t 1
    }
    ~ > ( vec_len [Thread] ts ) 0 {
        ?? ( vec_pop [Thread] ts ) { T h → { : i _j ( thread_join h ) } F → {} }
    }
    : i want * * ( threads ) ( conns ) ( echoes )
    ( nurl_print ? == ( atomic_load good ) want `every echo came back to its own connection\n` `echoes lost or mixed\n` )
    ^ 0
}
