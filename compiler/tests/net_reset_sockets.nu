// net_reset_sockets.nu — net_reset.nu's reset on the system's sockets: a read
// says NetReset where the peer threw the connection away, and an HTTP answer
// whose body such an end cuts is an error, not a short body.
//
// The peer closes with SO_LINGER at 0, which resets a connection everywhere.
// (Closing with something unread does so on Linux and Windows, not on FreeBSD.)
//
// requires: live

$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/core/mem.nu`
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

& `c` @ setsockopt i sock i32 level i32 name *u value i32 len → i32

// Close `c` so that its peer is reset.
unsafe @ reset TcpConn c → v {
    : i level ( posix_const `SOL_SOCKET` )
    : ( Vec u ) on ( vec_new [u] )
    // struct linger { 1, 0 }: two ints, on Windows two shorts
    ( vec_push [u] on 1 )
    ( vec_resize_zeroed [u] on 8 )
    : i32 rc ( setsockopt ( tcp_conn_wait_fd c ) # i32 level # i32 ? == level 1 13 128 ( vec_data [u] on ) # i32 8 )
    ? != # i rc 0 { ( nurl_println `no SO_LINGER FAILED` ) } {}
    ( tcp_close_conn c )
}

// An answer whose body ends with its connection, and which of the two ends it
// got: a cut one is an error, not a short body.
@ answer b cut → String {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_panic `no listener` ) } }
    : i port ( tcp_local_port l )
    : TcpListener served ( TcpListener_share l )
    : !Thread ThreadErr th ( thread_spawn \ → v {
        : TcpConn c ?? ( tcp_accept served ) { T x → x F _ → { ^ } }
        : ( Vec u ) some ( vec_new [u] )
        ?? ( tcp_read_into c some 4096 ) { T _ → {} F _ → {} }
        ( send c `HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nhalf` )
        ? cut { ( sleep_ms 200 ) } {}
        ? cut { ( reset c ) } { ( tcp_close_conn c ) }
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
    : Pair p ( system_pair )
    ( send . p server `the last word` )
    ( say `` `before the reset` ( hear . p client ) `the last word` )
    ( reset . p server )
    ( say `` `reset` ( hear . p client ) `NetReset` )
    ( say `http: ` `a body to the close` ( answer F ) `half` )
    ( say `http: ` `…that was cut` ( answer T ) `an error` )
    ^ 0
}
