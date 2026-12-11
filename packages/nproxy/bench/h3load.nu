// packages/nproxy/bench/h3load.nu — HTTP/3 load, for the README's numbers
// (oha does not speak HTTP/3 yet).
//
//   h3load PORT PATH CONNECTIONS REQUESTS
//
// CONNECTIONS fibers (on the M:N runtime: one worker per CPU it may use,
// NURL_WORKERS to say otherwise), each one QUIC connection to
// 127.0.0.1:PORT (name `localhost`, the certificate not verified), each
// asking for PATH REQUESTS / CONNECTIONS times, one request after
// another. (A thread per connection, as this was, spent more of the
// machine on its own socket calls than the server it measured: a blocking
// receive with a deadline is two setsockopt calls around the read.) Prints the
// requests that came back 200, the seconds taken and the rate, and the
// p50 / p99 of the requests' times in microseconds.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http3_client.nu`

// One connection's run: the times of its requests that came back 200 (µs).
@ __run i port s path i n → ( Vec i ) {
    : ( Vec i ) times ( vec_with_cap [i] n )
    : H3Client cl ( h3_client_connect `127.0.0.1` port `localhost` 0 5000 )
    ? | == 0 # i . cl ctl ! ( h3_client_connected cl ) { ^ times } {}
    : ~ i k 0
    ~ < k n {
        : i t0 ( monotonic_ns )
        ?? ( h3_client_request cl `GET` `https` `localhost` path ( vec_new [Header] ) ( vec_new [u] ) 10000 ) {
            T r → { ? == . r status 200 { ( vec_push [i] times / - ( monotonic_ns ) t0 1000 ) } {} }
            F _ → {}
        }
        = k + k 1
    }
    ( h3_client_close cl )
    ^ times
}

@ main → i {
    : ArgParser p ( args_new `h3load` `HTTP/3 load` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 4 { ( nurl_eprintln `usage: h3load PORT PATH CONNECTIONS REQUESTS` ) ^ 2 } {}
    : i port ( nurl_str_to_int ( string_data ( vec_at [String] av 0 ) ) )
    : String path ( string_clone ( vec_at [String] av 1 ) )
    : i nc ( nurl_str_to_int ( string_data ( vec_at [String] av 2 ) ) )
    : i nr ( nurl_str_to_int ( string_data ( vec_at [String] av 3 ) ) )
    // (a word that is no number reads as 0)
    ? | | < port 1 < nc 1 < nr nc { ( nurl_eprintln `h3load: PORT and CONNECTIONS must be positive, REQUESTS at least CONNECTIONS` ) ^ 2 } {}
    : i per / nr nc
    ( runtime_init 0 )
    : ( Channel ( Vec i ) ) out ( chan_new [( Vec i )] )
    : i t0 ( monotonic_ns )
    : ~ i k 0
    ~ < k nc {
        : ( Channel ( Vec i ) ) o2 ( Channel_share [( Vec i )] out )
        : String p2 ( string_clone path )
        ( spawn \ → v { : b _s ( chan_send [( Vec i )] o2 ( __run port ( string_data p2 ) per ) ) } )
        = k + k 1
    }
    : ( Vec i ) all ( vec_new [i] )
    = k 0
    ~ < k nc {
        ?? ( chan_recv [( Vec i )] out ) { T v → { ( vec_extend [i] all v ) } F → {} }
        = k + k 1
    }
    : i ns - ( monotonic_ns ) t0
    ( runtime_run )
    ( runtime_shutdown )
    : i n ( vec_len [i] all )
    ( sort_by [i] all \ i a i b → i { ^ ? < a b -1 ? > a b 1 0 } )
    : i p50 ? > n 0 ( vec_at [i] all / n 2 ) 0
    : i p99 ? > n 0 ( vec_at [i] all / * n 99 100 ) 0
    ( nurl_print `ok=` ) ( nurl_print_int n )
    ( nurl_print ` ms=` ) ( nurl_print_int / ns 1000000 )
    ( nurl_print ` rps=` ) ( nurl_print_int ? > ns 0 / * n 1000000000 ns 0 )
    ( nurl_print ` p50_us=` ) ( nurl_print_int p50 )
    ( nurl_print ` p99_us=` ) ( nurl_print_int p99 )
    ( nurl_println `` )
    ^ 0
}
