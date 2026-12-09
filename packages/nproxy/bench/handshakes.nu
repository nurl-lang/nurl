// bench/handshakes.nu — full TLS 1.3 handshakes a second against a
// server, each one a new connection carrying one request, with the
// standard library's client: it offers X25519MLKEM768, so this measures
// post-quantum handshakes where load generators built on other TLS stacks
// may settle for X25519.
//
//   handshakes PORT CONCURRENCY SECONDS [PATH]
//
// Prints the handshakes a second, how many of them used the hybrid group,
// and the failures.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/time.nu`

// One connection, one request, the response read to its close, all of
// it by `until` (monotonic ms): a handshake still going at the end of
// the run is not counted, and does not stretch the run.
@ __one i port s req i until → i {
    : i left - until ( monotonic_ms )
    ? <= left 0 { ^ -2 } {}
    : ( Vec u ) no_session ( vec_new [u] )
    : TcpConn c ?? ( tcp_connect_tls_timeout `127.0.0.1` port `localhost` 0 `` no_session left ) {
        T x → x
        F e → { ^ ?? e { NetTimeout → -2 _ → -1 } }
    }
    ( tcp_set_read_deadline c until )
    : i g ( tcp_tls_group c )
    // no group: a TLS 1.2 fallback, not the handshake measured here
    ? == g 0 { ^ -1 } {}
    // the request's write too, as a whole (partial writes do not restart it)
    ( tcp_set_write_deadline c * until 1000000 )
    ?? ( tcp_write_str c req ) { T _ → {} F e → { ^ ?? e { NetTimeout → -2 _ → -1 } } }
    : ( Vec u ) got ( vec_new [u] )
    ~ T {
        ?? ( tcp_read_into c got 4096 ) {
            T _ → {}
            F e → {
                // the response ends at the server's close; any other
                // failure (a record that does not authenticate) fails it
                ? ?? e { NetTimeout → T _ → F } { ^ -2 } {}
                ? ?? e { NetClosed → F _ → T } { ^ -1 } {}
                break
            }
        }
    }
    ? < ( vec_len [u] got ) 12 { ^ -1 } {}
    ^ g
}

@ main → i {
    : ArgParser p ( args_new `handshakes` `full TLS handshakes a second` )
    ? ! ( args_parse_argv p ) { ^ 2 } {}
    : ( Vec String ) av ( args_positionals p )
    ? < ( vec_len [String] av ) 3 { ( nurl_eprintln `usage: handshakes PORT CONCURRENCY SECONDS [PATH]` ) ^ 2 } {}
    : i port ?? ( string_to_int ( vec_at [String] av 0 ) ) { T x → x F _ → 0 }
    : i conc ?? ( string_to_int ( vec_at [String] av 1 ) ) { T x → x F _ → 0 }
    : i secs ?? ( string_to_int ( vec_at [String] av 2 ) ) { T x → x F _ → 0 }
    ? | | | < port 1 > port 65535 < conc 1 < secs 1 {
        ( nurl_eprintln `handshakes: PORT 1-65535, CONCURRENCY and SECONDS 1 or more` )
        ^ 2
    } {}
    : String req ( string_from `GET ` )
    ? > ( vec_len [String] av ) 3 { ( string_append req ( vec_at [String] av 3 ) ) } { ( string_push_str req `/` ) }
    ( string_push_str req ` HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n` )
    ( runtime_init 0 )
    : Atomic ok ( atomic_new 0 )
    : Atomic pq ( atomic_new 0 )
    : Atomic bad ( atomic_new 0 )
    : i until + ( monotonic_ms ) * secs 1000
    : ~ i k 0
    ~ < k conc {
        : String r ( string_clone req )
        ( spawn_owned \ → v {
            ~ < ( monotonic_ms ) until {
                : i g ( __one port ( string_data r ) until )
                // the run ended first: not a failure, not counted (a
                // timeout before the end is a failure)
                ? >= ( monotonic_ms ) until { break } {}
                ? < g 0 { ( atomic_add bad 1 ) } {
                    ( atomic_add ok 1 )
                    ? == g 4588 { ( atomic_add pq 1 ) } {}
                }
            }
        } )
        = k + k 1
    }
    ( runtime_run )
    : i n ( atomic_load ok )
    ( nurl_print `handshakes/s ` )
    ( nurl_print_int / n secs )
    ( nurl_print `  X25519MLKEM768 ` )
    ( nurl_print_int ( atomic_load pq ) )
    ( nurl_print `/` )
    ( nurl_print_int n )
    ( nurl_print `  failed ` )
    ( nurl_print_int ( atomic_load bad ) )
    ( nurl_println `` )
    ^ 0
}
