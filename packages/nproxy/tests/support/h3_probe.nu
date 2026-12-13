// tests/support/h3_probe.nu — an HTTP/3 request, for tests/nproxy_test.sh.
//
//   h3_probe [--name NAME] [--verify] PORT METHOD PATH [BODY_BYTES] [HEADER: VALUE]
//
// Connects to 127.0.0.1:PORT over QUIC (name NAME, `localhost` by
// default; the certificate verified for that name only with --verify,
// against SSL_CERT_FILE — so a test can tell which certificate the
// server chose), sends one request — BODY_BYTES of `a`..`z` repeating as
// its body, and the header when one is given — and prints
//   status=N pq=T|F len=L same=T|F ms=M
//   <the response's fields, one `name: value` a line>
//   body=<the first 200 bytes>
// `same`: the body is the request body exactly (an echo).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/args.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http3_client.nu`

@ main → i {
    : ArgParser p ( args_new `h3_probe` `one HTTP/3 request` )
    ( args_opt p `name` 0 `NAME` `the server name asked for (default localhost)` )
    ( args_flag p `verify` 0 `verify the certificate for NAME` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : String name ( args_value_or p `name` `localhost` )
    : i verify ? ( args_present p `verify` ) 1 0
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 3 { ( nurl_eprintln `usage: h3_probe PORT METHOD PATH [BODY_BYTES] [HEADER: VALUE]` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    : String method ( string_clone ( vec_at [String] av 1 ) )
    : String path ( string_clone ( vec_at [String] av 2 ) )
    : i nb ? > ( vec_len [String] av ) 3 ( nurl_str_to_int ( string_data ( vec_at [String] av 3 ) ) ) 0
    : ( Vec Header ) hs ( vec_new [Header] )
    ? > ( vec_len [String] av ) 4 {
        : ( Slice u ) hb ( string_bytes ( vec_at [String] av 4 ) )
        : i n ( slice_len [u] hb )
        : ~ i k 0
        ~ & < k n != ( slice_byte hb k ) 58 { = k + k 1 }
        : String nm ( string_new )
        ( string_push_window nm hb 0 k )
        : ~ i vs + k 1
        ~ & < vs n == ( slice_byte hb vs ) 32 { = vs + vs 1 }
        : String vl ( string_new )
        ( string_push_window vl hb vs - n vs )
        ( vec_push [Header] hs @ Header { nm vl } )
    } {}
    : ( Vec u ) body ( vec_with_cap [u] nb )
    : ~ i k 0
    ~ < k nb { ( vec_push [u] body # u + 97 % k 26 ) = k + k 1 }
    : ( Vec u ) want ( vec_clone [u] body )
    : i t0 ( monotonic_ms )
    : H3Client cl ( h3_client_connect `127.0.0.1` port ( string_data name ) verify 5000 )
    ? | == 0 # i . cl ctl ! ( h3_client_connected cl ) { ( nurl_println `status=connect-failed` ) ^ 1 } {}
    : b pq ( h3_client_is_pq cl )
    ?? ( h3_client_request cl ( string_data method ) `https` ( string_data name ) ( string_data path ) hs body 10000 ) {
        T r → {
            ( nurl_print `status=` ) ( nurl_print_int . r status )
            ( nurl_print ` pq=` ) ( nurl_print ? pq `T` `F` )
            ( nurl_print ` len=` ) ( nurl_print_int ( vec_len [u] . r body ) )
            ( nurl_print ` same=` ) ( nurl_print ? ( bytes_eq . r body want ) `T` `F` )
            ( nurl_print ` ms=` ) ( nurl_print_int - ( monotonic_ms ) t0 )
            ( nurl_println `` )
            : i nh ( vec_len [Header] . r headers )
            : ~ i j 0
            ~ < j nh {
                : Header h ( vec_at [Header] . r headers j )
                ( nurl_print ( string_data . h name ) ) ( nurl_print `: ` ) ( nurl_println ( string_data . h value ) )
                = j + j 1
            }
            : String b ( string_new )
            : i bl ( vec_len [u] . r body )
            ( string_push_window b ( slice_from_vec [u] . r body ) 0 ? > bl 200 200 bl )
            ( nurl_print `body=` ) ( nurl_println ( string_data b ) )
        }
        F e → {
            ( nurl_print `status=error-` ) ( nurl_print_int e ) ( nurl_println `` )
            ( h3_client_close cl )
            ^ 1
        }
    }
    ( h3_client_close cl )
    ^ 0
}
