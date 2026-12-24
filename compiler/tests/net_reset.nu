// net_reset.nu — a connection that was reset is not one that ended: a read
// says NetReset where the peer threw the connection away, NetClosed where it
// closed it, on the system's sockets and on the simulated network. A body
// that ends with its connection is whole only after the second.
//
// And tcp_conn_shutdown of both sides says the end: the peer reads what was
// written before it, then NetClosed, while this side still holds the
// connection.
//
// requires: live

$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/net_sim.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/http.nu`

@ say s where s what String got s want → v {
    ( nurl_print where )
    ( nurl_print what )
    ( nurl_print `: ` )
    ( nurl_print ( string_data got ) )
    ( nurl_println ? ( string_eq got ( string_from want ) ) `` ` FAILED` )
}

@ hear TcpConn c → String {
    ^ ?? ( tcp_read_chunk c 100 ) {
        T x → ( bytes_to_str x )
        F e → ( string_from ( net_err_name e ) )
    }
}

@ send TcpConn c s text → v { ?? ( tcp_write_str c text ) { T _ → {} F _ → {} } }

: Pair { TcpConn client TcpConn server }

// A connection's two ends, the server's having read nothing.
@ system_pair → Pair {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : TcpConn c ?? ( tcp_connect `127.0.0.1` ( tcp_local_port l ) ) { T x → x F _ → { ( nurl_panic `no connection` ) } }
    ^ @ Pair { c ?? ( tcp_accept l ) { T x → x F _ → { ( nurl_panic `nobody came` ) } } }
}

@ sim_pair NetSim net i port → Pair {
    : TcpListener l ?? ( netsim_listen net 0 port ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : TcpConn c ?? ( netsim_connect net 1 `10.0.0.1` port 5000 ) { T x → x F _ → { ( nurl_panic `no connection` ) } }
    ^ @ Pair { c ?? ( tcp_accept l ) { T x → x F _ → { ( nurl_panic `nobody came` ) } } }
}

// What the server's end does to a client that waits in a read.
@ check s where Pair closed Pair reset Pair shut → v {
    ( send . closed server `all of it` )
    ( tcp_close_conn . closed server )
    ( say where `closed, what was sent` ( hear . closed client ) `all of it` )
    ( say where `…then` ( hear . closed client ) `NetClosed` )

    // Closing with something unread resets the connection.
    ( send . reset client `a question nobody reads` )
    ?? ( tcp_wait_io . reset server T F 5000 ) { 1 → {} _ → ( nurl_println `nothing came FAILED` ) }
    ( tcp_close_conn . reset server )
    ( say where `reset` ( hear . reset client ) `NetReset` )

    ( send . shut server `the last word` )
    ( tcp_conn_shutdown . shut server T )
    ( say where `shut both ways, what was sent` ( hear . shut client ) `the last word` )
    ( say where `…then` ( hear . shut client ) `NetClosed` )
    ( say where `…and nothing more goes out` ?? ( tcp_write_str . shut server `late` ) { T _ → ( string_from `sent` ) F _ → ( string_from `refused` ) } `refused` )
}

// An answer whose body ends with its connection, and which of the two ends it
// got: a cut one is an error, not a short body.
@ answer b cut → String {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : i port ( tcp_local_port l )
    : TcpListener served ( TcpListener_share l )
    : !Thread ThreadErr th ( thread_spawn \ → v {
        : TcpConn c ?? ( tcp_accept served ) { T x → x F _ → { ^ } }
        // The request's first bytes; the rest of it is what is left unread.
        : ( Vec u ) some ( vec_new [u] )
        ?? ( tcp_read_into c some ? cut 1 4096 ) { T _ → {} F _ → {} }
        ( send c `HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nhalf` )
        ? cut { ( sleep_ms 200 ) } {}
        ( tcp_close_conn c )
    } )
    : String url ( string_from `http://127.0.0.1:` )
    ( string_push_int url port )
    : String out ?? ( http_get ( string_data url ) ) {
        T r → ( string_from ( http_body_str r ) )
        F _ → ( string_from `an error` )
    }
    ?? th { T h → { : i _j ( thread_join h ) } F _ → {} }
    ^ out
}

@ main → i {
    ( check `sockets: ` ( system_pair ) ( system_pair ) ( system_pair ) )
    : NetSim net ( netsim_new 2 7 0 1 0 )
    ( check `simulated: ` ( sim_pair net 1001 ) ( sim_pair net 1002 ) ( sim_pair net 1003 ) )
    ( say `http: ` `a body to the close` ( answer F ) `half` )
    ( say `http: ` `…that was cut` ( answer T ) `an error` )
    ^ 0
}
