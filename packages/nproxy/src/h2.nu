// packages/nproxy/src/h2.nu — HTTP/2 to clients.
//
// A connection speaks HTTP/2 when TLS chose `h2` by ALPN, or when a
// plain one opens with the client preface (prior knowledge, RFC 9113
// §3.3). stdlib/ext/http2_mux.nu then runs the connection: its loop does
// the protocol (framing, HPACK, flow control both ways, the flood limits)
// and each request stream gets a fiber of its own, so a stream waiting on
// a slow upstream holds no other stream back.
//
// On its fiber a stream is a request like any other. Its fields become a
// request head in HTTP/1.1 form, which the same parser checks and the
// same routing, static, return and proxy handlers serve (serve.nu
// __sv_one; the stream's fiber is serve.nu's __sv_h2_stream). `:authority` is the Host, `:method` and `:path` the request
// line, and the cookie fields are joined (RFC 9113 §8.2.3). A body without
// a content-length reaches the handlers chunked. What a handler writes
// goes back through the stream (ctx.nu cx_write): its head as HEADERS,
// the body as DATA, END_STREAM where the body's framing ends, and a reset
// for a body cut short. Upstreams stay HTTP/1.1 with their keep-alive
// pools, as nginx proxies HTTP/2 clients.
//
// An extended CONNECT (RFC 8441 over HTTP/2, RFC 9220 over HTTP/3:
// `:method CONNECT` with `:protocol`, a WebSocket on the stream) becomes
// the HTTP/1.1 upgrade it stands for: `GET` of its `:path`, with
// `Connection: upgrade` and `Upgrade: <protocol>` — and, for a WebSocket,
// a Sec-WebSocket-Key of its own, which the stream's client never sends.
// The upstream's `101` goes back as a `200`, and the stream's DATA is the
// tunnel from then on (proxy.nu __px_switch).

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_frame.nu`
$ `stdlib/ext/http2_conn.nu`
$ `stdlib/ext/http2_mux.nu`
$ `head.nu`

// Does `rb` start with the HTTP/2 client preface's first line, `PRI *
// HTTP/2.0` CRLF CRLF? (What an HTTP/1.1 head reader reads of it, the
// preface's first 18 bytes, is a whole head.)
@ h2_is_preface ( Vec u ) rb → b {
    : ( Slice u ) p ( slice_of_str `PRI * HTTP/2.0\r\n\r\n` )
    : i n ( slice_len [u] p )
    ? < ( vec_len [u] rb ) n { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] ( slice_from_vec [u] rb ) 0 n ) p )
}

@ __h2_is String s s lit → b { ^ != 0 ( nurl_str_eq ( string_data s ) lit ) }

// A fresh Sec-WebSocket-Key: 16 random bytes, base64 (RFC 6455 §4.1).
@ __h2_ws_key → String {
    : ( Vec u ) nonce ( vec_with_cap [u] 16 )
    : i r0 ( rand_u64 )
    : i r1 ( rand_u64 )
    : ~ i k 0
    ~ < k 16 {
        : i r ? < k 8 r0 r1
        ( vec_push [u] nonce # u & 255 >> r * % k 8 8 )
        = k + k 1
    }
    ^ ( b64_encode_vec nonce )
}

// The request's fields as an HTTP/1.1 head in `rb`. Bit 1: a HEAD
// request; bit 2: its body (no content-length) is framed as chunks for
// the handlers; bit 4: an extended CONNECT, written as the upgrade it
// asks for. -1: no method, or no path where one belongs (the stream is
// reset: the stdlib already refused every other malformed field).
@ h2_head ( Vec Header ) req b has_body ( Vec u ) rb → i {
    : i n ( vec_len [Header] req )
    : ~ i im -1
    : ~ i ip -1
    : ~ i ia -1
    : ~ i ipr -1
    : ~ b clen F
    : ~ b wsver F
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] req k )
        // (by the first byte: one comparison or none for most fields)
        : i c0 ? > ( string_len . h name ) 0 ( string_get . h name 0 ) 0
        ? == c0 58 {
            ? ( __h2_is . h name `:method` ) { = im k } {}
            ? ( __h2_is . h name `:path` ) { = ip k } {}
            ? ( __h2_is . h name `:authority` ) { = ia k } {}
            ? ( __h2_is . h name `:protocol` ) { = ipr k } {}
        } {}
        ? == c0 99 { ? ( __h2_is . h name `content-length` ) { = clen T } {} } {}
        ? == c0 115 {
            ? ( __h2_is . h name `sec-websocket-version` ) { = wsver T } {}
        } {}
        = k + k 1
    }
    ? < im 0 { ^ -1 } {}
    : String m . ( vec_at [Header] req im ) value
    : b connect ( __h2_is m `CONNECT` )
    ? & < ip 0 ! connect { ^ -1 } {}
    // the stdlib lets :protocol through only on a CONNECT with a :path
    : b ext & connect >= ipr 0
    ? ext {
        ? < ip 0 { ^ -1 } {}
        ( bytes_extend_str rb `GET ` )
        ( bytes_extend_slice rb ( string_bytes . ( vec_at [Header] req ip ) value ) )
    } {
        ( bytes_extend_slice rb ( string_bytes m ) )
        ( vec_push [u] rb 32 )
    }
    // CONNECT names its target by its authority alone (§8.5)
    ? ext {} { ? connect {
            ? < ia 0 { ^ -1 } {}
            ( bytes_extend_slice rb ( string_bytes . ( vec_at [Header] req ia ) value ) )
        } { ( bytes_extend_slice rb ( string_bytes . ( vec_at [Header] req ip ) value ) ) } }
    ( bytes_extend_str rb ` HTTP/1.1\r\n` )
    ? >= ia 0 {
        ( bytes_extend_str rb `Host: ` )
        ( bytes_extend_slice rb ( string_bytes . ( vec_at [Header] req ia ) value ) )
        ( bytes_extend_str rb `\r\n` )
    } {}
    // the fields; cookies in one line, "; " between (§8.2.3)
    : ~ b cookie F
    = k 0
    ~ < k n {
        : Header h ( vec_at [Header] req k )
        : ( Slice u ) nb ( string_bytes . h name )
        : b pseudo & > ( slice_len [u] nb ) 0 == ( slice_byte nb 0 ) 58
        // :authority, when there is one, is the Host
        : b host & >= ia 0 ( __h2_is . h name `host` )
        // An extended CONNECT's upgrade carries no body framing (the
        // stream's DATA is the tunnel's, not a body), and its key is
        // nproxy's own: a key from the stream's client is not passed on.
        : b drop & ext | | ( __h2_is . h name `content-length` ) ( __h2_is . h name `sec-websocket-key` ) ( __h2_is . h name `transfer-encoding` )
        ? ! | | pseudo host drop {
            ? ( __h2_is . h name `cookie` ) {
                ? ! cookie {
                    ( bytes_extend_str rb `cookie: ` )
                    = cookie T
                    : ~ i j k
                    : ~ b first T
                    ~ < j n {
                        : Header c ( vec_at [Header] req j )
                        ? ( __h2_is . c name `cookie` ) {
                            ? ! first { ( bytes_extend_str rb `; ` ) } {}
                            ( bytes_extend_slice rb ( string_bytes . c value ) )
                            = first F
                        } {}
                        = j + j 1
                    }
                    ( bytes_extend_str rb `\r\n` )
                } {}
            } {
                ( bytes_extend_slice rb nb )
                ( bytes_extend_str rb `: ` )
                ( bytes_extend_slice rb ( string_bytes . h value ) )
                ( bytes_extend_str rb `\r\n` )
            }
        } {}
        = k + k 1
    }
    ? ext {
        : String pr . ( vec_at [Header] req ipr ) value
        ( bytes_extend_str rb `Connection: upgrade\r\nUpgrade: ` )
        ( bytes_extend_slice rb ( string_bytes pr ) )
        ( bytes_extend_str rb `\r\n` )
        ? ( hd_ci_eq ( string_bytes pr ) 0 ( string_len pr ) `websocket` ) {
            // always nproxy's own (RFC 8441 §5: the stream's client sends none)
            ( bytes_extend_str rb `Sec-WebSocket-Key: ` )
            ( bytes_extend_slice rb ( string_bytes ( __h2_ws_key ) ) )
            ( bytes_extend_str rb `\r\n` )
            ? ! wsver { ( bytes_extend_str rb `Sec-WebSocket-Version: 13\r\n` ) } {}
        } {}
        // the stream's DATA is the tunnel's, not a body
        ( bytes_extend_str rb `\r\n` )
        ^ 4
    } {}
    : b chunk & has_body ! clen
    ? chunk { ( bytes_extend_str rb `Transfer-Encoding: chunked\r\n` ) } {}
    ( bytes_extend_str rb `\r\n` )
    ^ + ? ( __h2_is m `HEAD` ) 1 0 ? chunk 2 0
}
