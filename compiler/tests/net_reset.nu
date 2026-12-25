// net_reset.nu — a connection that was reset is not one that ended: a read
// says NetReset where the peer threw the connection away, NetClosed where it
// closed it. The end on the system's sockets and on the simulated network, the
// reset here on the second; net_reset_sockets.nu has it on the first.
//
// And tcp_conn_shutdown of both sides says the end: the peer reads what was
// written before it, then NetClosed, while this side still holds the
// connection.
//
// requires: live

$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/net_sim.nu`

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

: Ends { TcpConn client TcpConn server }

// A connection's two ends, the server's having read nothing.
@ system_pair → Ends {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : TcpConn c ?? ( tcp_connect `127.0.0.1` ( tcp_local_port l ) ) { T x → x F _ → { ( nurl_panic `no connection` ) } }
    ^ @ Ends { c ?? ( tcp_accept l ) { T x → x F _ → { ( nurl_panic `nobody came` ) } } }
}

@ sim_pair NetSim net i port → Ends {
    : TcpListener l ?? ( netsim_listen net 0 port ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : TcpConn c ?? ( netsim_connect net 1 `10.0.0.1` port 5000 ) { T x → x F _ → { ( nurl_panic `no connection` ) } }
    ^ @ Ends { c ?? ( tcp_accept l ) { T x → x F _ → { ( nurl_panic `nobody came` ) } } }
}

// What the server's end does to a client that waits in a read.
@ check s where Pair closed Pair shut → v {
    ( send . closed server `all of it` )
    ( tcp_close_conn . closed server )
    ( say where `closed, what was sent` ( hear . closed client ) `all of it` )
    ( say where `…then` ( hear . closed client ) `NetClosed` )

    ( send . shut server `the last word` )
    ( tcp_conn_shutdown . shut server T )
    ( say where `shut both ways, what was sent` ( hear . shut client ) `the last word` )
    ( say where `…then` ( hear . shut client ) `NetClosed` )
    ( say where `…and nothing more goes out` ?? ( tcp_write_str . shut server `late` ) { T _ → ( string_from `sent` ) F _ → ( string_from `refused` ) } `refused` )
}

@ main → i {
    ( check `sockets: ` ( system_pair ) ( system_pair ) )
    : NetSim net ( netsim_new 2 7 0 1 0 )
    ( check `simulated: ` ( sim_pair net 1001 ) ( sim_pair net 1002 ) )
    // Closing with something unread resets the connection.
    : Ends p ( sim_pair net 1003 )
    ( send . p client `a question nobody reads` )
    ?? ( tcp_wait_io . p server T F 5000 ) { 1 → {} _ → ( nurl_println `nothing came FAILED` ) }
    ( tcp_close_conn . p server )
    ( say `simulated: ` `reset` ( hear . p client ) `NetReset` )
    ^ 0
}
