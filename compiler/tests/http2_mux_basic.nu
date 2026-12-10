// http2_mux_basic.nu — stdlib/ext/http2_mux.nu over h2c on loopback,
// driven by stdlib/ext/http2_client.nu: three streams open on one
// connection at once. `/slow` answers after 400 ms, `/fast` at once,
// and `/echo` streams a 300 KB request body back (five times the
// stream window, so flow control has to go round both ways). The fast
// answer must arrive while the slow one is still waiting: its stream
// does not wait behind another's handler.
// requires: live fibers

$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http2_conn.nu`
$ `stdlib/ext/http2_mux.nu`
$ `stdlib/ext/http2_client.nu`

@ say s what b ok → b {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
    ^ ok
}

@ hdr s n s v → Header { ^ @ Header { ( string_from n ) ( string_from v ) } }

@ path_of ( Vec Header ) req → String {
    : i n ( vec_len [Header] req )
    : ~ i k 0
    ~ < k n {
        : Header h ( vec_at [Header] req k )
        ? != 0 ( nurl_str_eq ( string_data . h name ) `:path` ) { ^ ( string_clone . h value ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

@ handle ServerStream st → v {
    : String p ( path_of ( sstream_take_request st ) )
    : ( Vec Header ) head ( vec_new [Header] )
    ( vec_push [Header] head ( hdr `:status` `200` ) )
    ? != 0 ( nurl_str_eq ( string_data p ) `/echo` ) {
        : b _r ( sstream_respond st head F )
        : ( Vec u ) buf ( vec_new [u] )
        ~ T {
            ( vec_clear [u] buf )
            : i n ( sstream_read st buf 16384 5000 )
            ? <= n 0 { break } {}
            ? ! ( sstream_write st ( slice_from_vec [u] buf ) 5000 ) { ^ v } {}
        }
        : b _e ( sstream_end st )
        ^ v
    } {}
    ? != 0 ( nurl_str_eq ( string_data p ) `/slow` ) { ( sleep_ms 400 ) } {}
    : b _r ( sstream_respond st head F )
    : ( Vec u ) body ( bytes_from_str ( string_data p ) )
    : b _w ( sstream_write st ( slice_from_vec [u] body ) 5000 )
    : b _e ( sstream_end st )
}

@ server TcpListener l → v {
    : TcpConn c ?? ( tcp_accept_async l ) { T x → x F _ → { ^ v } }
    : !v H2ConnErr _r ( h2mux_serve c ( vec_new [u] ) ( h2mux_opts_default ) \ ServerStream st → v { ( handle st ) } \ → b { ^ F } )
    ( tcp_close_conn c )
}

@ client ( Channel i ) done → v {
    : ~ i bad 0
    ?? ( h2_client_connect_h2c `127.0.0.1` 18978 ) {
        F e → {
            ( nurl_print `connect: ` )
            ( nurl_println ( h2_client_err_name e ) )
            = bad 1
        }
        T cl → {
            : i t0 ( monotonic_ms )
            : ( Vec u ) big ( vec_new [u] )
            : ~ i k 0
            ~ < k 300000 { ( vec_push [u] big # u + 97 % k 26 ) = k + k 1 }
            : ( Vec u ) want ( vec_clone [u] big )
            : i s_slow ?? ( h2_client_submit cl `GET` `http` `127.0.0.1` `/slow` ( vec_new [Header] ) ( vec_new [u] ) ) { T x → x F _ → -1 }
            : i s_fast ?? ( h2_client_submit cl `GET` `http` `127.0.0.1` `/fast` ( vec_new [Header] ) ( vec_new [u] ) ) { T x → x F _ → -1 }
            : i s_echo ?? ( h2_client_submit cl `POST` `http` `127.0.0.1` `/echo` ( vec_new [Header] ) big ) { T x → x F _ → -1 }
            // the fast one first: pump until it is complete
            : ~ i fast_at -1
            ~ < fast_at 0 {
                ?? ( h2_client_pump_once cl ) { T _ → {} F _ → { break } }
                ?? ( h2_client_stream_state cl s_fast ) {
                    T st → { ? . st complete { = fast_at - ( monotonic_ms ) t0 } {} }
                    F → {}
                }
                ? > - ( monotonic_ms ) t0 3000 { break } {}
            }
            ?? ( h2_client_run_until_complete cl ) { T _ → {} F e → { ( nurl_println ( h2_client_err_name e ) ) } }
            : i all_at - ( monotonic_ms ) t0
            ?? ( h2_client_take_response cl s_fast ) {
                T r → { ? ! ( say `fast answered` & == . r status 200 ( slice_bytes_eq ( slice_from_vec [u] . r body ) ( slice_of_str `/fast` ) ) ) { = bad + bad 1 } {} }
                F _ → { ( say `fast answered` F ) = bad + bad 1 }
            }
            ?? ( h2_client_take_response cl s_slow ) {
                T r → { ? ! ( say `slow answered` == . r status 200 ) { = bad + bad 1 } {} }
                F _ → { ( say `slow answered` F ) = bad + bad 1 }
            }
            ?? ( h2_client_take_response cl s_echo ) {
                T r → { ? ! ( say `300 KB echoed through flow control` ( slice_bytes_eq ( slice_from_vec [u] . r body ) ( slice_from_vec [u] want ) ) ) { = bad + bad 1 } {} }
                F _ → { ( say `300 KB echoed through flow control` F ) = bad + bad 1 }
            }
            ? ! ( say `the fast stream did not wait for the slow one` & >= fast_at 0 < fast_at 300 ) { = bad + bad 1 } {}
            ? ! ( say `the slow one took its time` >= all_at 350 ) { = bad + bad 1 } {}
            ( h2_client_disconnect cl )
        }
    }
    ( chan_send [i] done bad )
}

@ main → i {
    ( runtime_init 2 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 18978 ) { T x → x F _ → { ( nurl_println `listen failed` ) ^ 1 } }
    : ( Channel i ) done ( chan_new [i] )
    ( spawn \ → v { ( server l ) } )
    // (no client, no answer to wait for: the test fails at once)
    : Thread ct ?? ( thread_spawn \ → v { ( client done ) } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : i bad ?? ( chan_recv [i] done ) { T v → v F → 1 }
    ( thread_join ct )
    ( runtime_run )
    ( runtime_shutdown )
    ? == bad 0 { ( nurl_println `http2_mux_basic: all checks passed` ) } { ( nurl_println `http2_mux_basic: FAILURES` ) }
    ^ bad
}
