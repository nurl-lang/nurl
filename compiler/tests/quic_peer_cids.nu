// quic_peer_cids.nu — the peer's connection IDs (stdlib/std/quic_conn.nu,
// RFC 9000 §5.1, §19.15): NEW_CONNECTION_ID frames one after another, and
// what the endpoint sends to and gives back.
//
//   * asked to retire the ID it sends to, it moves to the next and says so
//     with RETIRE_CONNECTION_ID, the first ID (number 0) included;
//   * an ID below what is retired already is retired as it comes;
//   * one number with two IDs, and more IDs than our limit, end the
//     connection;
//   * a peer that rotates its IDs a hundred thousand times leaves two of
//     them behind, and one that acknowledges nothing cannot grow the queue
//     of answers.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/quic_client.nu`
$ `stdlib/std/quic_conn.nu`

@ id i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ( bytes_push_u64_be v # u64 n )
    ^ v
}

@ fresh → QuicConn {
    ^ ( quic_conn_new_client ( udp_addr_new ) `localhost` `echo` ( quic_client_default_tp ) 0 0 )
}

@ yes s label b ok → v { ( nurl_print label ) ( nurl_println ? ok `: yes` `: NO` ) }

// The numbers the queued RETIRE_CONNECTION_ID frames (0x19) name.
@ retired ( Vec u ) q → String {
    : String out ( string_new )
    : ~ i at 0
    ~ < at ( vec_len [u] q ) {
        ? != 25 # i ( vec_at [u] q at ) { ( string_push_str out ` ?` ) ^ out } {}
        ( string_push_str out ` ` )
        ( string_push_int out ( quic_varint_read q + at 1 ) )
        = at + + at 1 ( quic_varint_len_at q + at 1 )
    }
    ^ out
}

unsafe @ main → i {
    : QuicConn one ( fresh )
    : ~ * QuicConnImpl c ( _quic_conn_ptr one )
    : ( Vec u ) first ( bytes_slice . c dcid 0 ( vec_len [u] . c dcid ) )
    ( vec_clear [u] . c ctl2 )
    ( _qc_new_peer_cid . c 0 1 0 ( id 101 ) )
    ( yes `still the first` ( bytes_eq . c dcid first ) )
    ( _qc_new_peer_cid . c 0 2 1 ( id 102 ) )
    ( yes `on to number 1` ( bytes_eq . c dcid ( id 101 ) ) )
    ( nurl_print `retired:` ) ( nurl_println ( string_data ( retired . c ctl2 ) ) )
    ( _qc_new_peer_cid . c 0 0 0 ( id 999 ) )
    ( nurl_print `an old number:` ) ( nurl_println ( string_data ( retired . c ctl2 ) ) )
    ( yes `the same again` == 0 ( _qc_new_peer_cid . c 0 2 1 ( id 102 ) ) )
    ( nurl_print `held: ` ) ( nurl_println_int ( vec_len [QcPeerCid] . c peer_cids ) )
    ( yes `another id for number 2 fails` == 1 ( _qc_new_peer_cid . c 0 2 1 ( id 103 ) ) )

    : QuicConn two ( fresh )
    : ~ * QuicConnImpl d ( _quic_conn_ptr two )
    : ~ i n 1
    ~ & < n 100 == 0 ( _qc_new_peer_cid . d 0 n 0 ( id n ) ) { = n + n 1 }
    ( yes `one more than our limit fails` == n ( quic_tp_active_connection_id_limit . d local_tp ) )

    // Every frame acknowledged (the queue emptied): two are left.
    : QuicConn three ( fresh )
    : ~ * QuicConnImpl e ( _quic_conn_ptr three )
    = n 1
    ~ & <= n 100000 == 0 ( _qc_new_peer_cid . e 0 n - n 1 ( id n ) ) {
        ( vec_clear [u] . e ctl2 )
        = n + n 1
    }
    ( nurl_print `rotations: ` ) ( nurl_println_int - n 1 )
    ( nurl_print `held: ` ) ( nurl_println_int ( vec_len [QcPeerCid] . e peer_cids ) )
    ( yes `sends to the last but one` ( bytes_eq . e dcid ( id 99999 ) ) )

    // None acknowledged.
    : QuicConn four ( fresh )
    : ~ * QuicConnImpl f ( _quic_conn_ptr four )
    = n 1
    ~ & <= n 100000 == 0 ( _qc_new_peer_cid . f 0 n n ( id n ) ) { = n + n 1 }
    ( yes `the queue has a limit` & < n 100000 < ( vec_len [u] . f ctl2 ) + 64 QC_MAX_CONTROL )
    ^ 0
}
