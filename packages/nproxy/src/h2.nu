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

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_frame.nu`
$ `stdlib/ext/http2_conn.nu`
$ `stdlib/ext/http2_mux.nu`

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

// The request's fields as an HTTP/1.1 head in `rb`. Bit 1: a HEAD
// request; bit 2: its body (no content-length) is framed as chunks for
// the handlers. -1: no method, or no path where one belongs (the stream
// is reset: the stdlib already refused every other malformed field).
@ h2_head ( Vec Header ) req b has_body ( Vec u ) rb → i {
    : i n ( vec_len [Header] req )
    : ~ i im -1
    : ~ i ip -1
    : ~ i ia -1
    : ~ b clen F
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] req k )
        ? ( __h2_is . h name `:method` ) { = im k } {}
        ? ( __h2_is . h name `:path` ) { = ip k } {}
        ? ( __h2_is . h name `:authority` ) { = ia k } {}
        ? ( __h2_is . h name `content-length` ) { = clen T } {}
        = k + k 1
    }
    ? < im 0 { ^ -1 } {}
    : String m . ( vec_at [Header] req im ) value
    : b connect ( __h2_is m `CONNECT` )
    ? & < ip 0 ! connect { ^ -1 } {}
    ( bytes_extend_slice rb ( string_bytes m ) )
    ( vec_push [u] rb 32 )
    // CONNECT names its target by its authority alone (§8.5)
    ? connect {
        ? < ia 0 { ^ -1 } {}
        ( bytes_extend_slice rb ( string_bytes . ( vec_at [Header] req ia ) value ) )
    } { ( bytes_extend_slice rb ( string_bytes . ( vec_at [Header] req ip ) value ) ) }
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
        ? ! | pseudo host {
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
    : b chunk & has_body ! clen
    ? chunk { ( bytes_extend_str rb `Transfer-Encoding: chunked\r\n` ) } {}
    ( bytes_extend_str rb `\r\n` )
    ^ + ? ( __h2_is m `HEAD` ) 1 0 ? chunk 2 0
}
