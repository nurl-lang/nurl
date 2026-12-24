// tests/support/upstream.nu — the backend tests/nproxy_test.sh proxies to.
//
//   upstream PORT
//
// Each path answers in a way one proxy behaviour can be read off:
//   /          `upstream ok`
//   /headers   the request head exactly as it arrived (what the proxy
//              forwarded, dropped and added)
//   /echo      the request body as it arrived — framed bytes and all for
//              a chunked one, with `X-Framing: chunked`
//   /chunked   a chunked response, three chunks
//   /close     no length: the body runs to the close
//   /cut       the same, but a reset cuts the body: it closes with the end
//              of the request unread (POST 100 kB to it)
//   /big       2 MiB of `a`
//   /conn      which accepted connection served this (keep-alive reuse)
//   /status/N  an empty response with status N
//   /range     206 of bytes 0-3 of `0123456789` (a range passed back)
//   /slow      `slow` after 800 ms (one stream waiting, others not)
//   /ws        a WebSocket: the handshake (101), then every message back
//              as it came; `X-Upgrade-Seen` says what Upgrade arrived. A
//              handshake without `Upgrade: websocket` or with a key that is
//              not 16 bytes of base64 gets a 400
//   /switch-other  a 101 to a protocol nobody asked for (`Upgrade: foo`)
//   /ws-badaccept  /ws's 101 with a Sec-WebSocket-Accept that is not the key's
//   /nows/…    as `…` (a location of the proxy's that passes no upgrade)

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/ext/websocket.nu`
$ `../../src/head.nu`
$ `../../src/chunked.nu`

// Is the target `t` (offset, length into `b`) the path `p`?
@ __is ( Slice u ) b i off i len s p → b {
    : ( Slice u ) l ( slice_of_str p )
    : i n ( slice_len [u] l )
    ? != len n { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte b + off k ) ( slice_byte l k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __starts ( Slice u ) b i off i len s p → b {
    : i n ( nurl_str_len p )
    ? < len n { ^ F } {}
    ^ ( __is b off n p )
}

@ __send TcpConn c i status ( Vec u ) extra ( Vec u ) body b length → b {
    : ( Vec u ) out ( vec_with_cap [u] + 128 ( vec_len [u] body ) )
    ( bytes_extend_str out `HTTP/1.1 ` )
    ( bytes_push_int out status )
    ( bytes_extend_str out ` X\r\n` )
    ( bytes_extend_bytes out extra )
    ? length {
        ( bytes_extend_str out `Content-Length: ` )
        ( bytes_push_int out ( vec_len [u] body ) )
        ( bytes_extend_str out `\r\n` )
    } {}
    ( bytes_extend_str out `\r\n` )
    ( bytes_extend_bytes out body )
    ?? ( tcp_write_all c out ) { T _ → { ^ T } F _ → { ^ F } }
}

@ __conn TcpConn c i id → v {
    : ( Vec u ) rb ( vec_with_cap [u] 4096 )
    : ( Vec i ) hs ( vec_new [i] )
    ~ T {
        : ~ i end -1
        ~ < end 0 {
            = end ( hd_find_end ( slice_from_vec [u] rb ) 0 )
            ? < end 0 {
                ?? ( tcp_read_into c rb 65536 ) { T _ → {} F _ → { ^ v } }
            } {}
        }
        : ( Slice u ) b0 ( slice_from_vec [u] rb )
        : ReqHead h ?? ( hd_parse_request b0 end hs ) { T x → x F _ → { ^ v } }
        ? ( __is b0 . h t_off . h t_len `/cut` ) {
            : !v NetErr _w ( tcp_write_str c `HTTP/1.1 200 X\r\nConnection: close\r\n\r\nhalf` )
            // (until the rest of the request is here, and the half there)
            ( sleep_ms 200 )
            ( tcp_close_conn c )
            ^ v
        } {}
        // the body, whole
        : ~ i bend end
        ? . h chunked {
            : ~ ChunkScan cs ( ck_new )
            : ~ i e -1
            // the scanner resumes where it stopped: each read's new bytes
            // are scanned once
            : ~ i from end
            ~ < e 0 {
                = e ( ck_scan cs ( slice_from_vec [u] rb ) from )
                ? == e -2 { ^ v } {}
                ? < e 0 {
                    = from ( vec_len [u] rb )
                    ?? ( tcp_read_into c rb 65536 ) { T _ → {} F _ → { ^ v } }
                } {}
            }
            = bend e
        } {
            = bend + end ? > . h clen 0 . h clen 0
            ~ < ( vec_len [u] rb ) bend {
                ?? ( tcp_read_into c rb 65536 ) { T _ → {} F _ → { ^ v } }
            }
        }
        : ( Slice u ) b ( slice_from_vec [u] rb )
        : ~ i to . h t_off
        : ~ i tl . h t_len
        ? & ( __starts b to tl `/nows/` ) > tl 5 { = to + to 5 = tl - tl 5 } {}
        : ( Vec u ) extra ( vec_new [u] )
        : ( Vec u ) body ( vec_new [u] )
        : ~ i status 200
        : ~ b length T
        : ~ b close F
        ? ( __is b to tl `/` ) { ( bytes_extend_str body `upstream ok\n` ) } {}
        ? ( __is b to tl `/headers` ) { ( bytes_extend_bytes body ( slice_to_vec [u] ( slice_window [u] b 0 end ) ) ) } {}
        ? ( __is b to tl `/echo` ) {
            ? . h chunked { ( bytes_extend_str extra `X-Framing: chunked\r\n` ) } {}
            ( bytes_extend_bytes body ( slice_to_vec [u] ( slice_window [u] b end - bend end ) ) )
        } {}
        ? ( __is b to tl `/chunked` ) {
            ( bytes_extend_str extra `Transfer-Encoding: chunked\r\n` )
            ( bytes_extend_str body `6\r\nhello \r\n8\r\nchunked \r\n6\r\nworld\n\r\n0\r\n\r\n` )
            = length F
        } {}
        ? ( __is b to tl `/close` ) {
            ( bytes_extend_str extra `Connection: close\r\n` )
            ( bytes_extend_str body `until close\n` )
            = length F
            = close T
        } {}
        ? ( __is b to tl `/big` ) {
            : ~ i k 0
            ~ < k 2097152 { ( vec_push [u] body 97 ) = k + k 1 }
        } {}
        ? ( __is b to tl `/slow` ) {
            // (said on stdout: a test waits for it before it stops nproxy)
            ( nurl_println `slow: started` )
            // (stdout is a file there: buffered until flushed)
            ( nurl_flush_stdout )
            ( sleep_ms 800 )
            ( bytes_extend_str body `slow\n` )
        } {}
        ? ( __is b to tl `/range` ) {
            = status 206
            ( bytes_extend_str extra `Content-Range: bytes 0-3/10\r\n` )
            ( bytes_extend_str body `0123` )
        } {}
        ? ( __is b to tl `/conn` ) { ( bytes_push_int body id ) ( vec_push [u] body 10 ) } {}
        ? ( __is b to tl `/ws` ) {
            ( __ws_echo c b hs . h nhdr F )
            ^ v
        } {}
        ? ( __is b to tl `/ws-badaccept` ) {
            ( __ws_echo c b hs . h nhdr T )
            ^ v
        } {}
        ? ( __is b to tl `/switch-other` ) {
            : !v NetErr _w ( tcp_write_str c `HTTP/1.1 101 Switching Protocols\r\nUpgrade: foo\r\nConnection: Upgrade\r\n\r\n` )
            ( tcp_close_conn c )
            ^ v
        } {}
        ? ( __starts b to tl `/status/` ) {
            = status 0
            : ~ i k + to 8
            ~ < k + to tl {
                = status + * status 10 - ( slice_byte b k ) 48
                = k + k 1
            }
        } {}
        ? ! ( __send c status extra body length ) { ^ v } {}
        ? | close . h close { ( tcp_close_conn c ) ^ v } {}
        ( bytes_drop_front rb bend )
    }
}

// A header's value, by name (lower case), or "" when absent.
@ __field ( Slice u ) b ( Vec i ) hs i n s name → String {
    : ~ i k 0
    ~ < k n {
        ? ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) name ) {
            ^ ( string_from_vec ( slice_to_vec [u] ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) ) ) )
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// /ws: the server's half of a WebSocket handshake, then an echo of every
// frame until a close.
@ __ws_echo TcpConn c ( Slice u ) b ( Vec i ) hs i n b bad_accept → v {
    : String key ( __field b hs n `sec-websocket-key` )
    : String up ( __field b hs n `upgrade` )
    // the handshake whole (RFC 6455 §4.2.1), or no switch
    : b up_ok ( hd_ci_eq ( string_bytes up ) 0 ( string_len up ) `websocket` )
    : b key_ok ?? ( b64_decode_vec ( string_data key ) ) { T k → == ( vec_len [u] k ) 16 F _ → F }
    ? ! & up_ok key_ok {
        : !v NetErr _w ( tcp_write_str c `HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n` )
        ( tcp_close_conn c )
        ^
    } {}
    : ( Vec u ) out ( vec_new [u] )
    ( bytes_extend_str out `HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ` )
    ( bytes_extend_str out ? bad_accept `s3pPLMBiTxaQ9kYGzzhZRbK+xOo=` ( string_data ( ws_accept_key ( string_data key ) ) ) )
    ( bytes_extend_str out `\r\nX-Upgrade-Seen: ` )
    ( bytes_extend_str out ( string_data up ) )
    ( bytes_extend_str out `\r\n\r\n` )
    ?? ( tcp_write_all c out ) { T _ → {} F _ → { ^ } }
    : WsLimits lim ( ws_default_limits )
    ~ T {
        ?? ( ws_read_frame c lim ) {
            T f → {
                ? == . f opcode ( ws_opcode_close ) {
                    : !v WsErr _c ( ws_write_frame c T ( ws_opcode_close ) . f payload )
                    break
                } {}
                ? == . f opcode ( ws_opcode_ping ) {
                    : !v WsErr _p ( ws_write_frame c T ( ws_opcode_pong ) . f payload )
                } {
                    ?? ( ws_write_frame c . f fin . f opcode . f payload ) { T _ → {} F _ → { break } }
                }
            }
            F _ → { break }
        }
    }
    ( tcp_close_conn c )
}

@ main → i {
    : ArgParser p ( args_new `upstream` `the backend of nproxy's end-to-end test` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 1 { ( nurl_eprintln `usage: upstream PORT` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen_with `127.0.0.1` port ( tcp_listen_opts_default ) ) {
        T x → x
        F e → { ( nurl_eprint `upstream: listen: ` ) ( nurl_eprintln ( net_err_name e ) ) ^ 1 }
    }
    : Atomic ids ( atomic_new 0 )
    ( spawn_owned \ → v {
        ~ T {
            ?? ( tcp_accept_transport l ) {
                T c → {
                    : i id ( atomic_add ids 1 )
                    ( spawn_owned \ → v { ( __conn c id ) } )
                }
                F _ → { ^ v }
            }
        }
    } )
    ( runtime_run )
    ^ 0
}
