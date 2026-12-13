// stdlib/std/quic_tls.nu — QUIC's use of TLS 1.3 (RFC 9001 §4), server
// role. The handshake itself is `std/tls_server.nu`'s message-level
// machine (`_srv_hs_*`); this file is the CRYPTO-frame side of it:
// bytes arrive per encryption level with stream offsets (any order,
// any split), whole handshake messages go in, and the messages the
// server must send come out per level for the connection to put in
// CRYPTO frames. Traffic secrets are read straight off the machine so
// the connection derives packet keys with `quic_keys_derive`.
//
//   ( quic_tls_srv_new ( Arc TlsIdent ) id alpn_prefs tp )   id: std/tls_server.nu tls_ident_*
//   ( quic_tls_srv_new_sites ( Arc TlsSites ) sites alpn_prefs tp )   certificates chosen by the
//                                                    client's name (SNI), std/tls_server.nu TlsSites
//                                         → QuicTlsSrv    `tp` = encoded quic_transport_parameters body
//   ( quic_tls_srv_set_pq s ( Arc TlsIdent ) pq ) → v   optional ML-DSA identity beside the classical one
//   ( quic_tls_srv_free s )               → v             early release (optional: the last owner
//                                                          of a QuicTlsSrv releases it)
//   ( quic_tls_srv_crypto s level off data ) → i          0 ok, else a QUIC transport error code:
//                                                          0x100+alert (CRYPTO_ERROR), 0x0a PROTOCOL_VIOLATION,
//                                                          0x0d CRYPTO_BUFFER_EXCEEDED
//   ( quic_tls_srv_state s )              → i             0 awaiting ClientHello · 1 awaiting client Finished ·
//                                                          2 handshake confirmed · 3 failed
//   ( quic_tls_srv_take_out s level )     → ( Vec u )     OWNED bytes to send as CRYPTO at that level
//                                                          (0 Initial, 1 Handshake, 2 1-RTT); empty when none
//   ( quic_tls_srv_client_tp s )          → ( Vec u )     BORROWED body of the client's transport parameters
//   ( quic_tls_srv_cipher s )             → i             quic_packet cipher id: 1 AES-128-GCM, 2 ChaCha20-Poly1305
//   ( quic_tls_srv_alpn s )               → ( Vec u )     BORROWED selected ALPN
//   ( quic_tls_srv_is_pq s )              → b             the key exchange was X25519MLKEM768
//   secrets (BORROWED, valid once state ≥ 1): quic_tls_srv_c_hs / _s_hs / _c_ap / _s_ap
//
// What this refuses (each an h3spec "QUIC servers" case, RFC 9001 §4.1.3
// / §8.1–8.3): a TLS KeyUpdate or EndOfEarlyData message at any level,
// a ClientHello anywhere but Initial, anything after the Finished, a
// ClientHello without the transport-parameters extension
// (missing_extension), a ClientHello whose ALPN does not name a protocol
// this server serves — or that offers no ALPN at all
// (no_application_protocol; QUIC has no other way to pick one).

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/quic_rxbuf.nu`
$ `stdlib/core/rcbox.nu`

// RFC 9000 §7.5 asks for at least 4096 bytes of buffering per level; a
// ClientHello with a hybrid key share is ~1.3 KB, a post-quantum
// certificate chain several KB. 64 KB is well past any handshake.
@ quic_crypto_rx_cap → i { ^ 65536 }

@ __qt_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

// The next complete handshake message ([type][u24 len][body]) from the
// contiguous prefix, or an empty Vec when none is complete yet.
@ __qt_rx_take QuicRxBuf r → ( Vec u ) {
    : i avail ( quic_rxbuf_avail r )
    ? < avail 4 { ^ ( vec_new [u] ) } {}
    : i mlen | | << ( quic_rxbuf_peek_u8 r 1 ) 16 << ( quic_rxbuf_peek_u8 r 2 ) 8 ( quic_rxbuf_peek_u8 r 3 )
    ? < avail + 4 mlen { ^ ( vec_new [u] ) } {}
    ^ ( quic_rxbuf_read r + 4 mlen )
}

: QuicTlsSrvImpl {
    SrvHs hs
    QuicRxBuf rx0
    QuicRxBuf rx1
    QuicRxBuf rx2
    i state
    i seen_ch
    ( Vec u ) out0
    ( Vec u ) out1
    ( Vec u ) out2
}

// A QuicTlsSrv is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: QuicTlsSrv { ( Shared QuicTlsSrvImpl ) ctl }

@ QuicTlsSrv_share QuicTlsSrv h → QuicTlsSrv { ^ @ QuicTlsSrv { ( shared_clone [QuicTlsSrvImpl] . h ctl ) } }

@ QuicTlsSrv_drop sink QuicTlsSrv h → v {}

@ __QuicTlsSrv_ptr QuicTlsSrv h → *QuicTlsSrvImpl { ^ ( shared_ptr [QuicTlsSrvImpl] . h ctl ) }

@ quic_tls_srv_new ( Arc TlsIdent ) id ( Vec u ) alpn_prefs ( Vec u ) tp → QuicTlsSrv {
    ^ ( __quic_tls_srv_on ( _srv_hs_new id alpn_prefs ) tp )
}

// The handshake choosing its certificates by the client's name (SNI)
// from `sites`, as the TCP listener's does (std/tls_server.nu TlsSites).
@ quic_tls_srv_new_sites ( Arc TlsSites ) sites ( Vec u ) alpn_prefs ( Vec u ) tp → QuicTlsSrv {
    ^ ( __quic_tls_srv_on ( _srv_hs_new_sites sites alpn_prefs ) tp )
}

@ __quic_tls_srv_on sink SrvHs hs ( Vec u ) tp → QuicTlsSrv {
    : ( Shared QuicTlsSrvImpl ) s__box ( shared_zero [QuicTlsSrvImpl] )
    : *QuicTlsSrvImpl s ( shared_ptr [QuicTlsSrvImpl] s__box )
    = . s hs hs
    // EncryptedExtensions carries quic_transport_parameters (0x0039).
    : ( Vec u ) ext ( vec_with_cap [u] + 4 ( vec_len [u] tp ) )
    ( _tls_u16 ext 57 )
    ( _blk16 ext tp )
    ( _srv_hs_set_ext . s hs 57 ext )
    = . s rx0 ( quic_rxbuf_new ( quic_crypto_rx_cap ) )
    = . s rx1 ( quic_rxbuf_new ( quic_crypto_rx_cap ) )
    = . s rx2 ( quic_rxbuf_new ( quic_crypto_rx_cap ) )
    = . s state 0
    = . s seen_ch 0
    = . s out0 ( vec_new [u] )
    = . s out1 ( vec_new [u] )
    = . s out2 ( vec_new [u] )
    ^ @ QuicTlsSrv { s__box }
}

// A second, ML-DSA identity for this handshake — chosen over the
// classical one when the ClientHello's signature_algorithms lists its
// scheme (`_srv_hs_set_pq` / `__srv_pick_cert` in std/tls_server.nu).
@ quic_tls_srv_set_pq QuicTlsSrv s__h ( Arc TlsIdent ) pq → v {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ( _srv_hs_set_pq . s hs pq )
}

// Let go of `s` now rather than at the end of its owner's scope.
@ quic_tls_srv_free sink QuicTlsSrv s → v {}

@ quic_tls_srv_state QuicTlsSrv s__h → i {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ . s state
}

@ __qt_rx_of inout QuicTlsSrvImpl s i level → QuicRxBuf {
    ? == level 0 { ^ . s rx0 } {}
    ? == level 1 { ^ . s rx1 } {}
    ^ . s rx2
}

// QUIC transport error codes this file produces.
@ quic_err_protocol_violation → i { ^ 10 }

@ quic_err_crypto_buffer_exceeded → i { ^ 13 }

@ quic_err_crypto i alert → i { ^ + 256 alert }

// Handle one complete handshake message at `level`.
@ __qt_message inout QuicTlsSrvImpl s i level ( Vec u ) m → i {
    : i mtype ( __qt_bget m 0 )
    // Messages QUIC forbids outright (RFC 9001 §4.1.3, §8.3, §6).
    ? | == mtype 24 == mtype 5 { ^ ( quic_err_crypto 10 ) } {}
    ? == level 0 {
        ? | != mtype 1 != . s seen_ch 0 { ^ ( quic_err_crypto 10 ) } {}
        = . s seen_ch 1
        : i rc ( _srv_hs_client_hello . s hs m )
        ? != rc 0 { = . s state 3 ^ ( quic_err_crypto rc ) } {}
        // QUIC has no other way to agree on an application protocol
        // (RFC 9001 §8.1): no ALPN at all is no_application_protocol too.
        ? == ( vec_len [u] ( _srv_hs_alpn_sel . s hs ) ) 0 { = . s state 3 ^ ( quic_err_crypto 120 ) } {}
        ( bytes_extend_bytes . s out0 ( _srv_hs_out_sh . s hs ) )
        ( bytes_extend_bytes . s out1 ( _srv_hs_out_hs . s hs ) )
        = . s state 1
        ^ 0
    } {}
    ? == level 1 {
        ? | != mtype 20 != . s state 1 { ^ ( quic_err_crypto 10 ) } {}
        : i rc ( _srv_hs_client_finished . s hs m )
        ? != rc 0 { = . s state 3 ^ ( quic_err_crypto rc ) } {}
        ( bytes_extend_bytes . s out2 ( _srv_hs_out_ticket . s hs ) )
        = . s state 2
        ^ 0
    } {}
    // 1-RTT: a server expects no post-handshake message from a client
    // (client NewSessionTicket / KeyUpdate are both illegal here).
    ^ ( quic_err_crypto 10 )
}

// Feed CRYPTO frame bytes. Returns 0, or the transport error code the
// connection must close with.
@ quic_tls_srv_crypto QuicTlsSrv s__h i level i off ( Vec u ) data → i {
    : ~ * QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ? == . s state 3 { ^ ( quic_err_protocol_violation ) } {}
    ? | < level 0 > level 2 { ^ ( quic_err_protocol_violation ) } {}
    : QuicRxBuf r ( __qt_rx_of . s 0 level )
    ? ! ( quic_rxbuf_add r off data ) { ^ ( quic_err_crypto_buffer_exceeded ) } {}
    ~ T {
        : ( Vec u ) m ( __qt_rx_take r )
        ? == ( vec_len [u] m ) 0 { ^ 0 } {}
        : i rc ( __qt_message . s 0 level m )
        ? != rc 0 { = . s state 3 ^ rc } {}
    }
    ^ 0
}

// OWNED: the bytes queued for CRYPTO frames at `level`, cleared here.
@ quic_tls_srv_take_out QuicTlsSrv s__h i level → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    : ( Vec u ) src ? == level 0 . s out0 ? == level 1 . s out1 . s out2
    : ( Vec u ) out ( bytes_slice src 0 ( vec_len [u] src ) )
    ( vec_clear [u] src )
    ^ out
}

@ quic_tls_srv_client_tp QuicTlsSrv s__h → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_ext_in . s hs )
}

@ quic_tls_srv_alpn QuicTlsSrv s__h → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_alpn_sel . s hs )
}

// T when the key exchange was X25519MLKEM768.
@ quic_tls_srv_is_pq QuicTlsSrv s__h → b {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ == ( _srv_hs_kx_group . s hs ) 4588
}

@ quic_tls_srv_cipher QuicTlsSrv s__h → i {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ? == ( _srv_hs_cipher . s hs ) 1 1 2
}

// The CertificateVerify scheme this handshake signs with (see tls_cv_scheme).
@ quic_tls_srv_sig_scheme QuicTlsSrv s__h → i {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_sig_scheme . s hs )
}

@ quic_tls_srv_c_hs QuicTlsSrv s__h → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_c_hs . s hs )
}

@ quic_tls_srv_s_hs QuicTlsSrv s__h → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_s_hs . s hs )
}

@ quic_tls_srv_c_ap QuicTlsSrv s__h → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_c_ap . s hs )
}

@ quic_tls_srv_s_ap QuicTlsSrv s__h → ( Vec u ) {
    : *QuicTlsSrvImpl s ( __QuicTlsSrv_ptr s__h )
    ^ ( _srv_hs_s_ap . s hs )
}

// ── client role ──────────────────────────────────────────────────
//
// The same shape over `CliHs` (std/tls.nu). Levels: the ClientHello
// leaves at Initial and the ServerHello arrives there; the server's
// flight (EncryptedExtensions, Certificate, CertificateVerify,
// Finished) arrives at Handshake and the client Finished leaves there;
// NewSessionTicket arrives at 1-RTT. The ClientHello carries our
// quic_transport_parameters and the EncryptedExtensions must carry the
// server's (missing_extension otherwise).
//
//   ( quic_tls_cli_new server_name alpn tp )  → QuicTlsCli   `alpn` = "h3" (a space-separated preference
//                                                            list); `tp` = encoded client transport parameters
//   ( quic_tls_cli_free s )                   → v            early release (optional: the last owner
//                                                            of a QuicTlsCli releases it)
//   ( quic_tls_cli_crypto s level off data )  → i            0 ok, else a QUIC transport error code (as the server)
//   ( quic_tls_cli_state s )                  → i            0 awaiting ServerHello · 1 awaiting the server
//                                                            flight · 2 handshake complete (Finished queued) · 3 failed
//   ( quic_tls_cli_take_out s level )         → ( Vec u )    OWNED bytes to send as CRYPTO at that level
//   ( quic_tls_cli_server_tp s )              → ( Vec u )    BORROWED body of the server's transport parameters (state ≥ 2)
//   ( quic_tls_cli_alpn s ) · ( quic_tls_cli_cipher s ) · ( quic_tls_cli_is_pq s )
//   ( quic_tls_cli_verify s server_name )     → i            0 = the server's certificate verifies for
//                                                            `server_name` (std/tls_verify.nu), 42 bad_certificate otherwise
//   secrets (BORROWED): quic_tls_cli_c_hs / _s_hs (state ≥ 1) · _c_ap / _s_ap (state ≥ 2)
//
// Refused: a TLS 1.2 ServerHello (protocol_version — QUIC is TLS 1.3
// only, RFC 9001 §4.2), a HelloRetryRequest (this client offers every
// group it has, so there is nothing to retry with), KeyUpdate at any
// level, anything but the ServerHello at Initial, anything but the
// flight at Handshake, anything but NewSessionTicket at 1-RTT, and a
// handshake that ends without an ALPN (§8.1).

: QuicTlsCliImpl {
    CliHs hs
    QuicRxBuf rx0
    QuicRxBuf rx1
    QuicRxBuf rx2
    i state
    ( Vec u ) out0
    ( Vec u ) out1
    ( Vec u ) out2
}

// A QuicTlsCli is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: QuicTlsCli { ( Shared QuicTlsCliImpl ) ctl }

@ QuicTlsCli_share QuicTlsCli h → QuicTlsCli { ^ @ QuicTlsCli { ( shared_clone [QuicTlsCliImpl] . h ctl ) } }

@ QuicTlsCli_drop sink QuicTlsCli h → v {}

@ __QuicTlsCli_ptr QuicTlsCli h → *QuicTlsCliImpl { ^ ( shared_ptr [QuicTlsCliImpl] . h ctl ) }

@ quic_tls_cli_new s server_name s alpn ( Vec u ) tp → QuicTlsCli {
    : ( Shared QuicTlsCliImpl ) s__box ( shared_zero [QuicTlsCliImpl] )
    : *QuicTlsCliImpl s ( shared_ptr [QuicTlsCliImpl] s__box )
    : ( Vec u ) nosess ( vec_new [u] )
    = . s hs ( _cli_hs_new server_name alpn nosess )
    // ClientHello carries quic_transport_parameters (0x0039); the
    // EncryptedExtensions must bring the server's back.
    : ( Vec u ) ext ( vec_with_cap [u] + 4 ( vec_len [u] tp ) )
    ( _tls_u16 ext 57 )
    ( _blk16 ext tp )
    ( _cli_hs_set_ext . s hs ext 57 )
    // no TLS compatibility mode in QUIC (RFC 9001 §8.4): an empty
    // legacy_session_id — Google's and Cloudflare's servers refuse the
    // 32-byte one with illegal_parameter (UNEXPECTED_COMPATIBILITY_MODE)
    ( _cli_hs_set_compat . s hs 0 )
    ( _cli_hs_start . s hs )
    = . s rx0 ( quic_rxbuf_new ( quic_crypto_rx_cap ) )
    = . s rx1 ( quic_rxbuf_new ( quic_crypto_rx_cap ) )
    = . s rx2 ( quic_rxbuf_new ( quic_crypto_rx_cap ) )
    = . s state 0
    = . s out0 ( bytes_slice ( _cli_hs_out_ch . s hs ) 0 ( vec_len [u] ( _cli_hs_out_ch . s hs ) ) )
    = . s out1 ( vec_new [u] )
    = . s out2 ( vec_new [u] )
    ^ @ QuicTlsCli { s__box }
}

// Let go of `s` now rather than at the end of its owner's scope.
@ quic_tls_cli_free sink QuicTlsCli s → v {}

@ quic_tls_cli_state QuicTlsCli s__h → i {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ . s state
}

@ __qtc_rx_of inout QuicTlsCliImpl s i level → QuicRxBuf {
    ? == level 0 { ^ . s rx0 } {}
    ? == level 1 { ^ . s rx1 } {}
    ^ . s rx2
}

// Handle one complete handshake message at `level`.
@ __qtc_message inout QuicTlsCliImpl s i level ( Vec u ) m → i {
    : i mtype ( __qt_bget m 0 )
    ? | == mtype 24 == mtype 5 { ^ ( quic_err_crypto 10 ) } {}
    ? == level 0 {
        ? | != mtype 2 != . s state 0 { ^ ( quic_err_crypto 10 ) } {}
        : i rc ( _cli_hs_server_hello . s hs m )
        ? != rc 0 { = . s state 3 ^ ( quic_err_crypto rc ) } {}
        // TLS 1.2 has no place in QUIC (RFC 9001 §4.2)
        ? == ( _cli_hs_version . s hs ) 12 { = . s state 3 ^ ( quic_err_crypto 70 ) } {}
        = . s state 1
        ^ 0
    } {}
    ? == level 1 {
        ? != . s state 1 { ^ ( quic_err_crypto 10 ) } {}
        : i rc ( _cli_hs_message . s hs m )
        ? != rc 0 { = . s state 3 ^ ( quic_err_crypto rc ) } {}
        ? == ( _cli_hs_state . s hs ) 3 {
            // QUIC has no other way to agree on an application protocol
            // (RFC 9001 §8.1): no ALPN at all is no_application_protocol.
            ? == ( vec_len [u] ( _cli_hs_alpn_sel . s hs ) ) 0 { = . s state 3 ^ ( quic_err_crypto 120 ) } {}
            ( bytes_extend_bytes . s out1 ( _cli_hs_out_fin . s hs ) )
            = . s state 2
        } {}
        ^ 0
    } {}
    // 1-RTT: NewSessionTicket is the one post-handshake message a server
    // sends here (KeyUpdate was refused above). It is accepted and not
    // kept — this client does not offer QUIC session resumption yet.
    ? | != mtype 4 != . s state 2 { ^ ( quic_err_crypto 10 ) } {}
    ^ 0
}

// Feed CRYPTO frame bytes. Returns 0, or the transport error code the
// connection must close with.
@ quic_tls_cli_crypto QuicTlsCli s__h i level i off ( Vec u ) data → i {
    : ~ * QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ? == . s state 3 { ^ ( quic_err_protocol_violation ) } {}
    ? | < level 0 > level 2 { ^ ( quic_err_protocol_violation ) } {}
    : QuicRxBuf r ( __qtc_rx_of . s 0 level )
    ? ! ( quic_rxbuf_add r off data ) { ^ ( quic_err_crypto_buffer_exceeded ) } {}
    ~ T {
        : ( Vec u ) m ( __qt_rx_take r )
        ? == ( vec_len [u] m ) 0 { ^ 0 } {}
        : i rc ( __qtc_message . s 0 level m )
        ? != rc 0 { = . s state 3 ^ rc } {}
    }
    ^ 0
}

// OWNED: the bytes queued for CRYPTO frames at `level`, cleared here.
@ quic_tls_cli_take_out QuicTlsCli s__h i level → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    : ( Vec u ) src ? == level 0 . s out0 ? == level 1 . s out1 . s out2
    : ( Vec u ) out ( bytes_slice src 0 ( vec_len [u] src ) )
    ( vec_clear [u] src )
    ^ out
}

// The ClientHello once more, for a fresh Initial after a Retry.
@ quic_tls_cli_client_hello QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_out_ch . s hs )
}

@ quic_tls_cli_server_tp QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_ext_in . s hs )
}

@ quic_tls_cli_alpn QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_alpn_sel . s hs )
}

@ quic_tls_cli_cipher QuicTlsCli s__h → i {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ? == ( _cli_hs_cipher . s hs ) 1 1 2
}

// T when the key exchange was X25519MLKEM768.
@ quic_tls_cli_is_pq QuicTlsCli s__h → b {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ == ( _cli_hs_kx_group . s hs ) 4588
}

// The CertificateVerify scheme the server signed with (see tls_cv_scheme).
@ quic_tls_cli_sig_scheme QuicTlsCli s__h → i {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_cv_scheme . s hs )
}

@ quic_tls_cli_verify QuicTlsCli s__h s server_name → i {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ? != ( _cli_hs_resumed . s hs ) 0 { ^ 0 } {}
    : i rc ( tls_cert_verify ( _cli_hs_cert_msg . s hs ) ( _cli_hs_cv_scheme . s hs ) ( _cli_hs_cv_sig . s hs ) ( _cli_hs_th_cert . s hs ) server_name )
    ^ ? == rc 0 0 42
}

@ quic_tls_cli_c_hs QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_c_hs . s hs )
}

@ quic_tls_cli_s_hs QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_s_hs . s hs )
}

@ quic_tls_cli_c_ap QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_c_ap . s hs )
}

@ quic_tls_cli_s_ap QuicTlsCli s__h → ( Vec u ) {
    : *QuicTlsCliImpl s ( __QuicTlsCli_ptr s__h )
    ^ ( _cli_hs_s_ap . s hs )
}
