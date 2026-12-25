// quic_server_retry.nu — a server that has enough connections waiting for
// their peer to prove its address answers an Initial by a Retry and keeps
// nothing (RFC 9000 §8.1.2, AGORA-1538).
//
//   tokens  one is good for the address, the connection ID and the time it was
//           made for, and not when a byte of it changed
//   forged  40 Initials from addresses that never answer, the limit at 4: 4
//           connections, 36 Retries, each with the integrity tag of RFC 9001
//           §5.8, and less than three times what came
//   client  a real client then connects, by a Retry, and has its stream echoed
//   below   with room left nobody gets a Retry, and a client that has shown its
//           address leaves its room to the next: three, one after another, with
//           the limit at 1
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/quic_packet.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/std/quic_server.nu`
$ `stdlib/std/quic_client.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http3_server.nu`

@ line s what b ok → v { ( nurl_print what ) ( nurl_print ? ok `: ok\n` `: WRONG\n` ) }

@ hx s raw → ( Vec u ) { ^ ?? ( bytes_from_hex raw ) { T v → v F _ → ( vec_new [u] ) } }

@ opens HmacSha256 key ( Vec u ) addr ( Vec u ) rscid ( Vec u ) token i now ( Vec u ) odcid → b {
    ^ ?? ( _quic_token_open key addr rscid token now ) { T first → ( bytes_eq first odcid ) F _ → F }
}

@ tokens → v {
    : HmacSha256 key ( hmac_sha256_key ( rand_bytes 32 ) )
    : ( Vec u ) here ?? ( udp_addr_resolve `192.0.2.7` 4433 ) { T a → a F _ → ( udp_addr_new ) }
    : ( Vec u ) port ?? ( udp_addr_resolve `192.0.2.7` 4434 ) { T a → a F _ → ( udp_addr_new ) }
    : ( Vec u ) host ?? ( udp_addr_resolve `192.0.2.8` 4433 ) { T a → a F _ → ( udp_addr_new ) }
    : ( Vec u ) rscid ( hx `a1a2a3a4a5a6a7a8` )
    : ( Vec u ) odcid ( hx `0102030405060708090a0b0c0d0e0f1011121314` )
    : ( Vec u ) token ( _quic_token_make key here rscid odcid 100000 )
    ( line `token, taken back` ( opens key here rscid token 100000 odcid ) )
    ( line `token, 15 s later` ( opens key here rscid token 115000 odcid ) )
    ( line `token, too old` ! ( opens key here rscid token 115001 odcid ) )
    ( line `token, from before it was made` ! ( opens key here rscid token 99999 odcid ) )
    ( line `token, another port` ! ( opens key port rscid token 100000 odcid ) )
    ( line `token, another address` ! ( opens key host rscid token 100000 odcid ) )
    ( line `token, another connection ID` ! ( opens key here odcid token 100000 odcid ) )
    ( line `token, another server` ! ( opens ( hmac_sha256_key ( rand_bytes 32 ) ) here rscid token 100000 odcid ) )
    : ~ b refused T
    : ~ i k 0
    ~ < k ( vec_len [u] token ) {
        : ( Vec u ) changed ( vec_clone [u] token )
        ( vec_set [u] changed k ^^ ( vec_at [u] token k ) 1 )
        ? ?? ( _quic_token_open key here rscid changed 100000 ) { T _ → T F _ → F } { = refused F } {}
        = k + k 1
    }
    ( line `token, any byte changed` refused )
    : ~ b short T
    = k 0
    ~ < k ( vec_len [u] token ) {
        ? ?? ( _quic_token_open key here rscid ( bytes_slice token 0 k ) 100000 ) { T _ → T F _ → F } { = short F } {}
        = k + k 1
    }
    ( line `token, cut anywhere` short )
}

// An Initial as a stranger can write it: the header is right, nothing in it
// needs to be.
@ forged ( Vec u ) dcid → ( Vec u ) {
    : ( Vec u ) d ( hx `c300000001` )
    ( vec_push [u] d # u ( vec_len [u] dcid ) )
    ( bytes_extend_bytes d dcid )
    ( bytes_extend_bytes d ( hx `0811121314151617180044a0` ) )
    : b _z ( vec_resize_zeroed [u] d 1210 )
    ^ d
}

// Send `n` forged Initials; how many Retries came back that are right.
@ flood i port i n → i {
    : UdpSocket u ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → { ^ -1 } }
    : ( Vec u ) to ?? ( udp_addr_resolve `127.0.0.1` port ) { T a → a F _ → ( udp_addr_new ) }
    ( udp_set_timeout u 500 )
    : ( Vec u ) buf ( vec_with_cap [u] 2048 )
    : ( Vec u ) from ( udp_addr_new )
    : ~ i right 0
    : ~ i k 0
    ~ < k n {
        : ( Vec u ) dcid ( rand_bytes 8 )
        ?? ( udp_send_addr u ( forged dcid ) to ) { T _ → {} F _ → {} }
        ?? ( udp_recv_into u buf from ) {
            T len → {
                : QuicHdr h ( quic_hdr_parse buf 0 8 )
                ? && == . h ptype 3 < len 3600 {
                    : ( Vec u ) tag ( bytes_slice buf - len 16 len )
                    ? && ( bytes_eq tag ( quic_retry_tag dcid ( bytes_slice buf 0 - len 16 ) ) ) ( bytes_eq ( quic_hdr_dcid h buf ) ( hx `1112131415161718` ) ) { = right + right 1 } {}
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ right
}

@ echo QuicConn c i ev → v {
    ? != ev 2 { ^ } {}
    : ( Vec i ) ids ( quic_conn_take_readable c )
    ~ id ids {
        : ( Vec u ) data ( quic_conn_stream_recv c id 65536 )
        : b fin ( quic_conn_stream_fin c id )
        ? | > ( vec_len [u] data ) 0 fin { : i _n ( quic_conn_stream_send c id data fin ) } {}
        ? fin { ( quic_conn_stream_done c id ) } {}
    }
}

@ client i port → b {
    : QuicClient cl ( quic_client_connect `127.0.0.1` port `localhost` `echo` ( quic_client_default_tp ) 0 10000 )
    ? ! ( quic_client_connected cl ) { ^ F } {}
    : QuicConn c ( quic_client_conn cl )
    : i id ( quic_conn_open_bidi c )
    : ( Vec u ) said ( bytes_from_str `hello` )
    : i _n ( quic_conn_stream_send c id said T )
    ( quic_client_pump cl )
    : ( Vec u ) got ( vec_new [u] )
    : ~ i tries 0
    ~ && < tries 50 ! ( quic_conn_stream_fin c id ) {
        ? ( quic_client_wait_readable cl 200 ) { ( bytes_extend_bytes got ( quic_conn_stream_recv c id 4096 ) ) } {}
        = tries + tries 1
    }
    ^ ( bytes_eq got said )
}

@ serve QuicCreds creds i limit i forgeries i left i clients → v {
    : UdpSocket sock ?? ( udp_bind `127.0.0.1` 0 ) { T x → x F _ → { ( line `bind` F ) ^ } }
    : i port ( udp_local_port sock )
    : QuicServer srv ( quic_server_new sock creds ( tls_alpn_pack `echo` ) ( http3_default_tp ) \ QuicConn c i ev → v { ( echo c ev ) } )
    ( quic_server_set_retry_at srv limit )
    : QuicServer loop ( QuicServer_share srv )
    ?? ( thread_spawn \ → v { ( quic_server_run loop ) } ) {
        T t → {
            : i answered ( flood port forgeries )
            ( line `forged: connections` == ( quic_server_accepted srv ) - forgeries left )
            ( line `forged: Retries` && == answered left == ( quic_server_retried srv ) left )
            : ~ i came 0
            ~ && < came clients ( client port ) { = came + came 1 }
            ( line `clients connect` == came clients )
            // (its hello may span two datagrams, each answered)
            ( line `…by a Retry` ? > left 0 > ( quic_server_retried srv ) left == ( quic_server_retried srv ) 0 )
            ( line `…a connection for each` == ( quic_server_accepted srv ) + - forgeries left clients )
            ( quic_server_stop srv )
            : i _j ( thread_join t )
        }
        F _ → { ( line `spawn` F ) }
    }
}

@ tmp_path s name → String {
    : String p ( env_temp_dir )
    ( string_push_char p 47 )
    ( string_push_str p name )
    ^ p
}

@ main → i {
    ( tokens )
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : String cp ( tmp_path `nurl_quic_server_retry.crt` )
    : String kp ( tmp_path `nurl_quic_server_retry.key` )
    ?? ( write_file ( string_data cp ) ( string_data . cert cert_pem ) ) { T _ → {} F _ → {} }
    ?? ( write_file ( string_data kp ) ( string_data . cert key_pem ) ) { T _ → {} F _ → {} }
    : QuicCreds creds ( http3_creds_load ( string_data cp ) ( string_data kp ) )
    ? ! ( http3_creds_ok creds ) { ( line `creds` F ) ^ 1 } {}
    ( nurl_print `-- the limit at 4\n` )
    ( serve creds 4 40 36 1 )
    ( nurl_print `-- the limit at 0\n` )
    ( serve creds 0 3 3 1 )
    ( nurl_print `-- below the limit\n` )
    ( serve creds 1024 3 0 1 )
    ( nurl_print `-- one after another, the limit at 1\n` )
    ( serve creds 1 0 0 3 )
    ^ 0
}
