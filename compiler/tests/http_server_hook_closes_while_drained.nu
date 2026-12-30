// http_server_hook_closes_while_drained.nu — a streaming hook closes the
// connection it took over, while another thread shuts the server down, and
// while a new hook is set: the shutdown reaches a socket that is still this
// connection's, and a connection runs the hook that was set as it began.

$ `stdlib/ext/http_server.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

@ ask i port → s {
    ?? ( tcp_connect `127.0.0.1` port ) {
        T c → {
            ( tcp_set_timeout c 20000 )
            : !v NetErr _w ( tcp_write_str c `GET / HTTP/1.1\r\nHost: a\r\n\r\n` )
            ^ ?? ( tcp_read_chunk c 100 ) { T _ → `answered` F e → ( net_err_name e ) }
        }
        F _ → { ^ `no connection` }
    }
}

@ closes Atomic seen → ( @ b TcpConn HttpRequest ) {
    ^ \ TcpConn c HttpRequest r → b {
        ( atomic_add seen 1 )
        ( tcp_close_conn c )
        ( sleep_ms 50 )
        ^ T
    }
}

@ main → i {
    : Atomic first ( atomic_new 0 )
    : Atomic second ( atomic_new 0 )
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        T l → {
            : i port ( tcp_local_port l )
            : HttpServer srv ( server_new l \ HttpRequest q → HttpResponse { ^ ( response_text 200 `x` ) } )
            ( server_set_stream ( closes first ) )
            ?? ( thread_spawn \ → v { : !v NetErr _r ( server_run_pool srv 3 ) } ) {
                T workers → {
                    ( nurl_println ( ask port ) )
                    ( server_set_stream ( closes second ) )
                    ( nurl_println ( ask port ) )
                    ( server_shutdown srv )
                    : i _joined ( thread_join workers )
                }
                F _ → { ( nurl_println `no thread` ) }
            }
        }
        F _ → { ( nurl_println `no listener` ) }
    }
    ( nurl_println ( nurl_str_int ( atomic_load first ) ) )
    ( nurl_println ( nurl_str_int ( atomic_load second ) ) )
    ^ 0
}
