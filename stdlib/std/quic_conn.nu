// stdlib/std/quic_conn.nu — one QUIC v1 connection, either role
// (RFC 9000 / 9001 / 9002). Sans-IO: datagrams in with a clock,
// datagrams out, timers as absolute deadlines; the listener
// (`std/quic_server.nu`) or the client pump (`std/quic_client.nu`) owns
// the socket, the loop and the clock, and the application (HTTP/3 in
// `ext/http3_conn.nu` / `ext/http3_client.nu`) talks to streams.
//
//   ( quic_conn_new_server scid odcid peer creds alpn_prefs tp now ) → QuicConn
//   ( quic_conn_new_server_retried scid dcid odcid peer creds alpn_prefs tp now ) → QuicConn
//                                                                   after a Retry whose token was good: `dcid` is
//                                                                   the Retry's SCID, `odcid` the DCID before it
//   ( quic_conn_new_client peer server_name alpn tp verify now )     → QuicConn   the ClientHello is queued;
//                                                                                  `alpn` = "h3" (preference list);
//                                                                                  verify = 1 checks the certificate chain
//                                                                                  + hostname (std/tls_verify.nu)
//   ( quic_conn_set_cid_lead c lead )                    → v        IDs it issues from now on start with `lead`
//   ( quic_conn_free c )                                 → v        early release (optional: the last
//                                                                   owner of a QuicConn releases it)
//   ( quic_conn_recv c dgram from now )                  → v        one UDP datagram (coalesced packets)
//   ( quic_conn_send c now )                             → ( Vec u ) OWNED next datagram, empty when nothing to send
//   ( quic_conn_on_timeout c now )                       → v
//   ( quic_conn_next_timeout c )                         → i        absolute ms, 0 = none
//   ( quic_conn_state c )                                → i        0 handshaking · 1 established · 2 closing · 3 draining · 4 closed
//   ( quic_conn_close c app code reason )                → v        start closing (app = 1 for an application error)
//   ( quic_conn_alpn c ) · ( quic_conn_peer c ) · ( quic_conn_cids c )  BORROWED
//   ( quic_conn_retired_cids c )                         → ( Vec u ) BORROWED ids the peer retired, until
//                                                                   ( quic_conn_clear_retired_cids c )
//
// Streams (ids per RFC 9000 §2.1; the server's own streams are odd):
//
//   ( quic_conn_take_readable c )                        → ( Vec i ) OWNED stream ids with new data / FIN / RESET
//   ( quic_conn_stream_recv c id max )                   → ( Vec u ) OWNED bytes (empty when none)
//   ( quic_conn_stream_fin c id )                        → b        FIN reached and all data read
//   ( quic_conn_stream_reset_err c id )                  → i        RESET_STREAM error code, -1 none
//   ( quic_conn_open_uni c )                             → i        a new locally-initiated unidirectional stream, -1 at the peer's limit
//   ( quic_conn_open_bidi c )                            → i        a new locally-initiated bidirectional stream, -1 at the peer's limit
//   ( quic_conn_is_client c ) · ( quic_conn_is_pq c ) · ( quic_conn_confirmed c )
//   ( quic_conn_close_code c ) · ( quic_conn_close_is_app c ) · ( quic_conn_closed_by_peer c ) · ( quic_conn_close_reason c )
//   ( quic_conn_new_token c )                            → ( Vec u ) BORROWED: the server's NEW_TOKEN for a later connection (client)
//   ( quic_conn_stream_send c id data fin )              → i        bytes accepted (buffered), -1 no such / closed stream
//   ( quic_conn_stream_reset c id err ) · ( quic_conn_stream_stop_sending c id err )
//   ( quic_conn_stream_stop_err c id )                   → i        STOP_SENDING error code from the peer, -1 none
//   ( quic_conn_stream_done c id )                       → v        the application is finished with the stream
//
// Deliberately absent (documented in temp.md / NETWORKING.md): 0-RTT,
// NEW_TOKEN frames from the server (it validates addresses by Retry,
// std/quic_server.nu; the client sends NEW_TOKEN tokens back),
// preferred_address, stateless reset emission, ECN marking, path
// migration beyond following a validated peer address, and 1-RTT
// packets that arrive before the peer's Finished (dropped; the peer's
// PTO retransmits them).

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/quic_varint.nu`
$ `stdlib/std/quic_packet.nu`
$ `stdlib/std/quic_frame.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/quic_rxbuf.nu`
$ `stdlib/std/quic_tls.nu`
$ `stdlib/std/quic_recovery.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/thread.nu`

// ── error codes (RFC 9000 §20.1) ─────────────────────────────────
@ quic_err_no_error → i { ^ 0 }

@ quic_err_internal → i { ^ 1 }

@ quic_err_flow_control → i { ^ 3 }

@ quic_err_stream_limit → i { ^ 4 }

@ quic_err_stream_state → i { ^ 5 }

@ quic_err_final_size → i { ^ 6 }

@ quic_err_frame_encoding → i { ^ 7 }

@ quic_err_transport_parameter → i { ^ 8 }

@ quic_err_connection_id_limit → i { ^ 9 }

@ quic_err_application → i { ^ 12 }

// Server credentials: the certificates connections are shown —
// std/tls_server.nu TlsSites: sets chosen by the client's name (SNI),
// each an identity with its key prepared once (TlsIdent) and an optional
// ML-DSA twin served to clients whose signature_algorithms list it
// (`quic_creds_set_pq`, the tls_accept_ident_dual inputs). A QuicCreds
// is shared by every connection of a listener, on every worker, and by
// whoever renews its certificates: every copy is the same credentials,
// and the last owner releases them. Each handshake takes a count on the
// sites it begins with, so quic_creds_set_sites (a renewal, a host
// added) changes what the next connection gets and never one under way.
// The sites are a Locked's value (std/thread.nu), so the handle is Sync
// by its fields, and a change from any thread is one under the lock.
// quic_creds_free is an early release (optional). `ok`: F for the empty
// credentials http3_creds_load gives when its files do not load.
: QuicCreds { ( Locked ( Arc TlsSites ) ) sites b ok }

@ QuicCreds_share QuicCreds h → QuicCreds { ^ @ QuicCreds { ( Locked_share [( Arc TlsSites )] . h sites ) . h ok } }

@ quic_creds_ident ( Arc TlsIdent ) id → QuicCreds {
    ^ ( quic_creds_sites ( arc_new [TlsSites] ( tls_sites_new ( tls_cert_set id @ ?( Arc TlsIdent ) { F } ) F ) ) )
}

// Credentials serving `sites` (a count on them).
@ quic_creds_sites ( Arc TlsSites ) sites → QuicCreds {
    ^ @ QuicCreds { ( locked_new [( Arc TlsSites )] ( arc_clone [TlsSites] sites ) ) T }
}

// Credentials that serve nothing (`ok` F): what a load that failed gives.
@ quic_creds_none → QuicCreds {
    : TlsSites none @ TlsSites { ( vec_new [TlsCertSet] ) ( vec_new [TlsSiteName] ) T }
    ^ @ QuicCreds { ( locked_new [( Arc TlsSites )] ( arc_new [TlsSites] none ) ) F }
}

// Do the credentials serve anything? (F: quic_creds_none.)
@ quic_creds_ok QuicCreds k → b { ^ . k ok }

// Serve `sites` from the next connection on; those under way keep what
// they began with.
@ quic_creds_set_sites QuicCreds k__h ( Arc TlsSites ) sites → v {
    ( locked_set [( Arc TlsSites )] . k__h sites ( arc_clone [TlsSites] sites ) )
}

// The sites served now (a count on them).
@ quic_creds_get_sites QuicCreds k__h → ( Arc TlsSites ) {
    ^ ( locked_get [( Arc TlsSites )] . k__h sites )
}

// The same from the inputs `tls_accept_dual_alpn` takes: keytype 0 = EC
// P-256 (ec_priv = scalar), 1 = RSA (the plain private exponent), 2 =
// ML-DSA (ec_priv = the FIPS 204 secret key, ml_level its parameter set).
@ quic_creds_new ( Vec u ) cert_chain i keytype ( Vec u ) ec_priv ( Vec u ) rsa_n ( Vec u ) rsa_e ( Vec u ) rsa_d i ml_level → QuicCreds {
    ^ ( quic_creds_ident ( _tls_srv_ident_of cert_chain keytype ec_priv rsa_n rsa_e rsa_d ml_level ) )
}

// Park an ML-DSA identity beside the default classical one.
@ quic_creds_set_pq_ident QuicCreds k__h ( Arc TlsIdent ) pq → v {
    : ( Arc TlsSites ) cur ( quic_creds_get_sites k__h )
    : TlsSites ns ( tls_sites_copy ( arc_get [TlsSites] cur ) )
    : TlsCertSet d ( vec_at [TlsCertSet] . ns sets 0 )
    : TlsCertSet nd ( tls_cert_set . d id @ ?( Arc TlsIdent ) { T ( arc_clone [TlsIdent] pq ) } )
    : b _r ( tls_sites_replace ns 0 nd )
    ( quic_creds_set_sites k__h ( arc_new [TlsSites] ns ) )
}

@ quic_creds_set_pq QuicCreds k__h ( Vec u ) pq_chain i pq_level ( Vec u ) pq_sk → v {
    ( quic_creds_set_pq_ident k__h ( tls_ident_mldsa pq_chain pq_level pq_sk ) )
}

// Let go of `k` now rather than at the end of its owner's scope.
@ quic_creds_free sink QuicCreds k → v {}

// ── streams ──────────────────────────────────────────────────────

: QuicStreamImpl {
    i id
    QuicRxBuf rx
    i rx_window
    i rx_max_data
    i rx_fin_off
    i rx_reset_err
    i rx_done
    i readable
    ( Vec u ) tx_buf
    i tx_off
    i tx_fin
    i tx_fin_sent
    i tx_max_data
    i tx_reset_err
    i tx_reset_sent
    i tx_stop_err
    i tx_done
    i app_done
    // tx_buf's bytes before this were sent: a packet moves it on instead
    // of copying the rest down; the buffer is compacted now and then
    i tx_head
    // the stream's bytes counted as consumed for the connection's flow
    // control: what the application read, and what it never will (a
    // reset's final size, a stream it let go of)
    i rx_credited
}

@ __qc_stream_is_bidi i id → b { ^ == & id 2 0 }

@ _qc_stream_is_server i id → b { ^ == & id 1 1 }

// A stream is a handle on its state in an rcbox (stdlib/core/rcbox.nu),
// kept in the connection's `streams`; its receive buffer and send queue
// go with it.
: QuicStream { ( Shared QuicStreamImpl ) ctl }

@ QuicStream_share QuicStream h → QuicStream { ^ @ QuicStream { ( shared_clone [QuicStreamImpl] . h ctl ) } }

@ QuicStream_drop sink QuicStream h → v {}

@ __QuicStream_ptr QuicStream h → *QuicStreamImpl { ^ ( shared_ptr [QuicStreamImpl] . h ctl ) }

// `local`: this endpoint opened the stream.
@ __qc_stream_new i id i rx_window i tx_max b local → QuicStream {
    // Our own unidirectional stream has no receive side; the peer's
    // unidirectional stream has no send side.
    : b has_rx ! & local ! ( __qc_stream_is_bidi id )
    : b has_tx | local ( __qc_stream_is_bidi id )
    : QuicRxBuf rx ? has_rx ( quic_rxbuf_new rx_window ) @ QuicRxBuf { ( shared_null [QuicRxBufImpl] ) }
    ^ @ QuicStream { ( shared_new [QuicStreamImpl] @ QuicStreamImpl {
            id rx rx_window rx_window -1 -1 ? has_rx 0 1 0
            ( vec_new [u] ) 0 0 0 tx_max -1 0 -1 ? has_tx 0 1 0 0 0 } ) }
}

// ── the connection ───────────────────────────────────────────────

// A connection ID the peer gave us, with its sequence number.
: QcPeerCid { i seq ( Vec u ) cid }

// Control frames of ours that wait for the congestion window, at most: a
// peer that asks for answers and acknowledges none would grow the queue.
: i QC_MAX_CONTROL 65536

: QuicConnImpl {
    i state
    i now
    ( Vec u ) scid
    ( Vec u ) dcid
    ( Vec u ) odcid
    ( Vec u ) peer
    ( Vec u ) cids
    ( Vec u ) retired_cids  // issued ids the peer retired, until the listener unroutes them
    ( Vec u ) rxs  // the packet being opened (__qc_recv_packet), its buffer kept between packets
    QuicFrame rxf  // the frame being handled, parsed into again for the next (its buffers kept)
    ( Vec i ) cid_seqs
    i cid_next_seq
    i cid_extra_issued
    i cid_lead1  // 0, or 1 + the byte every ID this endpoint issues starts with (quic_conn_set_cid_lead)
    i place  // the listener's (_quic_conn_place)
    ( Vec QcPeerCid ) peer_cids  // the IDs of the peer's we may send to; empty until it issues one
    i peer_cid_cur  // the sequence number of the one we send to (`dcid`)
    i peer_cid_retire_prior  // it asked us to retire every one below this
    i validated
    i bytes_recv
    i bytes_sent
    QuicTlsSrv tls
    i tls_state
    QuicKeys k_rx0
    QuicKeys k_tx0
    QuicKeys k_rx1
    QuicKeys k_tx1
    QuicKeys k_rx2
    QuicKeys k_tx2
    QuicKeys k_rx2_prev
    QuicKeys k_rx2_next
    i key_phase
    i key_update_pn
    i keys0_dropped
    i keys1_dropped
    i next_pn0
    i next_pn1
    i next_pn2
    i largest_rx0
    i largest_rx1
    i largest_rx2
    i largest_rx_time2
    ( Vec i ) rx_ranges0
    ( Vec i ) rx_ranges1
    ( Vec i ) rx_ranges2
    i ack_needed0
    i ack_needed1
    i ack_needed2
    i ae_since_ack2
    QuicRecovery rec
    i crypto_sent0
    i crypto_sent1
    i crypto_sent2
    ( Vec u ) crypto_out0
    ( Vec u ) crypto_out1
    ( Vec u ) crypto_out2
    ( Vec u ) retx0
    ( Vec u ) retx1
    ( Vec u ) retx2
    ( Vec u ) ctl2
    QuicTp local_tp
    QuicTp peer_tp
    i max_data_local
    i data_recv
    i data_consumed
    i max_data_peer
    i data_sent
    i max_streams_bidi_local
    i max_streams_uni_local
    i peer_bidi_opened
    i peer_uni_opened
    i peer_bidi_closed
    i peer_uni_closed
    i max_streams_bidi_peer
    i max_streams_uni_peer
    i next_local_bidi
    i next_local_uni
    ( Vec QuicStream ) streams
    ( Vec i ) readable
    i idle_timeout
    i last_activity
    i rx_authed  // Handshake and 1-RTT packets that decrypted: what commits a peer-address move
    i handshake_done_sent
    i confirmed
    i close_code
    i close_app
    i close_frame_type
    ( Vec u ) close_reason
    i close_deadline
    i close_sent
    i close_pkts_since
    i max_udp
    i stream_rx_window
    i alpn_ok
    // ── role ──
    i is_client
    QuicTlsCli tlsc  // the client's TLS machine (`tls` is the server's)
    ( Vec u ) token  // Retry token to put in our Initials (client)
    ( Vec u ) new_token  // the server's NEW_TOKEN, for a later connection (client)
    i retry_seen
    ( Vec u ) retry_scid  // the Retry's SCID, to be echoed in the server's transport parameters
    i dcid_learned  // client: the server's SCID has replaced the DCID we chose
    ( Vec u ) server_name  // client: for certificate verification
    i verify
    i peer_closed  // the close code / reason came from the peer's CONNECTION_CLOSE
    i gc_due  // a stream's side finished after its application let go: look for streams to release
    i app_deadline  // ms: the application wants a turn then (0: none), quic_conn_set_app_deadline
}

// A QuicConn is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same connection (the listener's table, the HTTP/3
// layer on top), and the last owner releases it.
: QuicConn { ( Shared QuicConnImpl ) ctl }

@ QuicConn_share QuicConn h → QuicConn { ^ @ QuicConn { ( shared_clone [QuicConnImpl] . h ctl ) } }

@ QuicConn_drop sink QuicConn h → v {}

@ __QuicConn_ptr QuicConn h → *QuicConnImpl { ^ ( shared_ptr [QuicConnImpl] . h ctl ) }

@ quic_conn_default_idle_ms → i { ^ 30000 }

@ quic_conn_default_stream_window → i { ^ 262144 }

@ quic_conn_default_conn_window → i { ^ 1048576 }

@ quic_conn_default_max_streams_bidi → i { ^ 100 }

@ quic_conn_default_max_streams_uni → i { ^ 3 }

// The state itself, for a test that feeds it frames.
@ _quic_conn_ptr QuicConn h → *QuicConnImpl { ^ ( __QuicConn_ptr h ) }

// The listener's place for this connection in its deadline heap
// (std/quic_server.nu); nothing here reads it.
@ _quic_conn_place QuicConn c__h → i { ^ . ( __QuicConn_ptr c__h ) place }

@ _quic_conn_set_place QuicConn c__h i k → v {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    = . c place k
}

// Every connection ID this endpoint issues from now on starts with
// `lead` (0..255): a listener with a loop per worker names the loop that
// owns the connection in its IDs (quic_server_steer), so a datagram that
// reaches another loop finds its way back.
@ quic_conn_set_cid_lead QuicConn h i lead → v {
    : *QuicConnImpl c ( __QuicConn_ptr h )
    = . c cid_lead1 ? | < lead 0 > lead 255 0 + lead 1
}

// Did this endpoint open stream `id`? (server: odd ids; client: even)
@ __qc_is_local inout QuicConnImpl c i id → b { ^ == & id 1 ? != . c is_client 0 0 1 }

@ __qc_rand i n → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] ? > n 0 n 1 )
    : b _ok ( vec_resize_zeroed [u] v n )
    : i r ( nurl_rand_fill # *u ( vec_data [u] v ) n )
    ? & > n 0 == r 0 { ( nurl_panic `quic: CSPRNG (nurl_rand_fill) failed` ) } {}
    ^ v
}

// Everything both roles share: `tp` is the caller's template (limits);
// the connection IDs, keys and the TLS machine are the role's to add.
@ __qc_new_common ( Vec u ) scid ( Vec u ) peer QuicTp tp i now → QuicConn {
    : ( Shared QuicConnImpl ) c__box ( shared_zero [QuicConnImpl] )
    : *QuicConnImpl c ( shared_ptr [QuicConnImpl] c__box )
    = . c state 0
    = . c now now
    = . c scid ( bytes_slice scid 0 ( vec_len [u] scid ) )
    = . c dcid ( vec_new [u] )
    = . c odcid ( vec_new [u] )
    = . c peer ( bytes_slice peer 0 ( vec_len [u] peer ) )
    = . c cids ( bytes_slice scid 0 ( vec_len [u] scid ) )
    = . c retired_cids ( vec_new [u] )
    = . c rxs ( vec_new [u] )
    = . c rxf ( quic_frame_new )
    = . c cid_seqs ( vec_new [i] )
    ( vec_push [i] . c cid_seqs 0 )
    = . c cid_next_seq 1
    = . c cid_extra_issued 0
    = . c peer_cids ( vec_new [QcPeerCid] )
    = . c peer_cid_cur 0
    = . c peer_cid_retire_prior 0
    = . c validated 0
    = . c bytes_recv 0
    = . c bytes_sent 0
    // our transport parameters
    : QuicTp mine ( quic_tp_new )
    ( quic_tp_set_max_idle_timeout mine ( quic_tp_max_idle_timeout tp ) )
    ( quic_tp_set_max_udp_payload_size mine ( quic_tp_max_udp_payload_size tp ) )
    ( quic_tp_set_initial_max_data mine ( quic_tp_initial_max_data tp ) )
    ( quic_tp_set_initial_max_stream_data_bidi_local mine ( quic_tp_initial_max_stream_data_bidi_local tp ) )
    ( quic_tp_set_initial_max_stream_data_bidi_remote mine ( quic_tp_initial_max_stream_data_bidi_remote tp ) )
    ( quic_tp_set_initial_max_stream_data_uni mine ( quic_tp_initial_max_stream_data_uni tp ) )
    ( quic_tp_set_initial_max_streams_bidi mine ( quic_tp_initial_max_streams_bidi tp ) )
    ( quic_tp_set_initial_max_streams_uni mine ( quic_tp_initial_max_streams_uni tp ) )
    ( quic_tp_set_ack_delay_exponent mine 3 )
    ( quic_tp_set_max_ack_delay mine 25 )
    ( quic_tp_set_disable_active_migration mine 1 )
    ( quic_tp_set_active_connection_id_limit mine 4 )
    ( quic_tp_set_initial_scid mine scid )
    = . c local_tp mine
    = . c tls @ QuicTlsSrv { ( shared_null [QuicTlsSrvImpl] ) }
    = . c tls_state 0
    = . c k_rx0 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_tx0 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_rx1 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_tx1 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_rx2 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_tx2 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_rx2_prev @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_rx2_next @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c key_phase 0
    = . c key_update_pn -1
    = . c keys0_dropped 0
    = . c keys1_dropped 0
    = . c next_pn0 0
    = . c next_pn1 0
    = . c next_pn2 0
    = . c largest_rx0 -1
    = . c largest_rx1 -1
    = . c largest_rx2 -1
    = . c largest_rx_time2 0
    = . c rx_ranges0 ( vec_new [i] )
    = . c rx_ranges1 ( vec_new [i] )
    = . c rx_ranges2 ( vec_new [i] )
    = . c ack_needed0 0
    = . c ack_needed1 0
    = . c ack_needed2 0
    = . c ae_since_ack2 0
    = . c rec ( quic_rec_new 1200 )
    = . c crypto_sent0 0
    = . c crypto_sent1 0
    = . c crypto_sent2 0
    = . c crypto_out0 ( vec_new [u] )
    = . c crypto_out1 ( vec_new [u] )
    = . c crypto_out2 ( vec_new [u] )
    = . c retx0 ( vec_new [u] )
    = . c retx1 ( vec_new [u] )
    = . c retx2 ( vec_new [u] )
    = . c ctl2 ( vec_new [u] )
    = . c peer_tp @ QuicTp { ( shared_null [QuicTpImpl] ) }
    = . c max_data_local ( quic_tp_initial_max_data tp )
    = . c data_recv 0
    = . c data_consumed 0
    = . c max_data_peer 0
    = . c data_sent 0
    = . c max_streams_bidi_local ( quic_tp_initial_max_streams_bidi tp )
    = . c max_streams_uni_local ( quic_tp_initial_max_streams_uni tp )
    = . c peer_bidi_opened 0
    = . c peer_uni_opened 0
    = . c peer_bidi_closed 0
    = . c peer_uni_closed 0
    = . c max_streams_bidi_peer 0
    = . c max_streams_uni_peer 0
    = . c next_local_bidi 1
    = . c next_local_uni 3
    = . c streams ( vec_new [QuicStream] )
    = . c readable ( vec_new [i] )
    = . c idle_timeout ( quic_tp_max_idle_timeout tp )
    = . c last_activity now
    = . c rx_authed 0
    = . c handshake_done_sent 0
    = . c confirmed 0
    = . c close_code -1
    = . c close_app 0
    = . c close_frame_type 0
    = . c close_reason ( vec_new [u] )
    = . c close_deadline 0
    = . c close_sent 0
    = . c close_pkts_since 0
    = . c max_udp 1200
    = . c stream_rx_window ( quic_tp_initial_max_stream_data_bidi_remote tp )
    = . c alpn_ok 0
    = . c is_client 0
    = . c tlsc @ QuicTlsCli { ( shared_null [QuicTlsCliImpl] ) }
    = . c token ( vec_new [u] )
    = . c new_token ( vec_new [u] )
    = . c retry_seen 0
    = . c retry_scid ( vec_new [u] )
    = . c dcid_learned 1
    = . c server_name ( vec_new [u] )
    = . c verify 0
    = . c peer_closed 0
    = . c gc_due 0
    = . c app_deadline 0
    ^ @ QuicConn { c__box }
}

// The transport parameters this server sends: `tp` is the caller's
// template (limits); the connection IDs are filled in here.
@ quic_conn_new_server ( Vec u ) scid ( Vec u ) odcid ( Vec u ) peer QuicCreds creds__h ( Vec u ) alpn_prefs QuicTp tp i now → QuicConn {
    ^ ( __qc_new_server scid odcid odcid F peer creds__h alpn_prefs tp now )
}

// A server connection whose client came back with a Retry's token: its address
// is proved (§8.1.2), and the transport parameters name both IDs (§7.3).
@ quic_conn_new_server_retried ( Vec u ) scid ( Vec u ) dcid ( Vec u ) odcid ( Vec u ) peer QuicCreds creds__h ( Vec u ) alpn_prefs QuicTp tp i now → QuicConn {
    ^ ( __qc_new_server scid dcid odcid T peer creds__h alpn_prefs tp now )
}

// `dcid` keys the Initial packets, `first` is the DCID of the client's first
// one: the same unless a Retry came between.
@ __qc_new_server ( Vec u ) scid ( Vec u ) dcid ( Vec u ) first b retried ( Vec u ) peer QuicCreds creds__h ( Vec u ) alpn_prefs QuicTp tp i now → QuicConn {
    : QuicConn h ( __qc_new_common scid peer tp now )
    : *QuicConnImpl c ( __QuicConn_ptr h )
    ( bytes_extend_bytes . c odcid dcid )
    : QuicTp mine . c local_tp
    ( quic_tp_set_original_dcid mine first )
    ? retried {
        ( quic_tp_set_retry_scid mine dcid )
        = . c validated 1
    } {}
    : ( Vec u ) tok ( __qc_rand 16 )
    ( quic_tp_set_stateless_reset_token mine tok )
    : ( Vec u ) tpb ( quic_tp_encode mine T )
    = . c tls ( quic_tls_srv_new_sites ( quic_creds_get_sites creds__h ) alpn_prefs tpb )
    = . c k_rx0 ( quic_initial_keys dcid T )
    = . c k_tx0 ( quic_initial_keys dcid F )
    ^ h
}

// A client connection to `peer` (a udp_addr): the ClientHello is built
// and queued, so the first `quic_conn_send` is the 1200-byte Initial.
// The DCID we choose (`odcid`, 8 random bytes) keys the Initial packets
// until the server's first Initial tells us its SCID (§7.2); the server
// must echo it back as original_destination_connection_id (§7.3).
@ quic_conn_new_client ( Vec u ) peer s server_name s alpn QuicTp tp i verify i now → QuicConn {
    : ( Vec u ) scid ( __qc_rand 8 )
    : ( Vec u ) dcid ( __qc_rand 8 )
    : QuicConn h ( __qc_new_common scid peer tp now )
    : ~ * QuicConnImpl c ( __QuicConn_ptr h )
    = . c is_client 1
    ( bytes_extend_bytes . c dcid dcid )
    ( bytes_extend_bytes . c odcid dcid )
    = . c dcid_learned 0
    : ( Vec u ) sn ( bytes_from_str server_name )
    ( bytes_extend_bytes . c server_name sn )
    = . c verify verify
    // The client's address needs no validating (§8.1) and the client
    // never sends HANDSHAKE_DONE (§19.20).
    = . c validated 1
    = . c handshake_done_sent 1
    = . c next_local_bidi 0
    = . c next_local_uni 2
    : ( Vec u ) tpb ( quic_tp_encode . c local_tp F )
    = . c tlsc ( quic_tls_cli_new server_name alpn tpb )
    = . c k_tx0 ( quic_initial_keys dcid T )
    = . c k_rx0 ( quic_initial_keys dcid F )
    ( __qc_tls_pump . c 0 )
    ^ h
}

// Let go of `c` now rather than at the end of its owner's scope.
@ quic_conn_free sink QuicConn c → v {}

@ quic_conn_state QuicConn c__h → i {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c state
}

@ quic_conn_alpn QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ? != . c is_client 0 { ^ ( quic_tls_cli_alpn . c tlsc ) } {}
    ^ ( quic_tls_srv_alpn . c tls )
}

@ quic_conn_is_client QuicConn c__h → b {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ != . c is_client 0
}

// T when the key exchange was X25519MLKEM768.
@ quic_conn_is_pq QuicConn c__h → b {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ? != . c is_client 0 { ^ ( quic_tls_cli_is_pq . c tlsc ) } {}
    ^ ( quic_tls_srv_is_pq . c tls )
}

// Has the peer shown that it receives at its address (§8.1)?
@ quic_conn_validated QuicConn c__h → b {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ != . c validated 0
}

// Handshake confirmed (§4.1.2): the server on the client's Finished,
// the client on HANDSHAKE_DONE.
@ quic_conn_confirmed QuicConn c__h → b {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ != . c confirmed 0
}

// The code the connection is closing / closed with (-1 none); with
// `quic_conn_close_is_app` telling an application error from a
// transport one.
@ quic_conn_close_code QuicConn c__h → i {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c close_code
}

@ quic_conn_close_is_app QuicConn c__h → b {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ != . c close_app 0
}

// T when the close was the peer's (its CONNECTION_CLOSE), F when ours.
@ quic_conn_closed_by_peer QuicConn c__h → b {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ != . c peer_closed 0
}

// BORROWED: the reason phrase of the close (ours or the peer's).
@ quic_conn_close_reason QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c close_reason
}

@ quic_conn_new_token QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c new_token
}

@ quic_conn_peer QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c peer
}

@ quic_conn_cids QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c cids
}

// BORROWED: ids this endpoint issued that the peer has since retired
// (8 bytes each) — still in a listener's routing table until it calls
// quic_conn_clear_retired_cids.
@ quic_conn_retired_cids QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c retired_cids
}

@ quic_conn_clear_retired_cids QuicConn c__h → v {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ( vec_clear [u] . c retired_cids )
}

@ quic_conn_scid_len → i { ^ 8 }

@ __qc_ri ( Vec i ) v i k → i {
    ?? ( vec_get [i] v k ) { T x → ^ x F → ^ 0 }
}

@ __qc_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

// ── closing ──────────────────────────────────────────────────────

// Enter the closing state with a transport (`app` = 0) or application
// (`app` = 1) error. The CONNECTION_CLOSE goes out with the next
// `quic_conn_send`; the state lasts 3 PTOs (§10.2).
@ __qc_fail inout QuicConnImpl c i app i code i frame_type → v {
    ? >= . c state 2 { ^ } {}
    = . c state 2
    = . c close_app app
    = . c close_code code
    = . c close_frame_type frame_type
    = . c close_sent 0
    = . c close_pkts_since 0
    = . c close_deadline + . c now * 3 ( quic_rec_pto . c rec )
}

@ quic_conn_close QuicConn c__h i app i code ( Vec u ) reason → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    ( vec_clear [u] . c close_reason )
    ( bytes_extend_bytes . c close_reason reason )
    ( __qc_fail . c 0 app code 0 )
}

// ── streams: lookup / open ───────────────────────────────────────

@ __qc_stream_get inout QuicConnImpl c i id → *QuicStreamImpl {
    : *QuicStream sp ( vec_data [QuicStream] . c streams )
    : i n ( vec_len [QuicStream] . c streams )
    : ~ i k 0
    ~ < k n {
        : *QuicStreamImpl s ( __QuicStream_ptr . sp k )
        ? == . s id id { ^ s } {}
        = k + k 1
    }
    ^ # *QuicStreamImpl 0
}

// The peer's stream `id`: open it (and every lower one of its kind not
// yet seen) unless it is beyond the limit we advertised. Returns the
// stream, or 0 with the connection failed.
@ __qc_peer_stream inout QuicConnImpl c i id → *QuicStreamImpl {
    : *QuicStreamImpl s ( __qc_stream_get c id )
    ? != # i s 0 { ^ s } {}
    : b bidi ( __qc_stream_is_bidi id )
    : i idx >> id 2
    : i limit ? bidi . c max_streams_bidi_local . c max_streams_uni_local
    ? >= idx limit { ( __qc_fail c 0 ( quic_err_stream_limit ) 0 ) ^ # *QuicStreamImpl 0 } {}
    // A stream below one already closed and forgotten: nothing to reopen.
    : i opened ? bidi . c peer_bidi_opened . c peer_uni_opened
    ? < idx opened {
        // it was opened and later released — treat as closed: no state
        ^ # *QuicStreamImpl 0
    } {}
    : i window ? bidi ( quic_tp_initial_max_stream_data_bidi_remote . c local_tp ) ( quic_tp_initial_max_stream_data_uni . c local_tp )
    : i tx_max ? bidi ? != 0 # i . . c peer_tp ctl ( quic_tp_initial_max_stream_data_bidi_local . c peer_tp ) 0 0
    : ~ i i opened
    ~ <= i idx {
        : i nid | << i 2 & id 3
        ( vec_push [QuicStream] . c streams ( __qc_stream_new nid window tx_max F ) )
        = i + i 1
    }
    ? bidi { = . c peer_bidi_opened + idx 1 } { = . c peer_uni_opened + idx 1 }
    ^ ( __qc_stream_get c id )
}

@ __qc_mark_readable inout QuicConnImpl c * QuicStreamImpl s → v {
    ? != . s readable 0 { ^ } {}
    = . s readable 1
    ( vec_push [i] . c readable . s id )
}

// Put ids back in front of the readable queue (the listener peeked).
@ _qc_requeue_readable QuicConn c__h ( Vec i ) ids → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        : *QuicStreamImpl s ( __qc_stream_get . c 0 ( __qc_ri ids k ) )
        ? != # i s 0 { ( __qc_mark_readable . c 0 s ) } {}
        = k + k 1
    }
}

@ quic_conn_odcid QuicConn c__h → ( Vec u ) {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ^ . c odcid
}

@ quic_conn_take_readable QuicConn c__h → ( Vec i ) {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    // The queue moves out (the connection starts an empty one).
    : ( Vec i ) out ( mem_replace [( Vec i )] . c readable ( vec_new [i] ) )
    : ~ i k 0
    ~ < k ( vec_len [i] out ) {
        : *QuicStreamImpl s ( __qc_stream_get . c 0 ( __qc_ri out k ) )
        ? != # i s 0 { = . s readable 0 } {}
        = k + k 1
    }
    ^ out
}

// ── streams: application side ────────────────────────────────────

@ quic_conn_stream_recv QuicConn c__h i id i max → ( Vec u ) {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? | == # i s 0 == 0 # i . . s rx ctl { ^ ( vec_new [u] ) } {}
    ? >= . s rx_reset_err 0 { ^ ( vec_new [u] ) } {}
    : ( Vec u ) out ( quic_rxbuf_read . s rx max )
    : i n ( vec_len [u] out )
    ? > n 0 {
        // stream window: re-advertise when half is used up
        : i consumed ( quic_rxbuf_consumed . s rx )
        ? < - . s rx_max_data consumed / . s rx_window 2 {
            = . s rx_max_data + consumed . s rx_window
            ( quic_rxbuf_set_cap . s rx . s rx_max_data )
            ( quic_push_max_stream_data . c ctl2 id . s rx_max_data )
        } {}
        // the connection window likewise
        ( __qc_credit_to . c 0 s consumed )
    } {}
    ? & >= . s rx_fin_off 0 == ( quic_rxbuf_consumed . s rx ) . s rx_fin_off {
        = . s rx_done 1
        // (a stream its application let go of is released once its
        // late FIN is read, as when a side finishes elsewhere)
        ? != . s app_done 0 { = . c gc_due 1 } {}
    } {}
    ^ out
}

@ quic_conn_stream_fin QuicConn c__h i id → b {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? | == # i s 0 == 0 # i . . s rx ctl { ^ F } {}
    ? < . s rx_fin_off 0 { ^ F } {}
    ^ == ( quic_rxbuf_consumed . s rx ) . s rx_fin_off
}

@ quic_conn_stream_reset_err QuicConn c__h i id → i {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ -1 } {}
    ^ . s rx_reset_err
}

@ quic_conn_stream_stop_err QuicConn c__h i id → i {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ -1 } {}
    ^ . s tx_stop_err
}

@ quic_conn_open_uni QuicConn c__h → i {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    : i idx >> . c next_local_uni 2
    ? >= idx . c max_streams_uni_peer { ^ -1 } {}
    : i id . c next_local_uni
    = . c next_local_uni + id 4
    : i tx_max ? != 0 # i . . c peer_tp ctl ( quic_tp_initial_max_stream_data_uni . c peer_tp ) 0
    ( vec_push [QuicStream] . c streams ( __qc_stream_new id 0 tx_max T ) )
    ^ id
}

// A bidirectional stream of our own. Needs the peer's transport
// parameters (the handshake), like the flow-control limit it obeys.
@ quic_conn_open_bidi QuicConn c__h → i {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ? == 0 # i . . c peer_tp ctl { ^ -1 } {}
    : i idx >> . c next_local_bidi 2
    ? >= idx . c max_streams_bidi_peer { ^ -1 } {}
    : i id . c next_local_bidi
    = . c next_local_bidi + id 4
    ( vec_push [QuicStream] . c streams ( __qc_stream_new id ( quic_tp_initial_max_stream_data_bidi_local . c local_tp ) ( quic_tp_initial_max_stream_data_bidi_remote . c peer_tp ) T ) )
    ^ id
}

// Buffer `data` (and a FIN) for sending. Everything is accepted up to
// 4 MB of unsent bytes per stream; flow control applies at send time.
@ quic_conn_stream_send QuicConn c__h i id ( Vec u ) data b fin → i {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ -1 } {}
    ? | != . s tx_done 0 != . s tx_fin 0 { ^ -1 } {}
    ? >= . s tx_reset_err 0 { ^ -1 } {}
    : i room - 4194304 - ( vec_len [u] . s tx_buf ) . s tx_head
    : i n ( vec_len [u] data )
    : i take ? < n room n room
    ? > take 0 {
        : *u p ( vec_data [u] data )
        ( bytes_extend_raw . s tx_buf # s p take )
    } {}
    ? & fin == take n { = . s tx_fin 1 } {}
    ^ take
}

// The bytes quic_conn_stream_send would take on stream `id` now (-1: no
// such stream, or its sending side is over).
@ quic_conn_stream_room QuicConn c__h i id → i {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ -1 } {}
    ? | | != . s tx_done 0 != . s tx_fin 0 >= . s tx_reset_err 0 { ^ -1 } {}
    ^ - 4194304 - ( vec_len [u] . s tx_buf ) . s tx_head
}

// Has the application let go of stream `id` (quic_conn_stream_done) while
// QUIC still keeps it, for a side not yet finished? F for a stream it
// still has, and for one QUIC does not know.
@ quic_conn_stream_released QuicConn c__h i id → b {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ F } {}
    ^ != . s app_done 0
}

// Has stream `id`'s sending side gone out whole — its last byte and its
// FIN sent, or its reset — or is the stream gone? (Sent, not yet
// acknowledged: QUIC retransmits what is lost.)
@ quic_conn_stream_sent_all QuicConn c__h i id → b {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ T } {}
    ^ != . s tx_done 0
}

// The bytes queued on stream `id` and not sent yet (-1: no such stream).
@ quic_conn_stream_unsent QuicConn c__h i id → i {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ -1 } {}
    ^ - ( vec_len [u] . s tx_buf ) . s tx_head
}

@ quic_conn_stream_reset QuicConn c__h i id i err → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? | == # i s 0 != . s tx_done 0 { ^ } {}
    ? >= . s tx_reset_err 0 { ^ } {}
    = . s tx_reset_err err
    = . s tx_reset_sent 0
    ( vec_clear [u] . s tx_buf )
    = . s tx_head 0
}

@ quic_conn_stream_stop_sending QuicConn c__h i id i err → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? | == # i s 0 == 0 # i . . s rx ctl { ^ } {}
    ? != . s rx_done 0 { ^ } {}
    ( quic_push_stop_sending . c ctl2 id err )
}

// Count stream `s`'s bytes up to `upto` as consumed for the connection's
// flow control (each byte once), and re-advertise the connection window
// when half of it is used up. Bytes no one will read count too — a
// reset stream's up to its final size, and those of a stream its
// application let go of — or they would hold the window shut for good
// (RFC 9000 §4.5).
@ __qc_credit_to inout QuicConnImpl c * QuicStreamImpl s i upto → v {
    ? <= upto . s rx_credited { ^ } {}
    = . c data_consumed + . c data_consumed - upto . s rx_credited
    = . s rx_credited upto
    ? < - . c max_data_local . c data_consumed / ( quic_tp_initial_max_data . c local_tp ) 2 {
        = . c max_data_local + . c data_consumed ( quic_tp_initial_max_data . c local_tp )
        ( quic_push_max_data . c ctl2 . c max_data_local )
    } {}
}

@ quic_conn_stream_done QuicConn c__h i id → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    : *QuicStreamImpl s ( __qc_stream_get . c 0 id )
    ? == # i s 0 { ^ } {}
    = . s app_done 1
    // what came and will not be read now is the connection's again
    ? != 0 # i . . s rx ctl { ( __qc_credit_to . c 0 s ( quic_rxbuf_highest . s rx ) ) } {}
    ( __qc_stream_gc . c 0 )
}

// Release streams both sides are done with; credit the peer's stream
// limit for its streams (MAX_STREAMS keeps `max_streams_*_local` open
// slots ahead of what has been closed).
@ __qc_stream_gc inout QuicConnImpl c → v {
    : ~ i k 0
    ~ < k ( vec_len [QuicStream] . c streams ) {
        : *QuicStreamImpl s ( __QuicStream_ptr . ( vec_data [QuicStream] . c streams ) k )
        : b tx_finished | != . s tx_done 0 | & != . s tx_fin_sent 0 == ( vec_len [u] . s tx_buf ) . s tx_head != . s tx_reset_sent 0
        : b rx_finished | != . s rx_done 0 >= . s rx_reset_err 0
        ? & & != . s app_done 0 tx_finished rx_finished {
            ? ! ( __qc_is_local c . s id ) {
                ? ( __qc_stream_is_bidi . s id ) {
                    = . c peer_bidi_closed + . c peer_bidi_closed 1
                    : i want + . c peer_bidi_closed ( quic_tp_initial_max_streams_bidi . c local_tp )
                    ? > want . c max_streams_bidi_local {
                        = . c max_streams_bidi_local want
                        ( quic_push_max_streams . c ctl2 T want )
                    } {}
                } {
                    = . c peer_uni_closed + . c peer_uni_closed 1
                    : i want + . c peer_uni_closed ( quic_tp_initial_max_streams_uni . c local_tp )
                    ? > want . c max_streams_uni_local {
                        = . c max_streams_uni_local want
                        ( quic_push_max_streams . c ctl2 F want )
                    } {}
                }
            } {}
            // Out of the list, and gone with it.
            : ?QuicStream gone ( vec_remove [QuicStream] . c streams k )
        } { = k + k 1 }
    }
}

// ── receive: packet-number bookkeeping ───────────────────────────

@ __qc_rx_ranges inout QuicConnImpl c i space → ( Vec i ) {
    ? == space 0 { ^ . c rx_ranges0 } {}
    ? == space 1 { ^ . c rx_ranges1 } {}
    ^ . c rx_ranges2
}

@ __qc_largest_rx inout QuicConnImpl c i space → i {
    ? == space 0 { ^ . c largest_rx0 } {}
    ? == space 1 { ^ . c largest_rx1 } {}
    ^ . c largest_rx2
}

// Is `pn` already in the received set?
@ __qc_rx_seen inout QuicConnImpl c i space i pn → b {
    : ( Vec i ) r ( __qc_rx_ranges c space )
    : ~ i k 0
    ~ < k ( vec_len [i] r ) {
        ? & >= pn ( __qc_ri r k ) <= pn ( __qc_ri r + k 1 ) { ^ T } {}
        = k + k 2
    }
    ^ F
}

// Record `pn`; ranges are kept sorted descending [hi, lo] pairs as an
// ACK frame wants them, at most 32 ranges (older ones fall off).
@ __qc_rx_record inout QuicConnImpl c i space i pn → v {
    : ( Vec i ) r ( __qc_rx_ranges c space )
    : ( Vec i ) out ( vec_new [i] )
    : ~ b placed F
    : ~ i lo pn
    : ~ i hi pn
    : ~ i k 0
    ~ < k ( vec_len [i] r ) {
        : i rlo ( __qc_ri r k )
        : i rhi ( __qc_ri r + k 1 )
        ? > rlo + hi 1 {
            ( vec_push [i] out rlo ) ( vec_push [i] out rhi )
        } {
            ? < rhi - lo 1 {
                ? ! placed { ( vec_push [i] out lo ) ( vec_push [i] out hi ) = placed T } {}
                ( vec_push [i] out rlo ) ( vec_push [i] out rhi )
            } {
                ? < rlo lo { = lo rlo } {}
                ? > rhi hi { = hi rhi } {}
            }
        }
        = k + k 2
    }
    ? ! placed { ( vec_push [i] out lo ) ( vec_push [i] out hi ) } {}
    ~ > ( vec_len [i] out ) 64 { : ?i _a ( vec_pop [i] out ) : ?i _b ( vec_pop [i] out ) }
    // (one space's ranges take `out`: the tests exclude each other)
    ? == space 0 { = . c rx_ranges0 out } { ? == space 1 { = . c rx_ranges1 out } { ? == space 2 { = . c rx_ranges2 out } {} } }
    ? > pn ( __qc_largest_rx c space ) {
        ? == space 0 { = . c largest_rx0 pn } {}
        ? == space 1 { = . c largest_rx1 pn } {}
        ? == space 2 { = . c largest_rx2 pn = . c largest_rx_time2 . c now } {}
    } {}
}

// Build an ACK frame for `space` from the received ranges.
@ __qc_push_ack inout QuicConnImpl c i space ( Vec u ) out → v {
    : ( Vec i ) r ( __qc_rx_ranges c space )
    ? == ( vec_len [i] r ) 0 { ^ } {}
    : i largest ( __qc_ri r 1 )
    : i first_lo ( __qc_ri r 0 )
    : ( Vec i ) rest ( vec_new [i] )
    : ~ i prev_lo first_lo
    : ~ i k 2
    ~ < k ( vec_len [i] r ) {
        : i lo ( __qc_ri r k )
        : i hi ( __qc_ri r + k 1 )
        ( vec_push [i] rest - - prev_lo hi 2 )
        ( vec_push [i] rest - hi lo )
        = prev_lo lo
        = k + k 2
    }
    : ~ i delay 0
    ? == space 2 { = delay >> * - . c now . c largest_rx_time2 1000 3 } {}
    ? < delay 0 { = delay 0 } {}
    ( quic_push_ack out largest delay - largest first_lo rest -1 0 0 )
}

// ── receive: keys per space ──────────────────────────────────────

@ __qc_install_handshake_keys inout QuicConnImpl c → v {
    ? != 0 # i . . c k_tx1 ctl { ^ } {}
    ? != . c is_client 0 {
        : i cipher ( quic_tls_cli_cipher . c tlsc )
        = . c k_tx1 ( quic_keys_derive cipher ( quic_tls_cli_c_hs . c tlsc ) )
        = . c k_rx1 ( quic_keys_derive cipher ( quic_tls_cli_s_hs . c tlsc ) )
        ^
    } {}
    : i cipher ( quic_tls_srv_cipher . c tls )
    = . c k_tx1 ( quic_keys_derive cipher ( quic_tls_srv_s_hs . c tls ) )
    = . c k_rx1 ( quic_keys_derive cipher ( quic_tls_srv_c_hs . c tls ) )
    = . c k_tx2 ( quic_keys_derive cipher ( quic_tls_srv_s_ap . c tls ) )
    = . c k_rx2 ( quic_keys_derive cipher ( quic_tls_srv_c_ap . c tls ) )
}

// The client's 1-RTT keys, once the server Finished has verified.
@ __qc_install_app_keys inout QuicConnImpl c → v {
    ? != 0 # i . . c k_tx2 ctl { ^ } {}
    : i cipher ( quic_tls_cli_cipher . c tlsc )
    = . c k_tx2 ( quic_keys_derive cipher ( quic_tls_cli_c_ap . c tlsc ) )
    = . c k_rx2 ( quic_keys_derive cipher ( quic_tls_cli_s_ap . c tlsc ) )
}

// The peer's transport parameters, once the TLS layer has them.
@ __qc_apply_peer_tp inout QuicConnImpl c → v {
    ? != 0 # i . . c peer_tp ctl { ^ } {}
    : QuicTp p ? != . c is_client 0 ( quic_tp_decode ( quic_tls_cli_server_tp . c tlsc ) F ) ( quic_tp_decode ( quic_tls_srv_client_tp . c tls ) T )
    ? == 0 # i . p ctl { ( __qc_fail c 0 ( quic_err_transport_parameter ) 0 ) ^ } {}
    // §7.3: initial_source_connection_id must be the SCID of the peer's
    // first packet — the DCID we send to.
    : ~ b ok ( bytes_eq ( quic_tp_initial_scid p ) . c dcid )
    ? != . c is_client 0 {
        // ... and a server proves it saw our first Initial: the DCID we
        // chose comes back as original_destination_connection_id, and
        // after a Retry that packet's SCID as retry_source_connection_id
        // (a retry_source_connection_id with no Retry is as wrong).
        ? | ! ( quic_tp_has_original_dcid p ) ! ( bytes_eq ( quic_tp_original_dcid p ) . c odcid ) { = ok F } {}
        ? != . c retry_seen 0 {
            ? | ! ( quic_tp_has_retry_scid p ) ! ( bytes_eq ( quic_tp_retry_scid p ) . c retry_scid ) { = ok F } {}
        } { ? ( quic_tp_has_retry_scid p ) { = ok F } {} }
    } {}
    ? ! ok {
        ( __qc_fail c 0 ( quic_err_transport_parameter ) 0 )
        ^
    } {}
    // The parameters move into the connection; read them from there.
    = . c peer_tp p
    = . c max_data_peer ( quic_tp_initial_max_data . c peer_tp )
    = . c max_streams_bidi_peer ( quic_tp_initial_max_streams_bidi . c peer_tp )
    = . c max_streams_uni_peer ( quic_tp_initial_max_streams_uni . c peer_tp )
    ( quic_rec_set_peer . c rec ( quic_tp_max_ack_delay . c peer_tp ) ( quic_tp_ack_delay_exponent . c peer_tp ) )
    : ~ i idle ( quic_tp_max_idle_timeout . c local_tp )
    ? > ( quic_tp_max_idle_timeout . c peer_tp ) 0 { ? | == idle 0 < ( quic_tp_max_idle_timeout . c peer_tp ) idle { = idle ( quic_tp_max_idle_timeout . c peer_tp ) } {} } {}
    = . c idle_timeout idle
    : i mu ? < ( quic_tp_max_udp_payload_size . c peer_tp ) 1350 ( quic_tp_max_udp_payload_size . c peer_tp ) 1350
    = . c max_udp mu
    // streams opened before the parameters arrived (none for a server —
    // client data waits for 1-RTT — but keep the invariant)
    : ~ i k 0
    ~ < k ( vec_len [QuicStream] . c streams ) {
        : *QuicStreamImpl s ( __QuicStream_ptr . ( vec_data [QuicStream] . c streams ) k )
        ? ( __qc_stream_is_bidi . s id ) {
            = . s tx_max_data ? ( __qc_is_local c . s id ) ( quic_tp_initial_max_stream_data_bidi_remote p ) ( quic_tp_initial_max_stream_data_bidi_local p )
        } {}
        = k + k 1
    }
}

// Drain the TLS layer's outputs into the CRYPTO queues and react to
// its state changes.
@ __qc_tls_pump inout QuicConnImpl c → v {
    ? != . c is_client 0 { ( __qc_tls_pump_client c ) ^ } {}
    : ( Vec u ) o0 ( quic_tls_srv_take_out . c tls 0 )
    ( bytes_extend_bytes . c crypto_out0 o0 )
    : ( Vec u ) o1 ( quic_tls_srv_take_out . c tls 1 )
    ( bytes_extend_bytes . c crypto_out1 o1 )
    : ( Vec u ) o2 ( quic_tls_srv_take_out . c tls 2 )
    ( bytes_extend_bytes . c crypto_out2 o2 )
    : i st ( quic_tls_srv_state . c tls )
    ? & >= st 1 == . c tls_state 0 {
        = . c tls_state 1
        ( __qc_install_handshake_keys c )
        ( __qc_apply_peer_tp c )
    } {}
    ? & >= st 2 < . c tls_state 2 {
        = . c tls_state 2
        // Handshake confirmed (§4.1.2): 1-RTT both ways, HANDSHAKE_DONE,
        // Handshake keys dropped (§4.9.2), extra connection IDs issued.
        = . c state 1
        = . c confirmed 1
        ( quic_rec_set_confirmed . c rec )
        ( __qc_drop_keys c 1 )
        ( quic_rec_new_max_datagram . c rec . c max_udp )
        ( __qc_issue_cids c )
    } {}
}

// The client: handshake keys after the ServerHello; 1-RTT keys, the
// server's transport parameters and the certificate check once its
// Finished verified — the handshake is then complete (streams may
// open, 1-RTT data flows both ways) but confirmed only on the server's
// HANDSHAKE_DONE (§4.1.2), which is when the Handshake keys go.
@ __qc_tls_pump_client inout QuicConnImpl c → v {
    : ( Vec u ) o0 ( quic_tls_cli_take_out . c tlsc 0 )
    ( bytes_extend_bytes . c crypto_out0 o0 )
    : ( Vec u ) o1 ( quic_tls_cli_take_out . c tlsc 1 )
    ( bytes_extend_bytes . c crypto_out1 o1 )
    : ( Vec u ) o2 ( quic_tls_cli_take_out . c tlsc 2 )
    ( bytes_extend_bytes . c crypto_out2 o2 )
    : i st ( quic_tls_cli_state . c tlsc )
    ? & >= st 1 == . c tls_state 0 {
        = . c tls_state 1
        ( __qc_install_handshake_keys c )
    } {}
    ? & >= st 2 < . c tls_state 2 {
        = . c tls_state 2
        ? != . c verify 0 {
            : String sn ( string_from_bytes ( vec_data [u] . c server_name ) ( vec_len [u] . c server_name ) )
            : i vrc ( quic_tls_cli_verify . c tlsc ( string_data sn ) )
            ? != vrc 0 { ( __qc_fail c 0 ( quic_err_crypto vrc ) 0 ) ^ } {}
        } {}
        ( __qc_install_app_keys c )
        ( __qc_apply_peer_tp c )
        ? >= . c state 2 { ^ } {}
        = . c state 1
        ( quic_rec_new_max_datagram . c rec . c max_udp )
        ( __qc_issue_cids c )
    } {}
}

@ __qc_drop_keys inout QuicConnImpl c i space → v {
    ? == space 0 {
        ? != . c keys0_dropped 0 { ^ } {}
        = . c keys0_dropped 1
        = . c k_rx0 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
        = . c k_tx0 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
        ( vec_clear [u] . c crypto_out0 ) ( vec_clear [u] . c retx0 )
        ( quic_rec_discard_space . c rec 0 )
        ^
    } {}
    ? != . c keys1_dropped 0 { ^ } {}
    = . c keys1_dropped 1
    = . c k_rx1 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    = . c k_tx1 @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
    ( vec_clear [u] . c crypto_out1 ) ( vec_clear [u] . c retx1 )
    ( quic_rec_discard_space . c rec 1 )
}

// More connection IDs for the peer (§5.1.1), each with a reset token:
// up to two extra, never more than its active_connection_id_limit allows
// (the initial one counts; the default limit of 2 leaves room for one).
@ __qc_issue_cids inout QuicConnImpl c → v {
    : i limit ? != 0 # i . . c peer_tp ctl ( quic_tp_active_connection_id_limit . c peer_tp ) 2
    : ~ i want - limit 1
    ? > want 2 { = want 2 } {}
    ~ < . c cid_extra_issued want {
        : ( Vec u ) cid ( __qc_rand 8 )
        ? > . c cid_lead1 0 { : b _l ( vec_set [u] cid 0 # u - . c cid_lead1 1 ) } {}
        : ( Vec u ) tok ( __qc_rand 16 )
        ( quic_push_new_connection_id . c ctl2 . c cid_next_seq 0 cid tok )
        ( bytes_extend_bytes . c cids cid )
        ( vec_push [i] . c cid_seqs . c cid_next_seq )
        = . c cid_next_seq + . c cid_next_seq 1
        = . c cid_extra_issued + . c cid_extra_issued 1
    }
}

// ── receive: frames ──────────────────────────────────────────────

// Returns 0 to continue, 1 when the connection has failed.
@ __qc_on_stream_frame inout QuicConnImpl c QuicFrame f → i {
    : i id ( quic_frame_a f )
    ? ( __qc_is_local c id ) {
        ? ! ( __qc_stream_is_bidi id ) { ( __qc_fail c 0 ( quic_err_stream_state ) ( quic_frame_type f ) ) ^ 1 } {}
        ? >= id . c next_local_bidi { ( __qc_fail c 0 ( quic_err_stream_state ) ( quic_frame_type f ) ) ^ 1 } {}
    } {}
    : *QuicStreamImpl s ? ( __qc_is_local c id ) ( __qc_stream_get c id ) ( __qc_peer_stream c id )
    ? == # i s 0 { ^ ? >= . c state 2 1 0 } {}
    ? == 0 # i . . s rx ctl { ( __qc_fail c 0 ( quic_err_stream_state ) ( quic_frame_type f ) ) ^ 1 } {}
    : i off ( quic_frame_b f )
    : i len ( quic_frame_c f )
    : i end + off len
    // §4.1 flow control on the stream, then on the connection
    ? > end . s rx_max_data { ( __qc_fail c 0 ( quic_err_flow_control ) ( quic_frame_type f ) ) ^ 1 } {}
    : i prev_high ( quic_rxbuf_highest . s rx )
    ? > end prev_high {
        : i grow - end prev_high
        ? > + . c data_recv grow . c max_data_local { ( __qc_fail c 0 ( quic_err_flow_control ) ( quic_frame_type f ) ) ^ 1 } {}
        = . c data_recv + . c data_recv grow
    } {}
    // final size consistency (§4.5)
    ? != ( quic_frame_d f ) 0 {
        ? & >= . s rx_fin_off 0 != . s rx_fin_off end { ( __qc_fail c 0 ( quic_err_final_size ) ( quic_frame_type f ) ) ^ 1 } {}
        ? < end prev_high { ( __qc_fail c 0 ( quic_err_final_size ) ( quic_frame_type f ) ) ^ 1 } {}
        = . s rx_fin_off end
    } {
        ? & >= . s rx_fin_off 0 > end . s rx_fin_off { ( __qc_fail c 0 ( quic_err_final_size ) ( quic_frame_type f ) ) ^ 1 } {}
    }
    ? ! ( quic_rxbuf_add . s rx off ( quic_frame_bytes f ) ) { ( __qc_fail c 0 ( quic_err_flow_control ) ( quic_frame_type f ) ) ^ 1 } {}
    // (a stream its application let go of reads nothing more)
    ? != . s app_done 0 { ( __qc_credit_to c s ( quic_rxbuf_highest . s rx ) ) } {}
    ? | > ( quic_rxbuf_avail . s rx ) 0 != ( quic_frame_d f ) 0 { ( __qc_mark_readable c s ) } {}
    ^ 0
}

// NEW_CONNECTION_ID (§19.15, §5.1). The peer's IDs we hold are the ones it
// has not asked us to retire, so there are never more than our
// active_connection_id_limit of them; the ID it began with is number 0.
@ _qc_new_peer_cid inout QuicConnImpl c i seq i rpt ( Vec u ) cid → i {
    // the peer chose a zero-length connection id: it may not then send us more
    ? == ( vec_len [u] . c dcid ) 0 { ( __qc_fail c 0 ( quic_err_protocol_violation ) 24 ) ^ 1 } {}
    ? > rpt seq { ( __qc_fail c 0 ( quic_err_frame_encoding ) 24 ) ^ 1 } {}
    ? > ( vec_len [u] . c ctl2 ) QC_MAX_CONTROL { ( __qc_fail c 0 ( quic_err_connection_id_limit ) 24 ) ^ 1 } {}
    ? == 0 ( vec_len [QcPeerCid] . c peer_cids ) {
        ( vec_push [QcPeerCid] . c peer_cids @ QcPeerCid { 0 ( bytes_slice . c dcid 0 ( vec_len [u] . c dcid ) ) } )
    } {}
    // one it has asked us to retire already: retired as it comes
    ? < seq . c peer_cid_retire_prior { ( quic_push_retire_connection_id . c ctl2 seq ) ^ 0 } {}
    // a number we know repeats the same id
    : ~ b known F
    : ~ b clash F
    ~ p . c peer_cids { ? == . p seq seq { = known T = clash ! ( bytes_eq . p cid cid ) } {} }
    ? clash { ( __qc_fail c 0 ( quic_err_protocol_violation ) 24 ) ^ 1 } {}
    ? ! known { ( vec_push [QcPeerCid] . c peer_cids @ QcPeerCid { seq ( bytes_slice cid 0 ( vec_len [u] cid ) ) } ) } {}
    ? > rpt . c peer_cid_retire_prior {
        = . c peer_cid_retire_prior rpt
        : ~ i k 0
        ~ < k ( vec_len [QcPeerCid] . c peer_cids ) {
            : i s . ( vec_at [QcPeerCid] . c peer_cids k ) seq
            ? < s rpt {
                ( quic_push_retire_connection_id . c ctl2 s )
                : ?QcPeerCid _gone ( vec_remove [QcPeerCid] . c peer_cids k )
            } { = k + k 1 }
        }
        // the one we send to is retired: on to the next
        ? < . c peer_cid_cur rpt {
            : ~ i lo -1
            ~ p . c peer_cids { ? | < lo 0 < . p seq lo { = lo . p seq } {} }
            ~ p . c peer_cids {
                ? == . p seq lo {
                    ( vec_clear [u] . c dcid )
                    ( bytes_extend_bytes . c dcid . p cid )
                } {}
            }
            = . c peer_cid_cur lo
        } {}
    } {}
    ? > ( vec_len [QcPeerCid] . c peer_cids ) ( quic_tp_active_connection_id_limit . c local_tp ) { ( __qc_fail c 0 ( quic_err_connection_id_limit ) 24 ) ^ 1 } {}
    ^ 0
}

@ __qc_on_frame inout QuicConnImpl c i space QuicFrame f → i {
    : i ft ( quic_frame_type f )
    ? | == ft 0 == ft 1 { ^ 0 } {}
    ? | == ft 2 == ft 3 {
        ? < ( quic_rec_on_ack . c rec space f . c now ) 0 { ( __qc_fail c 0 10 ft ) ^ 1 } {}
        : ( Vec u ) lost ( quic_rec_take_lost . c rec space )
        ? == space 0 { ( bytes_extend_bytes . c retx0 lost ) } {}
        ? == space 1 { ( bytes_extend_bytes . c retx1 lost ) } {}
        ? == space 2 { ( bytes_extend_bytes . c retx2 lost ) } {}
        ^ 0
    } {}
    ? == ft 6 {
        : i rc ? != . c is_client 0 ( quic_tls_cli_crypto . c tlsc space ( quic_frame_a f ) ( quic_frame_bytes f ) ) ( quic_tls_srv_crypto . c tls space ( quic_frame_a f ) ( quic_frame_bytes f ) )
        ? != rc 0 { ( __qc_fail c 0 rc ft ) ^ 1 } {}
        ( __qc_tls_pump c )
        ^ ? >= . c state 2 1 0
    } {}
    ? == ft 7 {
        // NEW_TOKEN: a server may not receive one (§19.7); a client keeps
        // the newest for a later connection to this server.
        ? == . c is_client 0 { ( __qc_fail c 0 10 ft ) ^ 1 } {}
        ? == ( vec_len [u] ( quic_frame_bytes f ) ) 0 { ( __qc_fail c 0 ( quic_err_frame_encoding ) ft ) ^ 1 } {}
        ( vec_clear [u] . c new_token )
        ( bytes_extend_bytes . c new_token ( quic_frame_bytes f ) )
        ^ 0
    } {}
    ? ( quic_frame_is_stream ft ) { ^ ( __qc_on_stream_frame c f ) } {}
    ? == ft 4 {
        : i id ( quic_frame_a f )
        ? & ( __qc_is_local c id ) ! ( __qc_stream_is_bidi id ) { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        ? & ( __qc_is_local c id ) >= id . c next_local_bidi { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        : *QuicStreamImpl s ? ( __qc_is_local c id ) ( __qc_stream_get c id ) ( __qc_peer_stream c id )
        ? == # i s 0 { ^ ? >= . c state 2 1 0 } {}
        ? == 0 # i . . s rx ctl { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        : i final ( quic_frame_c f )
        ? & >= . s rx_fin_off 0 != . s rx_fin_off final { ( __qc_fail c 0 ( quic_err_final_size ) ft ) ^ 1 } {}
        ? < final ( quic_rxbuf_highest . s rx ) { ( __qc_fail c 0 ( quic_err_final_size ) ft ) ^ 1 } {}
        ? > final . s rx_max_data { ( __qc_fail c 0 ( quic_err_flow_control ) ft ) ^ 1 } {}
        : i grow - final ( quic_rxbuf_highest . s rx )
        ? > + . c data_recv grow . c max_data_local { ( __qc_fail c 0 ( quic_err_flow_control ) ft ) ^ 1 } {}
        = . c data_recv + . c data_recv grow
        = . s rx_fin_off final
        ? < . s rx_reset_err 0 { = . s rx_reset_err ( quic_frame_b f ) } {}
        // a reset stream's bytes, up to its final size, are never read
        ( __qc_credit_to c s final )
        ? != . s app_done 0 { = . c gc_due 1 } {}
        ( __qc_mark_readable c s )
        ^ 0
    } {}
    ? == ft 5 {
        : i id ( quic_frame_a f )
        // receive-only for us: the peer's unidirectional streams
        ? & ! ( __qc_is_local c id ) ! ( __qc_stream_is_bidi id ) { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        ? & ( __qc_is_local c id ) >= id ? ( __qc_stream_is_bidi id ) . c next_local_bidi . c next_local_uni { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        : *QuicStreamImpl s ? ( __qc_is_local c id ) ( __qc_stream_get c id ) ( __qc_peer_stream c id )
        ? == # i s 0 { ^ ? >= . c state 2 1 0 } {}
        ? < . s tx_stop_err 0 {
            = . s tx_stop_err ( quic_frame_b f )
            ? < . s tx_reset_err 0 { = . s tx_reset_err ( quic_frame_b f ) = . s tx_reset_sent 0 ( vec_clear [u] . s tx_buf ) = . s tx_head 0 } {}
            ( __qc_mark_readable c s )
        } {}
        ^ 0
    } {}
    ? == ft 16 { ? > ( quic_frame_a f ) . c max_data_peer { = . c max_data_peer ( quic_frame_a f ) } {} ^ 0 } {}
    ? == ft 17 {
        : i id ( quic_frame_a f )
        ? & ! ( __qc_is_local c id ) ! ( __qc_stream_is_bidi id ) { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        ? & ( __qc_is_local c id ) >= id ? ( __qc_stream_is_bidi id ) . c next_local_bidi . c next_local_uni { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        : *QuicStreamImpl s ? ( __qc_is_local c id ) ( __qc_stream_get c id ) ( __qc_peer_stream c id )
        ? == # i s 0 { ^ ? >= . c state 2 1 0 } {}
        ? > ( quic_frame_b f ) . s tx_max_data { = . s tx_max_data ( quic_frame_b f ) } {}
        ^ 0
    } {}
    ? | == ft 18 == ft 19 {
        ? > ( quic_frame_a f ) 1152921504606846976 { ( __qc_fail c 0 ( quic_err_frame_encoding ) ft ) ^ 1 } {}
        ? == ft 18 { ? > ( quic_frame_a f ) . c max_streams_bidi_peer { = . c max_streams_bidi_peer ( quic_frame_a f ) } {} }
        { ? > ( quic_frame_a f ) . c max_streams_uni_peer { = . c max_streams_uni_peer ( quic_frame_a f ) } {} }
        ^ 0
    } {}
    ? == ft 20 { ^ 0 } {}
    ? == ft 21 {
        : i id ( quic_frame_a f )
        ? & ! ( __qc_is_local c id ) ! ( __qc_stream_is_bidi id ) { ( __qc_fail c 0 ( quic_err_stream_state ) ft ) ^ 1 } {}
        ^ 0
    } {}
    ? | == ft 22 == ft 23 {
        ? > ( quic_frame_a f ) 1152921504606846976 { ( __qc_fail c 0 ( quic_err_frame_encoding ) ft ) ^ 1 } {}
        ^ 0
    } {}
    ? == ft 24 {
        ^ ( _qc_new_peer_cid c ( quic_frame_a f ) ( quic_frame_b f ) ( bytes_slice ( quic_frame_bytes f ) 0 ( quic_frame_c f ) ) )
    } {}
    ? == ft 25 {
        : i seq ( quic_frame_a f )
        ? >= seq . c cid_next_seq { ( __qc_fail c 0 10 ft ) ^ 1 } {}
        // retiring the id this very packet arrived on is a violation
        : ~ i k 0
        ~ < k ( vec_len [i] . c cid_seqs ) {
            ? == ( __qc_ri . c cid_seqs k ) seq {
                : ( Vec u ) that ( bytes_slice . c cids * k 8 + * k 8 8 )
                ? ( bytes_eq that . c scid ) { ( __qc_fail c 0 10 ft ) ^ 1 } {}
                ( bytes_extend_bytes . c retired_cids that )
                : ?i _r ( vec_remove [i] . c cid_seqs k )
                : ( Vec u ) rest ( bytes_slice . c cids + * k 8 8 ( vec_len [u] . c cids ) )
                : b _t ( vec_set_len [u] . c cids * k 8 )
                ( bytes_extend_bytes . c cids rest )
                = . c cid_extra_issued - . c cid_extra_issued 1
                ( __qc_issue_cids c )
                ^ 0
            } {}
            = k + k 1
        }
        ^ 0
    } {}
    // (a challenge the queue has no room for goes unanswered, as a lost one)
    ? == ft 26 { ? < ( vec_len [u] . c ctl2 ) QC_MAX_CONTROL { ( quic_push_path_response . c ctl2 ( quic_frame_bytes f ) ) } {} ^ 0 } {}
    ? == ft 27 { ^ 0 } {}
    ? | == ft 28 == ft 29 {
        // the peer is closing: drain (§10.2.2); its code and reason are
        // kept for the application (quic_conn_close_code / _reason)
        ? < . c state 3 {
            = . c state 3
            = . c close_deadline + . c now * 3 ( quic_rec_pto . c rec )
            = . c close_code ( quic_frame_a f )
            = . c close_app ? == ft 29 1 0
            = . c close_frame_type ? == ft 28 ( quic_frame_b f ) 0
            = . c peer_closed 1
            ( vec_clear [u] . c close_reason )
            ( bytes_extend_bytes . c close_reason ( quic_frame_bytes f ) )
        } {}
        ^ 1
    } {}
    ? == ft 30 {
        // HANDSHAKE_DONE: only a server sends it (§19.20); for the client
        // it confirms the handshake — Handshake keys go (§4.9.2).
        ? == . c is_client 0 { ( __qc_fail c 0 10 ft ) ^ 1 } {}
        ? == . c confirmed 0 {
            = . c confirmed 1
            ( quic_rec_set_confirmed . c rec )
            ( __qc_drop_keys c 1 )
        } {}
        ^ 0
    } {}
    ( __qc_fail c 0 ( quic_err_frame_encoding ) ft )
    ^ 1
}

// ── receive: packets ─────────────────────────────────────────────

@ __qc_rx_keys inout QuicConnImpl c i space → QuicKeys {
    ? == space 0 { ^ . c k_rx0 } {}
    ? == space 1 { ^ . c k_rx1 } {}
    ^ . c k_rx2
}

// Does this packet's DCID name us? Initial packets may still carry the
// client's original DCID (it learns ours from the ServerHello packet).
@ __qc_is_ours inout QuicConnImpl c ( Vec u ) pkt QuicHdr h → b {
    : i dl . h dcid_len
    : ( Vec u ) d ( quic_hdr_dcid h pkt )
    ? & == . h ptype 0 ( bytes_eq d . c odcid ) { ^ T } {}
    ? != dl 8 { ^ F } {}
    : ~ i k 0
    : ~ b ok F
    ~ & ! ok < + k 8 + ( vec_len [u] . c cids ) 1 {
        : ( Vec u ) cid ( bytes_slice . c cids k + k 8 )
        ? ( bytes_eq cid d ) { = ok T } {}
        = k + k 8
    }
    ^ ok
}

// Version Negotiation (§6.2), client only, and only before any packet
// of the server's has been processed (a Retry counts): if version 1 is listed the packet is
// a fake and ignored; otherwise there is no version in common and the
// attempt is abandoned — the connection closes with no packet sent.
@ __qc_on_vn inout QuicConnImpl c ( Vec u ) dgram QuicHdr h → v {
    ? | | | == . c is_client 0 >= . c largest_rx0 0 != . c tls_state 0 != . c retry_seen 0 { ^ } {}
    : ~ i p . h pn_off
    : ~ b has1 F
    ~ < + p 4 + . h end 1 {
        : i v | | | << ( __qc_bget dgram p ) 24 << ( __qc_bget dgram + p 1 ) 16 << ( __qc_bget dgram + p 2 ) 8 ( __qc_bget dgram + p 3 )
        ? == v 1 { = has1 T } {}
        = p + p 4
    }
    ? has1 { ^ } {}
    = . c state 4
    = . c close_code ( quic_err_no_error )
}

// Retry (§17.2.5), client only, once, and only before any packet of the
// server's has been read: check the integrity tag against the DCID we
// chose, then start the Initial exchange again — the Retry's SCID is the
// new DCID (new Initial keys), its token rides in every Initial, the
// ClientHello goes again, and packet numbers continue (§17.2.5.3). A
// Retry that fails its tag or repeats our own DCID is discarded.
@ __qc_on_retry inout QuicConnImpl c ( Vec u ) dgram i off QuicHdr h → v {
    ? | | | == . c is_client 0 != . c retry_seen 0 >= . c largest_rx0 0 != . c tls_state 0 { ^ } {}
    : i n . h end
    ? < - n off 16 { ^ } {}
    : ( Vec u ) body ( bytes_slice dgram off - n 16 )
    : ( Vec u ) tag ( bytes_slice dgram - n 16 n )
    : ( Vec u ) want ( quic_retry_tag . c odcid body )
    : b ok ( bytes_eq tag want )
    ? ! ok { ^ } {}
    : ( Vec u ) rscid ( quic_hdr_scid h dgram )
    ? | == ( vec_len [u] rscid ) 0 ( bytes_eq rscid . c dcid ) { ^ } {}
    = . c retry_seen 1
    ( vec_clear [u] . c retry_scid ) ( bytes_extend_bytes . c retry_scid rscid )
    ( vec_clear [u] . c dcid ) ( bytes_extend_bytes . c dcid rscid )
    : ( Vec u ) tok ( quic_hdr_token h dgram )
    ( vec_clear [u] . c token ) ( bytes_extend_bytes . c token tok )
    = . c k_tx0 ( quic_initial_keys rscid T )
    = . c k_rx0 ( quic_initial_keys rscid F )
    // the Initial we sent is gone as far as the server is concerned
    ( quic_rec_discard_space . c rec 0 )
    ( vec_clear [u] . c retx0 )
    ( vec_clear [u] . c crypto_out0 )
    ( bytes_extend_bytes . c crypto_out0 ( quic_tls_cli_client_hello . c tlsc ) )
    = . c crypto_sent0 0
    = . c ack_needed0 0
}

// One packet out of a datagram. Returns the offset after it, or -1 to
// stop processing the datagram.
// `pkt[at, …)` = `dgram[from, end)` again (a failed open zeroes what it
// tried).
@ __qc_refill ( Vec u ) pkt ( Vec u ) dgram i from i end i at → v {
    : b _l ( vec_set_len [u] pkt at )
    ( bytes_extend_slice pkt ( slice_window [u] ( slice_from_vec [u] dgram ) from - end from ) )
}

@ __qc_recv_packet inout QuicConnImpl c ( Vec u ) dgram i off → i {
    : QuicHdr h ( quic_hdr_parse dgram off 8 )
    ? < . h ptype 0 { ^ -1 } {}
    : i ptype . h ptype
    : i end . h end
    ? == ptype 5 { ( __qc_on_vn c dgram h ) ^ -1 } {}
    ? & != ptype 4 != . h version 1 { ^ -1 } {}
    ? ! ( __qc_is_ours c dgram h ) { ^ end } {}
    // a Retry is never coalesced with anything else (§17.2.5.1)
    ? == ptype 3 { ( __qc_on_retry c dgram off h ) ^ -1 } {}
    ? == ptype 1 { ^ end } {}
    : i space ? == ptype 0 0 ? == ptype 2 1 2
    // 1-RTT before the client's Finished: dropped (see the header).
    ? & == space 2 < . c tls_state 2 { ^ end } {}
    : QuicKeys keys ( __qc_rx_keys c space )
    ? == 0 # i . keys ctl { ^ end } {}
    // The packet is opened where it lies, in the connection's own
    // buffer (taken out for the packet and given back after it): a copy of
    // its bytes, no allocation once the buffer has grown.
    : ( Vec u ) pkt ( mem_replace [( Vec u )] . c rxs ( vec_new [u] ) )
    ( vec_clear [u] pkt )
    ( bytes_extend_slice pkt ( slice_window [u] ( slice_from_vec [u] dgram ) off - end off ) )
    : i r ( __qc_open_packet c dgram h off end space keys pkt )
    = . c rxs pkt
    ^ r
}

// The packet `dgram[off, end)`, copied into `pkt`: its protection off,
// then what it carries. What __qc_recv_packet returns.
@ __qc_open_packet inout QuicConnImpl c ( Vec u ) dgram QuicHdr h i off i end i space QuicKeys keys ( Vec u ) pkt → i {
    : i ptype . h ptype
    : i plen - end off
    : i pn_off - . h pn_off off
    : i pn_len ( quic_hp_remove_in keys pkt 0 pn_off plen )
    ? < pn_len 0 { ^ end } {}
    : i b0 ( __qc_bget pkt 0 )
    : i pn ( quic_pn_decode ( quic_pn_read pkt pn_off pn_len ) pn_len ( __qc_largest_rx c space ) )
    : i hl + pn_off pn_len
    : ~ b opened F
    : ~ b phase_flip F
    ? == space 2 {
        : i phase ? != & b0 4 0 1 0
        ? == phase . c key_phase {
            = opened ( quic_open_in keys pn pkt 0 hl plen )
            // an old-phase packet after an update (the failed open zeroed
            // the body: its ciphertext again)
            ? & ! opened != 0 # i . . c k_rx2_prev ctl {
                ( __qc_refill pkt dgram + off hl end hl )
                = opened ( quic_open_in . c k_rx2_prev pn pkt 0 hl plen )
            } {}
        } {
            ? == 0 # i . . c k_rx2_next ctl { = . c k_rx2_next ( quic_keys_update . c k_rx2 ) } {}
            = opened ( quic_open_in . c k_rx2_next pn pkt 0 hl plen )
            = phase_flip opened
        }
    } {
        = opened ( quic_open_in keys pn pkt 0 hl plen )
    }
    // the plaintext alone: header and tag off
    ? opened {
        : b _t ( vec_set_len [u] pkt - plen 16 )
        ( bytes_drop_front pkt hl )
    } {}
    : ( Vec u ) payload pkt
    // the server's SCID from its first authenticated Initial is the DCID
    // we send to from now on (§7.2)
    : ( Vec u ) srv_scid ? & & opened == space 0 == . c dcid_learned 0 ( quic_hdr_scid h dgram ) ( vec_new [u] )
    ? ! opened { ^ end } {}
    ? & == space 0 == . c dcid_learned 0 {
        = . c dcid_learned 1
        ( vec_clear [u] . c dcid )
        ( bytes_extend_bytes . c dcid srv_scid )
    } {}
    // reserved bits (§17.2 / §17.3.1), only meaningful once authenticated
    ? != & b0 12 0 { ( __qc_fail c 0 10 0 ) ^ -1 } {}
    ? ( __qc_rx_seen c space pn ) { ^ end } {}
    ? phase_flip {
        // key update (§6): the peer's new keys are good; rotate ours too
        = . c k_rx2_prev . c k_rx2
        = . c k_rx2 . c k_rx2_next
        = . c k_rx2_next @ QuicKeys { ( shared_null [QuicKeysImpl] ) }
        : QuicKeys ntx ( quic_keys_update . c k_tx2 )
        = . c k_tx2 ntx
        = . c key_phase ? == . c key_phase 0 1 0
        = . c key_update_pn pn
    } {}
    ( __qc_rx_record c space pn )
    = . c last_activity . c now
    // (Not an Initial: its keys come from the DCID, which everybody on the way
    // has read, so that it opens proves nothing of who sent it, and where.)
    ? != space 0 { = . c rx_authed + . c rx_authed 1 } {}
    // a Handshake packet proves the address (§8.1) and ends Initial (§4.9.1)
    ? == space 1 {
        = . c validated 1
        ( __qc_drop_keys c 0 )
    } {}
    ? == ( vec_len [u] payload ) 0 { ( __qc_fail c 0 10 0 ) ^ -1 } {}
    : ~ i p 0
    : ~ i ack_eliciting 0
    : ~ i stop 0
    : QuicFrame f ( QuicFrame_share . c rxf )
    ~ & == stop 0 < p ( vec_len [u] payload ) {
        ? ! ( quic_frame_parse_into f payload p ) {
            : i ft ( quic_varint_read payload p )
            ( __qc_fail c 0 ( quic_err_frame_encoding ) ? < ft 0 0 ft )
            = stop 1
        } {
            ? ! ( quic_frame_allowed ( quic_frame_type f ) ptype ) {
                ( __qc_fail c 0 10 ( quic_frame_type f ) )
                = stop 1
            } {
                ? ( quic_frame_is_ack_eliciting ( quic_frame_type f ) ) { = ack_eliciting 1 } {}
                = p ( quic_frame_next f )
                ? != ( __qc_on_frame c space f ) 0 { = stop 1 } {}
            }
        }
    }
    ? != ack_eliciting 0 {
        ? == space 0 { = . c ack_needed0 1 } {}
        ? == space 1 { = . c ack_needed1 1 } {}
        ? == space 2 {
            = . c ae_since_ack2 + . c ae_since_ack2 1
            ? >= . c ae_since_ack2 2 { = . c ack_needed2 1 } {}
            ? == . c ack_needed2 0 { = . c ack_needed2 2 } {}
        } {}
    } {}
    ? != stop 0 { ^ -1 } {}
    ^ end
}

@ quic_conn_recv QuicConn c__h ( Vec u ) dgram ( Vec u ) from i now → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    = . c now now
    ? >= . c state 3 {
        // draining / closed: nothing is processed
        ^
    } {}
    = . c bytes_recv + . c bytes_recv ( vec_len [u] dgram )
    // Peer-address change (NAT rebinding, or an off-path spoof). We do
    // NOT move the connection here: an attacker who has only seen the
    // cleartext DCID could otherwise redirect it with one junk datagram.
    // The move is committed AFTER the packet loop, and only if a packet
    // from the new address actually authenticated — tracked by whether
    // rx_authed advances, which happens solely on a successful decrypt.
    // (Not last_activity: a send moves that too, so a packet decrypted
    // in the millisecond the connection last sent would lose its move.)
    // A spoofed datagram never decrypts, so it never migrates the
    // connection; an Initial does, for anybody, and does not count: the
    // address a Retry's token proved stays the one that is answered. (RFC 9000 §9 — a path must be validated by an
    // authenticated packet before it is used.)
    : b __addr_changed & != . c validated 0 ! ( bytes_eq from . c peer )
    : i __authed_before . c rx_authed
    // first Initial: learn the peer's SCID
    ? == ( vec_len [u] . c dcid ) 0 {
        : QuicHdr h ( quic_hdr_parse dgram 0 8 )
        ? >= . h ptype 0 {
            ? == . h ptype 0 {
                : ( Vec u ) sc ( quic_hdr_scid h dgram )
                ( bytes_extend_bytes . c dcid sc )
            } {}
        } {}
    } {}
    : ~ i off 0
    ~ & >= off 0 < off ( vec_len [u] dgram ) {
        = off ( __qc_recv_packet . c 0 dgram off )
    }
    // Commit a peer-address migration only now, and only if a packet in
    // this datagram authenticated (rx_authed advanced). This ties the
    // move to a decrypt success, defeating off-path address-spoofing.
    ? & __addr_changed > . c rx_authed __authed_before {
        ( vec_clear [u] . c peer )
        ( bytes_extend_bytes . c peer from )
    } {}
    ? == . c state 2 {
        // a packet arrived while closing: repeat the close, rate-limited
        = . c close_pkts_since + . c close_pkts_since 1
        ? >= . c close_pkts_since 3 { = . c close_sent 0 = . c close_pkts_since 0 } {}
    } {}
}

// ── send ─────────────────────────────────────────────────────────

@ __qc_tx_keys inout QuicConnImpl c i space → QuicKeys {
    ? == space 0 { ^ . c k_tx0 } {}
    ? == space 1 { ^ . c k_tx1 } {}
    ^ . c k_tx2
}

@ __qc_next_pn inout QuicConnImpl c i space → i {
    ? == space 0 { ^ . c next_pn0 } {}
    ? == space 1 { ^ . c next_pn1 } {}
    ^ . c next_pn2
}

@ __qc_bump_pn inout QuicConnImpl c i space → v {
    ? == space 0 { = . c next_pn0 + . c next_pn0 1 ^ } {}
    ? == space 1 { = . c next_pn1 + . c next_pn1 1 ^ } {}
    = . c next_pn2 + . c next_pn2 1
}

@ __qc_crypto_out inout QuicConnImpl c i space → ( Vec u ) {
    ? == space 0 { ^ . c crypto_out0 } {}
    ? == space 1 { ^ . c crypto_out1 } {}
    ^ . c crypto_out2
}

@ __qc_crypto_sent inout QuicConnImpl c i space → i {
    ? == space 0 { ^ . c crypto_sent0 } {}
    ? == space 1 { ^ . c crypto_sent1 } {}
    ^ . c crypto_sent2
}

@ __qc_retx inout QuicConnImpl c i space → ( Vec u ) {
    ? == space 0 { ^ . c retx0 } {}
    ? == space 1 { ^ . c retx1 } {}
    ^ . c retx2
}

// Move whole frames from `src` into `dst` while they fit in `room`.
// Frames were built by this endpoint, so they parse; a frame that does
// not fit stays for the next packet.
@ __qc_move_frames ( Vec u ) src ( Vec u ) dst i room → i {
    : ~ i used 0
    : ~ i p 0
    ~ < p ( vec_len [u] src ) {
        : QuicFrame f ( quic_frame_parse src p )
        ? == 0 # i . f ctl { : b _t ( vec_set_len [u] src p ) = p ( vec_len [u] src ) } {
            : i fl - ( quic_frame_next f ) p
            ? > fl - room used { = p ( vec_len [u] src ) } {
                ( bytes_extend_slice dst ( slice_window [u] ( slice_from_vec [u] src ) p fl ) )
                = used + used fl
                = p ( quic_frame_next f )
            }
        }
    }
    ? > used 0 {
        : ( Vec u ) rest ( bytes_slice src used ( vec_len [u] src ) )
        ( vec_clear [u] src )
        ( bytes_extend_bytes src rest )
    } {}
    ^ used
}

// Frames for one packet in `space`. `retx` receives the retransmittable
// frames (everything but ACK / PADDING / CONNECTION_CLOSE); returns
// 1 when the packet is ack-eliciting.

// Append the reserved ACK when it is due or the packet has other frames;
// returns the packet's ack-eliciting flag unchanged.
@ __qc_finish_ack inout QuicConnImpl c i space ( Vec u ) out ( Vec u ) ackbuf b due i ae → i {
    ? & > ( vec_len [u] ackbuf ) 0 | due > ( vec_len [u] out ) 0 {
        ( bytes_extend_bytes out ackbuf )
        ? == space 0 { = . c ack_needed0 0 } {}
        ? == space 1 { = . c ack_needed1 0 } {}
        ? == space 2 { = . c ack_needed2 0 = . c ae_since_ack2 0 } {}
    } {}
    ^ ae
}

@ __qc_build_payload inout QuicConnImpl c i space i room ( Vec u ) out ( Vec u ) retx → i {
    : ~ i ae 0
    : ~ i left room
    // CONNECTION_CLOSE, alone (§10.2.3)
    ? == . c state 2 {
        ? == . c close_sent 0 {
            ? != . c close_app 0 {
                ? == space 2 { ( quic_push_application_close out . c close_code . c close_reason ) }
                { : ( Vec u ) e ( vec_new [u] ) ( quic_push_connection_close out ( quic_err_application ) 0 e ) }
            } { ( quic_push_connection_close out . c close_code . c close_frame_type . c close_reason ) }
        } {}
        ^ 0
    } {}
    // ACK — built first so its size is reserved; it goes into the packet
    // when it is due (immediately in Initial/Handshake, after two
    // ack-eliciting packets or max_ack_delay in 1-RTT) or whenever this
    // packet carries anything else (§13.2.1: a pending ACK rides along
    // with any packet sent, delaying only when there is nothing to send).
    : i need ? == space 0 . c ack_needed0 ? == space 1 . c ack_needed1 . c ack_needed2
    : ( Vec u ) ackbuf ( vec_new [u] )
    : ~ b ack_due F
    ? != need 0 {
        ( __qc_push_ack c space ackbuf )
        = ack_due | != space 2 | == need 1 >= . c now + . c largest_rx_time2 25
        = left - left ( vec_len [u] ackbuf )
    } {}
    // retransmissions first, then probes
    : ( Vec u ) rq ( __qc_retx c space )
    ? > ( vec_len [u] rq ) 0 {
        : ( Vec u ) piece ( vec_new [u] )
        : i moved ( __qc_move_frames rq piece left )
        ? > moved 0 { ( bytes_extend_bytes out piece ) ( bytes_extend_bytes retx piece ) = ae 1 = left - left moved } {}
    } {}
    // CRYPTO
    : ( Vec u ) co ( __qc_crypto_out c space )
    ? & > ( vec_len [u] co ) 0 > left 12 {
        : i sent ( __qc_crypto_sent c space )
        : i overhead + 1 + ( quic_varint_size sent ) 4
        : i cap - left overhead
        : i n ? < ( vec_len [u] co ) cap ( vec_len [u] co ) cap
        ? > n 0 {
            : ( Vec u ) chunk ( bytes_slice co 0 n )
            : ( Vec u ) fr ( vec_new [u] )
            ( quic_push_crypto fr sent chunk )
            ( bytes_extend_bytes out fr ) ( bytes_extend_bytes retx fr )
            = left - left ( vec_len [u] fr )
            = ae 1
            : ( Vec u ) rest ( bytes_slice co n ( vec_len [u] co ) )
            ( vec_clear [u] co ) ( bytes_extend_bytes co rest )
            ? == space 0 { = . c crypto_sent0 + sent n } {}
            ? == space 1 { = . c crypto_sent1 + sent n } {}
            ? == space 2 { = . c crypto_sent2 + sent n } {}
        } {}
    } {}
    ? != space 2 { ^ ( __qc_finish_ack c space out ackbuf ack_due ae ) } {}
    // HANDSHAKE_DONE once
    ? & != . c confirmed 0 == . c handshake_done_sent 0 {
        ? > left 1 {
            ( quic_push_handshake_done out ) ( quic_push_handshake_done retx )
            = . c handshake_done_sent 1
            = left - left 1
            = ae 1
        } {}
    } {}
    // control frames
    ? > ( vec_len [u] . c ctl2 ) 0 {
        : ( Vec u ) piece ( vec_new [u] )
        : i moved ( __qc_move_frames . c ctl2 piece left )
        ? > moved 0 { ( bytes_extend_bytes out piece ) ( bytes_extend_bytes retx piece ) = ae 1 = left - left moved } {}
    } {}
    // RESET_STREAM for streams asked to stop / reset by the application
    : ~ i k 0
    ~ & < k ( vec_len [QuicStream] . c streams ) > left 16 {
        : *QuicStreamImpl s ( __QuicStream_ptr . ( vec_data [QuicStream] . c streams ) k )
        ? & >= . s tx_reset_err 0 == . s tx_reset_sent 0 {
            ( quic_push_reset_stream out . s id . s tx_reset_err . s tx_off )
            ( quic_push_reset_stream retx . s id . s tx_reset_err . s tx_off )
            = . s tx_reset_sent 1
            = . s tx_done 1
            ? != . s app_done 0 { = . c gc_due 1 } {}
            = left - room ( vec_len [u] out )
            = ae 1
        } {}
        = k + k 1
    }
    // STREAM data, round-robin, under both flow-control limits and cwnd
    ? ! ( quic_rec_can_send . c rec room ) { ^ ( __qc_finish_ack c space out ackbuf ack_due ae ) } {}
    = k 0
    ~ & < k ( vec_len [QuicStream] . c streams ) > left 8 {
        : *QuicStreamImpl s ( __QuicStream_ptr . ( vec_data [QuicStream] . c streams ) k )
        : i pending - ( vec_len [u] . s tx_buf ) . s tx_head
        : b want_fin & != . s tx_fin 0 == . s tx_fin_sent 0
        ? & == . s tx_done 0 | > pending 0 want_fin {
            : i win_s - . s tx_max_data . s tx_off
            : i win_c - . c max_data_peer . c data_sent
            : ~ i allow pending
            ? < win_s allow { = allow win_s } {}
            ? < win_c allow { = allow win_c } {}
            ? < allow 0 { = allow 0 } {}
            // the frame overhead computed for the largest candidate is an
            // upper bound for any smaller one (varints only shrink)
            : i overhead ( quic_stream_frame_overhead . s id . s tx_off allow )
            ? > + overhead allow left { = allow - left overhead } {}
            ? < allow 0 { = allow 0 } {}
            ? > allow pending { = allow pending } {}
            : b fin_now & want_fin == allow pending
            ? | > allow 0 fin_now {
                // the frame straight into `out`, from where its bytes lie,
                // and the same bytes into `retx` (the overhead bound above
                // keeps it within `left`)
                : i fat ( vec_len [u] out )
                ( quic_push_stream_slice out . s id . s tx_off ( slice_window [u] ( slice_from_vec [u] . s tx_buf ) . s tx_head allow ) fin_now )
                : i flen - ( vec_len [u] out ) fat
                ? <= flen left {
                    ( bytes_extend_slice retx ( slice_window [u] ( slice_from_vec [u] out ) fat flen ) )
                    = left - left flen
                    = ae 1
                    = . s tx_head + . s tx_head allow
                    ? == . s tx_head ( vec_len [u] . s tx_buf ) {
                        ( vec_clear [u] . s tx_buf )
                        = . s tx_head 0
                    } {
                        // compact once the sent part is the larger half
                        ? & >= . s tx_head 65536 >= * . s tx_head 2 ( vec_len [u] . s tx_buf ) {
                            ( bytes_drop_front . s tx_buf . s tx_head )
                            = . s tx_head 0
                        } {}
                    }
                    = . s tx_off + . s tx_off allow
                    = . c data_sent + . c data_sent allow
                    ? fin_now {
                        = . s tx_fin_sent 1
                        = . s tx_done 1
                        // (a stream its application let go of earlier is
                        // released once both sides are through)
                        ? != . s app_done 0 { = . c gc_due 1 } {}
                    } {}
                } {
                    // (it did not fit after all: not sent)
                    : b _cut ( vec_set_len [u] out fat )
                }
            } {
                // blocked by flow control: say so once per limit
                ? & > pending 0 <= win_s 0 { ( quic_push_stream_data_blocked out . s id . s tx_max_data ) = left - room ( vec_len [u] out ) = ae 1 } {}
            }
        } {}
        = k + k 1
    }
    ^ ( __qc_finish_ack c space out ackbuf ack_due ae )
}

// Is there anything to send in `space`?
@ __qc_space_wants_send inout QuicConnImpl c i space → b {
    ? == # i ( __qc_tx_keys c space ) 0 { ^ F } {}
    ? == . c state 2 { ^ == . c close_sent 0 } {}
    : i need ? == space 0 . c ack_needed0 ? == space 1 . c ack_needed1 . c ack_needed2
    ? & != need 0 | != space 2 | == need 1 >= . c now + . c largest_rx_time2 25 { ^ T } {}
    ? > ( vec_len [u] ( __qc_retx c space ) ) 0 { ^ T } {}
    ? > ( vec_len [u] ( __qc_crypto_out c space ) ) 0 { ^ T } {}
    ? != space 2 { ^ F } {}
    ? & != . c confirmed 0 == . c handshake_done_sent 0 { ^ T } {}
    ? > ( vec_len [u] . c ctl2 ) 0 { ^ T } {}
    : ~ i k 0
    ~ < k ( vec_len [QuicStream] . c streams ) {
        : *QuicStreamImpl s ( __QuicStream_ptr . ( vec_data [QuicStream] . c streams ) k )
        ? & >= . s tx_reset_err 0 == . s tx_reset_sent 0 { ^ T } {}
        ? & == . s tx_done 0 | > ( vec_len [u] . s tx_buf ) . s tx_head & != . s tx_fin 0 == . s tx_fin_sent 0 {
            ? & > ( vec_len [u] . s tx_buf ) . s tx_head | <= - . s tx_max_data . s tx_off 0 <= - . c max_data_peer . c data_sent 0 {} { ^ T }
        } {}
        = k + k 1
    }
    ^ F
}

@ quic_conn_send QuicConn c__h i now → ( Vec u ) {
    : ( Vec u ) dgram ( vec_new [u] )
    ( quic_conn_send_into c__h now dgram )
    ^ dgram
}

// quic_conn_send into `dgram` (empty: the caller's buffer, reused from
// one datagram to the next).
@ quic_conn_send_into QuicConn c__h i now ( Vec u ) dgram → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    = . c now now
    ? != . c gc_due 0 { = . c gc_due 0 ( __qc_stream_gc . c 0 ) } {}
    ? >= . c state 3 { ^ } {}
    // amplification limit before the address is validated (§8.1)
    : ~ i budget . c max_udp
    ? == . c validated 0 {
        : i allowed - * 3 . c bytes_recv . c bytes_sent
        ? < allowed budget { = budget allowed } {}
        ? < budget 40 { ^ } {}
    } {}
    : i probe ( quic_rec_take_probe . c rec )
    ? >= probe 0 {
        : ( Vec u ) pf ( quic_rec_probe_frames . c rec probe )
        : ( Vec u ) rq ( __qc_retx . c 0 probe )
        ? > ( vec_len [u] pf ) 0 { ( bytes_extend_bytes rq pf ) } { ( quic_push_ping rq ) }
    } {}
    // Plaintext payloads per space first, so the datagram can be padded
    // as a whole; then seal in order.
    : ( Vec u ) pay0 ( vec_new [u] )
    : ( Vec u ) pay1 ( vec_new [u] )
    : ( Vec u ) pay2 ( vec_new [u] )
    : ( Vec u ) rt0 ( vec_new [u] )
    : ( Vec u ) rt1 ( vec_new [u] )
    : ( Vec u ) rt2 ( vec_new [u] )
    : ~ i ae0 0
    : ~ i ae1 0
    : ~ i ae2 0
    : ~ i used 0
    // per-space header cost: long = 1+4+1+8+1+dcid+token(varint+bytes, Initial)+len(2)+pn(4 at most) + 16 tag
    : i tok_cost + ( quic_varint_size ( vec_len [u] . c token ) ) ( vec_len [u] . c token )
    : i hdr_long + + + + + 1 4 1 8 1 + ( vec_len [u] . c dcid ) + 2 4
    : i hdr_short + + 1 ( vec_len [u] . c dcid ) 4
    : ~ i has0 0
    : ~ i has1 0
    : ~ i has2 0
    ? & ( __qc_space_wants_send . c 0 0 ) == . c keys0_dropped 0 {
        : i room - - budget used + + hdr_long tok_cost 16
        ? > room 0 { = ae0 ( __qc_build_payload . c 0 0 room pay0 rt0 ) } {}
        ? | > ( vec_len [u] pay0 ) 0 == . c close_sent 0 { = has0 1 = used + used + + + hdr_long tok_cost 16 ( vec_len [u] pay0 ) } {}
    } {}
    ? & ( __qc_space_wants_send . c 0 1 ) == . c keys1_dropped 0 {
        : i room - - budget used + hdr_long 16
        ? > room 0 { = ae1 ( __qc_build_payload . c 0 1 room pay1 rt1 ) } {}
        ? > ( vec_len [u] pay1 ) 0 { = has1 1 = used + used + + hdr_long 16 ( vec_len [u] pay1 ) } {}
    } {}
    ? & ( __qc_space_wants_send . c 0 2 ) != 0 # i . . c k_tx2 ctl {
        ? >= . c tls_state 2 {
            : i room - - budget used + hdr_short 16
            ? > room 0 { = ae2 ( __qc_build_payload . c 0 2 room pay2 rt2 ) } {}
            ? > ( vec_len [u] pay2 ) 0 { = has2 1 = used + used + + hdr_short 16 ( vec_len [u] pay2 ) } {}
        } {}
    } {}
    ? == . c state 2 { ? | | != has0 0 != has1 0 != has2 0 { = . c close_sent 1 } {} } {}
    ? & & == has0 0 == has1 0 == has2 0 {
        ^
    } {}
    // A datagram carrying an ack-eliciting Initial is padded to 1200
    // (§14.1) — a client pads every datagram with an Initial in it.
    ? & != has0 0 | != ae0 0 != . c is_client 0 {
        ? < used 1200 {
            : i pad - 1200 used
            ? != has2 0 { ( quic_push_padding pay2 pad ) } { ? != has1 0 { ( quic_push_padding pay1 pad ) } { ( quic_push_padding pay0 pad ) } }
            = used 1200
        } {}
    } {}
    : ( Vec u ) empty ( vec_new [u] )
    ? != has0 0 {
        : i pn . c next_pn0
        : i pn_len 4
        : i length + + pn_len ( vec_len [u] pay0 ) 16
        : ( Vec u ) hdr ( quic_long_hdr_build 0 . c dcid . c scid . c token length pn pn_len )
        : i plen ( quic_packet_protect_onto . c k_tx0 dgram hdr pn pn_len pay0 )
        ( quic_rec_on_sent . c rec 0 pn now plen ae0 rt0 )
        ( __qc_bump_pn . c 0 0 )
    } {}
    ? != has1 0 {
        : i pn . c next_pn1
        : i pn_len 4
        : i length + + pn_len ( vec_len [u] pay1 ) 16
        : ( Vec u ) hdr ( quic_long_hdr_build 2 . c dcid . c scid empty length pn pn_len )
        : i plen ( quic_packet_protect_onto . c k_tx1 dgram hdr pn pn_len pay1 )
        ( quic_rec_on_sent . c rec 1 pn now plen ae1 rt1 )
        ( __qc_bump_pn . c 0 1 )
    } {}
    ? != has2 0 {
        : i pn . c next_pn2
        : i pn_len 4
        : ( Vec u ) hdr ( quic_short_hdr_build . c dcid . c key_phase pn pn_len )
        : i plen ( quic_packet_protect_onto . c k_tx2 dgram hdr pn pn_len pay2 )
        ( quic_rec_on_sent . c rec 2 pn now plen ae2 rt2 )
        ( __qc_bump_pn . c 0 2 )
    } {}
    = . c bytes_sent + . c bytes_sent ( vec_len [u] dgram )
    ? > ( vec_len [u] dgram ) 0 { = . c last_activity now } {}
    // a client discards Initial keys when it first sends a Handshake packet (§4.9.1)
    ? & != . c is_client 0 != has1 0 { ( __qc_drop_keys . c 0 0 ) } {}
    ^
}

// ── timers ───────────────────────────────────────────────────────

// The application wants a turn at `at_ms` (the listener's clock, ms;
// 0: none) — a deadline of its own, such as a request head that must be
// whole by then. Its listener gives the connection a timer turn then
// (event 4 in std/quic_server.nu). One deadline: the latest call sets it.
@ quic_conn_set_app_deadline QuicConn c__h i at_ms → v {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    = . c app_deadline at_ms
}

@ quic_conn_next_timeout QuicConn c__h → i {
    : *QuicConnImpl c ( __QuicConn_ptr c__h )
    ? >= . c state 2 { ^ . c close_deadline } {}
    : ~ i best 0
    : i lt ( quic_rec_next_timeout . c rec )
    ? > lt 0 { = best lt } {}
    ? & > . c app_deadline 0 | == best 0 < . c app_deadline best { = best . c app_deadline } {}
    ? == . c ack_needed2 2 {
        : i t + . c largest_rx_time2 25
        ? | == best 0 < t best { = best t } {}
    } {}
    ? > . c idle_timeout 0 {
        : i t + . c last_activity . c idle_timeout
        ? | == best 0 < t best { = best t } {}
    } {}
    ^ best
}

@ quic_conn_on_timeout QuicConn c__h i now → v {
    : ~ * QuicConnImpl c ( __QuicConn_ptr c__h )
    = . c now now
    // (the application's deadline is its turn now: it sets the next)
    ? & > . c app_deadline 0 <= . c app_deadline now { = . c app_deadline 0 } {}
    ? >= . c state 2 {
        ? >= now . c close_deadline { = . c state 4 } {}
        ^
    } {}
    ? & > . c idle_timeout 0 >= now + . c last_activity . c idle_timeout {
        // idle: silently done (§10.1)
        = . c state 4
        ^
    } {}
    ( quic_rec_on_timeout . c rec now )
    : ~ i space 0
    ~ < space 3 {
        : ( Vec u ) lost ( quic_rec_take_lost . c rec space )
        ? > ( vec_len [u] lost ) 0 { ( bytes_extend_bytes ( __qc_retx . c 0 space ) lost ) } {}
        = space + space 1
    }
    ? == . c ack_needed2 2 { ? >= now + . c largest_rx_time2 25 { = . c ack_needed2 1 } {} } {}
}
