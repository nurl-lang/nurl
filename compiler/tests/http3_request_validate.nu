// http3_request_validate.nu — stdlib/ext/http3_conn.nu's request field-
// section rules (RFC 9114 §4.1.2 / §4.3.1): what a server accepts and
// what it refuses with H3_MESSAGE_ERROR (0x10e); and with extended
// CONNECT offered (RFC 9220), the `:protocol` rules of RFC 8441 §4.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http3_conn.nu`

@ check_int s label i got i want → i {
    ? == got want {
        ( nurl_print label ) ( nurl_print `: PASS\n` )
        ^ 0
    } {
        ( nurl_print label ) ( nurl_print `: FAIL got ` )
        ( nurl_print ( nurl_str_int got ) ) ( nurl_print ` want ` )
        ( nurl_print ( nurl_str_int want ) ) ( nurl_print `\n` )
        ^ 1
    }
}

// Build a section from alternating name/value literals ("" ends).
@ section s n0 s v0 s n1 s v1 s n2 s v2 s n3 s v3 s n4 s v4 → ( Vec Header ) {
    : ( Vec Header ) hs ( vec_new [Header] )
    ? > ( nurl_str_len n0 ) 0 { ( vec_push [Header] hs ( header_new n0 v0 ) ) } {}
    ? > ( nurl_str_len n1 ) 0 { ( vec_push [Header] hs ( header_new n1 v1 ) ) } {}
    ? > ( nurl_str_len n2 ) 0 { ( vec_push [Header] hs ( header_new n2 v2 ) ) } {}
    ? > ( nurl_str_len n3 ) 0 { ( vec_push [Header] hs ( header_new n3 v3 ) ) } {}
    ? > ( nurl_str_len n4 ) 0 { ( vec_push [Header] hs ( header_new n4 v4 ) ) } {}
    ^ hs
}

@ run s label i want s n0 s v0 s n1 s v1 s n2 s v2 s n3 s v3 s n4 s v4 → i {
    : ( Vec Header ) hs ( section n0 v0 n1 v1 n2 v2 n3 v3 n4 v4 )
    : i got ( _h3_validate_request hs )
    ( vec_free [Header] hs )
    ^ ( check_int label got want )
}

// The same, with extended CONNECT offered (our SETTINGS took it).
@ run_ext s label i want s n0 s v0 s n1 s v1 s n2 s v2 s n3 s v3 s n4 s v4 → i {
    : ( Vec Header ) hs ( section n0 v0 n1 v1 n2 v2 n3 v3 n4 v4 )
    : i got ( _h3_validate_request_ext hs T )
    ( vec_free [Header] hs )
    ^ ( check_int label got want )
}

// An extended CONNECT whole (method, :scheme, :authority, :path), with a
// `:protocol` and one more field: the case's own fault is then the only one.
@ run_ext6 s label i want s proto s n5 s v5 → i {
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `:method` `CONNECT` ) )
    ( vec_push [Header] hs ( header_new `:protocol` proto ) )
    ( vec_push [Header] hs ( header_new `:scheme` `https` ) )
    ( vec_push [Header] hs ( header_new `:authority` `h` ) )
    ( vec_push [Header] hs ( header_new `:path` `/ws` ) )
    ? > ( nurl_str_len n5 ) 0 { ( vec_push [Header] hs ( header_new n5 v5 ) ) } {}
    : i got ( _h3_validate_request_ext hs T )
    ( vec_free [Header] hs )
    ^ ( check_int label got want )
}

@ main → i {
    : ~ i fails 0
    : i E 270
    = fails + fails ( run `ok_get` 0 `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `accept` `*/*` )
    = fails + fails ( run `ok_host_instead_of_authority` 0 `:method` `GET` `:scheme` `https` `:path` `/` `host` `h` `` `` )
    = fails + fails ( run `ok_connect` 0 `:method` `CONNECT` `:authority` `h:443` `` `` `` `` `` `` )
    = fails + fails ( run `ok_te_trailers` 0 `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `te` `trailers` )
    = fails + fails ( run `missing_method` E `:scheme` `https` `:authority` `h` `:path` `/` `` `` `` `` )
    = fails + fails ( run `missing_scheme` E `:method` `GET` `:authority` `h` `:path` `/` `` `` `` `` )
    = fails + fails ( run `missing_path` E `:method` `GET` `:scheme` `https` `:authority` `h` `` `` `` `` )
    = fails + fails ( run `missing_authority_and_host` E `:method` `GET` `:scheme` `https` `:path` `/` `` `` `` `` )
    = fails + fails ( run `duplicate_pseudo` E `:method` `GET` `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` )
    = fails + fails ( run `pseudo_after_regular` E `:method` `GET` `:scheme` `https` `accept` `*/*` `:authority` `h` `:path` `/` )
    = fails + fails ( run `unknown_pseudo` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `:foo` `bar` )
    = fails + fails ( run `status_in_request` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `:status` `200` )
    = fails + fails ( run `uppercase_name` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `Accept` `*/*` )
    = fails + fails ( run `connection_header` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `connection` `close` )
    = fails + fails ( run `transfer_encoding` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `transfer-encoding` `chunked` )
    = fails + fails ( run `te_gzip` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `te` `gzip` )
    = fails + fails ( run `empty_path` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `` `` `` )
    = fails + fails ( run `connect_with_path` E `:method` `CONNECT` `:authority` `h` `:path` `/` `` `` `` `` )
    = fails + fails ( run `connect_without_authority` E `:method` `CONNECT` `` `` `` `` `` `` `` `` )
    // :protocol where no extended CONNECT is offered: an unknown pseudo-header
    = fails + fails ( run `protocol_not_offered` E `:method` `CONNECT` `:protocol` `websocket` `:scheme` `https` `:authority` `h` `:path` `/ws` )
    // extended CONNECT offered (RFC 9220 §3, RFC 8441 §4)
    = fails + fails ( run_ext `ext_ok_websocket` 0 `:method` `CONNECT` `:protocol` `websocket` `:scheme` `https` `:authority` `h` `:path` `/ws` )
    = fails + fails ( run_ext `ext_plain_connect_still_ok` 0 `:method` `CONNECT` `:authority` `h:443` `` `` `` `` `` `` )
    = fails + fails ( run_ext `ext_plain_get_still_ok` 0 `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `` `` )
    = fails + fails ( run_ext `ext_protocol_on_get` E `:method` `GET` `:protocol` `websocket` `:scheme` `https` `:authority` `h` `:path` `/ws` )
    = fails + fails ( run_ext `ext_without_path` E `:method` `CONNECT` `:protocol` `websocket` `:scheme` `https` `:authority` `h` `` `` )
    = fails + fails ( run_ext `ext_without_scheme` E `:method` `CONNECT` `:protocol` `websocket` `:authority` `h` `:path` `/ws` `` `` )
    = fails + fails ( run_ext `ext_without_authority` E `:method` `CONNECT` `:protocol` `websocket` `:scheme` `https` `:path` `/ws` `host` `h` )
    = fails + fails ( run_ext6 `ext_whole` 0 `websocket` `sec-websocket-version` `13` )
    = fails + fails ( run_ext6 `ext_duplicate_protocol` E `websocket` `:protocol` `websocket` )
    = fails + fails ( run_ext6 `ext_empty_protocol` E `` `` `` )
    // a value with CR or LF would forge a field once carried into an
    // HTTP/1.1 head (a proxy's upgrade): malformed, as on HTTP/2
    = fails + fails ( run_ext6 `ext_protocol_crlf` E `websocket\r\nx-injected: yes` `` `` )
    = fails + fails ( run `crlf_in_value` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `accept` `a\r\nx-injected: yes` )
    = fails + fails ( run `lf_in_value` E `:method` `GET` `:scheme` `https` `:authority` `h` `:path` `/` `accept` `a\nb` )
    ? == fails 0 { ( nurl_print `http3_request_validate: all PASS\n` ) } { ( nurl_print `http3_request_validate: FAILURES\n` ) }
    ^ fails
}
