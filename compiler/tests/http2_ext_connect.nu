// http2_ext_connect.nu — extended CONNECT (RFC 8441) over h2c on loopback:
// stdlib/ext/http2_mux.nu offers it (H2MuxOpts ext_connect, the server's
// SETTINGS say ENABLE_CONNECT_PROTOCOL), stdlib/ext/http2_client.nu
// opens a stream with `:protocol websocket`, the handler answers 200 and
// echoes the stream's bytes both ways until the client ends its side. A
// server that did not offer it: the client sees so and refuses to send
// one.
// requires: live fibers

$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http2_conn.nu`
$ `stdlib/ext/http2_mux.nu`
$ `stdlib/ext/http2_client.nu`

@ say s what b ok → b {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
    ^ ok
}

@ field ( Vec Header ) req s name → String {
    : i n ( vec_len [Header] req )
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] req k )
        ? != 0 ( nurl_str_eq ( string_data . h name ) name ) { ^ ( string_clone . h value ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// The tunnel's far end: 200 for a websocket extended CONNECT, then every
// byte back until the client ends its side.
@ handle ServerStream st → v {
    : ( Vec Header ) req ( sstream_take_request st )
    : b ok & != 0 ( nurl_str_eq ( string_data ( field req `:method` ) ) `CONNECT` ) != 0 ( nurl_str_eq ( string_data ( field req `:protocol` ) ) `websocket` )
    : ( Vec Header ) head ( vec_new [Header] )
    ( vec_push [Header] head ( header_new `:status` ? ok `200` `400` ) )
    : b _r ( sstream_respond st head ! ok )
    ? ! ok { ^ v } {}
    : ( Vec u ) buf ( vec_new [u] )
    ~ T {
        ( vec_clear [u] buf )
        : i n ( sstream_read st buf 16384 5000 )
        ? <= n 0 { break } {}
        ? ! ( sstream_write st ( slice_from_vec [u] buf ) 5000 ) { ^ v } {}
    }
    : b _e ( sstream_end st )
}

@ server TcpListener l b ext → v {
    : TcpConn c ?? ( tcp_accept_async l ) { T x → x F _ → { ^ v } }
    : H2MuxOpts o ( h2mux_opts_default )
    : H2MuxOpts oe @ H2MuxOpts { . o body_max . o idle_ms . o stream_buffer . o header_ms ext }
    : !v H2ConnErr _r ( h2mux_serve c ( vec_new [u] ) oe \ ServerStream st → v { ( handle st ) } \ → b { ^ F } )
    ( tcp_close_conn c )
}

// Pump `cl` until stream `sid` has data (appended to `got`) or is complete.
@ pump_data H2Client cl i sid ( Vec u ) got i want → b {
    : i t0 ( monotonic_ms )
    ~ < ( vec_len [u] got ) want {
        ?? ( h2_client_take_data cl sid ) { T d → { ( bytes_extend_bytes got d ) } F _ → { ^ F } }
        ? >= ( vec_len [u] got ) want { break } {}
        ? > - ( monotonic_ms ) t0 3000 { ^ F } {}
        ?? ( h2_client_pump_once cl ) { T _ → {} F _ → { ^ F } }
    }
    ^ T
}

@ client ( Channel i ) done → v {
    : ~ i bad 0
    ?? ( h2_client_connect_h2c `127.0.0.1` 18986 ) {
        F e → { ( nurl_print `connect: ` ) ( nurl_println ( h2_client_err_name e ) ) = bad 1 }
        T cl → {
            ? ! ( say `the server's SETTINGS offer extended CONNECT` ( h2_client_ext_connect cl ) ) { = bad + bad 1 } {}
            : i sid ?? ( h2_client_open_protocol cl `websocket` `http` `127.0.0.1` `/chat` ( vec_new [Header] ) ) { T x → x F _ → -1 }
            ? ! ( say `the extended CONNECT is sent` >= sid 0 ) { = bad + bad 1 } {}
            // the answer: 200, and the stream stays open
            : i t0 ( monotonic_ms )
            : ~ i status 0
            ~ & == status 0 < - ( monotonic_ms ) t0 3000 {
                ?? ( h2_client_pump_once cl ) { T _ → {} F _ → { break } }
                ?? ( h2_client_stream_state cl sid ) { T st → { = status . st status } F → {} }
            }
            ? ! ( say `200: the tunnel is open` == status 200 ) { = bad + bad 1 } {}
            // bytes there and back, twice, in one stream
            : ( Vec u ) got ( vec_new [u] )
            : !v H2ClientErr _s1 ( h2_client_send cl sid ( bytes_from_str `hello ` ) F )
            ? ! ( say `the first bytes come back` & ( pump_data cl sid got 6 ) ( slice_bytes_eq ( slice_from_vec [u] got ) ( slice_of_str `hello ` ) ) ) { = bad + bad 1 } {}
            : !v H2ClientErr _s2 ( h2_client_send cl sid ( bytes_from_str `tunnel` ) T )
            ? ! ( say `and the next, the client's side ended` & ( pump_data cl sid got 12 ) ( slice_bytes_eq ( slice_from_vec [u] got ) ( slice_of_str `hello tunnel` ) ) ) { = bad + bad 1 } {}
            // the server ends its side in turn
            : ~ b complete F
            : i t1 ( monotonic_ms )
            ~ & ! complete < - ( monotonic_ms ) t1 3000 {
                ?? ( h2_client_stream_state cl sid ) { T st → { = complete . st complete } F → {} }
                ? complete { break } {}
                ?? ( h2_client_pump_once cl ) { T _ → {} F _ → { break } }
            }
            ? ! ( say `the server ends the tunnel after the client` complete ) { = bad + bad 1 } {}
            ( h2_client_disconnect cl )
        }
    }
    // a server that did not offer it
    ?? ( h2_client_connect_h2c `127.0.0.1` 18987 ) {
        F e → { ( nurl_print `connect: ` ) ( nurl_println ( h2_client_err_name e ) ) = bad + bad 1 }
        T cl → {
            ? ! ( say `a plain server does not offer it` ! ( h2_client_ext_connect cl ) ) { = bad + bad 1 } {}
            : b refused ?? ( h2_client_open_protocol cl `websocket` `http` `127.0.0.1` `/chat` ( vec_new [Header] ) ) {
                T _ → F
                F e → ?? e { H2CRefused → T _ → F }
            }
            ? ! ( say `and the client does not send one there` refused ) { = bad + bad 1 } {}
            ( h2_client_disconnect cl )
        }
    }
    ( chan_send [i] done bad )
}

@ main → i {
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 18986 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : TcpListener lp ?? ( tcp_listen `127.0.0.1` 18987 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : ( Channel i ) done ( chan_new [i] )
    ( spawn \ → v { ( server l T ) } )
    ( spawn \ → v { ( server lp F ) } )
    : Thread ct ?? ( thread_spawn \ → v { ( client done ) } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : i bad ?? ( chan_recv [i] done ) { T v → v F → 1 }
    ( thread_join ct )
    ( runtime_run )
    ( runtime_shutdown )
    ? == bad 0 { ( nurl_println `http2_ext_connect: all checks passed` ) } { ( nurl_println `http2_ext_connect: FAILURES` ) }
    ^ bad
}
