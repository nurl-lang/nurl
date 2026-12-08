// http_header_injection.nu — the HTTP client (stdlib/ext/http_pure.nu)
// sends a header blob only when it is header lines: each "Name: value",
// the name a token, the value free of control bytes, each line ended by
// CRLF or LF. A value that ends its line and starts another header, a
// bare CR, an empty line (the header block's end: the rest would go as a
// body) and a name with a space or no colon are refused before anything
// is sent — HttpInvalidHeader, where a request that was sent to a port
// with nothing on it fails to connect.

$ `stdlib/core/string.nu`
$ `stdlib/ext/http.nu`

@ yn b v → s { ^ ? v `T` `F` }

@ show s label b v → v {
    ( nurl_print label )
    ( nurl_print `=` )
    ( nurl_println ( yn v ) )
}

// "A: " + `v` + CR LF
@ line s v → String {
    : ~ String b ( string_from `A: ` )
    ( string_push_str b v )
    ( string_push_char b 13 )
    ( string_push_char b 10 )
    ^ b
}

// "refused" (not sent), "connect" (sent to a port with nothing on it),
// or another error.
@ err_word HttpErr e → s {
    ^ ?? e {
        HttpInvalidHeader → `refused`
        HttpInvalidUrl → `invalid url`
        HttpConnect → `connect`
        HttpTimeout → `timeout`
        HttpTls → `tls`
        HttpDns → `dns`
        HttpOther → `other`
        HttpTooLarge → `too large`
    }
}

// What a request with `blob` comes to.
@ outcome String blob → s {
    ?? ( http_request_to `GET` `http://127.0.0.1:1/` `` ( string_data blob ) 2000 2000 ) {
        T _ → { ^ `answered` }
        F e → { ^ ( err_word e ) }
    }
}

// What a streamed request with `blob` comes to.
@ stream_outcome String blob → s {
    ?? ( http_stream_open_to `GET` `http://127.0.0.1:1/` `` ( string_data blob ) 2000 2000 ) {
        T st → {
            ( http_stream_close st )
            ^ `answered`
        }
        F e → { ^ ( err_word e ) }
    }
}

@ main → i {
    ( show `name_token` ( hp_header_name_ok `X-Api_Key.v2` ) )
    ( show `name_space` ( hp_header_name_ok `X Test` ) )
    ( show `name_colon` ( hp_header_name_ok `X-Test:` ) )
    ( show `name_empty` ( hp_header_name_ok `` ) )
    ( show `value_plain` ( hp_header_value_ok `Bearer abc, q=1	(tab)` ) )
    : ~ String crlf ( string_from `ok` )
    ( string_push_char crlf 13 )
    ( string_push_char crlf 10 )
    ( string_push_str crlf `Authorization: Bearer x` )
    ( show `value_crlf` ( hp_header_value_ok ( string_data crlf ) ) )
    : ~ String esc ( string_from `a` )
    ( string_push_char esc 27 )
    ( show `value_esc` ( hp_header_value_ok ( string_data esc ) ) )

    : ~ String two ( line `b` )
    ( string_push_str two ( string_data ( line `c` ) ) )
    ( show `blob_two_lines` ( hp_headers_ok ( string_data two ) ) )
    ( show `blob_lf_lines` ( hp_headers_ok `A: b\nC: d` ) )
    ( show `blob_unended` ( hp_headers_ok `A: b` ) )
    : ~ String blank ( line `b` )
    ( string_push_char blank 13 )
    ( string_push_char blank 10 )
    ( string_push_str blank `C: d` )
    ( show `blob_blank_line` ( hp_headers_ok ( string_data blank ) ) )
    : ~ String bare ( string_from `A: b` )
    ( string_push_char bare 13 )
    ( string_push_str bare `C: d` )
    ( show `blob_bare_cr` ( hp_headers_ok ( string_data bare ) ) )
    ( show `blob_no_colon` ( hp_headers_ok `A b` ) )
    ( show `blob_no_name` ( hp_headers_ok `: b` ) )
    ( show `blob_control` ( hp_headers_ok ( string_data ( line ( string_data esc ) ) ) ) )

    ( nurl_print `send_ok=` )
    ( nurl_println ( outcome ( line `b` ) ) )
    ( nurl_print `send_blank_line=` )
    ( nurl_println ( outcome blank ) )
    ( nurl_print `send_bare_cr=` )
    ( nurl_println ( outcome bare ) )
    ( nurl_print `stream_ok=` )
    ( nurl_println ( stream_outcome ( line `b` ) ) )
    ( nurl_print `stream_blank_line=` )
    ( nurl_println ( stream_outcome blank ) )
    ^ 0
}
