// tests/head_test.nu — the in-place head parser and the chunked scanner.
// Prints `ok N` per passing check and exits 1 on the first failure.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `../src/head.nu`
$ `../src/chunked.nu`

: ~ i g_n 0

@ check b cond s what → v {
    = g_n + g_n 1
    ? cond { ( nurl_print `ok ` ) ( nurl_println what ) } {
        ( nurl_print `FAIL ` ) ( nurl_println what )
        ( nurl_exit 1 )
    }
}

// Parse `text` as a request: the status (0 = parsed) and the head.
@ req_status s text → i {
    : ( Vec u ) buf ( bytes_from_str text )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i end ( hd_find_end b 0 )
    ? < end 0 { ^ -1 } {}
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b end hs ) {
        T _ → { ^ 0 }
        F st → { ^ st }
    }
}

// Does request `text` ask for 100 Continue?
@ req_expects s text → b {
    : ( Vec u ) buf ( bytes_from_str text )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) { T h → { ^ . h expect100 } F _ → { ^ F } }
}

// A field value with a 0x01 byte in it.
@ req_status_ctl → i {
    : ( Vec u ) buf ( bytes_from_str `GET / HTTP/1.1\r\nHost: a\r\nX: a` )
    ( vec_push [u] buf # u 1 )
    ( bytes_extend_str buf `b\r\n\r\n` )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) {
        T _ → { ^ 0 }
        F st → { ^ st }
    }
}

@ test_request → v {
    : ( Vec u ) buf ( bytes_from_str `\r\nGET /A/b?X=1 HTTP/1.1\r\nHost: example.com \r\nContent-Length: 0\r\nX-Other:\tv1 v2\r\nConnection: keep-alive, Upgrade\r\nUpgrade: websocket\r\n\r\nNEXT` )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i end ( hd_find_end b 0 )
    ( check == end - ( vec_len [u] buf ) 4 `find_end stops before the pipelined bytes` )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b end hs ) {
        F st → { ( check F `request parses` ) }
        T h → {
            ( check == . h method ( hd_method_get ) `method GET` )
            ( check ( slice_bytes_eq ( slice_window [u] b . h t_off . h t_len ) ( slice_of_str `/A/b?X=1` ) ) `target, byte for byte (case kept)` )
            ( check == . h minor 1 `HTTP/1.1` )
            ( check ( hd_ci_eq b . h host_off . h host_len `example.com` ) `host trimmed` )
            ( check == . h clen 0 `content-length 0` )
            ( check ! . h chunked `not chunked` )
            ( check ! . h close `keep-alive` )
            ( check . h upgrade `upgrade` )
            ( check == . h nhdr 5 `five fields` )
            : i k ( hd_find hs ( hd_kind_upgrade ) )
            ( check == k 4 `upgrade is field 4` )
            : i x 2
            ( check == ( hd_kind hs x ) 0 `X-Other is kind 0` )
            ( check == ( hd_value_len hs x ) 5 `X-Other value keeps inner OWS` )
            ( check == ( hd_name_kind ( slice_of_str `If-Range` ) 0 8 ) ( hd_kind_if_range ) `If-Range kind` )
            ( check == ( hd_name_kind ( slice_of_str `if-match` ) 0 8 ) ( hd_kind_if_match ) `If-Match kind beside it` )
            ( check == ( hd_name_kind ( slice_of_str `RANGE` ) 0 5 ) ( hd_kind_range ) `Range kind` )
            : ( Vec i ) toks ( vec_new [i] )
            ( check ( hd_conn_tokens b hs . h nhdr toks ) `Connection names collected` )
            ( check == ( vec_len [i] toks ) 4 `two names in Connection` )
            ( check ( hd_conn_listed b hs toks k ) `Upgrade named in Connection` )
            ( check ! ( hd_conn_listed b hs toks x ) `X-Other not named in Connection` )
            : ( Vec i ) none ( vec_new [i] )
            ( check ! ( hd_conn_listed b hs none k ) `no Connection field, nothing listed` )
        }
    }
}

@ test_conn_listed → v {
    : ( Vec u ) buf ( bytes_from_str `GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\nX-A: 1\r\nX-Ab: 2\r\nconnection: ,x-ab ,\tFoo\r\nfoo: 3\r\n\r\n` )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) {
        F _ → { ( check F `listed: parses` ) }
        T h → {
            : ( Vec i ) toks ( vec_new [i] )
            ( check ( hd_conn_tokens b hs . h nhdr toks ) `listed: names collected` )
            ( check ! ( hd_conn_listed b hs toks 2 ) `X-A is not x-ab` )
            ( check ( hd_conn_listed b hs toks 3 ) `X-Ab listed in the second Connection, any case` )
            ( check ( hd_conn_listed b hs toks 5 ) `foo listed after OWS` )
            ( check ! ( hd_conn_listed b hs toks 0 ) `Host not listed` )
        }
    }
    // more names than any client sends: refused, not scanned per field
    : ( Vec u ) many ( bytes_from_str `GET / HTTP/1.1\r\nHost: a\r\nConnection: ` )
    : ~ i j 0
    ~ < j 33 { ( bytes_extend_str many `x-n, ` ) = j + j 1 }
    ( bytes_extend_str many `close\r\n\r\n` )
    : ( Slice u ) mb ( slice_from_vec [u] many )
    : ( Vec i ) mhs ( vec_new [i] )
    ?? ( hd_parse_request mb ( hd_find_end mb 0 ) mhs ) {
        F _ → { ( check F `many names: parses` ) }
        T h → {
            : ( Vec i ) toks ( vec_new [i] )
            ( check ! ( hd_conn_tokens mb mhs . h nhdr toks ) `34 Connection names refused` )
        }
    }
}

// `text` with its `~` made a 0x01 byte (a string has no escape for one).
@ with_ctl s text → ( Vec u ) {
    : ( Vec u ) b ( bytes_from_str text )
    : i n ( vec_len [u] b )
    : ~ i k 0
    ~ < k n { ? == ( vec_at [u] b k ) 126 { ( vec_put [u] b k # u 1 ) } {} = k + k 1 }
    ^ b
}

// `close` of a request parsed from `text`.
@ req_close s text → b {
    : ( Vec u ) buf ( bytes_from_str text )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) {
        T h → { ^ . h close }
        F _ → {
            ( check F `a persistence fixture parses` )
            ^ F
        }
    }
}

// The status a response head `text` parses to, or what refuses it.
@ resp_status s text → i { ^ ( resp_status_v ( bytes_from_str text ) ) }

@ resp_status_v ( Vec u ) buf → i {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_response b ( hd_find_end b 0 ) hs ) { T r → { ^ . r status } F st → { ^ - 0 st } }
}

@ test_absolute_form → v {
    : ( Vec u ) buf ( bytes_from_str `GET HTTP://Real.example:8080/p?q=1 HTTP/1.1\r\nHost: other\r\n\r\n` )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b ( hd_find_end b 0 ) hs ) {
        F _ → { ( check F `absolute form parses` ) }
        T h → {
            ( check ( slice_bytes_eq ( slice_window [u] b . h host_off . h host_len ) ( slice_of_str `Real.example:8080` ) ) `the target's authority, not Host` )
            : i te + . h t_off . h t_len
            ( check ( slice_bytes_eq ( slice_window [u] b . h p_off - te . h p_off ) ( slice_of_str `/p?q=1` ) ) `its origin form` )
        }
    }
    : ( Vec u ) b2 ( bytes_from_str `GET /p HTTP/1.1\r\nHost: h\r\n\r\n` )
    : ( Slice u ) s2 ( slice_from_vec [u] b2 )
    ?? ( hd_parse_request s2 ( hd_find_end s2 0 ) hs ) {
        F _ → { ( check F `origin form parses` ) }
        T h → { ( check == . h p_off . h t_off `origin form starts at the target` ) }
    }
}

@ test_connection_close → v {
    ( check ( req_close `GET / HTTP/1.0\r\n\r\n` ) `HTTP/1.0 closes by default` )
    ( check ! ( req_close `GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n` ) `HTTP/1.0 keep-alive` )
    ( check ( req_close `GET / HTTP/1.0\r\nConnection: keep-alive, close\r\n\r\n` ) `HTTP/1.0 close wins over keep-alive` )
    ( check ( req_close `GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n` ) `HTTP/1.1 close` )
    ( check ! ( req_close `GET / HTTP/1.1\r\nHost: a\r\n\r\n` ) `HTTP/1.1 persists by default` )
}

@ test_status_line → v {
    ( check == ( resp_status `HTTP/1.1 204 \r\n\r\n` ) 204 `empty reason phrase` )
    ( check == ( resp_status `HTTP/1.1 204\r\n\r\n` ) 204 `no reason phrase at all` )
    ( check == ( resp_status `HTTP/1.1 200OK\r\n\r\n` ) -502 `reason without its space` )
    ( check == ( resp_status_v ( with_ctl `HTTP/1.1 200 O~K\r\n\r\n` ) ) -502 `control byte in the reason` )
}

@ test_refusals → v {
    ( check == ( req_status `GET / HTTP/1.1\r\n\r\n` ) 400 `HTTP/1.1 without Host` )
    ( check == ( req_status `GET / HTTP/1.0\r\n\r\n` ) 0 `HTTP/1.0 without Host` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n` ) 400 `two Hosts` )
    ( check == ( req_status `POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n` ) 400 `CL and TE` )
    ( check == ( req_status `POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\nContent-Length: 6\r\n\r\n` ) 400 `CL twice, differing` )
    ( check == ( req_status `POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\nContent-Length: 5\r\n\r\n` ) 0 `CL twice, same` )
    ( check == ( req_status `POST / HTTP/1.1\r\nHost: a\r\nContent-Length: +5\r\n\r\n` ) 400 `CL with a sign` )
    ( check == ( req_status `POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: gzip, chunked\r\n\r\n` ) 501 `TE other than chunked` )
    ( check ( req_expects `POST / HTTP/1.1\r\nHost: a\r\nExpect: 100-continue\r\n\r\n` ) `Expect: 100-continue` )
    ( check ( req_expects `POST / HTTP/1.1\r\nHost: a\r\nExpect: 100-Continue, 100-continue\r\n\r\n` ) `Expect as a list` )
    ( check ( req_expects `POST / HTTP/1.1\r\nHost: a\r\nExpect: x=1, 100-continue\r\n\r\n` ) `100-continue a later member` )
    ( check ! ( req_expects `POST / HTTP/1.1\r\nHost: a\r\nExpect: 100-continuex\r\n\r\n` ) `a longer token is not it` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost : a\r\n\r\n` ) 400 `space before colon` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\r\n folded\r\n\r\n` ) 400 `obs-fold` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\nX: b\r\n\r\n` ) 400 `bare LF in a field` )
    ( check == ( req_status `GET / HTTP/2.0\r\nHost: a\r\n\r\n` ) 505 `HTTP/2.0 request line` )
    ( check == ( req_status `GET  / HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `double space` )
    ( check == ( req_status `G(T / HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `method not a token` )
    ( check == ( req_status_ctl ) 400 `control byte in a value` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\nTransfer-Encoding: chunked\r\n\r\n` ) 400 `chunked twice` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a b\r\n\r\n` ) 400 `space inside Host` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: u@a\r\n\r\n` ) 400 `userinfo in Host` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::1]:8080\r\n\r\n` ) 0 `IP literal and port in Host` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost:\r\n\r\n` ) 0 `empty Host` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: example.com:abc\r\n\r\n` ) 400 `a port of letters` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a:1:2\r\n\r\n` ) 400 `two colons outside brackets` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a%zz\r\n\r\n` ) 400 `a broken escape in Host` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::1\r\n\r\n` ) 400 `an unclosed IP literal` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: []\r\n\r\n` ) 400 `IP literal [] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [not-an-ip]\r\n\r\n` ) 400 `IP literal [not-an-ip] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::1::]\r\n\r\n` ) 400 `IP literal [::1::] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [1:2:3:4:5:6:7:8:9]\r\n\r\n` ) 400 `IP literal [1:2:3:4:5:6:7:8:9] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [12345::]\r\n\r\n` ) 400 `IP literal [12345::] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [:1]\r\n\r\n` ) 400 `IP literal [:1] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [1:]\r\n\r\n` ) 400 `IP literal [1:] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [1.2.3.4]\r\n\r\n` ) 400 `IP literal [1.2.3.4] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::256.1.1.1]\r\n\r\n` ) 400 `IP literal [::256.1.1.1] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::01.1.1.1]\r\n\r\n` ) 400 `IP literal [::01.1.1.1] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [1:2:3:4:5:6:7:8::]\r\n\r\n` ) 400 `IP literal [1:2:3:4:5:6:7:8::] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [v1]\r\n\r\n` ) 400 `IP literal [v1] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [v.x]\r\n\r\n` ) 400 `IP literal [v.x] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [vg.x]\r\n\r\n` ) 400 `IP literal [vg.x] refused` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::1]:8080\r\n\r\n` ) 0 `IP literal [::1]:8080 accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::]\r\n\r\n` ) 0 `IP literal [::] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [2001:db8::7]\r\n\r\n` ) 0 `IP literal [2001:db8::7] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [1:2:3:4:5:6:7:8]\r\n\r\n` ) 0 `IP literal [1:2:3:4:5:6:7:8] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [::ffff:192.0.2.1]\r\n\r\n` ) 0 `IP literal [::ffff:192.0.2.1] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [1:2:3:4:5:6:1.2.3.4]\r\n\r\n` ) 0 `IP literal [1:2:3:4:5:6:1.2.3.4] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [v1.x:y]\r\n\r\n` ) 0 `IP literal [v1.x:y] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: [FE80::1]\r\n\r\n` ) 0 `IP literal [FE80::1] accepted` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: ex%41mple.com:\r\n\r\n` ) 0 `an escape and an empty port` )
    ( check == ( req_status `GET http:///x HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `absolute form without an authority` )
    ( check == ( req_status `GET http://:80/p HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `absolute form with an empty host` )
    ( check == ( req_status `GET http://h:/p HTTP/1.1\r\nHost: a\r\n\r\n` ) 0 `absolute form with an empty port` )
    ( check == ( req_status `GET http://h/p#s HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `a fragment in an absolute target` )
    ( check == ( req_status `GET /p#s HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `a fragment in an origin target` )
    ( check == ( req_status `GET /p%23s HTTP/1.1\r\nHost: a\r\n\r\n` ) 0 `an escaped # in the path` )
}

@ test_response → v {
    : ( Vec u ) buf ( bytes_from_str `HTTP/1.1 200 OK\r\nContent-Length: 12\r\nConnection: close\r\nServer: x\r\n\r\nhello world!` )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i end ( hd_find_end b 0 )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_response b end hs ) {
        F st → { ( check F `response parses` ) }
        T h → {
            ( check == . h status 200 `status 200` )
            ( check == . h clen 12 `content-length 12` )
            ( check . h close `close` )
            ( check == . h nhdr 3 `three fields` )
            ( check == ( hd_kind hs 2 ) ( hd_kind_server ) `Server kind` )
        }
    }
    : ( Vec u ) b2 ( bytes_from_str `HTTP/1.1 2x0 OK\r\n\r\n` )
    : ( Slice u ) s2 ( slice_from_vec [u] b2 )
    ?? ( hd_parse_response s2 ( hd_find_end s2 0 ) hs ) {
        F st → { ( check == st 502 `bad status → 502` ) }
        T _ → { ( check F `bad status refused` ) }
    }
    // a coding other than chunked is the proxy's to refuse, where the
    // response has a body: a 304 may name one
    : ( Vec u ) b3 ( bytes_from_str `HTTP/1.1 304 Not Modified\r\nTransfer-Encoding: gzip\r\n\r\n` )
    : ( Slice u ) s3 ( slice_from_vec [u] b3 )
    ?? ( hd_parse_response s3 ( hd_find_end s3 0 ) hs ) {
        F _ → { ( check F `304 naming gzip parses` ) }
        T h → { ( check & == . h status 304 . h te_other `304 naming gzip: te_other` ) }
    }
}

// Feed `text` to the scanner in pieces of `step` bytes: the end offset in
// the whole text, -1 if it never ended, -2 on a framing error.
@ ck_end_in_steps s text i step → i { ^ ( ck_end_in_steps_v ( bytes_from_str text ) step ) }

@ ck_end_in_steps_v ( Vec u ) buf i step → i {
    : i n ( vec_len [u] buf )
    : ~ ChunkScan c ( ck_new )
    : ~ i base 0
    ~ < base n {
        : i take ? < - n base step - n base step
        : ( Vec u ) piece ( bytes_slice buf base + base take )
        : ( Slice u ) s ( slice_from_vec [u] piece )
        : i r ( ck_scan c s 0 )
        ? == r -2 { ^ -2 } {}
        ? >= r 0 { ^ + base r } {}
        = base + base take
    }
    ^ -1
}

@ test_chunked → v {
    : s body `5\r\nhello\r\n1A;ext=1\r\nabcdefghijklmnopqrstuvwxyz\r\n0\r\nX-T: 1\r\n\r\nGET`
    : i want - ( nurl_str_len body ) 3
    ( check == ( ck_end_in_steps body 1000 ) want `chunked end, one piece` )
    ( check == ( ck_end_in_steps body 1 ) want `chunked end, byte by byte` )
    ( check == ( ck_end_in_steps body 7 ) want `chunked end, 7-byte pieces` )
    ( check == ( ck_end_in_steps `0\r\n\r\n` 1 ) 5 `empty chunked body` )
    ( check == ( ck_end_in_steps `5\r\nhello\r\n` 3 ) -1 `unfinished body` )
    ( check == ( ck_end_in_steps `5\r\nhelloX\r\n0\r\n\r\n` 100 ) -2 `no CRLF after data` )
    ( check == ( ck_end_in_steps `g\r\n` 100 ) -2 `size not hex` )
    ( check == ( ck_end_in_steps `1234567890abcdef0\r\n` 100 ) -2 `size too long` )
    ( check == ( ck_end_in_steps `5\nhello\r\n` 100 ) -2 `bare LF after size` )
    ( check == ( ck_end_in_steps `5 \r\nhello\r\n0\r\n\r\n` 100 ) -2 `whitespace and no extension` )
    ( check == ( ck_end_in_steps `5 ;a=b\r\nhello\r\n0\r\n\r\n` 2 ) 20 `whitespace before the extension` )
    ( check == ( ck_end_in_steps_v ( with_ctl `5;a~\r\nhello\r\n0\r\n\r\n` ) 100 ) -2 `control byte in an extension` )
    ( check == ( ck_end_in_steps `0\r\nno colon here\r\n\r\n` 3 ) -2 `trailer without a colon` )
    ( check == ( ck_end_in_steps `5;\r\nhello\r\n0\r\n\r\n` 100 ) -2 `extension without a name` )
    ( check == ( ck_end_in_steps `5;a=\r\nhello\r\n0\r\n\r\n` 100 ) -2 `extension with an empty value` )
    ( check == ( ck_end_in_steps `5 ; a = b ;c;d="x\\"y"\r\nhello\r\n0\r\n\r\n` 1 ) 35 `extensions: BWS, tokens, a quoted string` )
    ( check == ( ck_end_in_steps `5;a b\r\nhello\r\n0\r\n\r\n` 100 ) -2 `two names without a separator` )
    ( check == ( ck_end_in_steps `5;a \r\nhello\r\n0\r\n\r\n` 100 ) -2 `whitespace after a name, before CR` )
    ( check == ( ck_end_in_steps `5;a=b \r\nhello\r\n0\r\n\r\n` 100 ) -2 `whitespace after a token value, before CR` )
    ( check == ( ck_end_in_steps `5;a="b" \r\nhello\r\n0\r\n\r\n` 1 ) -2 `whitespace after a quoted value, before CR` )
    ( check == ( ck_end_in_steps `5;a="b";c\r\nhello\r\n0\r\n\r\n` 1 ) 23 `a quoted value, then another extension` )
    ( check == ( ck_end_in_steps `0\r\n: v\r\n\r\n` 100 ) -2 `trailer without a name` )
    // the trailer section is bounded whole: short lines add up
    : ( Vec u ) tb ( bytes_from_str `0\r\n` )
    : ~ i j 0
    ~ < j 1700 { ( bytes_extend_str tb `a:1\r\n` ) = j + j 1 }
    ( bytes_extend_str tb `\r\n` )
    : ( Slice u ) ts ( slice_from_vec [u] tb )
    : ~ ChunkScan tc ( ck_new )
    ( check == ( ck_scan tc ts 0 ) -2 `8 KiB of short trailer lines refused` )
    // the data, decoded, and its announced total
    : ( Vec u ) db ( bytes_from_str `5\r\nhello\r\n1;x=y\r\n!\r\n0\r\nT: 1\r\n\r\n` )
    : ( Slice u ) ds ( slice_from_vec [u] db )
    : ~ ChunkScan dc ( ck_new )
    : ( Vec u ) out ( vec_new [u] )
    ( check == ( ck_scan_into dc ds 0 T out ) ( vec_len [u] db ) `decoded to the end` )
    ( check ( slice_bytes_eq ( slice_from_vec [u] out ) ( slice_of_str `hello!` ) ) `decoded data` )
    ( check == . dc data 6 `six data bytes announced` )
}

@ main → i {
    ( test_request )
    ( test_conn_listed )
    ( test_refusals )
    ( test_connection_close )
    ( test_absolute_form )
    ( test_status_line )
    ( test_response )
    ( test_chunked )
    ( nurl_print `all ` )
    ( nurl_print ( nurl_str_int g_n ) )
    ( nurl_println ` checks passed` )
    ^ 0
}
