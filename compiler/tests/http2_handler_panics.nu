// http2_handler_panics.nu — an HTTP/2 connection whose handler panics, more
// than once: each such request is a 500, the ones between them are answered,
// and the connection's memory is released once.
//
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_server.nu`
$ `stdlib/ext/http2_client.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`

@ answer HttpRequest req → HttpResponse {
    ? ( string_starts_with . req path `/panic` ) { ( panic `the handler fell over` ) } {}
    ^ ( response_text 200 `ok` )
}

@ ask H2Client client s path → !HttpResponse H2ClientErr {
    : i sid \ ( h2_client_submit client `GET` `http` `127.0.0.1` path ( vec_new [Header] ) ( vec_new [u] ) )
    \ ( h2_client_run_until_complete client )
    ^ ( h2_client_take_response client sid )
}

@ asked H2Client client s path → v {
    ( nurl_print path )
    ( nurl_print ` ` )
    ?? ( ask client path ) {
        T r → { ( nurl_println ( nurl_str_int . r status ) ) }
        F e → { ( nurl_println ( h2_client_err_name e ) ) }
    }
}

@ main → i {
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ( nurl_println `no port` ) ^ 1 } }
    : i port ( tcp_local_port l )
    : HttpServer server ( server_new_with_timeout l \ HttpRequest req → HttpResponse { ^ ( answer req ) } 5000 )
    : Thread t ?? ( thread_spawn \ → v { : !v NetErr _r ( server_run_once server ) } ) { T x → x F _ → { ( nurl_println `no thread` ) ^ 1 } }
    ?? ( h2_client_connect_h2c `127.0.0.1` port ) {
        T client → {
            ( asked client `/first` )
            ( asked client `/panic` )
            ( asked client `/between` )
            ( asked client `/panic/again` )
            ( asked client `/last` )
            ( h2_client_disconnect client )
        }
        F e → { ( nurl_println ( h2_client_err_name e ) ) }
    }
    ( thread_join t )
    ( server_stop server )
    ^ 0
}
