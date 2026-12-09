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
    : ( Vec u ) buf ( bytes_from_str `\r\nGET /a/b?x=1 HTTP/1.1\r\nHost: example.com \r\nContent-Length: 0\r\nX-Other:\tv1 v2\r\nConnection: keep-alive, Upgrade\r\nUpgrade: websocket\r\n\r\nNEXT` )
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i end ( hd_find_end b 0 )
    ( check == end - ( vec_len [u] buf ) 4 `find_end stops before the pipelined bytes` )
    : ( Vec i ) hs ( vec_new [i] )
    ?? ( hd_parse_request b end hs ) {
        F st → { ( check F `request parses` ) }
        T h → {
            ( check == . h method ( hd_method_get ) `method GET` )
            ( check ( hd_ci_eq b . h t_off . h t_len `/a/b?x=1` ) `target` )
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
            : i conn ( hd_find hs ( hd_kind_connection ) )
            ( check ( hd_conn_listed b hs . h nhdr conn k ) `Upgrade named in Connection` )
            ( check ! ( hd_conn_listed b hs . h nhdr conn x ) `X-Other not named in Connection` )
            ( check ! ( hd_conn_listed b hs . h nhdr -1 k ) `no Connection field, nothing listed` )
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
            : i n . h nhdr
            : i conn ( hd_find hs ( hd_kind_connection ) )
            ( check ! ( hd_conn_listed b hs n conn 2 ) `X-A is not x-ab` )
            ( check ( hd_conn_listed b hs n conn 3 ) `X-Ab listed in the second Connection, any case` )
            ( check ( hd_conn_listed b hs n conn 5 ) `foo listed after OWS` )
            ( check ! ( hd_conn_listed b hs n conn 0 ) `Host not listed` )
        }
    }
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
    ( check == ( req_status `GET / HTTP/1.1\r\nHost : a\r\n\r\n` ) 400 `space before colon` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\r\n folded\r\n\r\n` ) 400 `obs-fold` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\nX: b\r\n\r\n` ) 400 `bare LF in a field` )
    ( check == ( req_status `GET / HTTP/2.0\r\nHost: a\r\n\r\n` ) 505 `HTTP/2.0 request line` )
    ( check == ( req_status `GET  / HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `double space` )
    ( check == ( req_status `G(T / HTTP/1.1\r\nHost: a\r\n\r\n` ) 400 `method not a token` )
    ( check == ( req_status_ctl ) 400 `control byte in a value` )
    ( check == ( req_status `GET / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\nTransfer-Encoding: chunked\r\n\r\n` ) 400 `chunked twice` )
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
}

// Feed `text` to the scanner in pieces of `step` bytes: the end offset in
// the whole text, -1 if it never ended, -2 on a framing error.
@ ck_end_in_steps s text i step → i {
    : ( Vec u ) buf ( bytes_from_str text )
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
}

@ main → i {
    ( test_request )
    ( test_conn_listed )
    ( test_refusals )
    ( test_response )
    ( test_chunked )
    ( nurl_print `all ` )
    ( nurl_print ( nurl_str_int g_n ) )
    ( nurl_println ` checks passed` )
    ^ 0
}
