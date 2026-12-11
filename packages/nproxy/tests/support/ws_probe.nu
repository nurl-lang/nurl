// tests/support/ws_probe.nu — a WebSocket client for nproxy's tests.
//
//   ws_probe PORT PATH tls(0|1) echo            one text message there and back:
//                                               prints `echo=<text>`
//   ws_probe PORT PATH tls(0|1) big MB [W]      MB megabytes as 64 KiB binary
//                                               messages, W of them (default 1) in
//                                               flight before their echoes are read:
//                                               prints `big=<MB> ok=<T|F> ms=<n>`
//   ws_probe PORT PATH tls(0|1) hold N SECS     N connections opened, each with one
//                                               echo, then held SECS seconds: prints
//                                               `held=<n>` once they are all open
//   ws_probe PORT PATH tls(0|1) idle            one echo, then quiet until the
//                                               proxy closes: prints `closed_after=<ms>`
//   ws_probe PORT PATH tls(0|1) h2echo          `echo` over HTTP/2: an extended
//                                               CONNECT (RFC 8441), h2c on a plain
//                                               address; prints `status=<n>` first
//   ws_probe PORT PATH tls(0|1) h2big MB        `big` over HTTP/2, one in flight
//   ws_probe PORT PATH 1 h3echo | h3big MB      the same over HTTP/3 (RFC 9220; QUIC
//                                               on the TLS port)
//
// TLS is not verified (the tests' certificates are self-signed).

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/websocket.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_client.nu`
$ `stdlib/ext/http3_client.nu`

@ ws_open i port s path b tls → !TcpConn WsErr {
    : !TcpConn NetErr r ? tls ( tcp_connect_tls `127.0.0.1` port `localhost` 0 ) ( tcp_connect `127.0.0.1` port )
    : TcpConn c ?? r { T x → x F _ → { ^ @ !TcpConn WsErr { F WsConnectFailed } } }
    ?? ( ws_client_handshake c `localhost` path @ ?String { F } ) {
        T _ → { ^ @ !TcpConn WsErr { T c } }
        F e → { ^ @ !TcpConn WsErr { F e } }
    }
}

// ── WebSocket over an HTTP/2 stream (RFC 8441) ──

: H2Ws {
    H2Client c
    i sid
    ( Vec u ) rx  // the stream's bytes not yet read as frames
    i status  // what the server answered the CONNECT with
}

// An extended CONNECT for a WebSocket at `path`; its answer's status
// (2xx: the tunnel is open), or -1.
@ h2ws_open i port s path b tls → !H2Ws i {
    : !H2Client H2ClientErr r ? tls ( h2_client_connect_tls `localhost` port F ) ( h2_client_connect_h2c `127.0.0.1` port )
    : H2Client c ?? r { T x → x F e → { ( nurl_print `error=` ) ( nurl_println ( h2_client_err_name e ) ) ^ @ !H2Ws i { F -1 } } }
    ? ! ( h2_client_ext_connect c ) { ( nurl_println `error=no-extended-connect` ) ^ @ !H2Ws i { F -1 } } {}
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `sec-websocket-version` `13` ) )
    : i sid ?? ( h2_client_open_protocol c `websocket` ? tls `https` `http` `localhost` path hs ) {
        T x → x
        F e → { ( nurl_print `error=` ) ( nurl_println ( h2_client_err_name e ) ) ^ @ !H2Ws i { F -1 } }
    }
    ~ T {
        ?? ( h2_client_stream_state c sid ) {
            T st → {
                ? != . st status 0 {
                    ? | < . st status 200 >= . st status 300 { ^ @ !H2Ws i { F . st status } } {}
                    ^ @ !H2Ws i { T @ H2Ws { c sid ( vec_new [u] ) . st status } }
                } {}
                ? . st complete { ^ @ !H2Ws i { F -1 } } {}
            }
            F _ → { ^ @ !H2Ws i { F -1 } }
        }
        ?? ( h2_client_pump_once c ) { T _ → {} F _ → { ^ @ !H2Ws i { F -1 } } }
    }
    ^ @ !H2Ws i { F -1 }
}

@ h2ws_send H2Ws w i opcode ( Vec u ) payload → b {
    : i r ( rand_u64 )
    : ( Vec u ) f ?? ( ws_serialize_frame_masked T opcode payload & 255 r & 255 >> r 8 & 255 >> r 16 & 255 >> r 24 ) { T x → x F _ → { ^ F } }
    ?? ( h2_client_send . w c . w sid f F ) { T _ → {} F _ → { ^ F } }
    ^ T
}

// The next whole (unmasked, server) frame's payload, or none.
@ h2ws_read inout H2Ws w → ?( Vec u ) {
    ~ T {
        : i n ( vec_len [u] . w rx )
        ? >= n 2 {
            : i b1 & 127 # i ( vec_at [u] . w rx 1 )
            : ~ i hl 2
            : ~ i len b1
            ? == b1 126 {
                = hl 4
                ? >= n 4 { = len | << # i ( vec_at [u] . w rx 2 ) 8 # i ( vec_at [u] . w rx 3 ) } {}
            } {}
            ? == b1 127 {
                = hl 10
                ? >= n 10 {
                    = len 0
                    : ~ i k 2
                    ~ < k 10 { = len | << len 8 # i ( vec_at [u] . w rx k ) = k + k 1 }
                } {}
            } {}
            ? >= n + hl len {
                : ( Vec u ) pl ( bytes_slice . w rx hl + hl len )
                ( bytes_drop_front . w rx + hl len )
                ^ @ ?( Vec u ) { T pl }
            } {}
        } {}
        ?? ( h2_client_take_data . w c . w sid ) {
            T d → { ? > ( vec_len [u] d ) 0 { ( bytes_extend_bytes . w rx d ) continue } {} }
            F _ → { ^ @ ?( Vec u ) { F } }
        }
        ?? ( h2_client_stream_state . w c . w sid ) { T st → { ? . st complete { ^ @ ?( Vec u ) { F } } {} } F _ → { ^ @ ?( Vec u ) { F } } }
        ?? ( h2_client_pump_once . w c ) { T _ → {} F _ → { ^ @ ?( Vec u ) { F } } }
    }
    ^ @ ?( Vec u ) { F }
}

@ h2_main i port s path b tls s mode i n → i {
    : ~ H2Ws w ?? ( h2ws_open port path tls ) {
        T x → x
        F st → { ( nurl_print `status=` ) ( nurl_print_int st ) ( nurl_println `` ) ^ 1 }
    }
    ( nurl_print `status=` ) ( nurl_print_int . w status ) ( nurl_println `` )
    ? != 0 ( nurl_str_eq mode `h2echo` ) {
        ? ! ( h2ws_send w ( ws_opcode_text ) ( bytes_from_str `hello websocket` ) ) { ( nurl_println `error=send` ) ^ 1 } {}
        ?? ( h2ws_read w ) {
            T pl → { ( nurl_print `echo=` ) ( nurl_println ( string_data ( string_from_vec pl ) ) ) }
            F → { ( nurl_println `error=read` ) ^ 1 }
        }
        : b _c ( h2ws_send w ( ws_opcode_close ) ( vec_new [u] ) )
        : ?( Vec u ) _r ( h2ws_read w )
        ^ 0
    } {}
    : ( Vec u ) msg ( vec_new [u] )
    : ~ i k 0
    ~ < k 65536 { ( vec_push [u] msg # u % k 253 ) = k + k 1 }
    : i count * n 16
    : ~ b ok T
    : i t0 ( monotonic_ms )
    : ~ i j 0
    ~ & ok < j count {
        ? ! ( h2ws_send w ( ws_opcode_binary ) ( vec_clone [u] msg ) ) { = ok F } {}
        ?? ( h2ws_read w ) { T pl → { ? ! ( bytes_eq pl msg ) { = ok F } {} } F → { = ok F } }
        = j + j 1
    }
    : i ms - ( monotonic_ms ) t0
    ( nurl_print `big=` ) ( nurl_print_int n ) ( nurl_print ` ok=` ) ( nurl_print ? ok `T` `F` )
    ( nurl_print ` ms=` ) ( nurl_print_int ms ) ( nurl_println `` )
    ^ ? ok 0 1
}

// ── WebSocket over an HTTP/3 stream (RFC 9220) ──

// The first whole server frame's payload out of `rx`, or none yet.
@ frame_take ( Vec u ) rx → ?( Vec u ) {
    : i n ( vec_len [u] rx )
    ? < n 2 { ^ @ ?( Vec u ) { F } } {}
    : i b1 & 127 # i ( vec_at [u] rx 1 )
    : ~ i hl 2
    : ~ i len b1
    ? == b1 126 {
        = hl 4
        ? < n 4 { ^ @ ?( Vec u ) { F } } {}
        = len | << # i ( vec_at [u] rx 2 ) 8 # i ( vec_at [u] rx 3 )
    } {}
    ? == b1 127 {
        = hl 10
        ? < n 10 { ^ @ ?( Vec u ) { F } } {}
        = len 0
        : ~ i k 2
        ~ < k 10 { = len | << len 8 # i ( vec_at [u] rx k ) = k + k 1 }
    } {}
    ? < n + hl len { ^ @ ?( Vec u ) { F } } {}
    : ( Vec u ) pl ( bytes_slice rx hl + hl len )
    ( bytes_drop_front rx + hl len )
    ^ @ ?( Vec u ) { T pl }
}

@ masked i opcode ( Vec u ) payload → ( Vec u ) {
    : i r ( rand_u64 )
    ?? ( ws_serialize_frame_masked T opcode payload & 255 r & 255 >> r 8 & 255 >> r 16 & 255 >> r 24 ) { T x → { ^ x } F _ → { ^ ( vec_new [u] ) } }
}

@ h3_read H3Client cl i sid ( Vec u ) rx → ?( Vec u ) {
    ~ T {
        ?? ( frame_take rx ) { T pl → { ^ @ ?( Vec u ) { T pl } } F → {} }
        ?? ( h3_client_stream_recv cl sid 10000 ) {
            T d → {
                ? == ( vec_len [u] d ) 0 { ^ @ ?( Vec u ) { F } } {}
                ( bytes_extend_bytes rx d )
            }
            F _ → { ^ @ ?( Vec u ) { F } }
        }
    }
    ^ @ ?( Vec u ) { F }
}

@ h3_main i port s path s mode i n → i {
    : H3Client cl ( h3_client_connect `127.0.0.1` port `localhost` 0 5000 )
    ? | ! ( h3_client_ok cl ) ! ( h3_client_connected cl ) { ( nurl_println `error=connect` ) ^ 1 } {}
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `sec-websocket-version` `13` ) )
    : i sid ?? ( h3_client_open_protocol cl `websocket` `https` `localhost` path hs 5000 ) {
        T x → x
        F e → { ( nurl_print `status=` ) ( nurl_print_int e ) ( nurl_println `` ) ^ 1 }
    }
    ( nurl_print `status=` ) ( nurl_print_int ( h3_client_stream_status cl sid ) ) ( nurl_println `` )
    : ( Vec u ) rx ( vec_new [u] )
    ? != 0 ( nurl_str_eq mode `h3echo` ) {
        ? ! ( h3_client_stream_send cl sid ( masked ( ws_opcode_text ) ( bytes_from_str `hello websocket` ) ) F 5000 ) { ( nurl_println `error=send` ) ^ 1 } {}
        ?? ( h3_read cl sid rx ) {
            T pl → { ( nurl_print `echo=` ) ( nurl_println ( string_data ( string_from_vec pl ) ) ) }
            F → { ( nurl_println `error=read` ) ^ 1 }
        }
        : b _c ( h3_client_stream_send cl sid ( masked ( ws_opcode_close ) ( vec_new [u] ) ) T 5000 )
        : ?( Vec u ) _r ( h3_read cl sid rx )
        ( h3_client_stream_close cl sid )
        ( h3_client_close cl )
        ^ 0
    } {}
    : ( Vec u ) msg ( vec_new [u] )
    : ~ i k 0
    ~ < k 65536 { ( vec_push [u] msg # u % k 253 ) = k + k 1 }
    : i count * n 16
    : ~ b ok T
    : i t0 ( monotonic_ms )
    : ~ i j 0
    ~ & ok < j count {
        ? ! ( h3_client_stream_send cl sid ( masked ( ws_opcode_binary ) msg ) F 10000 ) { = ok F } {}
        ?? ( h3_read cl sid rx ) { T pl → { ? ! ( bytes_eq pl msg ) { = ok F } {} } F → { = ok F } }
        = j + j 1
    }
    : i ms - ( monotonic_ms ) t0
    ( nurl_print `big=` ) ( nurl_print_int n ) ( nurl_print ` ok=` ) ( nurl_print ? ok `T` `F` )
    ( nurl_print ` ms=` ) ( nurl_print_int ms ) ( nurl_println `` )
    ( h3_client_stream_close cl sid )
    ( h3_client_close cl )
    ^ ? ok 0 1
}

@ main → i {
    : ArgParser p ( args_new `ws_probe` `a WebSocket client for nproxy's tests` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 4 { ( nurl_eprintln `usage: ws_probe PORT PATH tls MODE [N [SECS]]` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    : s path ( string_data ( vec_at [String] av 1 ) )
    : b tls != 0 ( nurl_str_to_int ( string_data ( vec_at [String] av 2 ) ) )
    : s mode ( string_data ( vec_at [String] av 3 ) )
    : WsLimits lim ( ws_default_limits )
    ? != 0 ( nurl_str_eq mode `h2echo` ) { ^ ( h2_main port path tls mode 0 ) } {}
    ? != 0 ( nurl_str_eq mode `h3echo` ) { ^ ( h3_main port path mode 0 ) } {}
    ? != 0 ( nurl_str_eq mode `echo` ) {
        : TcpConn c ?? ( ws_open port path tls ) { T x → x F e → { ( nurl_print `error=` ) ( nurl_println ( ws_err_name e ) ) ^ 1 } }
        ?? ( ws_client_send_text c `hello websocket` ) { T _ → {} F _ → { ( nurl_println `error=send` ) ^ 1 } }
        ?? ( ws_client_read_message c lim ) {
            T m → { ( nurl_print `echo=` ) ( nurl_println ( string_data ( string_from_vec ( vec_clone [u] . m payload ) ) ) ) }
            F e → { ( nurl_print `error=` ) ( nurl_println ( ws_err_name e ) ) ^ 1 }
        }
        : !v WsErr _c ( ws_client_send_close c 1000 `` )
        ( tcp_close_conn c )
        ^ 0
    } {}
    ? != 0 ( nurl_str_eq mode `idle` ) {
        : TcpConn c ?? ( ws_open port path tls ) { T x → x F e → { ( nurl_print `error=` ) ( nurl_println ( ws_err_name e ) ) ^ 1 } }
        ?? ( ws_client_send_text c `x` ) { T _ → {} F _ → { ( nurl_println `error=send` ) ^ 1 } }
        ?? ( ws_client_read_message c lim ) { T _ → {} F _ → { ( nurl_println `error=read` ) ^ 1 } }
        : i t0 ( monotonic_ms )
        // (the read ends with the close: nothing more is sent either way)
        // the close must be the transport's end: a frame instead, or
        // the read's own timeout, is no evidence of it
        ( tcp_set_timeout c 6000 )
        ?? ( ws_client_read_frame c lim ) {
            T _ → { ( nurl_println `error=a frame, not the close` ) ^ 1 }
            F _ → {}
        }
        : i took - ( monotonic_ms ) t0
        ? >= took 5900 { ( nurl_println `error=no close within 6 s` ) ^ 1 } {}
        ( nurl_print `closed_after=` ) ( nurl_print_int took ) ( nurl_println `` )
        ^ 0
    } {}
    ? < ( vec_len [String] av ) 5 { ( nurl_eprintln `this mode takes a count` ) ^ 2 } {}
    : i n ( nurl_str_to_int ( string_data ( vec_at [String] av 4 ) ) )
    ? != 0 ( nurl_str_eq mode `h2big` ) { ^ ( h2_main port path tls mode n ) } {}
    ? != 0 ( nurl_str_eq mode `h3big` ) { ^ ( h3_main port path mode n ) } {}
    ? != 0 ( nurl_str_eq mode `big` ) {
        : TcpConn c ?? ( ws_open port path tls ) { T x → x F e → { ( nurl_print `error=` ) ( nurl_println ( ws_err_name e ) ) ^ 1 } }
        : ( Vec u ) msg ( vec_new [u] )
        : ~ i k 0
        ~ < k 65536 { ( vec_push [u] msg # u % k 253 ) = k + k 1 }
        : i count * n 16
        : i win ? > ( vec_len [String] av ) 5 ( nurl_str_to_int ( string_data ( vec_at [String] av 5 ) ) ) 1
        : ~ b ok T
        : i t0 ( monotonic_ms )
        : ~ i sent 0
        : ~ i got 0
        ~ & ok < got count {
            // keep `win` messages in flight
            ~ & ok & < sent count < - sent got win {
                ?? ( ws_client_send_binary c msg ) { T _ → { = sent + sent 1 } F _ → { = ok F } }
            }
            ?? ( ws_client_read_message c lim ) {
                T m → { ? ! ( bytes_eq . m payload msg ) { = ok F } {} = got + got 1 }
                F _ → { = ok F }
            }
        }
        : i ms - ( monotonic_ms ) t0
        ( nurl_print `big=` ) ( nurl_print_int n ) ( nurl_print ` ok=` ) ( nurl_print ? ok `T` `F` )
        ( nurl_print ` ms=` ) ( nurl_print_int ms ) ( nurl_println `` )
        : !v WsErr _c ( ws_client_send_close c 1000 `` )
        ( tcp_close_conn c )
        ^ ? ok 0 1
    } {}
    // (a measure's baseline: N HTTP/1.1 keep-alive connections, each
    // after one request, held as `hold` holds its tunnels)
    ? != 0 ( nurl_str_eq mode `khold` ) {
        : i secs ? > ( vec_len [String] av ) 5 ( nurl_str_to_int ( string_data ( vec_at [String] av 5 ) ) ) 10
        : ( Vec TcpConn ) held ( vec_new [TcpConn] )
        : ~ i k 0
        ~ < k n {
            ?? ( tcp_connect `127.0.0.1` port ) {
                T c → {
                    : !v NetErr _w ( tcp_write_str c ( nurl_str_cat3 `GET ` path ` HTTP/1.1\r\nHost: localhost\r\n\r\n` ) )
                    : ( Vec u ) rb ( vec_new [u] )
                    ?? ( tcp_read_into c rb 4096 ) { T _ → { ( vec_push [TcpConn] held c ) } F _ → {} }
                }
                F _ → {}
            }
            = k + k 1
        }
        ( nurl_print `held=` ) ( nurl_print_int ( vec_len [TcpConn] held ) ) ( nurl_println `` )
        ( nurl_flush_stdout )
        ( sleep_ms * secs 1000 )
        ^ 0
    } {}
    ? != 0 ( nurl_str_eq mode `hold` ) {
        : i secs ? > ( vec_len [String] av ) 5 ( nurl_str_to_int ( string_data ( vec_at [String] av 5 ) ) ) 10
        : ( Vec TcpConn ) held ( vec_new [TcpConn] )
        : ~ i k 0
        ~ < k n {
            ?? ( ws_open port path tls ) {
                T c → {
                    : !v WsErr _s ( ws_client_send_text c `x` )
                    ?? ( ws_client_read_message c lim ) { T _ → { ( vec_push [TcpConn] held c ) } F _ → {} }
                }
                F _ → {}
            }
            = k + k 1
        }
        ( nurl_print `held=` ) ( nurl_print_int ( vec_len [TcpConn] held ) ) ( nurl_println `` )
        ( nurl_flush_stdout )
        ( sleep_ms * secs 1000 )
        ^ 0
    } {}
    ( nurl_eprintln `unknown mode` )
    ^ 2
}
