// quic_server_deadlines.nu — the QUIC listener keeps its connections in a
// heap by deadline (stdlib/std/quic_server.nu), so a turn of its loop costs
// what the connections it touches cost.
//
// 400 clients say hello and nothing more. Each asks for an idle timeout of
// its own, 300 to 700 ms in no order, and the server sends its answer again
// meanwhile, so deadlines are neither equal nor in the order of the clients,
// and move up and down the heap.
// Each connection goes at its idle timeout, once, and the heap is checked
// from inside the loop at every one of them: a parent is never due after
// its children, and each connection knows its place.
//
// The event finds the server in a Locked cell: the closure is made before
// the server is, and a plain local would be captured as it was then, empty.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/quic_client.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/std/quic_server.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http3_server.nu`

: i CLIENTS 400

@ creds → QuicCreds {
    : String dir ( env_temp_dir )
    : String cp ( string_clone dir )
    ( string_push_str cp `/nurl_quic_deadlines.crt` )
    : String kp ( string_clone dir )
    ( string_push_str kp `/nurl_quic_deadlines.key` )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    ?? ( write_file ( string_data cp ) ( string_data . cert cert_pem ) ) { T _ → {} F _ → {} }
    ?? ( write_file ( string_data kp ) ( string_data . cert key_pem ) ) { T _ → {} F _ → {} }
    ^ ( http3_creds_load ( string_data cp ) ( string_data kp ) )
}

@ hellos UdpSocket sock QuicServer srv i port → v {
    : ( Vec u ) to ?? ( udp_addr_resolve `127.0.0.1` port ) { T a → a F _ → ( udp_addr_new ) }
    : ~ i k 0
    ~ < k CLIENTS {
        : QuicTp tp ( quic_client_default_tp )
        ( quic_tp_set_max_idle_timeout tp + 300 % * k 149 400 )
        : QuicConn c ( quic_conn_new_client to `localhost` `echo` tp 0 ( monotonic_ms ) )
        : ~ b more T
        ~ more {
            : ( Vec u ) d ( vec_with_cap [u] 4096 )
            ( quic_conn_send_into c ( monotonic_ms ) d )
            = more > ( vec_len [u] d ) 0
            ? more { ?? ( udp_send_addr sock d to ) { T _ → {} F _ → {} } } {}
        }
        = k + k 1
        // (One at a time: a hello is two datagrams, and twenty of them do not
        // fit into the 42 KB a UDP socket has on FreeBSD.)
        : i t0 ( monotonic_ms )
        ~ < ( quic_server_accepted srv ) k {
            ? > - ( monotonic_ms ) t0 5000 { ( nurl_println `a hello was lost` ) ^ } {}
            ( sleep_ms 1 )
        }
    }
}

@ main → i {
    : QuicCreds cr ( creds )
    ?? ( udp_bind `127.0.0.1` 0 ) {
        T sock → {
            : QuicTp tp ( http3_default_tp )
            ( quic_tp_set_max_idle_timeout tp 700 )
            : Atomic gone ( atomic_new 0 )
            : Atomic wrong ( atomic_new 0 )
            : Atomic checked ( atomic_new 0 )
            : ( Locked ( Vec QuicServer ) ) self ( locked_new [( Vec QuicServer )] ( vec_new [QuicServer] ) )
            : QuicServer srv ( quic_server_new sock cr ( tls_alpn_pack `echo` ) tp \ QuicConn c i ev → v {
                ? == ev 3 {
                    ( locked_with [( Vec QuicServer )] self \ ( Vec QuicServer ) me → v {
                        ~ s me {
                            ( atomic_add checked 1 )
                            ? ! ( _quic_server_heap_ok s ) { ( atomic_add wrong 1 ) } {}
                        }
                    } )
                    // (last: who waits for it finds the check done)
                    ( atomic_add gone 1 )
                } {}
            } )
            : QuicServer known ( QuicServer_share srv )
            ( locked_with [( Vec QuicServer )] self \ ( Vec QuicServer ) me → v { ( vec_push [QuicServer] me ( QuicServer_share known ) ) } )
            : i port ( udp_local_port sock )
            : QuicServer served ( QuicServer_share srv )
            ?? ( thread_spawn \ → v { ( quic_server_run served ) } ) {
                T th → {
                    ?? ( udp_bind `127.0.0.1` 0 ) { T from → ( hellos from srv port ) F _ → {} }
                    : i t0 ( monotonic_ms )
                    ~ & < ( atomic_load gone ) CLIENTS < - ( monotonic_ms ) t0 20000 { ( sleep_ms 20 ) }
                    ( nurl_print `accepted: ` ) ( nurl_println_int ( quic_server_accepted srv ) )
                    ( nurl_print `gone at their timeout: ` ) ( nurl_println_int ( atomic_load gone ) )
                    ( nurl_print `heap looked at: ` ) ( nurl_println_int ( atomic_load checked ) )
                    ( nurl_print `heap out of order: ` ) ( nurl_println_int ( atomic_load wrong ) )
                    ( quic_server_stop srv )
                    ( thread_join th )
                    // (the server holds its event, which holds the server)
                    ( locked_with [( Vec QuicServer )] self \ ( Vec QuicServer ) me → v { ( vec_clear [QuicServer] me ) } )
                }
                F _ → ( nurl_println `no thread` )
            }
        }
        F _ → ( nurl_println `cannot bind` )
    }
    ^ 0
}
