// tcp_error_of_the_callers_own_call.nu — a connection's reader and writer are
// two threads or fibers: what the reader is told of a read that found nothing
// (7, would block) is that, whatever the writer has done since (AGORA-1987).
//
// requires: live

$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`

unsafe @ main → i {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ 1 } }
    : TcpConn c ?? ( tcp_connect `127.0.0.1` ( tcp_local_port l ) ) { T x → x F _ → { ^ 1 } }
    : i raw ( tcp_conn_raw c )
    : s buf ( nurl_zalloc 8 )
    ( nurl_println_int ( nurl_tcp_read_nowait raw buf 8 ) )
    ?? ( thread_spawn \ → v {
        ( nurl_println_int ( nurl_tcp_write raw `x` 1 ) )
        ( nurl_println_int ( nurl_tcp_err_kind raw ) )
    } ) { T t → { ( thread_join t ) } F _ → { ^ 1 } }
    ( nurl_println_int ( nurl_tcp_err_kind raw ) )
    // One that does both in turn is told of the later one.
    ( nurl_println_int ( nurl_tcp_write raw `y` 1 ) )
    ( nurl_println_int ( nurl_tcp_err_kind raw ) )
    ( nurl_println_int ( nurl_tcp_read_nowait raw buf 8 ) )
    ( nurl_println_int ( nurl_tcp_err_kind raw ) )
    ( nurl_free buf )
    ^ 0
}
