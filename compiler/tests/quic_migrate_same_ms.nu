// quic_migrate_same_ms.nu — a client's NAT rebinding is followed even
// when its packet arrives in the millisecond the server last sent.
// Driven sans-IO (std/quic_conn.nu on both ends, datagrams handed
// across by hand, one clock): after the handshake the server sends at
// t, and at the same t a packet from the client's new address arrives.
// It authenticates, so the server must move the connection to the new
// address (RFC 9000 §9.3). A datagram from a third address that does
// not decrypt must not move it.
//
// The move used to be committed only if `last_activity` advanced while
// the datagram was read; a send at the same millisecond had already
// set it to t, so the move was lost. Under the unikernel's no-libc
// build both ends' timers fire together, and nearly every move was.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/quic_packet.nu`
$ `stdlib/std/quic_conn.nu`

@ say s what b ok → i {
    ( nurl_print what )
    ( nurl_println ? ok `: ok` `: FAIL` )
    ^ ? ok 0 1
}

@ addr i port → ( Vec u ) {
    ^ ?? ( udp_addr_resolve `127.0.0.1` port ) { T x → x F _ → ( udp_addr_new ) }
}

// Every datagram `from` wants to send at `now`, received by `to` as
// coming from `src`. How many there were.
@ pump QuicConn from QuicConn to ( Vec u ) src i now → i {
    : ~ i n 0
    ~ T {
        : ( Vec u ) d ( quic_conn_send from now )
        ? == ( vec_len [u] d ) 0 { break } {}
        ( quic_conn_recv to d src now )
        = n + n 1
    }
    ^ n
}

@ tp_new → QuicTp {
    : QuicTp tp ( quic_tp_new )
    ( quic_tp_set_initial_max_data tp 65536 )
    ( quic_tp_set_initial_max_stream_data_bidi_local tp 16384 )
    ( quic_tp_set_initial_max_stream_data_bidi_remote tp 16384 )
    ( quic_tp_set_initial_max_stream_data_uni tp 16384 )
    ( quic_tp_set_initial_max_streams_bidi tp 4 )
    ( quic_tp_set_initial_max_streams_uni tp 3 )
    ^ tp
}

@ main → i {
    : ~ i bad 0
    : X509SelfSigned cert ( x509_selfsigned_p256 `localhost` 1 )
    : QuicCreds creds ?? ( tls_ident_pem . cert cert_pem . cert key_pem ) {
        T id → ( quic_creds_ident id )
        F _ → { ( nurl_println `identity: FAIL` ) ^ 1 }
    }
    : QuicTp tp ( tp_new )
    : ( Vec u ) srv_addr ( addr 4433 )
    : ( Vec u ) old_addr ( addr 50001 )
    : ( Vec u ) new_addr ( addr 50002 )
    : ( Vec u ) spoof_addr ( addr 50003 )
    : ~ i now 1000
    : QuicConn c ( quic_conn_new_client srv_addr `localhost` `h3` tp 0 now )
    // the server is made from the client's first Initial, as a listener does
    : ( Vec u ) first ( quic_conn_send c now )
    : QuicHdr h ( quic_hdr_parse first 0 8 )
    : ( Vec u ) odcid ( quic_hdr_dcid h first )
    : ( Vec u ) scid ?? ( bytes_from_hex `5151515151515151` ) { T x → x F _ → ( vec_new [u] ) }
    : QuicConn s ( quic_conn_new_server scid odcid old_addr creds ( tls_alpn_pack `h3` ) tp now )
    ( quic_conn_recv s first old_addr now )
    : ~ i rounds 0
    ~ & < rounds 20 ! & ( quic_conn_confirmed c ) ( quic_conn_confirmed s ) {
        = now + now 1
        : i _a ( pump s c srv_addr now )
        : i _b ( pump c s old_addr now )
        = rounds + rounds 1
    }
    = bad + bad ( say `the handshake completes, sans-IO` & ( quic_conn_confirmed c ) ( quic_conn_confirmed s ) )
    = bad + bad ( say `the server's peer is the client's first address` ( bytes_eq ( quic_conn_peer s ) old_addr ) )
    // the server sends at t…
    = now + now 5
    : i sid ( quic_conn_open_bidi s )
    : i _w ( quic_conn_stream_send s sid ( bytes_from_str `ping` ) F )
    : ( Vec u ) out ( quic_conn_send s now )
    = bad + bad ( say `the server sent at t` > ( vec_len [u] out ) 0 )
    ( quic_conn_recv c out srv_addr now )
    // …and at the same t an authenticated packet from a new address arrives
    : i cid ( quic_conn_open_bidi c )
    : i _v ( quic_conn_stream_send c cid ( bytes_from_str `pong` ) F )
    : ( Vec u ) moved ( quic_conn_send c now )
    = bad + bad ( say `the client sent from its new address` > ( vec_len [u] moved ) 0 )
    // a datagram that does not decrypt, from a third address, first
    : ( Vec u ) junk ( bytes_slice moved 0 ( vec_len [u] moved ) )
    : i lastk - ( vec_len [u] junk ) 1
    : i lastv ?? ( vec_get [u] junk lastk ) { T x → # i x F → 0 }
    : b _j ( vec_set [u] junk lastk # u ^^ lastv 255 )
    ( quic_conn_recv s junk spoof_addr now )
    = bad + bad ( say `a datagram that does not decrypt moves nothing` ( bytes_eq ( quic_conn_peer s ) old_addr ) )
    ( quic_conn_recv s moved new_addr now )
    = bad + bad ( say `an authenticated packet in the same millisecond moves the connection` ( bytes_eq ( quic_conn_peer s ) new_addr ) )
    // A server whose Retry proved the first address: an Initial opens for whoever
    // has read the connection ID, so one from elsewhere moves nothing (§8.1).
    : QuicConn r ( quic_conn_new_server_retried scid odcid odcid old_addr creds ( tls_alpn_pack `h3` ) tp now )
    ( quic_conn_recv r first spoof_addr now )
    = bad + bad ( say `the Initial opened, and is answered` > ( vec_len [u] ( quic_conn_send r now ) ) 0 )
    = bad + bad ( say `an Initial from another address does not move the connection` ( bytes_eq ( quic_conn_peer r ) old_addr ) )
    ? == bad 0 { ( nurl_println `quic_migrate_same_ms: all checks passed` ) } { ( nurl_println `quic_migrate_same_ms: FAILURES` ) }
    ^ bad
}
