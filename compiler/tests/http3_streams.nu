// http3_streams.nu — stdlib/ext/http3_server.nu in streaming mode
// (http3_server_new_streams): every request on a fiber of its own,
// answered through a ServerStream. Three clients on threads of their
// own: `/slow` answers after 500 ms, `/fast` (asked 100 ms later) must
// come back before it, so the QUIC loop is not held by a handler; and
// `/echo` streams a 300 KB body back, which has to pass both ways
// through the QUIC streams' flow control and the boxes' caps (16 KB).
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/server_stream.nu`
$ `stdlib/ext/http3_server.nu`
$ `stdlib/ext/http3_client.nu`
$ `stdlib/ext/env.nu`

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
            : i n ( sstream_read st buf 8192 5000 )
            ? <= n 0 { break } {}
            ? ! ( sstream_write st ( slice_from_vec [u] buf ) 5000 ) { ^ v } {}
        }
        : b _e ( sstream_end st )
        ^ v
    } {}
    ? != 0 ( nurl_str_eq ( string_data p ) `/slow` ) { ( sleep_ms 500 ) } {}
    : b _r ( sstream_respond st head F )
    : ( Vec u ) body ( bytes_from_str ( string_data p ) )
    : b _w ( sstream_write st ( slice_from_vec [u] body ) 5000 )
    : b _e ( sstream_end st )
}

// One request on a connection of its own: its status and body, and when
// it came back (ms since `t0`), sent on `out`.
: Got { i status i at i len b same }

@ ask s method s path ( Vec u ) body i t0 → Got {
    : H3Client cl ( h3_client_connect `127.0.0.1` 18964 `localhost` 0 5000 )
    ? | == 0 # i . cl ctl ! ( h3_client_connected cl ) { ^ @ Got { -1 0 0 F } } {}
    : ( Vec u ) want ( vec_clone [u] body )
    : Got g ?? ( h3_client_request cl method `https` `localhost` path ( vec_new [Header] ) body 10000 ) {
        T r → @ Got { . r status - ( monotonic_ms ) t0 ( vec_len [u] . r body ) ( bytes_eq . r body want ) }
        F e → { ( nurl_print `client error ` ) ( nurl_print_int e ) ( nurl_println `` ) ^ @ Got { -2 0 0 F } }
    }
    ( h3_client_close cl )
    ^ g
}

// An upload answered before it is all read (the server asks the peer to
// stop it with H3_NO_ERROR, and the client still takes the answer: RFC
// 9114 §4.1), then another request on the same connection, which the
// upload's late bytes must not have closed. 200 when both were answered.
@ ask_after_early_answer → i {
    : H3Client cl ( h3_client_connect `127.0.0.1` 18964 `localhost` 0 5000 )
    ? | == 0 # i . cl ctl ! ( h3_client_connected cl ) { ^ -1 } {}
    : ( Vec u ) big ( vec_new [u] )
    : ~ i k 0
    ~ < k 300000 { ( vec_push [u] big 120 ) = k + k 1 }
    : i first ?? ( h3_client_request cl `POST` `https` `localhost` `/early` ( vec_new [Header] ) big 10000 ) { T r → . r status F e → - 0 e }
    : i second ?? ( h3_client_request cl `GET` `https` `localhost` `/fast` ( vec_new [Header] ) ( vec_new [u] ) 10000 ) { T r → . r status F e → - -100 e }
    ( h3_client_close cl )
    ? != first 200 { ( nurl_print `early answer: ` ) ( nurl_print_int first ) ( nurl_println `` ) ^ first } {}
    ^ second
}

// More uploads answered early on one connection than the server's
// initial stream credit (100): each stream's late FIN must release it,
// or the client runs out of streams. How many were answered.
@ many_early_answers i n → i {
    : H3Client cl ( h3_client_connect `127.0.0.1` 18964 `localhost` 0 5000 )
    ? | == 0 # i . cl ctl ! ( h3_client_connected cl ) { ^ -1 } {}
    : ( Vec u ) body ( vec_new [u] )
    : ~ i k 0
    ~ < k 40000 { ( vec_push [u] body 121 ) = k + k 1 }
    : ~ i ok 0
    : ~ i j 0
    ~ < j n {
        : i st ?? ( h3_client_request cl `POST` `https` `localhost` `/early` ( vec_new [Header] ) ( vec_clone [u] body ) 10000 ) { T r → . r status F e → - 0 e }
        ? != st 200 { ( nurl_print `request ` ) ( nurl_print_int j ) ( nurl_print `: ` ) ( nurl_print_int st ) ( nurl_println `` ) break } {}
        = ok + ok 1
        = j + j 1
    }
    ( h3_client_close cl )
    ^ ok
}

@ main → i {
    ( runtime_init 2 )
    // the certificate and key in a directory of this run's own
    : String dir ?? ( fs_tempdir `` `nurl_http3_streams` ) { T d → d F _ → { ( nurl_println `no temporary directory` ) ^ 1 } }
    : String cpath ( string_clone dir )
    ( string_push_str cpath `/cert.pem` )
    : String kpath ( string_clone dir )
    ( string_push_str kpath `/key.pem` )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : b w1 ?? ( write_file ( string_data cpath ) ( string_data . cert cert_pem ) ) { T _ → T F _ → F }
    : b w2 ?? ( write_file ( string_data kpath ) ( string_data . cert key_pem ) ) { T _ → T F _ → F }
    : QuicCreds creds ( http3_creds_load ( string_data cpath ) ( string_data kpath ) )
    : !v IoErr _rm ( dir_remove_all ( string_data dir ) )
    ? | | ! w1 ! w2 ! ( http3_creds_ok creds ) { ( nurl_println `test credentials did not load` ) ^ 1 } {}
    : UdpSocket sock ?? ( udp_bind `127.0.0.1` 18964 ) { T x → x F _ → { ( nurl_println `udp_bind failed` ) ^ 1 } }
    : H3Server srv ( http3_server_new_streams sock creds ( tls_alpn_pack `h3` ) ( http3_default_tp ) ( ssh_new \ ServerStream st → v { ( handle st ) } ) 1048576 16384 )
    : H3Server srv2 ( H3Server_share srv )
    ( spawn \ → v { ( http3_server_run srv2 ) } )
    ( sleep_ms 100 )
    : i t0 ( monotonic_ms )
    : ( Channel Got ) slow ( chan_new [Got] )
    : ( Channel Got ) fast ( chan_new [Got] )
    : ( Channel Got ) echo ( chan_new [Got] )
    : ( Channel Got ) s2 ( Channel_share [Got] slow )
    : ( Channel Got ) f2 ( Channel_share [Got] fast )
    : ( Channel Got ) e2 ( Channel_share [Got] echo )
    // (a client that did not start answers nothing: the test fails at
    // once rather than wait for it)
    : Thread ta ?? ( thread_spawn \ → v { : b _s ( chan_send [Got] s2 ( ask `GET` `/slow` ( vec_new [u] ) t0 ) ) } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    ( sleep_ms 100 )
    : Thread tb ?? ( thread_spawn \ → v { : b _s ( chan_send [Got] f2 ( ask `GET` `/fast` ( vec_new [u] ) t0 ) ) } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : Thread tc ?? ( thread_spawn \ → v {
        : ( Vec u ) big ( vec_new [u] )
        : ~ i k 0
        ~ < k 300000 { ( vec_push [u] big # u + 97 % k 26 ) = k + k 1 }
        : b _s ( chan_send [Got] e2 ( ask `POST` `/echo` big t0 ) )
    } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : Got gs ?? ( chan_recv [Got] slow ) { T x → x F → @ Got { -3 0 0 F } }
    : Got gf ?? ( chan_recv [Got] fast ) { T x → x F → @ Got { -3 0 0 F } }
    : Got ge ?? ( chan_recv [Got] echo ) { T x → x F → @ Got { -3 0 0 F } }
    ( thread_join ta )
    ( thread_join tb )
    ( thread_join tc )
    : ~ i bad 0
    ( nurl_print `slow answered: ` ) ( nurl_println ? == . gs status 200 `ok` `FAIL` )
    ? != . gs status 200 { = bad + bad 1 } {}
    ( nurl_print `fast answered: ` ) ( nurl_println ? == . gf status 200 `ok` `FAIL` )
    ? != . gf status 200 { = bad + bad 1 } {}
    : b first < . gf at . gs at
    ( nurl_print `the fast one did not wait for the slow one: ` ) ( nurl_println ? first `ok` `FAIL` )
    ? ! first { = bad + bad 1 } {}
    : b eok & == . ge status 200 . ge same
    ( nurl_print `300 KB echoed through flow control: ` ) ( nurl_println ? eok `ok` `FAIL` )
    ? ! eok { ( nurl_print_int . ge status ) ( nurl_print ` ` ) ( nurl_print_int . ge len ) ( nurl_println `` ) } {}
    ? ! eok { = bad + bad 1 } {}
    : ( Channel i ) ac ( chan_new [i] )
    : ( Channel i ) ac2 ( Channel_share [i] ac )
    : Thread tq ?? ( thread_spawn \ → v { : b _s ( chan_send [i] ac2 ( ask_after_early_answer ) ) } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : i after ?? ( chan_recv [i] ac ) { T x → x F → -3 }
    ( thread_join tq )
    ( nurl_print `an upload answered early, and its connection after: ` ) ( nurl_println ? == after 200 `ok` `FAIL` )
    ? != after 200 { ( nurl_print_int after ) ( nurl_println `` ) = bad + bad 1 } {}
    // (on a thread of its own, as the clients above: the server's loop
    // and handlers run on the runtime meanwhile)
    : ( Channel i ) mc ( chan_new [i] )
    : ( Channel i ) mc2 ( Channel_share [i] mc )
    : Thread tm ?? ( thread_spawn \ → v { : b _s ( chan_send [i] mc2 ( many_early_answers 150 ) ) } ) { T t → t F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : i many ?? ( chan_recv [i] mc ) { T x → x F → -3 }
    ( thread_join tm )
    ( nurl_print `150 uploads answered early on one connection: ` ) ( nurl_println ? == many 150 `ok` `FAIL` )
    ? != many 150 { = bad + bad 1 } {}
    ( http3_server_stop srv )
    ( runtime_run )
    ( runtime_shutdown )
    ? == bad 0 { ( nurl_println `http3_streams: all checks passed` ) } { ( nurl_println `http3_streams: FAILURES` ) }
    ^ bad
}
