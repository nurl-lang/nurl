// net_sim_tls: TLS over a simulated network (Agora #250) — the record
// layer reads and writes a NetSim socket through std/tls.nu's
// TlsTransport, so the handshake, the ciphers and the session run as over
// the kernel's sockets, with no socket opened.
//
// Node 0 accepts a plaintext connection and takes the server side of the
// handshake (tls_accept_conn_ident, an identity generated in memory and
// loaded with tls_ident_pem); node 1 dials and upgrades its connection in
// place (tcp_starttls). An echo crosses in both directions, encrypted.
// Then the link is cut after the TCP connection is up: a handshake bounded
// by a deadline (tcp_starttls_until) fails with NetTimeout when it passes,
// and once the link heals a new connection's handshake goes through.
// Last, a client that writes and reads by turns, as one that pipelines has to
// (tcp_try_write_wire, tcp_try_read_into, tcp_wait_io and _wake): two megabytes
// to a server that echoes piece by piece, and so reads on only while its echo is
// taken. The write deadline and the shutdown reach the transport as well.
// And a server that goes on with its connection as a TcpConn (tcp_conn_from_tls):
// what it writes, prepares and says at its end goes under its own keys.
$ `stdlib/core/io.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/net_sim.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/waker.nu`

@ check s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
}

// One accepted connection: the TLS server side, then echo what arrives.
// A handshake the network cut off ends with the read timeout.
@ serve_one TcpListener l ( Arc TlsIdent ) id Atomic shook → v {
    ?? ( tcp_accept l ) {
        T c → {
            ( tcp_set_timeout c 1000 )
            ?? ( tls_accept_conn_ident c id ( vec_new [u] ) ) {
                T tc → {
                    : i _s ( atomic_add shook 1 )
                    ?? ( tls_server_read tc 1024 ) {
                        T msg → { : !v TlsErr _w ( tls_server_write tc msg ) }
                        F _ → {}
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }
}

@ echo_all TcpListener l ( Arc TlsIdent ) id → v {
    ?? ( tcp_accept l ) {
        F _ → {}
        T c → ?? ( tls_accept_conn_ident c id ( vec_new [u] ) ) {
            F _ → {}
            T tc → {
                ~ T {
                    ?? ( tls_server_read tc 16384 ) {
                        T piece → {
                            ? == ( vec_len [u] piece ) 0 { ^ } {}
                            ?? ( tls_server_write tc piece ) { T _ → {} F _ → { ^ } }
                        }
                        F _ → { ^ }
                    }
                }
            }
        }
    }
}

// The server's side as a TcpConn: an answer by each way to write, then the end.
@ serve_as_tcp TcpListener l ( Arc TlsIdent ) id → v {
    ?? ( tcp_accept l ) {
        F _ → {}
        T c → ?? ( tls_accept_conn_ident c id ( vec_new [u] ) ) {
            F _ → {}
            T tc → {
                : TcpConn s ( tcp_conn_from_tls tc )
                : ( Vec u ) said ?? ( tcp_read_chunk s 1024 ) { T b → b F _ → ( vec_new [u] ) }
                : !v NetErr _a ( tcp_write_all s said )
                : !v NetErr _b ( tcp_write_all2 s said said )
                ?? ( tcp_prepare_write s said ) { T wire → { : !i NetErr _n ( tcp_try_write_wire s wire 0 ) } F _ → {} }
                ( tcp_close_conn s )
            }
        }
    }
}

@ from_the_server NetSim net ( Arc TlsIdent ) id → v {
    : TcpListener l ?? ( netsim_listen net 0 10443 ) { T x → x F _ → { ( check `listen` F ) ^ } }
    : !Thread ThreadErr srv ( thread_spawn \ → v { ( serve_as_tcp l id ) } )
    : TcpConn c ?? ( netsim_connect net 1 `10.0.0.1` 10443 5000 ) { T x → x F _ → { ( check `connect` F ) ^ } }
    ( check `a server that goes on as a TcpConn` ?? ( tcp_starttls c `localhost` F ) { T _ → T F _ → F } )
    : !v NetErr _w ( tcp_write_str c `ab` )
    : ( Vec u ) got ( vec_new [u] )
    : ~ NetErr end NetOther
    : ~ b more T
    ~ more { ?? ( tcp_read_into c got 1024 ) { T _ → {} F e → { = end e = more F } } }
    ( check `…is read, whichever way it wrote` ( slice_bytes_eq ( slice_from_vec [u] got ) ( slice_of_str `abababab` ) ) )
    ( check `…to its end` ?? end { NetClosed → T _ → F } )
    ?? srv { T h → { : i _j ( thread_join h ) } F _ → {} }
}

// All of `data` there and back over `c`, neither side waiting for the other.
@ both_ways TcpConn c ( Vec u ) data ? Waker w → b {
    : ( Vec u ) wire ( vec_new [u] )
    : ( Vec u ) none ( vec_new [u] )
    ?? ( tcp_prepare_write2_to c wire data none ) { T _ → {} F _ → { ^ F } }
    : ( Vec u ) back ( vec_new [u] )
    : ~ i at 0
    : ~ i full 0
    ~ < ( vec_len [u] back ) ( vec_len [u] data ) {
        : i sent ? < at ( vec_len [u] wire ) ?? ( tcp_try_write_wire c wire at ) { T n → n F _ → -1 } 0
        ? < sent 0 { ^ F } {}
        = at + at sent
        : i got ?? ( tcp_try_read_into c back 65536 ) { T n → n F _ → -1 }
        ? < got 0 { ^ F } {}
        ? & == sent 0 == got 0 {
            : b more < at ( vec_len [u] wire )
            ? more { = full + full 1 } {}
            : i r ?? w { T k → ( tcp_wait_io_wake c T more k 5000 ) F → ( tcp_wait_io c T more 5000 ) }
            ? != r 1 { ^ F } {}
        } {}
    }
    ^ & > full 0 ( slice_bytes_eq ( slice_from_vec [u] back ) ( slice_from_vec [u] data ) )
}

@ by_turns NetSim net ( Arc TlsIdent ) id → v {
    : TcpListener l ?? ( netsim_listen net 0 9443 ) { T x → x F _ → { ( check `listen` F ) ^ } }
    : !Thread ThreadErr srv ( thread_spawn \ → v { ( echo_all l id ) } )
    : TcpConn c ?? ( netsim_connect net 1 `10.0.0.1` 9443 5000 ) { T x → x F _ → { ( check `connect` F ) ^ } }
    ( check `a connection to write and read by turns` ?? ( tcp_starttls c `localhost` F ) { T _ → T F _ → F } )
    : ( Vec u ) buf ( vec_new [u] )
    // (The server's session tickets come first, and are no data.)
    : ~ b quiet F
    : ~ b empty T
    : ~ i looks 0
    ~ & ! quiet < looks 50 {
        = empty & empty ?? ( tcp_try_read_into c buf 1024 ) { T n → == n 0 F _ → F }
        = quiet == ( tcp_wait_io c T F 200 ) 0
        = looks + looks 1
    }
    ( check `nothing there yet: a try-read answers 0` empty )
    ( check `…and a wait ends with its time` quiet )
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k 2000000 { ( vec_push [u] data # u & ^^ k >> k 8 255 ) = k + k 1 }
    ( check `two megabytes there and back` ( both_ways c data @ ?Waker { F } ) )
    : Waker w ( waker_new )
    ( check `…and once more, with a waker` ( both_ways c data @ ?Waker { T ( Waker_share w ) } ) )
    ( waker_wake w )
    ( check `a wake ends the wait` == ( tcp_wait_io_wake c T F w 5000 ) 2 )
    ( tcp_set_write_deadline c 77 )
    ( check `the write deadline is the transport's` == ( tcp_write_deadline c ) 77 )
    ( check `…and past it no wait to write` == ( tcp_wait_io c F T 5000 ) 0 )
    : ( Vec u ) late ( vec_new [u] )
    ( vec_push [u] late # u 23 )
    ( check `…and nothing more goes out, though there is room` ?? ( tcp_try_write_wire c late 0 ) { T _ → F F e → ?? e { NetTimeout → T _ → F } } )
    ( tcp_set_write_deadline c 0 )
    ( tcp_conn_shutdown c T )
    ( check `shut down: a read says closed` ?? ( tcp_read_into c buf 1024 ) { T _ → F F e → ?? e { NetClosed → T _ → F } } )
    ( tcp_close_conn c )
    ?? srv { T h → { : i _j ( thread_join h ) } F _ → {} }
}

@ main → i {
    : NetSim net ( netsim_new 2 250 0 1 0 )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : ( Arc TlsIdent ) id ?? ( tls_ident_pem ( string_clone . cert cert_pem ) ( string_clone . cert key_pem ) ) {
        T x → x
        F _ → {
            ( nurl_print `identity: FAILED\n` )
            ^ 1
        }
    }
    ( check `an identity from PEM text in memory` T )
    : TcpListener l ?? ( netsim_listen net 0 443 ) {
        T x → x
        F _ → {
            ( nurl_print `listen: FAILED\n` )
            ^ 1
        }
    }
    : Atomic shook ( atomic_new 0 )
    : Atomic sh ( Atomic_share shook )
    : !Thread ThreadErr srv ( thread_spawn \ → v { ( serve_one ( TcpListener_share l ) ( arc_clone [TlsIdent] id ) sh ) } )

    : TcpConn c ?? ( netsim_connect net 1 `10.0.0.1` 443 5000 ) {
        T x → x
        F _ → {
            ( nurl_print `connect: FAILED\n` )
            ^ 1
        }
    }
    ( check `the client's handshake over the simulated wire` ?? ( tcp_starttls c `localhost` F ) { T _ → T F _ → F } )
    : ( Vec u ) hello ( bytes_from_str `hello over TLS on a simulated wire` )
    ( check `an encrypted write` ?? ( tcp_write_all c hello ) { T _ → T F _ → F } )
    : ( Vec u ) got ( vec_new [u] )
    ~ < ( vec_len [u] got ) ( vec_len [u] hello ) {
        ?? ( tcp_read_into c got 1024 ) {
            T _ → {}
            F _ → { break }
        }
    }
    ( check `the echo comes back decrypted` ( slice_bytes_eq ( slice_from_vec [u] got ) ( slice_from_vec [u] hello ) ) )
    ?? srv {
        T h → { : i _j ( thread_join h ) }
        F _ → {}
    }
    ( check `the server's side of the handshake` == ( atomic_load shook ) 1 )

    // ── a partition mid-handshake ──
    : TcpListener l2 ?? ( netsim_listen net 0 8443 ) {
        T x → x
        F _ → {
            ( nurl_print `listen: FAILED\n` )
            ^ 1
        }
    }
    : Atomic shook2 ( atomic_new 0 )
    : Atomic sh2 ( Atomic_share shook2 )
    : !Thread ThreadErr srv2 ( thread_spawn \ → v {
        ( serve_one ( TcpListener_share l2 ) ( arc_clone [TlsIdent] id ) ( Atomic_share sh2 ) )
        ( serve_one ( TcpListener_share l2 ) ( arc_clone [TlsIdent] id ) ( Atomic_share sh2 ) )
    } )
    : TcpConn cut ?? ( netsim_connect net 1 `10.0.0.1` 8443 5000 ) {
        T x → x
        F _ → {
            ( nurl_print `connect: FAILED\n` )
            ^ 1
        }
    }
    ( netsim_partition net 0 1 )
    : i t0 ( monotonic_ns )
    : !v NetErr cut_r ( tcp_starttls_until cut `localhost` F + t0 300000000 )
    : i spent_ms / - ( monotonic_ns ) t0 1000000
    ( check `cut off mid-handshake, the deadline ends it: NetTimeout` ?? cut_r { T _ → F F e → ?? e { NetTimeout → T _ → F } } )
    ( check `…when it passes, not later` & >= spent_ms 299 < spent_ms 2000 )
    ( netsim_heal net 0 1 )
    : TcpConn again ?? ( netsim_connect net 1 `10.0.0.1` 8443 5000 ) {
        T x → x
        F _ → {
            ( nurl_print `connect after the heal: FAILED\n` )
            ^ 1
        }
    }
    ( check `healed, a new handshake goes through` ?? ( tcp_starttls_until again `localhost` F + ( monotonic_ns ) 5000000000 ) { T _ → T F _ → F } )
    : ( Vec u ) ping ( bytes_from_str `after the heal` )
    : !v NetErr _pw ( tcp_write_all again ping )
    : ( Vec u ) back ( vec_new [u] )
    ~ < ( vec_len [u] back ) ( vec_len [u] ping ) {
        ?? ( tcp_read_into again back 1024 ) {
            T _ → {}
            F _ → { break }
        }
    }
    ( check `and carries an echo` ( slice_bytes_eq ( slice_from_vec [u] back ) ( slice_from_vec [u] ping ) ) )
    ?? srv2 {
        T h → { : i _j ( thread_join h ) }
        F _ → {}
    }
    ( check `the server: the cut handshake ended, the second completed` == ( atomic_load shook2 ) 1 )
    ( by_turns net id )
    ( from_the_server net id )
    ^ 0
}
