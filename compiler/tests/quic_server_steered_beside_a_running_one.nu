// quic_server_steered_beside_a_running_one.nu — loops of one address are
// steered one after another, each running at once: the first hands datagrams to
// the second's inbox while that is given its loop's waker, and is told when to
// answer by a Retry while it runs. The parameters a server is made with stay
// the caller's to change.

$ `stdlib/core/vec.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/std/quic_server.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/udp.nu`

@ bound → UdpSocket { ^ ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → ( udp_socket_none ) } }

@ server sink UdpSocket sock QuicTp tp → QuicServer {
    ^ ( quic_server_new sock ( quic_creds_none ) ( vec_new [u] ) tp \ QuicConn c i ev → v {} )
}

// Packets of a connection that loop 1 would have opened.
@ send_to_the_second i port → v {
    : UdpSocket from ( bound )
    : ( Vec u ) packet ( vec_zeroed [u] 40 )
    ( vec_put [u] packet 0 # u 64 )
    ( vec_put [u] packet 1 # u 1 )
    : ~ i k 0
    ~ < k 100 {
        ?? ( udp_send_to from packet `127.0.0.1` port ) { T _ → {} F _ → {} }
        ? == 0 % k 10 { ( sleep_ms 1 ) } {}
        = k + k 1
    }
}

@ main → i {
    : UdpSocket sock ( bound )
    : i port ( udp_local_port sock )
    : QuicTp tp ( quic_tp_new )
    : QuicSteer g ( quic_steer_new 2 )
    : QuicServer first ( server sock tp )
    ( quic_server_steer first g 0 )
    ?? ( thread_spawn \ → v { ( quic_server_run first ) } ) {
        T running → {
            : !Thread ThreadErr sending ( thread_spawn \ → v { ( send_to_the_second port ) } )
            : ~ i k 0
            ~ < k 20 {
                ( quic_server_set_retry_at first k )
                ( quic_tp_set_max_idle_timeout tp k )
                : QuicServer second ( server ( bound ) tp )
                ( quic_server_steer second g 1 )
                ( sleep_ms 1 )
                = k + k 1
            }
            ?? sending { T t → { : i _j ( thread_join t ) } F _ → {} }
            : i t0 ( monotonic_ms )
            ~ & == 0 ( quic_steer_forwarded g ) < - ( monotonic_ms ) t0 10000 { ( sleep_ms 1 ) }
            ( quic_server_stop first )
            : i _joined ( thread_join running )
            ( nurl_println ? > ( quic_steer_forwarded g ) 0 `forwarded` `nothing forwarded` )
        }
        F _ → { ( nurl_println `no thread` ) }
    }
    ^ 0
}
