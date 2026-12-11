// http3_steer_migrate.nu — two HTTP/3 loops on one address
// (udp_bind_opts reuse_port, http3_server_steer): each with its own UDP
// socket, the kernel giving each client's datagrams to one of them. A
// client asks, then moves to a new local port (a NAT rebinding,
// h3_client_rebind), asking again after each move: a datagram the wrong
// loop gets is handed to the loop that owns the connection (its
// connection IDs name it). Every request must be answered. Only Linux
// spreads a shared port's datagrams by the peer's address (elsewhere one
// socket gets them all, and nothing crosses): there the client moves 48
// times, each new address hashing to either socket, so a move crosses
// in all but one run in 2^48 — and that one is checked.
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
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/server_stream.nu`
$ `stdlib/ext/http3_server.nu`
$ `stdlib/ext/http3_client.nu`

@ say s what b ok → i {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
    ^ ? ok 0 1
}

@ handle ServerStream st → v {
    : ( Vec Header ) _req ( sstream_take_request st )
    : ( Vec Header ) head ( vec_new [Header] )
    ( vec_push [Header] head ( header_new `:status` `200` ) )
    : b _r ( sstream_respond st head F )
    : b _w ( sstream_write st ( slice_of_str `still here` ) 5000 )
    : b _e ( sstream_end st )
}

// Ask, then move and ask again `moves` times: the answers that came back.
@ client i moves → i {
    : H3Client cl ( h3_client_connect `127.0.0.1` 18967 `localhost` 0 5000 )
    ? | == 0 # i . cl ctl ! ( h3_client_connected cl ) { ^ -1 } {}
    : ~ i ok 0
    : ~ i k 0
    ~ <= k moves {
        // a move that did not happen would let the answers prove nothing
        ? & > k 0 ! ( h3_client_rebind cl ) { ( h3_client_close cl ) ^ -1 } {}
        ?? ( h3_client_request cl `GET` `https` `localhost` `/` ( vec_new [Header] ) ( vec_new [u] ) 5000 ) {
            T r → { ? & == . r status 200 ( bytes_eq . r body ( bytes_from_str `still here` ) ) { = ok + ok 1 } {} }
            F _ → {}
        }
        = k + k 1
    }
    ( h3_client_close cl )
    ^ ok
}

@ main → i {
    ( runtime_init 2 )
    : String dir ?? ( fs_tempdir `` `nurl_http3_steer` ) { T d → d F _ → { ( nurl_println `no temporary directory` ) ^ 1 } }
    : String cpath ( string_clone dir )
    ( string_push_str cpath `/cert.pem` )
    : String kpath ( string_clone dir )
    ( string_push_str kpath `/key.pem` )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : b w1 ?? ( write_file ( string_data cpath ) ( string_data . cert cert_pem ) ) { T _ → T F _ → F }
    : b w2 ?? ( write_file ( string_data kpath ) ( string_data . cert key_pem ) ) { T _ → T F _ → F }
    : QuicCreds creds ( http3_creds_load ( string_data cpath ) ( string_data kpath ) )
    ? | | ! w1 ! w2 ! ( http3_creds_ok creds ) { ( nurl_println `test credentials did not load` ) ^ 1 } {}
    : UdpBindOpts shared @ UdpBindOpts { T }
    : UdpSocket s0 ?? ( udp_bind_opts `127.0.0.1` 18967 shared ) { T x → x F _ → { ( nurl_println `udp_bind failed` ) ^ 1 } }
    : UdpSocket s1 ?? ( udp_bind_opts `127.0.0.1` 18967 shared ) { T x → x F _ → { ( nurl_println `udp_bind failed` ) ^ 1 } }
    : QuicSteer g ( quic_steer_new 2 )
    : H3Server h0 ( http3_server_new_streams s0 creds ( tls_alpn_pack `h3` ) ( http3_default_tp ) ( ssh_new \ ServerStream st → v { ( handle st ) } ) 1048576 16384 )
    : H3Server h1 ( http3_server_new_streams s1 creds ( tls_alpn_pack `h3` ) ( http3_default_tp ) ( ssh_new \ ServerStream st → v { ( handle st ) } ) 1048576 16384 )
    ( http3_server_steer h0 g 0 )
    ( http3_server_steer h1 g 1 )
    : H3Server r0 ( H3Server_share h0 )
    : H3Server r1 ( H3Server_share h1 )
    ( spawn \ → v { ( http3_server_run r0 ) } )
    ( spawn \ → v { ( http3_server_run r1 ) } )
    ( sleep_ms 100 )
    : ~ i bad 0
    : ( Channel i ) res ( chan_new [i] )
    : ( Channel i ) r2 ( Channel_share [i] res )
    : b linux == ( sys_os ) SYS_OS_LINUX
    : i moves ? linux 48 12
    : Thread t ?? ( thread_spawn \ → v { : b _s ( chan_send [i] r2 ( client moves ) ) } ) { T x → x F _ → { ( nurl_println `thread_spawn failed` ) ^ 1 } }
    : i ok ?? ( chan_recv [i] res ) { T x → x F → -2 }
    ( thread_join t )
    = bad + bad ( say `every request answered, a move between each two` == ok + moves 1 )
    : i fwd ( quic_steer_forwarded g )
    = bad + bad ( say `a move crossed to the other loop's socket and was handed back` | ! linux > fwd 0 )
    ( http3_server_stop h0 )
    ( http3_server_stop h1 )
    ( runtime_run )
    ( runtime_shutdown )
    ? == bad 0 { ( nurl_println `http3_steer_migrate: all checks passed` ) } { ( nurl_println `http3_steer_migrate: FAILURES` ) }
    ^ bad
}
