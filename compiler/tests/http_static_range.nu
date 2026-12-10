// http_static_range.nu — serve_static (stdlib/ext/http_static.nu)
// answers byte ranges through stdlib/ext/http_range.nu: one range 206,
// several 206 multipart/byteranges, a set outside the file 416, and
// the whole file (200, Accept-Ranges) when Range is absent, ignored
// (not GET, two fields, a bad set) or under an If-Range this handler
// cannot validate. A file in the platform's temp directory; no socket.
// main returns the failure count.

$ `stdlib/std/fs.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_static.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/random.nu`

@ ask s dir s method s range s range2 b if_range → HttpResponse {
    : HttpRequest req ( request_new )
    = . req method ( string_from method )
    = . req path ( string_from `/d.txt` )
    ? > ( nurl_str_len range ) 0 { ( vec_push [Header] . req headers @ Header { ( string_from `Range` ) ( string_from range ) } ) } {}
    ? > ( nurl_str_len range2 ) 0 { ( vec_push [Header] . req headers @ Header { ( string_from `range` ) ( string_from range2 ) } ) } {}
    ? if_range { ( vec_push [Header] . req headers @ Header { ( string_from `If-Range` ) ( string_from `"x"` ) } ) } {}
    ^ ( serve_static dir req )
}

@ field HttpResponse r s name → String {
    : i n ( vec_len [Header] . r headers )
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] . r headers k )
        ? != 0 ( nurl_str_eq ( string_data . h name ) name ) { ^ ( string_clone . h value ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

@ body_text HttpResponse r → String {
    : String t ( string_new )
    ( string_push_window t ( slice_from_vec [u] . r body ) 0 ( vec_len [u] . r body ) )
    ^ t
}

@ want s label b ok → i {
    ? ok { ( nurl_print `  ok   ` ) ( nurl_println label ) ^ 0 } {}
    ( nurl_print `  FAIL ` )
    ( nurl_println label )
    ^ 1
}

@ starts String s s p → b {
    : i n ( nurl_str_len p )
    ? < ( string_len s ) n { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] ( string_bytes s ) 0 n ) ( slice_of_str p ) )
}

@ eq String s s p → b { ^ != 0 ( nurl_str_eq ( string_data s ) p ) }

@ main → i {
    : String tdir ( env_temp_dir )
    : String dir ( string_clone tdir )
    // a directory of this run's own: runs side by side do not share
    // the fixture
    ( string_push_str dir `/nurl_static_range_` )
    ( string_append dir ( rand_hex_str 16 ) )
    : !v IoErr d1 ( dir_create_all ( string_data dir ) )
    ?? d1 { T _ → {} F _ → { ( nurl_println `SETUP FAIL: dir_create_all` ) } }
    : String fp ( string_clone dir )
    ( string_push_str fp `/d.txt` )
    // 200 bytes: `0123456789` twenty times
    : String content ( string_new )
    : ~ i k 0
    ~ < k 20 { ( string_push_str content `0123456789` ) = k + k 1 }
    : !v IoErr w ( write_file ( string_data fp ) ( string_data content ) )
    ?? w { T _ → {} F _ → { ( nurl_println `SETUP FAIL: write d.txt` ) } }
    : s d ( string_data dir )
    : ~ i f 0

    : HttpResponse a ( ask d `GET` `` `` F )
    = f + f ( want `no Range: 200, whole` & == . a status 200 == ( vec_len [u] . a body ) 200 )
    = f + f ( want `no Range: Accept-Ranges` ( eq ( field a `Accept-Ranges` ) `bytes` ) )

    : HttpResponse b ( ask d `GET` `bytes=2-5` `` F )
    = f + f ( want `one range: 206` == . b status 206 )
    = f + f ( want `one range: body` ( eq ( body_text b ) `2345` ) )
    = f + f ( want `one range: Content-Range` ( eq ( field b `Content-Range` ) `bytes 2-5/200` ) )
    = f + f ( want `one range: Content-Type` ( eq ( field b `Content-Type` ) `text/plain; charset=utf-8` ) )

    : HttpResponse c ( ask d `GET` `bytes=-3` `` F )
    = f + f ( want `suffix range` & == . c status 206 ( eq ( body_text c ) `789` ) )

    : HttpResponse e ( ask d `GET` `bytes=500-` `` F )
    = f + f ( want `unsatisfiable: 416` == . e status 416 )
    = f + f ( want `unsatisfiable: Content-Range` ( eq ( field e `Content-Range` ) `bytes */200` ) )

    : HttpResponse m ( ask d `GET` `bytes=0-0,150-151` `` F )
    = f + f ( want `several: 206` == . m status 206 )
    : String mct ( field m `Content-Type` )
    = f + f ( want `several: multipart` ( starts mct `multipart/byteranges; boundary=` ) )
    : String mb ( body_text m )
    = f + f ( want `several: parts` & ( string_contains mb `Content-Range: bytes 0-0/200` ) ( string_contains mb `Content-Range: bytes 150-151/200` ) )
    = f + f ( want `several: closing delimiter` ( string_ends_with mb `--\r\n` ) )

    : HttpResponse h ( ask d `HEAD` `bytes=0-1` `` F )
    = f + f ( want `HEAD ignores Range` == . h status 200 )
    : HttpResponse t ( ask d `GET` `bytes=0-1` `bytes=2-3` F )
    = f + f ( want `two Range fields ignored` == . t status 200 )
    : HttpResponse x ( ask d `GET` `bytes=5-4` `` F )
    = f + f ( want `a bad set ignored` == . x status 200 )
    : HttpResponse i ( ask d `GET` `bytes=0-1` `` T )
    = f + f ( want `If-Range without validators: whole` & == . i status 200 == ( vec_len [u] . i body ) 200 )

    : !v IoErr _gone ( dir_remove_all ( string_data dir ) )
    ? == f 0 { ( nurl_println `http_static_range: all checks passed` ) } { ( nurl_println `http_static_range: FAILURES` ) }
    ^ f
}
