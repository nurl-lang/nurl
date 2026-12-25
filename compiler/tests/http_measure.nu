// http_measure.nu — how long HTTP requests take, by what is known of them
// (stdlib/ext/http_measure.nu): the series a server and a client keep, from
// one thread and from sixteen at once.
//
// requires: live

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_measure.nu`
$ `stdlib/ext/prometheus.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`

@ one s method s route i status → v {
    : i began ( http_server_clock )
    ( http_route_measured ( slice_of_str route ) )
    ? != began 0 { ( http_server_measured began method F `1.1` status ) } {}
}

// A handler that writes to the connection itself, and may not say what.
@ taken_over i status → v {
    : i began ( http_server_clock )
    ? != status 0 { ( http_answer_begins status ) } {}
    ? != began 0 { ( http_server_taken_over began `GET` F `1.1` ) } {}
}

@ served → v {
    ( one `GET` `/a` 200 )
    ( one `GET` `/b` 200 )
    ( one `BREW` `` 404 )
    ( one `GET` `/a` 503 )
    ( taken_over 206 )
    ( taken_over 101 )
    ( taken_over 0 )
    ( http_measure_server ( nurl_monotonic_ns ) `POST` T `2` 200 ( slice_of_str `/a` ) ( slice_of_str `one.example` ) )
    ( http_measure_server ( nurl_monotonic_ns ) `POST` T `2` 200 ( slice_of_str `/a` ) ( slice_of_str `two.example` ) )
}

@ called → v {
    {
        : ~ HttpTimed t ( http_client_timed `GET` `example.com` 80 )
        ( http_client_timed_done t 200 `1.1` )
    }
    {
        : ~ HttpTimed t ( http_client_timed `GET` `example.com` 80 )
        ( http_client_timed_done t 404 `2` )
    }
    {
        : ~ HttpTimed t ( http_client_timed `GET` `example.com` 80 )
        ( http_client_timed_failed t `timeout` )
    }
    // Other servers whose series fall on the same place.
    {
        : ~ HttpTimed t ( http_client_timed `GET` `example.net` 77 )
        ( http_client_timed_done t 200 `1.1` )
    }
    {
        : ~ HttpTimed t ( http_client_timed `GET` `exomple.com` 80 )
        ( http_client_timed_done t 200 `1.1` )
        // (The answer broke off.)
        ( http_client_timed_failed t `connection` )
    }
}

// The counts, without what is the same in each line.
@ tell s what → v {
    ( nurl_print `-- ` ) ( nurl_println what )
    : String all ( prometheus_text F )
    : ( Vec String ) lines ( string_split all `\n` )
    ~ line lines { ? ( string_contains line `_count{` ) { ( nurl_println ( string_data line ) ) } {} }
}

@ main → i {
    ( served ) ( called )
    ( tell `nobody keeps numbers` )
    ( served ) ( called )
    ( tell `once` )
    : ( Vec Thread ) all ( vec_new [Thread] )
    : ~ i k 0
    ~ < k 16 {
        ?? ( thread_spawn \ → v {
            : ~ i n 0
            ~ < n 1000 { ( served ) ( called ) = n + n 1 }
        } ) { T t → { ( vec_push [Thread] all t ) } F _ → {} }
        = k + k 1
    }
    ~ > ( vec_len [Thread] all ) 0 { ?? ( vec_pop [Thread] all ) { T t → { ( thread_join t ) } F → {} } }
    ( tell `and 16000 times` )
    ^ 0
}
