// stdlib/std/tls.nu — a pure-NURL TLS 1.3 client (RFC 8446).
//
// No OpenSSL, no FFI beyond the libc TCP socket: the handshake crypto
// (X25519, ChaCha20-Poly1305, HKDF, SHA-256) is all pure NURL, so a
// program can open an authenticated, encrypted TLS 1.3 connection on a
// host with nothing installed — Linux, macOS, the BSDs, Windows.
//
// Cipher suites: TLS_AES_128_GCM_SHA256 and TLS_CHACHA20_POLY1305_SHA256
// with the X25519 group — between them accepted by essentially every
// modern TLS 1.3 server (OpenSSL, BoringSSL, nginx, the big CDNs).
//
// Surface:
//   ( tls_connect host port server_name )          → !TlsConn TlsErr  (verify-full)
//   ( tls_connect_insecure host port server_name ) → !TlsConn TlsErr  (no cert check)
//   ( tls_write conn bytes )                       → !v TlsErr
//   ( tls_read conn max )                          → !( Vec u ) TlsErr  ([] at EOF)
//   ( tls_read_into conn dst max )                 → !i TlsErr  (appended to dst; 0 at EOF)
//   ( tls_key_update conn request_peer )           → !v TlsErr  KeyUpdate (RFC 8446 §4.6.3)
//   ( tls_ktls conn )                              → i  record protection to the kernel
//                                                     (1 write, 2 read, 3 both; Linux 6.14+)
//   ( tls_ktls_default on )                        → v  every connection after its handshake
//                                                     (or NURL_KTLS=1)
//   ( tls_close conn )                             → v  close_notify + close the socket
//
// A TlsConn is a handle: every copy is the same connection, and its last
// owner releases it (closing the socket if tls_close has not).
//
// `tls_connect` is secure by default: it completes the handshake and then
// verifies the server certificate chain (see verify.nu) against the system
// trust store, failing with TlsBadCert otherwise. `tls_connect_insecure`
// is the encrypted-but-unauthenticated escape hatch. A `TlsClient`
// (tls_client_new) says how else to check the server, and which certificate
// to show one that asks; std/net's tcp_starttls_with takes it.

$ `stdlib/core/marker.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/hkdf.nu`
$ `stdlib/std/x25519.nu`
$ `stdlib/std/ecdsa_p256.nu`
$ `stdlib/std/chacha20poly1305.nu`
$ `stdlib/std/aes_gcm.nu`
$ `stdlib/std/mlkem.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/tls_ident.nu`
$ `stdlib/std/tls_verify.nu`
$ `stdlib/std/tls_wire.nu`

& `libc` @ nurl_tcp_connect in s host i port → i

& `c` @ nurl_monotonic_ns → i

// Fiber/reactor primitives (nurl_fiber_current, nurl_reactor_wait_*,
// nurl_tcp_get_fd / _timeout_ms / _set_nonblock). FFI-only module, so
// this import keeps tls.nu free of any stdlib/std/net.nu dependency —
// net.nu imports THIS module and dispatches its polymorphic TcpConn
// reads/writes to the pure TLS stack without an import cycle.
$ `stdlib/std/async_ffi.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`

// Park the current fiber until `raw`'s socket is readable (want = 0)
// or writable (want = 1), honouring the handle's configured timeout
// (0 = wait for ever, matching the blocking path's SO_RCVTIMEO
// semantics), or for at most `ms` when that is 0 or more (a read whose
// record is bounded as a whole, __fill). Returns T when the socket is
// ready, F on timeout or a missing fiber context.
// requires: `raw` is a live runtime TCP handle (it is read as one).
// SAFETY: only reads and waits: the runtime's record behind `raw` is the
// caller's, who keeps it open for the call.
raw @ _tls_io_wait i raw i want i ms0 → b {
    : i fd ( nurl_tcp_get_fd raw )
    : i ms ? >= ms0 0 ms0 ( nurl_tcp_timeout_ms raw )
    : i deadline ? != want 0 ( nurl_tcp_write_wait_ms raw ) ? > ms 0 ms - 0 1
    ? == deadline 0 { ^ F } {}
    : i rc ? != want 0 ( nurl_reactor_wait_write fd deadline ) ( nurl_reactor_wait_read fd deadline )
    ^ > rc 0
}

// Write all of `data` to the raw socket fd. Returns F on any error.
//
// Context-aware: on a fiber the socket is flipped non-blocking and an
// EAGAIN parks on the reactor until writable (the worker pthread stays
// free for other fibers); off a fiber the write blocks in the kernel,
// which is what a synchronous client wants.
// requires: `fd` is a live runtime TCP handle (it is read as one).
// SAFETY: the bytes sent are dp[off .. n) of `data`, which is borrowed for
// the call and not changed while the fiber is parked. `fd` as in
// _tls_io_wait.
raw @ _tls_sock_write i fd ( Vec u ) data → b {
    : *u dp ( vec_data [u] data )
    : i n ( vec_len [u] data )
    : b on_fiber != ( nurl_fiber_current ) 0
    ? on_fiber { ( nurl_tcp_set_nonblock fd 1 ) } {}
    : ~ i off 0
    ~ < off n {
        : i wn ( nurl_tcp_write fd # s + # i dp off - n off )
        ? <= wn 0 {
            : ~ b retry F
            ? & on_fiber == ( nurl_tcp_err_kind fd ) 7 {
                = retry ( _tls_io_wait fd 1 -1 )
            } {}
            ? retry {} { ^ F }
        } {
            = off + off wn
        }
    }
    ^ T
}

// `head` then `body` to the socket in one sendmsg per attempt
// (nurl_tcp_write2), parking a fiber while the socket is full.
// requires: `fd` is a live runtime TCP handle (it is read as one).
// SAFETY: as _tls_sock_write, over two Vecs: `off` counts through `head`
// first, and the first branch is taken only while it is inside it.
raw @ _tls_sock_write2 i fd ( Vec u ) head ( Vec u ) body → b {
    : *u hp ( vec_data [u] head )
    : *u bp ( vec_data [u] body )
    : i hn ( vec_len [u] head )
    : i bn ( vec_len [u] body )
    : i n + hn bn
    : b on_fiber != ( nurl_fiber_current ) 0
    ? on_fiber { ( nurl_tcp_set_nonblock fd 1 ) } {}
    : ~ i off 0
    ~ < off n {
        : i wn ? < off hn ( nurl_tcp_write2 fd # *u + # i hp off - hn off bp bn ) ( nurl_tcp_write fd # s + # i bp - off hn - n off )
        ? <= wn 0 {
            : ~ b retry F
            ? & on_fiber == ( nurl_tcp_err_kind fd ) 7 { = retry ( _tls_io_wait fd 1 -1 ) } {}
            ? retry {} { ^ F }
        } { = off + off wn }
    }
    ^ T
}

// ── transports ───────────────────────────────────────────────────
//
// A connection need not run over a runtime socket: one made over a
// TlsTransport (_tls_conn_over, tls_attach_over, tls_accept_over) reads
// and writes its records through it — std/net.nu adapts its transports
// to this, so TLS runs over a simulated network's sockets (std/net_sim.nu)
// as over the kernel's, without this file importing std/net.nu. Such a
// connection has no socket handle (tls_socket is 0) and never hands its
// keys to the kernel (kTLS); everything above the record layer — the
// handshakes, the ciphers, the session state — is the same code.
% TlsTransport [T] : Send Sync {
    // Append up to `max` bytes to `buf`: how many (> 0); 0 when the peer
    // has closed; -2 when the read timeout passed; -3, with `wait` F, when
    // nothing is there yet; -4 when the peer reset the connection; another
    // value < 0 for an error.
    @ tt_read T self ( Vec u ) buf i max b wait → i
    // All of `bytes`, or F.
    @ tt_write T self ( Vec u ) bytes → b
    // What of `bytes` from `off` fits now: how many (> 0), 0 when nothing
    // does; -2 when the write deadline passed; another value < 0 for an error.
    @ tt_try_write T self ( Vec u ) bytes i off → i
    // 1 when readable / writable as asked, 0 when `timeout_ms` passed first
    // (0 = poll, < 0 = no deadline), < 0 when it cannot wait.
    @ tt_wait_io T self b readable b writable i timeout_ms → i
    // The read timeout in ms (0: none) and the write deadline, absolute
    // monotonic ns (0: none) — what the handshake's deadline sets.
    @ tt_set_timeout T self i ms → v
    // The read timeout as it stands (ms, 0: none).
    @ tt_timeout_ms T self → i
    @ tt_set_write_deadline T self i ns → v
    // The write deadline as it stands (0: none).
    @ tt_write_deadline T self → i
    // The read side ends (a read that waits returns), with `both` the write
    // side too.
    @ tt_shutdown T self b both → v
    @ tt_close T self → v
    // The peer's address, "ip:port" — lent for as long as the transport.
    @ tt_peer T self → s
}

: TlsTransportBox { % TlsTransport t }

// requires: the word is given back, once, with __tt_release; the
// transport holds nothing that can reach the TlsConn over it.
// TODO(#248): the same known compromise as std/net's transport word.
// SAFETY: the count behind the word is the transport's one owner until
// __tt_release.
raw @ __tt_word sink %TlsTransport t → i {
    ^ ( shared_into_word [TlsTransportBox] ( shared_new [TlsTransportBox] @ TlsTransportBox { t } ) )
}

// requires: `w` came from __tt_word and is given back only this once.
// SAFETY: takes the count __tt_word gave, so the transport goes with its last
// owner.
raw @ __tt_release i w → v { : ( Shared TlsTransportBox ) _back ( shared_from_word [TlsTransportBox] w ) }

@ __tt i w → %TlsTransport { ^ . ( rcbox_ptr [TlsTransportBox] w ) t }

& `c` @ nurl_ktls_supported → i

& `c` @ nurl_ktls_set i conn i dir i cipher in *u key in *u iv i seq → i

& `c` @ nurl_ktls_send i conn i rtype in *u buf i n → i

& `c` @ nurl_ktls_recv i conn *u buf i n i nowait → i

unsafe & `c` @ nurl_ktls_rtype i conn → i

// Two-segment send: `b1[0..n1)` then `b2[0..n2)` through ONE
// sendmsg(2)/WSASend, returning the count written across both (short
// counts allowed; -1 = nothing written, err_kind set). With one segment
// empty it is exactly nurl_tcp_write. Declared here rather than in the
// compiler preamble, like the other stdlib-only runtime entry points
// (std/net.nu, which imports this file, writes with it as well).
unsafe & `c` @ nurl_tcp_write2 i conn in *u b1 i n1 in *u b2 i n2 → i

: | TlsErr {
    TlsConnect
    TlsHandshake
    TlsDecrypt
    TlsRead
    TlsWrite
    TlsClosed
    TlsAlert
    TlsProtocol
    TlsBadCipher
    TlsHRR
    TlsBadCert
}

@ tls_err_name TlsErr e → s {
    ^ ?? e {
        TlsConnect → `TlsConnect`
        TlsHandshake → `TlsHandshake`
        TlsDecrypt → `TlsDecrypt`
        TlsRead → `TlsRead`
        TlsWrite → `TlsWrite`
        TlsClosed → `TlsClosed`
        TlsAlert → `TlsAlert`
        TlsProtocol → `TlsProtocol`
        TlsBadCipher → `TlsBadCipher`
        TlsHRR → `TlsHRR`
        TlsBadCert → `TlsBadCert`
    }
}

// Live connection state. Vec fields are reassigned as keys rotate
// (handshake → application) and as buffers are consumed. Sealed (`raw`):
// `fd` is a runtime socket handle its drop closes, and the record layer
// trusts the keys, ivs and buffers to be the ones it set — a state built
// or changed field by field outside `unsafe` code could name any memory.
raw : TlsConnImpl {
    i fd
    i owns_fd  // 1 until tls_close closes the socket
    i tw  // a TlsTransport's word when the connection runs over one; 0: over `fd`
    i read_nowait  // one try-read call must not park on partial records
    ( Vec u ) rxbuf  // raw socket bytes not yet split into records
    ( Vec u ) hsbuf  // decrypted handshake bytes not yet a full message
    ( Vec u ) appbuf  // decrypted application bytes for the caller
    ( Vec u ) s_key
    ( Vec u ) s_iv
    ( Vec u ) c_key
    ( Vec u ) c_iv
    // The AES-GCM keys of s_key / c_key, prepared once per traffic secret
    // (round keys, GHASH powers) — null unless the suite is AES-GCM.
    AesGcmKey s_gk
    AesGcmKey c_gk
    // Outgoing records are built and sealed in place here, one write's
    // worth at a time; it keeps its capacity across writes.
    ( Vec u ) txbuf
    // kTLS (opt-in, Linux): where each key direction's records are
    // protected — 0 here, 1 by the kernel as TX, 2 by the kernel as RX —
    // for the server's write keys (s_*) and the client's (c_*).
    i ktls_s
    i ktls_c
    i ktls_want  // 1 once a handover was asked for: a read side that
    // could not go yet (rxbuf held a record) goes when rxbuf drains
    i server  // 1 on the accepting side
    ( Vec u ) s_secret  // retained TLS 1.3 traffic secrets for KeyUpdate
    ( Vec u ) c_secret
    i update_pending  // peer requested our next write-key generation
    i fatal_alert  // queued protocol failure, emitted before closing
    i s_seq
    i c_seq
    i enc_read  // 1 once server records are encrypted
    i established
    i closed
    ( Vec u ) cert_msg  // raw Certificate handshake message (full chain)
    ( Vec u ) cv_sig  // CertificateVerify signature
    ( Vec u ) th_cert  // transcript hash through Certificate (for CertVerify)
    i cv_scheme  // CertificateVerify SignatureScheme
    i cipher  // 0 = ChaCha20-Poly1305, 1 = AES-128-GCM
    i version  // 13 = TLS 1.3, 12 = TLS 1.2
    ( Vec u ) kx_p256  // P-256 ephemeral private key (empty if X25519 chosen)
    ( Vec u ) kx_mlkem  // ML-KEM-768 decapsulation key (empty unless the
    // hybrid group is chosen)
    i kx_group  // negotiated group: 4588 X25519MLKEM768, 29 x25519,
    // 23 secp256r1, 0 before the handshake reaches it
    ( Vec u ) alpn_sel  // ALPN protocol the server selected (empty if none)
    // ── session resumption (RFC 8446 §4.6.1 / §4.2.11) ──
    i resumed  // 1 when this connection came up from a PSK ticket
    ( Vec u ) res_master  // resumption_master_secret, set when the handshake
    // completes; the PSK of every ticket on this connection derives from it
    ( Vec u ) res_early  // client scratch: early_secret(PSK) while offering
    ( Vec u ) tk_ticket  // newest ticket (to offer next time / being offered)
    ( Vec u ) tk_psk  // its PSK
    i tk_age_add  // its ticket_age_add
    i tk_lifetime  // its ticket_lifetime, seconds
    i tk_received_ms  // wall clock (ms) when it arrived
    i hs_deadline_ns  // absolute monotonic ns bounding the handshake's
    // reads and writes (tls_attach_full_until), and after it the record
    // reads (_tls_set_read_deadline); 0 = none
    i rd_timeout_ms  // under a read deadline: the socket's own timeout,
    // which still bounds each wait (0: none)
    i rd_on  // 1: hs_deadline_ns is a read deadline (_tls_set_read_deadline).
    // __tls_arm gives the socket what is left of it as its timeout, which
    // the runtime shares between reads and writes; a write gives the
    // socket its own timeout back first (__tls_unarm)
    i read_timed_out  // 1: the last read failed on time (a timeout or a
    // deadline), not on the connection (_tls_read_timed_out); 2: a read
    // that does not wait found nothing on the transport yet
    i rec_end_ns  // the bound of the record at rxbuf's front, once part
    // of it had to be waited for (__tls_rec_wait); 0 = none yet
}

// The socket is the one raw part: a connection nobody tls_close'd is
// closed by its last owner (without a close_notify — that alert is
// tls_close's, said at a point of the caller's choosing).
% Drop TlsConnImpl {
    @ drop TlsConnImpl c → v {
        ? != . c tw 0 {
            ( tt_close ( __tt . c tw ) )
            ( __tt_release . c tw )
        } {
            ? != . c owns_fd 0 { ( nurl_tcp_close . c fd ) } {}
        }
    }
}

// A TlsConn is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same connection, and the last owner releases it.
: TlsConn { ( Shared TlsConnImpl ) ctl }

// Its drop closes something the outside world sees (stdlib/core/marker.nu).
% Resource TlsConn {}

@ TlsConn_share TlsConn h → TlsConn { ^ @ TlsConn { ( shared_clone [TlsConnImpl] . h ctl ) } }

@ TlsConn_drop sink TlsConn h → v {}

@ __TlsConn_ptr TlsConn h → *TlsConnImpl { ^ ( shared_ptr [TlsConnImpl] . h ctl ) }

// The state in place, for the stdlib's own transport layer (std/net.nu).
@ _tls_ptr TlsConn h → *TlsConnImpl { ^ ( shared_ptr [TlsConnImpl] . h ctl ) }

// The connection as a word, for a holder that is not a handle itself
// (std/net.nu's TcpConn keeps one): one more owner, which
// `_tls_word_release` gives back.
// requires: the word is given back, once, with _tls_word_release.
// SAFETY: the clone's count goes into the word, one owner more until
// _tls_word_release.
raw @ _tls_word TlsConn h → i { ^ ( shared_into_word [TlsConnImpl] ( shared_clone [TlsConnImpl] . h ctl ) ) }

// requires: `w` came from _tls_word and is given back only this once.
// SAFETY: takes the count _tls_word gave.
raw @ _tls_word_release i w → v { : ( Shared TlsConnImpl ) _back ( shared_from_word [TlsConnImpl] w ) }

// ── the record layer for whoever is handed a connection ───────────
//
// std/net.nu reads, writes and closes connections of which some may be TLS
// ones, and most programs that use it never make one. So it asks an object, the
// connection's side (_tls_side), which is there from the first connection made
// on: the client's from _tls_conn_new, the server's from its handshake
// (std/tls_server.nu). What a program does not make it does not hold: without
// that a plain TCP client was four fifths ciphers.
% TlsSide [T] : Send Sync {
    // tls_read_into, tls_try_read_into, …: this side's.
    @ ts_read_into T self TlsConn c ( Vec u ) dst i max → !i TlsErr
    @ ts_try_read_into T self TlsConn c ( Vec u ) dst i max → !i TlsErr
    @ ts_write T self TlsConn c ( Vec u ) data → !v TlsErr
    @ ts_write2 T self TlsConn c ( Vec u ) head ( Vec u ) body → !v TlsErr
    @ ts_prepare_write T self TlsConn c ( Vec u ) data → !( Vec u ) TlsErr
    @ ts_prepare_write2_to T self TlsConn c ( Vec u ) out ( Vec u ) head ( Vec u ) body → !v TlsErr
    // Records the connection owes its peer (a key update, an alert), onto `out`.
    @ ts_control_to T self TlsConn c ( Vec u ) out → v
    @ ts_ktls_tx_ready T self TlsConn c → b
    @ ts_close T self TlsConn c → v
}

: TlsSideBox { % TlsSide side }

: i TLS_CLIENT_SIDE 21  // the publish-once slots (std/tls_server.nu lists them)
: i TLS_SERVER_SIDE 22

// The one object of a side, for all connections.
@ _tls_side_publish i slot sink %TlsSide side → v {
    : *TlsSideBox _there ( shared_publish_once [TlsSideBox] slot ( shared_new [TlsSideBox] @ TlsSideBox { side } ) )
}

// The side that made `h`, lent.
@ _tls_side TlsConn h → %TlsSide {
    ^ . ( shared_published [TlsSideBox] ? != . ( __TlsConn_ptr h ) server 0 TLS_SERVER_SIDE TLS_CLIENT_SIDE ) side
}

: TlsClientSide { b any }

% TlsSide TlsClientSide {
    @ ts_read_into TlsClientSide self TlsConn c ( Vec u ) dst i max → !i TlsErr { ^ ( tls_read_into c dst max ) }
    @ ts_try_read_into TlsClientSide self TlsConn c ( Vec u ) dst i max → !i TlsErr { ^ ( tls_try_read_into c dst max ) }
    @ ts_write TlsClientSide self TlsConn c ( Vec u ) data → !v TlsErr { ^ ( tls_write c data ) }
    @ ts_write2 TlsClientSide self TlsConn c ( Vec u ) head ( Vec u ) body → !v TlsErr { ^ ( tls_write2 c head body ) }
    @ ts_prepare_write TlsClientSide self TlsConn c ( Vec u ) data → !( Vec u ) TlsErr { ^ ( tls_prepare_write c data ) }
    @ ts_prepare_write2_to TlsClientSide self TlsConn c ( Vec u ) out ( Vec u ) head ( Vec u ) body → !v TlsErr { ^ ( tls_prepare_write2_to c out head body ) }
    @ ts_control_to TlsClientSide self TlsConn c ( Vec u ) out → v {
        : ~ * TlsConnImpl st ( __TlsConn_ptr c )
        ( _tls_control_to . st 0 out 1 )
    }
    @ ts_ktls_tx_ready TlsClientSide self TlsConn c → b { ^ ( tls_ktls_tx_ready c ) }
    @ ts_close TlsClientSide self TlsConn c → v { ( tls_close c ) }
}

// A connection over socket `raw`. The connection owns the socket from
// here: tls_close closes it, or else the last owner does. A `raw` of 0 is
// no socket (a connection state built for a test).
// requires: `raw` is 0 or a live runtime TCP handle nothing else closes.
// SAFETY: the state is a zeroed box of its own, for which every field is
// empty and valid, and each Vec is stored over such an empty one. The socket
// is owned from here, which is why nothing else may close it.
raw @ _tls_conn_new i raw → TlsConn {
    ? == 0 ( once_published TLS_CLIENT_SIDE ) { ( _tls_side_publish TLS_CLIENT_SIDE ( dyn TlsSide @ TlsClientSide { T } ) ) } {}
    : ( Shared TlsConnImpl ) c__box ( shared_zero [TlsConnImpl] )
    : *TlsConnImpl c ( shared_ptr [TlsConnImpl] c__box )
    = . c fd raw
    = . c read_nowait 0
    = . c s_secret ( vec_new [u] )
    = . c c_secret ( vec_new [u] )
    = . c update_pending 0
    = . c fatal_alert 0
    = . c rxbuf ( vec_new [u] )
    = . c hsbuf ( vec_new [u] )
    = . c appbuf ( vec_new [u] )
    = . c s_key ( vec_new [u] )
    = . c s_iv ( vec_new [u] )
    = . c c_key ( vec_new [u] )
    = . c c_iv ( vec_new [u] )
    = . c txbuf ( vec_new [u] )
    = . c s_seq 0
    = . c c_seq 0
    = . c enc_read 0
    = . c established 0
    = . c closed 0
    = . c cert_msg ( vec_new [u] )
    = . c cv_sig ( vec_new [u] )
    = . c th_cert ( vec_new [u] )
    = . c cv_scheme 0
    = . c cipher 0
    = . c version 13
    = . c kx_p256 ( vec_new [u] )
    = . c kx_mlkem ( vec_new [u] )
    = . c kx_group 0
    = . c alpn_sel ( vec_new [u] )
    = . c resumed 0
    = . c res_master ( vec_new [u] )
    = . c res_early ( vec_new [u] )
    = . c tk_ticket ( vec_new [u] )
    = . c tk_psk ( vec_new [u] )
    = . c tk_age_add 0
    = . c tk_lifetime 0
    = . c tk_received_ms 0
    = . c owns_fd ? > raw 0 1 0
    ^ @ TlsConn { c__box }
}

// A connection over transport `t`, which it now owns: tls_close closes
// it, or else the last owner does (tt_close, then the transport goes).
@ _tls_conn_over sink %TlsTransport t → TlsConn {
    : TlsConn h ( _tls_conn_new 0 )
    = . ( __TlsConn_ptr h ) tw ( __tt_word t )
    ^ h
}

// The connection's I/O knobs, through its transport or on its socket.
@ _tls_io_timeout TlsConnImpl c i ms → v {
    ? != . c tw 0 { ( tt_set_timeout ( __tt . c tw ) ms ) } { ( nurl_tcp_set_timeout . c fd ms ) }
}

@ _tls_io_write_deadline TlsConnImpl c i ns → v {
    ? != . c tw 0 { ( tt_set_write_deadline ( __tt . c tw ) ns ) } { ( nurl_tcp_set_write_deadline . c fd ns ) }
}

// Every record read from here on is bounded by the monotonic time
// `at_ns` as a whole, however many socket reads its bytes take (0: no
// longer). Each wait is still bounded by the socket's own timeout
// `timeout_ms` (0: none), whichever is sooner. For std/net.nu's
// tcp_set_read_deadline, which gives the timeout back when it clears.
@ _tls_set_read_deadline TlsConn c__h i at_ns i timeout_ms → v {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    = . c hs_deadline_ns at_ns
    = . c rd_timeout_ms ? > at_ns 0 timeout_ms 0
    = . c rd_on ? > at_ns 0 1 0
    // (cleared: the socket's own timeout again, which std/net.nu sets)
}

// No read and no write goes on past the monotonic time `at_ns`, however many
// records and waits it takes (0: no longer); `timeout_ms` still bounds each
// wait (0: none).
@ tls_set_deadline TlsConn c__h i at_ns i timeout_ms → v {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ( _tls_set_read_deadline c__h at_ns timeout_ms )
    ( _tls_io_write_deadline . c 0 at_ns )
    ? <= at_ns 0 { ( _tls_io_timeout . c 0 timeout_ms ) } {}
}

// Before a write under a read deadline: the socket's own timeout, not
// what __tls_arm left of the deadline for the last read. The runtime
// keeps one timeout for both directions (SO_RCVTIMEO and SO_SNDTIMEO, and
// a parked fiber's wait either way), so a read deadline would otherwise
// shorten a later blocking write, and a write that could not finish in
// that time would close the connection. The next read arms it again.
@ __tls_unarm TlsConnImpl c → v {
    ? != . c rd_on 0 { ( _tls_io_timeout c . c rd_timeout_ms ) } {}
}

// The same, for std/net.nu's tcp_sendfile, which writes a kTLS
// connection's socket itself.
@ _tls_write_timeout TlsConn c__h → v { ( __tls_unarm . ( __TlsConn_ptr c__h ) 0 ) }

// Bytes that arrived and no read has returned yet: a record partly
// here, or records not yet read. A read that timed out with some of a
// record here has begun to receive what comes next, though it could not
// return any of it.
@ _tls_rx_pending TlsConn c__h → b {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ | > ( vec_len [u] . c rxbuf ) 0 > ( vec_len [u] . c appbuf ) 0
}

// Did the last read fail on time — the socket's timeout, a record's
// bound or a read deadline — rather than on the connection? For
// std/net.nu, which reports that as NetTimeout.
@ _tls_read_timed_out TlsConn c__h → b { ^ == . ( __TlsConn_ptr c__h ) read_timed_out 1 }

// Did the last read over a transport fail because the peer reset it? (On a
// socket the runtime's error kind says it.)
@ _tls_read_reset TlsConn c__h → b { ^ == . ( __TlsConn_ptr c__h ) read_timed_out 3 }

// One read waits at most the socket's timeout as a whole, as a plain
// read waits at most that long for its one receive: counted from the
// read's first wait, the bound spans every wait after it — for the
// first byte, for the rest of a record that came in pieces, for the next
// record after one the read consumed. What is left of it in ms (0:
// spent), or -1 with no such bound (no timeout, or a deadline, which
// __tls_arm keeps). A read starts it afresh (_tls_read_into_in,
// _read_record), so a peer that sends a record a byte at a time, each
// inside the timeout, no longer holds a read for as long as it keeps
// them coming; a read that times out leaves the record's bytes in place,
// and the next read — a retry — has its own timeout to finish it in. The
// clock is read only before a wait, never while data is there. (A
// connection over a transport keeps its transport's timeouts:
// __fill_tt.)
@ __tls_rec_wait inout TlsConnImpl c i raw → i {
    ? > . c hs_deadline_ns 0 { ^ -1 } {}
    : i to ( nurl_tcp_timeout_ms raw )
    ? <= to 0 { ^ -1 } {}
    : i now ( nurl_monotonic_ns )
    ? == . c rec_end_ns 0 { = . c rec_end_ns + now * to 1000000 } {}
    : i left_ns - . c rec_end_ns now
    ? <= left_ns 0 { ^ 0 } {}
    ^ / + left_ns 999999 1000000
}

// Wait until `raw` is readable: for `wl` ms when 0 or more, else for the
// socket's timeout (none: for ever). A fiber parks on the reactor; a
// thread polls. F: the time ran out.
@ __tls_rx_wait i raw b on_fiber i wl → b {
    ? on_fiber { ^ ( _tls_io_wait raw 0 wl ) } {}
    : i to ( nurl_tcp_timeout_ms raw )
    ^ > ( nurl_tcp_wait_io raw 1 ? >= wl 0 wl ? > to 0 to -1 ) 0
}

// Under a deadline, the socket's timeout for the next wait: what is left
// of the deadline, or the socket's own timeout when that is sooner. F:
// the deadline has passed. (No deadline: T, nothing touched.)
// Rounded UP, plus the 1 ms the reactor's millisecond clock can fire
// early by; a wait that ends early all the same is waited out
// (__tls_wait_left). So a read that times out has really reached the
// deadline, which is how the caller tells a timeout from a failure.
@ __tls_arm TlsConnImpl c → b {
    ? <= . c hs_deadline_ns 0 { ^ T } {}
    : i left_ns - . c hs_deadline_ns ( nurl_monotonic_ns )
    ? <= left_ns 0 { ^ F } {}
    : ~ i ms + / + left_ns 999999 1000000 1
    ? & > . c rd_timeout_ms 0 < . c rd_timeout_ms ms { = ms . c rd_timeout_ms } {}
    ( _tls_io_timeout c ms )
    ^ T
}

// A thread's read that timed out before its deadline: wait for what is
// left. A system may end a socket's wait early by the clock the deadline
// is kept in (Windows counts it in ticks of up to 15.6 ms, and the one
// under way counts as whole). T: read again, or find the deadline passed
// (__tls_arm). F: the read has timed out: the deadline is here, or the
// connection's own read timeout was the sooner of the two; or the socket
// cannot be waited on.
@ __tls_wait_left TlsConnImpl c → b {
    ? <= . c hs_deadline_ns 0 { ^ F } {}
    ? & > . c rd_timeout_ms 0 == ( nurl_tcp_timeout_ms . c fd ) . c rd_timeout_ms { ^ F } {}
    : i left_ns - . c hs_deadline_ns ( nurl_monotonic_ns )
    ? <= left_ns 0 { ^ F } {}
    ^ >= ( nurl_tcp_wait_io . c fd 1 / + left_ns 999999 1000000 ) 0
}

// Over a transport rather than a socket (std/net.nu asks, to send a
// connection's knobs the right way).
@ tls_over_transport TlsConn c__h → b { ^ != . ( __TlsConn_ptr c__h ) tw 0 }

// The read timeout of a connection over a transport (ms; 0 = none).
@ tls_transport_set_timeout TlsConn c__h i ms → v {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ? != . c tw 0 { ( tt_set_timeout ( __tt . c tw ) ms ) } {}
}

// The read timeout of a connection over a transport (ms, 0: none).
@ tls_transport_timeout_ms TlsConn c__h → i {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ? != . c tw 0 ( tt_timeout_ms ( __tt . c tw ) ) 0
}

// The other knobs of a connection over a transport, for std/net.nu: each does
// nothing over a socket (a wait: -1).
@ tls_transport_try_write TlsConn c__h ( Vec u ) wire i off → i {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ? == . c tw 0 { ^ -1 } {}
    ( __tls_unarm . c 0 )
    ^ ( tt_try_write ( __tt . c tw ) wire off )
}

@ tls_transport_wait_io TlsConn c__h b readable b writable i timeout_ms → i {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ? != . c tw 0 ( tt_wait_io ( __tt . c tw ) readable writable timeout_ms ) -1
}

@ tls_transport_set_write_deadline TlsConn c__h i ns → v {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ? != . c tw 0 { ( tt_set_write_deadline ( __tt . c tw ) ns ) } {}
}

@ tls_transport_write_deadline TlsConn c__h → i {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ? != . c tw 0 ( tt_write_deadline ( __tt . c tw ) ) 0
}

@ tls_transport_shutdown TlsConn c__h b both → v {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ? != . c tw 0 { ( tt_shutdown ( __tt . c tw ) both ) } {}
}

// Did the last read end because nothing was there yet (read_nowait)?
@ tls_transport_would_block TlsConn c__h → b {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ & != . c tw 0 == . c read_timed_out 2
}

// The peer of a connection over a transport ("" over a socket).
@ tls_transport_peer TlsConn c__h → s {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ? != . c tw 0 { ^ ( tt_peer ( __tt . c tw ) ) } {}
    ^ ``
}

// All of `data` out: through the transport, or to the socket.
@ _tls_send TlsConnImpl c ( Vec u ) data → b {
    ( __tls_unarm c )
    ? != . c tw 0 { ^ ( tt_write ( __tt . c tw ) data ) } {}
    ^ ( _tls_sock_write . c fd data )
}

// `head` then `body` out, as one stream.
@ _tls_send2 TlsConnImpl c ( Vec u ) head ( Vec u ) body → b {
    ( __tls_unarm c )
    ? != . c tw 0 {
        : %TlsTransport t ( __tt . c tw )
        ^ & ( tt_write t head ) ( tt_write t body )
    } {}
    ^ ( _tls_sock_write2 . c fd head body )
}

// Constant-time all-zero test (OR-accumulate every byte; no early exit). An
// empty vector counts as zero. Used to reject a degenerate ECDHE secret.
@ _all_zero ( Vec u ) v → b {
    : i n ( vec_len [u] v )
    ? == n 0 { ^ T } {}
    : ~ i acc 0
    : ~ i k 0
    ~ < k n { = acc | acc ( _t_bget v k ) = k + k 1 }
    ^ == acc 0
}

// X25519MLKEM768 (RFC 9370 group 0x11ec): turn the server's 1120-byte
// key_share into the 64-byte secret the key schedule consumes.
//
// The server share is `ML-KEM-768 ciphertext (1088) ‖ X25519 public key
// (32)`, and the result is `ML-KEM shared secret ‖ X25519 shared secret`
// in the same order.
//
// Decapsulation cannot report failure — that is the point of ML-KEM's
// implicit rejection, which returns an unpredictable key rather than an
// error so an attacker learns nothing from probing. A wrong ciphertext
// therefore surfaces here as a handshake that fails at Finished, which
// is exactly the intended behaviour.
//
// The X25519 half still gets RFC 8446 §7.4.2's all-zero check on its
// own. Checking only the concatenation would not do: a low-order peer
// point makes the X25519 half all-zero while the ML-KEM half stays
// random, so the pair looks fine and the classical half is silently
// worthless. Returning an empty vector here makes the caller's
// `_all_zero` test fail closed.
@ __hybrid_shared ( Vec u ) dk ( Vec u ) priv ( Vec u ) spub → ( Vec u ) {
    : ( Vec u ) ct ( bytes_slice spub 0 1088 )
    : ( Vec u ) xpub ( bytes_slice spub 1088 1120 )
    : ( Vec u ) xs ( x25519 priv xpub )
    ? ( _all_zero xs ) {
        ^ ( vec_new [u] )
    } {}
    : ( Vec u ) out ( mlkem_decaps 768 dk ct )
    ( bytes_extend_bytes out xs )
    ^ out
}

// RFC 8446 §4.1.3 downgrade sentinel: a TLS 1.3-capable client that ends up
// on TLS 1.2 must abort if the last 8 bytes of the 32-byte server random are
// "DOWNGRD" + 0x01 (1.2) or + 0x00 (1.1/below) — the server is signalling a
// forced downgrade by an active attacker.
@ __downgrade_sentinel ( Vec u ) srand → b {
    ? < ( vec_len [u] srand ) 32 { ^ F } {}
    : ~ b m T
    ? != ( _t_bget srand 24 ) 68 { = m F } {}  // 'D'
    ? != ( _t_bget srand 25 ) 79 { = m F } {}  // 'O'
    ? != ( _t_bget srand 26 ) 87 { = m F } {}  // 'W'
    ? != ( _t_bget srand 27 ) 78 { = m F } {}  // 'N'
    ? != ( _t_bget srand 28 ) 71 { = m F } {}  // 'G'
    ? != ( _t_bget srand 29 ) 82 { = m F } {}  // 'R'
    ? != ( _t_bget srand 30 ) 68 { = m F } {}  // 'D'
    : i last ( _t_bget srand 31 )
    ? & != last 0 != last 1 { = m F } {}
    ^ m
}

// ── socket record I/O ─────────────────────────────────────────────
// Ensure rxbuf holds at least `n` bytes, reading from the socket.
//
// Context-aware: on a fiber the socket is non-blocking and an EAGAIN
// parks on the reactor until readable — the worker pthread stays free,
// so a fiber HTTP-over-TLS server multiplexes its connections instead
// of pinning one worker per idle keep-alive conn. Off a fiber the raw
// blocking read is what a synchronous client wants (SO_RCVTIMEO still
// bounds it; the reactor deadline mirrors that via _tls_io_wait).
// __fill over a transport: the same deadline, the same answers.
@ __fill_tt inout TlsConnImpl c i n → !i TlsErr {
    : %TlsTransport t ( __tt . c tw )
    = . c read_timed_out 0
    ~ < ( vec_len [u] . c rxbuf ) n {
        // (what is left of a deadline, before every read that may wait:
        // see __fill)
        ? == . c read_nowait 0 {
            ? ! ( __tls_arm c ) {
                = . c read_timed_out 1
                ^ @ !i TlsErr { F # TlsErr TlsRead }
            } {}
        } {}
        : i got ( tt_read t . c rxbuf 16384 == . c read_nowait 0 )
        ? < got 0 {
            // (-2: the transport's read timeout)
            ? == got -2 { = . c read_timed_out 1 } {}
            // (nothing there yet, for a read that does not wait)
            ? == got -3 { = . c read_timed_out 2 } {}
            ? == got -4 { = . c read_timed_out 3 } {}
            ^ @ !i TlsErr { F # TlsErr TlsRead }
        } {}
        ? == got 0 { ^ @ !i TlsErr { F # TlsErr TlsClosed } } {}
    }
    ^ @ !i TlsErr { T 1 }
}

@ __fill inout TlsConnImpl c i n → !i TlsErr {
    ? != . c tw 0 { ^ ( __fill_tt c n ) } {}
    : i raw . c fd
    : b on_fiber != ( nurl_fiber_current ) 0
    ? & on_fiber == . c read_nowait 0 { ( nurl_tcp_set_nonblock raw 1 ) } {}
    = . c read_timed_out 0
    ~ < ( vec_len [u] . c rxbuf ) n {
        // Under a deadline (a handshake's, or a read deadline) every
        // socket read and every wait gets what is left of it as its
        // timeout — SO_RCVTIMEO on a thread, the reactor deadline on a
        // fiber (both read nurl_tcp_set_timeout) — taken afresh each
        // time, so the whole, not each read, is bounded: a record whose
        // bytes trickle in cannot outlast it (__tls_arm). Without one, a
        // record partly here is bounded by the socket's timeout as a
        // whole (__tls_rec_wait). A read that does not wait
        // (read_nowait: tcp_try_read_into) is not bounded by it: what is
        // here is read, even past the deadline.
        ? == . c read_nowait 0 {
            ? ! ( __tls_arm c ) {
                = . c read_timed_out 1
                ^ @ !i TlsErr { F # TlsErr TlsRead }
            } {}
        } {}
        ? & ! on_fiber == . c read_nowait 0 {
            // a thread's blocking read: the first one has the socket's
            // timeout (SO_RCVTIMEO), the bound's whole; a later one
            // waits first, for at most what is left of it
            : b first == . c rec_end_ns 0
            : i wl ( __tls_rec_wait c raw )
            ? & >= wl 0 ! first {
                ? | == wl 0 <= ( nurl_tcp_wait_io raw 1 wl ) 0 {
                    = . c read_timed_out 1
                    ^ @ !i TlsErr { F # TlsErr TlsRead }
                } {}
            } {}
        } {}
        // Read straight into rxbuf's spare capacity — the previous
        // per-fill 16 KB scratch Vec + copy-append + free was pure
        // overhead on the record hot path (once per record read, i.e.
        // once per keep-alive HTTPS request). Capacity settles at
        // ~len+16 K and is reused for the connection's lifetime.
        ( vec_reserve [u] . c rxbuf 16384 )
        : i len ( vec_len [u] . c rxbuf )
        : *u p ( vec_data [u] . c rxbuf )
        : s pbuf # s + # i p len
        : ~ i got ? != . c read_nowait 0 ( nurl_tcp_read_nowait raw pbuf 16384 ) ( nurl_tcp_read raw pbuf 16384 )
        : ~ b timed_out F
        : ~ i at len
        ~ & == . c read_nowait 0 & ! timed_out & on_fiber & < got 0 == ( nurl_tcp_err_kind raw ) 7 {
            // (a wake whose bytes another reader took waits again: with
            // what is left now)
            : i wl ( __tls_rec_wait c raw )
            ? & & ( __tls_arm c ) != wl 0 ( _tls_io_wait raw 0 wl ) {
                // Parked: another fiber holding this connection may have
                // read into rxbuf meanwhile and moved it, so the place to
                // read into is taken again, not the one from before.
                ( vec_reserve [u] . c rxbuf 16384 )
                = at ( vec_len [u] . c rxbuf )
                = got ( nurl_tcp_read raw # s + # i ( vec_data [u] . c rxbuf ) at 16384 )
            } { = timed_out T }
        }
        ? < got 0 {
            ? | timed_out == ( nurl_tcp_err_kind raw ) 7 {
                // (A thread's read only: a fiber's wait keeps the
                // deadline's own clock.)
                ? && && ! timed_out == . c read_nowait 0 ( __tls_wait_left c ) { continue } {}
                = . c read_timed_out 1
            } {}
            ^ @ !i TlsErr { F # TlsErr TlsRead }
        } {}
        ? == got 0 { ^ @ !i TlsErr { F # TlsErr TlsClosed } } {}
        : b _ok ( vec_set_len [u] . c rxbuf + at got )
    }
    ^ @ !i TlsErr { T 1 }
}

// Drop the first `n` bytes of rxbuf (consume them). In place: shift the
// tail down and shrink len — the old slice-copy allocated (and freed) a
// fresh Vec per consumed record. The tail is empty in the common case
// (one record per read), so the memmove is usually zero bytes.
@ __consume inout TlsConnImpl c i n → v {
    : ( Vec u ) buf . c rxbuf
    : i total ( vec_len [u] buf )
    ? >= n total { ( vec_clear [u] buf ) ^ v } {}
    : i remaining - total n
    : *u p ( vec_data [u] buf )
    ( nurl_memmove # s p # s # *u + # i p n remaining )
    : b _ok ( vec_set_len [u] buf remaining )
}

// Record = type(1) ver(2) length(2) body. Returns (type, body); body is
// an owned slice.
: TlsRecord { i rtype ( Vec u ) body }

@ _read_record inout TlsConnImpl c → !TlsRecord TlsErr {
    // (a read of its own: its own bound, __tls_rec_wait)
    = . c rec_end_ns 0
    : !i TlsErr h ( __fill c 5 )
    ?? h { T _ → {} F e → { ^ @ !TlsRecord TlsErr { F e } } }
    : i rtype ( _t_bget . c rxbuf 0 )
    : i len ( _rdint . c rxbuf 3 2 )
    : !i TlsErr b ( __fill c + 5 len )
    ?? b { T _ → {} F e → { ^ @ !TlsRecord TlsErr { F e } } }
    : ( Vec u ) body ( bytes_slice . c rxbuf 5 + 5 len )
    ( __consume c + 5 len )
    ^ @ !TlsRecord TlsErr { T @ TlsRecord { rtype body } }
}

// Build the per-record nonce: static IV with the 64-bit sequence number
// XORed into the low 8 bytes.
@ _nonce ( Vec u ) iv i seq → ( Vec u ) {
    : ( Vec u ) n ( vec_with_cap [u] 12 )
    : ~ i k 0
    ~ < k 12 { ( vec_push [u] n # u ( _t_bget iv k ) ) = k + k 1 }
    : ~ i b 0
    ~ < b 8 {
        : i sb & >> seq * 8 - 7 b 255
        ( vec_set [u] n + 4 b # u ^^ ( _t_bget n + 4 b ) sb )
        = b + b 1
    }
    ^ n
}

// AEAD-open one record body (ct‖tag) — already a copy, on the
// handshake's path — under the keys the peer writes with (`peer` 0: the
// server's, a client connection's read side; 1: the client's) → the
// inner plaintext. The application-data path opens in place instead
// (__open_front).
@ _tls_open_body inout TlsConnImpl c i peer ( Vec u ) body → ?( Vec u ) {
    : ( Vec u ) aad ( vec_with_cap [u] 5 )
    ( vec_push [u] aad # u 23 )
    ( vec_push [u] aad # u 3 )
    ( vec_push [u] aad # u 3 )
    ( _tls_u16 aad ( vec_len [u] body ) )
    ? == peer 0 {
        : ( Vec u ) nonce ( _nonce . c s_iv . c s_seq )
        = . c s_seq + . c s_seq 1
        ? == . c cipher 1 { ^ ( aes_gcm_open . c s_gk nonce aad body ) } {}
        ^ ( aead_decrypt . c s_key nonce aad body )
    } {}
    : ( Vec u ) nonce ( _nonce . c c_iv . c c_seq )
    = . c c_seq + . c c_seq 1
    ? == . c cipher 1 { ^ ( aes_gcm_open . c c_gk nonce aad body ) } {}
    ^ ( aead_decrypt . c c_key nonce aad body )
}

// AEAD-decrypt one record body under the server's keys → inner plaintext.
@ __decrypt_record inout TlsConnImpl c ( Vec u ) body → ?( Vec u ) {
    ^ ( _tls_open_body c 0 body )
}

// The next whole record in rxbuf, left at its front: Ok(its length on
// the wire, header included). Nothing is copied out of it.
@ __rec_front inout TlsConnImpl c → !i TlsErr {
    : !i TlsErr h ( __fill c 5 )
    ?? h { T _ → {} F e → { ^ @ !i TlsErr { F e } } }
    : i len ( _rdint . c rxbuf 3 2 )
    : !i TlsErr b ( __fill c + 5 len )
    ?? b { T _ → {} F e → { ^ @ !i TlsErr { F e } } }
    ^ @ !i TlsErr { T + 5 len }
}

// Open the TLS 1.3 record at the front of rxbuf (`rlen` bytes) in place,
// under the keys `peer` writes with: its inner plaintext is then
// rxbuf[5, 5 + plen), padding and type byte stripped (RFC 8446 §5.4).
// Returns plen · 256 + the content type — type 0 for a record that is
// all padding — or -1 for one that does not authenticate.
@ __open_front inout TlsConnImpl c i peer i rlen → i {
    : ~ b ok F
    ? == peer 0 {
        = ok ? == . c cipher 1 ( aes_gcm_open_in . c s_gk . c s_iv . c s_seq . c rxbuf 0 5 rlen ) ( chacha20poly1305_open_in . c s_key . c s_iv . c s_seq . c rxbuf 0 5 rlen )
        = . c s_seq + . c s_seq 1
    } {
        = ok ? == . c cipher 1 ( aes_gcm_open_in . c c_gk . c c_iv . c c_seq . c rxbuf 0 5 rlen ) ( chacha20poly1305_open_in . c c_key . c c_iv . c c_seq . c rxbuf 0 5 rlen )
        = . c c_seq + . c c_seq 1
    }
    ? ! ok { ^ -1 } {}
    : *u p ( vec_data [u] . c rxbuf )
    : ~ i k - rlen 17
    ~ & >= k 5 == # i . p k 0 { = k - k 1 }
    ? < k 5 { ^ 0 } {}
    ^ + * - k 5 256 # i . p k
}

// `n` plaintext bytes at rxbuf[5 ..]: up to `room` of them appended to
// `dst`, the rest to appbuf. Returns how many went to `dst`.
@ __deliver inout TlsConnImpl c ( Vec u ) dst i n i room → i {
    : i take ? < n room n room
    : *u p ( vec_data [u] . c rxbuf )
    ( bytes_extend_raw dst # s + # i p 5 take )
    ? > n take { ( bytes_extend_raw . c appbuf # s + # i p + 5 take - n take ) } {}
    ^ take
}

// Up to `max` decrypted application bytes appended to `dst`: Ok(how
// many), 0 on clean EOF (close_notify). `peer` is who writes the records
// read here (0 the server: a client connection; 1 the client). Records
// are opened in place in rxbuf and the plaintext copied once, into
// `dst`; only what does not fit waits in appbuf. Post-handshake messages
// (tickets, key updates) are consumed transparently.
@ _tls_read_into_in inout TlsConnImpl c i peer ( Vec u ) dst i max → !i TlsErr {
    ? <= max 0 { ^ @ !i TlsErr { T 0 } } {}
    // a read of its own: its own record bound, and no stale timeout
    = . c rec_end_ns 0
    = . c read_timed_out 0
    : i have ( vec_len [u] . c appbuf )
    ? > have 0 {
        : i take ? < have max have max
        : *u ap ( vec_data [u] . c appbuf )
        ( bytes_extend_raw dst # s ap take )
        ( nurl_memmove # s ap # s + # i ap take - have take )
        : b _al ( vec_set_len [u] . c appbuf - have take )
        ^ @ !i TlsErr { T take }
    } {}
    ? != 0 ( _tls_ktls_of c peer ) { ^ ( _tls_ktls_read_into c peer dst max ) } {}
    ~ == . c closed 0 {
        ? != . c fatal_alert 0 { ^ @ !i TlsErr { F TlsProtocol } } {}
        ? != . c update_pending 0 {
            ? != . c read_nowait 0 { ^ @ !i TlsErr { F TlsRead } } {}
            ?? ( _tls_flush_control c - 1 peer ) { T _ → {} F error → { ^ @ !i TlsErr { F error } } }
        } {}
        : !i TlsErr fr ( __rec_front c )
        ?? fr {
            F e → {
                ?? e {
                    TlsClosed → { = . c closed 1 ^ @ !i TlsErr { T 0 } }
                    _ → { ^ @ !i TlsErr { F e } }
                }
            }
            T rlen → {
                : i rtype ( _t_bget . c rxbuf 0 )
                ? == rtype 20 { ( __consume c rlen ) } {
                    ? == . c version 12 {
                        // TLS 1.2: the record type is the real content
                        // type, and the explicit nonce rides in the body.
                        : ( Vec u ) body ( bytes_slice . c rxbuf 5 rlen )
                        ( __consume c rlen )
                        ?? ( __decrypt_record_12 c rtype body ) {
                            T inner → {
                                ? == rtype 23 {
                                    : i n ( vec_len [u] inner )
                                    : i take ? < n max n max
                                    ( bytes_extend_raw dst # s ( vec_data [u] inner ) take )
                                    ? > n take { ( bytes_extend_raw . c appbuf # s + # i ( vec_data [u] inner ) take - n take ) } {}
                                    ? > take 0 { ^ @ !i TlsErr { T take } } {}
                                } {
                                    // 21 alert: closed; 22 (post-handshake, e.g. tickets): ignored
                                    ? == rtype 21 { = . c closed 1 } {}
                                }
                            }
                            F _ → { ^ @ !i TlsErr { F # TlsErr TlsDecrypt } }
                        }
                    } {
                        : i r ( __open_front c peer rlen )
                        ? < r 0 {
                            ( __consume c rlen )
                            ^ @ !i TlsErr { F # TlsErr TlsDecrypt }
                        } {}
                        : i ct & r 255
                        : i plen >> r 8
                        ? == ct 23 {
                            ? != ( vec_len [u] . c hsbuf ) 0 {
                                ( __consume c rlen )
                                : !v TlsErr failed ( _tls_post_fail c peer 10 )
                                ?? failed { T _ → {} F _ → {} }
                                ^ @ !i TlsErr { F TlsProtocol }
                            } {}
                            : i got ( __deliver c dst plen max )
                            ( __consume c rlen )
                            ? & != . c ktls_want 0 == ( vec_len [u] . c rxbuf ) 0 { : i _m ( _tls_ktls_in c ) } {}
                            ? > got 0 { ^ @ !i TlsErr { T got } } {}
                        } {
                            : ( Vec u ) inner ( bytes_slice . c rxbuf 5 + 5 plen )
                            ( __consume c rlen )
                            ? == ct 21 { = . c closed 1 } {}
                            ? == ct 22 {
                                ?? ( _tls_post_hs c inner peer ) {
                                    T _ → {}
                                    F error → { ^ @ !i TlsErr { F error } }
                                }
                            } {}
                        }
                    }
                }
            }
        }
    }
    ^ @ !i TlsErr { T 0 }
}

// Up to `max` decrypted application bytes appended to `dst`: Ok(n), 0 on
// clean EOF — the zero-copy form of tls_read: the plaintext is copied
// once, from the record buffer into `dst`.
@ tls_read_into TlsConn c__h ( Vec u ) dst i max → !i TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_read_into_in . c 0 0 dst max )
}

// What has come, without waiting for more: up to `max` decrypted bytes
// appended to `dst`. Ok(0): nothing yet (a session ticket, a key update or a
// part of a record may have been taken in); TlsClosed: the end.
@ tls_try_read_into TlsConn c__h ( Vec u ) dst i max → !i TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_try_read_into_in . c 0 0 dst max )
}

@ _tls_try_read_into_in inout TlsConnImpl c i peer ( Vec u ) dst i max → !i TlsErr {
    ? <= max 0 { ^ @ !i TlsErr { T 0 } } {}
    : i previous . c read_nowait
    = . c read_nowait 1
    : !i TlsErr got ( _tls_read_into_in c peer dst max )
    = . c read_nowait previous
    ?? got {
        T n → { ^ ? == n 0 @ !i TlsErr { F TlsClosed } @ !i TlsErr { T n } }
        F e → {
            : b nothing ?? e {
                TlsRead → | != . c update_pending 0 ? != . c tw 0 == . c read_timed_out 2 == ( nurl_tcp_err_kind . c fd ) 7
                TlsProtocol → != . c fatal_alert 0
                _ → F
            }
            ^ ? nothing @ !i TlsErr { T 0 } @ !i TlsErr { F e }
        }
    }
}

// Strip TLS 1.3 inner padding: trailing zeros then the real content type.
// Returns the content type; truncates `inner` to the real content length.
@ _inner_type ( Vec u ) inner → i {
    : ~ i i - ( vec_len [u] inner ) 1
    ~ & >= i 0 == ( _t_bget inner i ) 0 { = i - i 1 }
    ? < i 0 { ^ 0 } {}
    : i ct ( _t_bget inner i )
    : b _ok ( vec_set_len [u] inner i )
    ^ ct
}

// Encrypt + send one record of `content` under the client keys.
@ __send_encrypted inout TlsConnImpl c i content_type ( Vec u ) content → !v TlsErr {
    : ( Vec u ) buf ( _tls_tx_take c )
    ( _tls_rec_range_to c buf 1 content_type content 0 ( vec_len [u] content ) )
    : !v TlsErr r ( _tls_tx_flush c buf )
    ( _tls_tx_put c buf )
    ^ r
}

@ _tls_seal_direction_to inout TlsConnImpl c ( Vec u ) out i dir i content_type ( Vec u ) inner → v {
    ? != 0 ( _tls_ktls_of c dir ) {
        ( _tls_rec_range_to c out dir content_type inner 0 ( vec_len [u] inner ) )
        ^ v
    } {}
    : i at ( _tls_rec_open out ( vec_len [u] inner ) )
    ( _tls_cat out inner )
    ( _tls_rec_close c out dir at content_type )
}

// ── records built in place ─────────────────────────────────────────
// A TLS 1.3 record is sealed where it is written: the header, then the
// plaintext appended straight from wherever it lies, then the content
// type byte, then the AEAD runs over that range of `out` and appends the
// tag. No inner-plaintext Vec, no sealed copy, no nonce or AAD Vec — the
// nonce is the direction's iv and sequence number, the AAD the header
// itself (RFC 8446 §5.2) — and the AES-GCM key is the connection's
// prepared one, not a key schedule per record.

// Room past a record for the AEAD's scratch (aes_gcm.nu's __gcm_scratch,
// chacha20poly1305.nu's __ccp_scratch) and its 16-byte alignment.
@ _tls_rec_slack → i { ^ 400 }

// Start a record at the end of `out` — its header, the length still 0 —
// with room reserved for `n` plaintext bytes, the type byte, the tag and
// the sealer's scratch: one growth at most. Returns where it starts.
@ _tls_rec_open ( Vec u ) out i n → i {
    : i at ( vec_len [u] out )
    ( vec_reserve [u] out + + n 22 ( _tls_rec_slack ) )
    ( vec_push [u] out # u 23 )
    ( vec_push [u] out # u 3 )
    ( vec_push [u] out # u 3 )
    ( vec_push [u] out # u 0 )
    ( vec_push [u] out # u 0 )
    ^ at
}

// Finish the record started at `at`: the content type byte, the header's
// length, and the seal under direction `dir`'s keys (0 = server write,
// 1 = client write), which appends the tag.
@ _tls_rec_close inout TlsConnImpl c ( Vec u ) out i dir i at i content_type → v {
    ( vec_push [u] out # u content_type )
    : i total + - ( vec_len [u] out ) + at 5 16
    ( vec_put [u] out + at 3 # u >> total 8 )
    ( vec_put [u] out + at 4 # u & total 255 )
    ? == dir 0 {
        : b _s ? == . c cipher 1 ( aes_gcm_seal_in . c s_gk . c s_iv . c s_seq out at + at 5 ) ( chacha20poly1305_seal_in . c s_key . c s_iv . c s_seq out at + at 5 )
        = . c s_seq + . c s_seq 1
    } {
        : b _s ? == . c cipher 1 ( aes_gcm_seal_in . c c_gk . c c_iv . c c_seq out at + at 5 ) ( chacha20poly1305_seal_in . c c_key . c c_iv . c c_seq out at + at 5 )
        = . c c_seq + . c c_seq 1
    }
}

// Bytes [lo, hi) of the logical concatenation `head`‖`body` appended to
// `out` — a record's plaintext cut from two buffers without joining them.
@ _tls_pair_into ( Vec u ) out ( Vec u ) head ( Vec u ) body i lo i hi → v {
    : i hn ( vec_len [u] head )
    : i bn ( vec_len [u] body )
    : ~ i a lo
    : ~ i z hi
    ? < a 0 { = a 0 } {}
    ? > z + hn bn { = z + hn bn } {}
    ? < z a { = z a } {}
    ? < a hn {
        : i h_hi ? < z hn z hn
        ( bytes_extend_raw out # s + # i ( vec_data [u] head ) a - h_hi a )
    } {}
    ? > z hn {
        : i b_lo ? > a hn - a hn 0
        ( bytes_extend_raw out # s + # i ( vec_data [u] body ) b_lo - - z hn b_lo )
    } {}
}

// One record of `data[lo, hi)` (content type `ct`) appended to `out`
// under direction `dir`'s keys. With that direction in the kernel the
// plaintext of application data is appended instead (the kernel seals
// it on the way out), and any other content type is sent at once as a
// record of its own (_tls_ktls_send).
@ _tls_rec_range_to inout TlsConnImpl c ( Vec u ) out i dir i ct ( Vec u ) data i lo i hi → v {
    // [lo, hi) within `data`, once per record (an empty range is still a
    // record: an empty one).
    : i dn ( vec_len [u] data )
    ? | | < lo 0 > lo dn | < hi lo > hi dn { ^ v } {}
    ? != 0 ( _tls_ktls_of c dir ) {
        ? == ct 23 { ( bytes_extend_raw out # s + # i ( vec_data [u] data ) lo - hi lo ) } { : b _k ( _tls_ktls_send c ct # *u + # i ( vec_data [u] data ) lo - hi lo ) }
        ^ v
    } {}
    : i at ( _tls_rec_open out - hi lo )
    ( bytes_extend_raw out # s + # i ( vec_data [u] data ) lo - hi lo )
    ( _tls_rec_close c out dir at ct )
}

// One record of `head`‖`body`[lo, hi) appended to `out`.
@ _tls_rec_pair_to inout TlsConnImpl c ( Vec u ) out i dir i ct ( Vec u ) head ( Vec u ) body i lo i hi → v {
    ? != 0 ( _tls_ktls_of c dir ) {
        ? == ct 23 { ( _tls_pair_into out head body lo hi ) } {
            : ( Vec u ) part ( vec_new [u] )
            ( _tls_pair_into part head body lo hi )
            : b _k ( _tls_ktls_send c ct ( vec_data [u] part ) ( vec_len [u] part ) )
        }
        ^ v
    } {}
    : i at ( _tls_rec_open out - hi lo )
    ( _tls_pair_into out head body lo hi )
    ( _tls_rec_close c out dir at ct )
}

// ── kTLS (opt-in, Linux 6.14+) ─────────────────────────────────────
// After the handshake the connection can hand its record protection to
// the kernel (runtime: nurl_ktls_*): application data is then plain
// write / recv on the socket — the kernel seals and opens the records,
// and sendfile produces records too — while alerts and post-handshake
// messages travel as records of their own type. It pays for sendfile
// traffic and NIC TLS offload; from memory the userspace record layer is
// faster, bulk included (docs/NETWORKING.md, agora #94), hence opt-in:
// NURL_KTLS=1 in the environment, tls_ktls_default T, or tls_ktls on one
// connection.

// Is key direction `dir` (0 the server's write keys, 1 the client's)
// protected by the kernel? 0, or 1 (as TX) / 2 (as RX).
@ _tls_ktls_of inout TlsConnImpl c i dir → i { ^ ? == dir 0 . c ktls_s . c ktls_c }

// One record of content type `ct` through kernel TX, parking a fiber
// while the socket is full; a short send continues as further records of
// the same type (handshake messages may span records; an alert is two
// bytes). F — and the connection closed — on a send that fails.
// SAFETY: requires n bytes at p; the socket is the connection's own. Its two
// callers pass a range of a Vec they have checked.
raw @ _tls_ktls_send inout TlsConnImpl c i ct * u p i n → b {
    ( __tls_unarm c )
    : b on_fiber != ( nurl_fiber_current ) 0
    : ~ i off 0
    ~ < off n {
        : i wn ( nurl_ktls_send . c fd ct # *u + # i p off - n off )
        ? <= wn 0 {
            : ~ b retry F
            ? & on_fiber == ( nurl_tcp_err_kind . c fd ) 7 { = retry ( _tls_io_wait . c fd 1 -1 ) } {}
            ? retry {} { = . c closed 1 ^ F }
        } { = off + off wn }
    }
    ^ T
}

// Process-wide default: -1 not read yet, 0 off, 1 on.
: ~ i g_tls_ktls -1

// Hand every TLS 1.3 connection to the kernel after its handshake (where
// the kernel can take it), or stop doing so. Overrides NURL_KTLS.
@ tls_ktls_default b on → v { = g_tls_ktls ? on 1 0 }

@ __tls_ktls_wanted → b {
    ? < g_tls_ktls 0 {
        : s v ( getenv `NURL_KTLS` )
        = g_tls_ktls 0
        // `&` evaluates both sides: the null check guards on its own.
        ? != # i v 0 { ? != 0 ( nurl_str_eq v `1` ) { = g_tls_ktls 1 } {} } {}
    } {}
    ^ == g_tls_ktls 1
}

// Give the connection's record protection to the kernel, each direction
// that can go: its write side always, its read side only while rxbuf
// holds nothing undecrypted (bytes of a record already read out of the
// socket cannot be handed back). Returns what the kernel now protects:
// 1 the write side, 2 the read side, 3 both, 0 neither (no ULP, an older
// kernel, TLS 1.2, a closed connection — the record layer here stays).
@ _tls_ktls_in inout TlsConnImpl c → i {
    ? | | | != . c version 13 != . c established 1 != . c closed 0 != . c tw 0 { ^ 0 } {}
    = . c ktls_want 1
    : i wdir ? == . c server 1 0 1
    : i rdir - 1 wdir
    : ~ i mask 0
    ? == 0 ( _tls_ktls_of c wdir ) {
        : i rc ? == wdir 0 ( nurl_ktls_set . c fd 1 . c cipher ( vec_data [u] . c s_key ) ( vec_data [u] . c s_iv ) . c s_seq ) ( nurl_ktls_set . c fd 1 . c cipher ( vec_data [u] . c c_key ) ( vec_data [u] . c c_iv ) . c c_seq )
        ? == rc 0 { ? == wdir 0 { = . c ktls_s 1 } { = . c ktls_c 1 } } {}
    } {}
    ? & == 0 ( _tls_ktls_of c rdir ) == ( vec_len [u] . c rxbuf ) 0 {
        : i rc ? == rdir 0 ( nurl_ktls_set . c fd 2 . c cipher ( vec_data [u] . c s_key ) ( vec_data [u] . c s_iv ) . c s_seq ) ( nurl_ktls_set . c fd 2 . c cipher ( vec_data [u] . c c_key ) ( vec_data [u] . c c_iv ) . c c_seq )
        ? == rc 0 { ? == rdir 0 { = . c ktls_s 2 } { = . c ktls_c 2 } } {}
    } {}
    ? != 0 ( _tls_ktls_of c wdir ) { = mask | mask 1 } {}
    ? != 0 ( _tls_ktls_of c rdir ) { = mask | mask 2 } {}
    ^ mask
}

// Send a KeyUpdate (RFC 8446 §4.6.3) and move this end's writes to the
// next key generation; with `request_peer` the peer is asked to do the
// same for its writes (it answers on its next write). Under kTLS the
// message goes out as a handshake record through the kernel and the
// kernel takes the new key. TLS 1.3 only.
@ tls_key_update TlsConn c__h b request_peer → !v TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_key_update_in . c 0 request_peer )
}

@ _tls_key_update_in inout TlsConnImpl c b request_peer → !v TlsErr {
    ? | | != . c version 13 != . c established 1 != . c closed 0 { ^ @ !v TlsErr { F TlsClosed } } {}
    : i wdir ? == . c server 1 0 1
    : ( Vec u ) msg ( vec_new [u] )
    ( vec_push [u] msg # u 24 ) ( _u24 msg 1 )
    ( vec_push [u] msg # u ? request_peer 1 0 )
    : ( Vec u ) buf ( _tls_tx_take c )
    ( _tls_seal_direction_to c buf wdir 22 msg )
    : !v TlsErr r ( _tls_tx_flush c buf )
    ( _tls_tx_put c buf )
    ?? r { T _ → {} F e → { ^ @ !v TlsErr { F e } } }
    ( _tls_rotate_keys c wdir )
    ? != . c closed 0 { ^ @ !v TlsErr { F TlsClosed } } {}
    ^ @ !v TlsErr { T 0 }
}

// Is this connection's write side sealed by the kernel — so that a
// sendfile on its socket produces TLS records? Pending control records
// (a KeyUpdate answer, an alert) go out first, since bytes written past
// the record layer would otherwise overtake them. F for a connection
// that seals its own records, or one that has failed.
@ tls_ktls_tx_ready TlsConn c__h → b {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_ktls_tx_ready_in . c 0 )
}

@ _tls_ktls_tx_ready_in inout TlsConnImpl c → b {
    : i wdir ? == . c server 1 0 1
    ? | != 1 ( _tls_ktls_of c wdir ) != . c closed 0 { ^ F } {}
    ?? ( _tls_flush_control c wdir ) { T _ → {} F _ → { ^ F } }
    ^ == . c closed 0
}

// tls_ktls for one connection: 1 write side, 2 read side, 3 both, 0
// neither — see _tls_ktls_in.
@ tls_ktls TlsConn c__h → i {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_ktls_in . c 0 )
}

// The handshake's last step: the opt-in handover.
@ _tls_ktls_auto inout TlsConnImpl c → v {
    ? ( __tls_ktls_wanted ) { : i _m ( _tls_ktls_in c ) } {}
}

// _tls_read_into_in with the read side in the kernel: application data
// straight from the socket into `dst`; an alert or a post-handshake
// message arrives as a read of its own type and is handled as the
// record layer handles it.
// SAFETY: the kernel writes at most `max` bytes behind `dst`'s length, which
// vec_reserve has just made room for, and nothing runs between the two that
// could move it; the runtime reads nothing for max ≤ 0. The socket is the
// connection's own.
unsafe @ _tls_ktls_read_into inout TlsConnImpl c i peer ( Vec u ) dst i max → !i TlsErr {
    : i raw . c fd
    : b on_fiber != ( nurl_fiber_current ) 0
    ? & on_fiber == . c read_nowait 0 { ( nurl_tcp_set_nonblock raw 1 ) } {}
    ~ == . c closed 0 {
        ? != . c fatal_alert 0 { ^ @ !i TlsErr { F TlsProtocol } } {}
        ? != . c update_pending 0 {
            ? != . c read_nowait 0 { ^ @ !i TlsErr { F TlsRead } } {}
            ?? ( _tls_flush_control c - 1 peer ) { T _ → {} F error → { ^ @ !i TlsErr { F error } } }
        } {}
        // under a read deadline, each receive and wait gets what is left
        // of it (__tls_arm), as in __fill; a read that does not wait is
        // not bounded by it
        ? == . c read_nowait 0 {
            ? ! ( __tls_arm c ) {
                = . c read_timed_out 1
                ^ @ !i TlsErr { F TlsRead }
            } {}
        } {}
        // The receive never waits, on a thread either: the kernel
        // consumes an empty record inside one blocking receive and waits
        // again with SO_RCVTIMEO afresh, so a peer sending empty records
        // held a blocking one past any bound. A receive with nothing to
        // read waits below, for what is left of the read's bound.
        ( vec_reserve [u] dst max )
        : i len ( vec_len [u] dst )
        : i got ( nurl_ktls_recv raw # *u + # i ( vec_data [u] dst ) len max 1 )
        ? > got 0 {
            : i rt ( nurl_ktls_rtype raw )
            ? == rt 23 {
                : b _l ( vec_set_len [u] dst + len got )
                ^ @ !i TlsErr { T got }
            } {}
            : ( Vec u ) inner ( vec_with_cap [u] got )
            ( bytes_extend_raw inner # s + # i ( vec_data [u] dst ) len got )
            ? == rt 21 { = . c closed 1 } {
                ? == rt 22 {
                    ?? ( _tls_post_hs c inner peer ) { T _ → {} F error → { ^ @ !i TlsErr { F error } } }
                } {
                    : !v TlsErr _f ( _tls_post_fail c peer 10 )
                    ^ @ !i TlsErr { F TlsProtocol }
                }
            }
        } {
            ? == got 0 { = . c closed 1 ^ @ !i TlsErr { T 0 } } {}
            ? | != . c read_nowait 0 != ( nurl_tcp_err_kind raw ) 7 { ^ @ !i TlsErr { F TlsRead } } {}
            // Nothing to read yet: wait for what is left of the read's
            // bound (__tls_rec_wait), or of a deadline (__tls_arm set the
            // socket's timeout to it), then receive again.
            : i wl ( __tls_rec_wait c raw )
            ? | == wl 0 ! ( __tls_rx_wait raw on_fiber wl ) {
                = . c read_timed_out 1
                ^ @ !i TlsErr { F TlsRead }
            } {}
        }
    }
    ^ @ !i TlsErr { T 0 }
}

// The connection's write buffer, TAKEN for one write — an empty one left
// in its place — and put back after it (_tls_tx_put). A write may park
// on the socket with a pointer into the buffer; a second writer on the
// same connection (two fibers holding copies of it) then builds into a
// buffer of its own instead of growing the one being written. Their
// records would still interleave — one connection takes one writer at a
// time — but no write reads memory another has moved. In steady state the
// same buffer goes round and nothing is allocated.
@ _tls_tx_take inout TlsConnImpl c → ( Vec u ) {
    : ( Vec u ) buf ( mem_replace [( Vec u )] . c txbuf ( vec_new [u] ) )
    ( vec_clear [u] buf )
    ^ buf
}

@ _tls_tx_put inout TlsConnImpl c sink ( Vec u ) buf → v {
    ( vec_clear [u] buf )
    = . c txbuf buf
}

// Write `buf` to the socket and empty it; a failure closes the
// connection.
@ _tls_tx_flush inout TlsConnImpl c ( Vec u ) buf → !v TlsErr {
    : b written ( _tls_send c buf )
    ( vec_clear [u] buf )
    ? ! written { = . c closed 1 } {}
    ^ ? written @ !v TlsErr { T 0 } @ !v TlsErr { F TlsWrite }
}

// Write a plaintext record straight to the socket.
@ _send_plain inout TlsConnImpl c i rtype ( Vec u ) body → !v TlsErr {
    : ( Vec u ) rec ( vec_with_cap [u] + ( vec_len [u] body ) 5 )
    ( vec_push [u] rec # u rtype )
    // legacy_record_version 0x0303 (RFC 8446 §5.1: required for every
    // record except the initial ClientHello, where 0x0303 is also valid).
    ( vec_push [u] rec # u 3 )
    ( vec_push [u] rec # u 3 )
    ( _tls_u16 rec ( vec_len [u] body ) )
    ( _tls_cat rec body )
    : b w ( _tls_send c rec )
    ^ ? w @ !v TlsErr { T 0 } @ !v TlsErr { F # TlsErr TlsWrite }
}

// ── handshake-message reader ──────────────────────────────────────
// Pull the next complete handshake message (header + body) from hsbuf,
// decrypting more records as needed. CCS records are skipped.
@ __next_hs inout TlsConnImpl c → !( Vec u ) TlsErr {
    : ~ i need 1
    ~ == need 1 {
        : i have ( vec_len [u] . c hsbuf )
        ? >= have 4 {
            : i mlen ( _rdint . c hsbuf 1 3 )
            ? >= have + 4 mlen {
                : ( Vec u ) msg ( bytes_slice . c hsbuf 0 + 4 mlen )
                : ( Vec u ) rest ( bytes_slice . c hsbuf + 4 mlen have )
                = . c hsbuf rest
                ^ @ !( Vec u ) TlsErr { T msg }
            } {}
        } {}
        // Need more bytes: read another record.
        : !TlsRecord TlsErr rr ( _read_record c )
        ?? rr {
            F e → { ^ @ !( Vec u ) TlsErr { F e } }
            T rec → {
                ? == . rec rtype 20 {
                    // change_cipher_spec — ignore.
                } {
                    ? == . rec rtype 23 {
                        ?? ( __decrypt_record c . rec body ) {
                            T inner → {
                                : i ct ( _inner_type inner )
                                ? == ct 22 {
                                    ( _tls_cat . c hsbuf inner )
                                } {
                                    ? == ct 21 { ^ @ !( Vec u ) TlsErr { F # TlsErr TlsAlert } } {}
                                    ^ @ !( Vec u ) TlsErr { F # TlsErr TlsProtocol }
                                }
                            }
                            F _ → {
                                ^ @ !( Vec u ) TlsErr { F # TlsErr TlsDecrypt }
                            }
                        }
                    } {
                        // plaintext handshake (ServerHello stage) or alert
                        ? == . rec rtype 22 {
                            ( _tls_cat . c hsbuf . rec body )
                        } {
                            ^ @ !( Vec u ) TlsErr { F # TlsErr TlsProtocol }
                        }
                    }
                }
            }
        }
    }
    ^ @ !( Vec u ) TlsErr { F # TlsErr TlsProtocol }
}

// ── ClientHello ───────────────────────────────────────────────────
@ __build_client_hello ( Vec u ) host ( Vec u ) pubkey ( Vec u ) p256pub ( Vec u ) pqpub ( Vec u ) random ( Vec u ) sessid ( Vec u ) alp_list ( Vec u ) ext_extra ( Vec u ) psk_id i obf_age → ( Vec u ) {
    : ( Vec u ) body ( vec_new [u] )
    ( _tls_u16 body 771 )  // legacy_version 0x0303
    ( _tls_cat body random )  // 32-byte random
    ( vec_push [u] body # u ( vec_len [u] sessid ) )  // legacy_session_id (empty for QUIC)
    ( _tls_cat body sessid )
    // cipher_suites: TLS_AES_128_GCM_SHA256 (0x1301) and
    // TLS_CHACHA20_POLY1305_SHA256 (0x1303) — both use the SHA-256 key
    // schedule, so either keeps the rest of the handshake unchanged —
    // the faster one for THIS CPU first: AES-GCM where it has the
    // hardware crypto tier — AES-NI and PCLMULQDQ, or AES and PMULL on
    // AArch64 (nurl_cpu_has_aes; std/aes_gcm.nu's hardware path, ~3 GB/s
    // over 16 KB records on a Haswell and ~9–12 on VAES, against
    // ChaCha's ~1.1–1.4) — ChaCha where it does not (the bitsliced AES
    // runs at ~113 MB/s). Servers
    // honouring client preference (Cloudflare et al.) pick the first;
    // AES-only peers get 0x1301 from the same list either way.
    // 1.3 suites first, then the TLS 1.2 ECDHE suites in the same order.
    : b hw_aes ( nurl_cpu_has_aes )
    ( _tls_u16 body 12 )
    ? hw_aes {
        ( _tls_u16 body 4865 )  // 0x1301 TLS_AES_128_GCM_SHA256
        ( _tls_u16 body 4867 )  // 0x1303 TLS_CHACHA20_POLY1305_SHA256
        ( _tls_u16 body 49195 )  // 0xc02b ECDHE-ECDSA-AES128-GCM-SHA256
        ( _tls_u16 body 49199 )  // 0xc02f ECDHE-RSA-AES128-GCM-SHA256
        ( _tls_u16 body 52393 )  // 0xcca9 ECDHE-ECDSA-CHACHA20-POLY1305
        ( _tls_u16 body 52392 )  // 0xcca8 ECDHE-RSA-CHACHA20-POLY1305
    } {
        ( _tls_u16 body 4867 )  // 0x1303 TLS_CHACHA20_POLY1305_SHA256
        ( _tls_u16 body 4865 )  // 0x1301 TLS_AES_128_GCM_SHA256
        ( _tls_u16 body 52393 )  // 0xcca9 ECDHE-ECDSA-CHACHA20-POLY1305
        ( _tls_u16 body 52392 )  // 0xcca8 ECDHE-RSA-CHACHA20-POLY1305
        ( _tls_u16 body 49195 )  // 0xc02b ECDHE-ECDSA-AES128-GCM-SHA256
        ( _tls_u16 body 49199 )  // 0xc02f ECDHE-RSA-AES128-GCM-SHA256
    }
    // compression methods
    ( vec_push [u] body # u 1 )
    ( vec_push [u] body # u 0 )

    // extensions
    : ( Vec u ) ext ( vec_new [u] )

    // server_name (0x0000)
    : ( Vec u ) sni ( vec_new [u] )
    : i hl ( vec_len [u] host )
    ( _tls_u16 sni + hl 3 )  // ServerNameList length
    ( vec_push [u] sni # u 0 )  // name_type host_name
    ( _tls_u16 sni hl )
    : ~ i k 0
    ~ < k hl { ( vec_push [u] sni # u ( _t_bget host k ) ) = k + k 1 }
    ( _tls_u16 ext 0 )
    ( _blk16 ext sni )

    // supported_groups (0x000a): X25519MLKEM768 (0x11ec) first, then
    // x25519 (0x001d) and secp256r1 (0x0017).
    //
    // The hybrid group leads because it is the only one here that
    // survives a quantum adversary, and because it is what current
    // browsers put first — servers that know it will take it. The two
    // classical groups stay for everything else; PostgreSQL/OpenSSL
    // servers commonly default to P-256. Order is a preference, not a
    // demand: the server picks, and we sent a key share for all three.
    : ( Vec u ) grp ( vec_new [u] )
    ( _tls_u16 grp 6 )
    ( _tls_u16 grp 4588 )  // X25519MLKEM768 0x11ec
    ( _tls_u16 grp 29 )  // x25519
    ( _tls_u16 grp 23 )  // secp256r1
    ( _tls_u16 ext 10 )
    ( _blk16 ext grp )

    // signature_algorithms (0x000d)
    // ML-DSA leads: it is the only family here a quantum adversary
    // cannot forge, and a server that has an ML-DSA certificate should
    // use it. The classical schemes follow for everything else — which
    // today is everything with a publicly-issued certificate, since no
    // CA issues ML-DSA yet.
    : ( Vec u ) sa ( vec_new [u] )
    ( _tls_u16 sa 22 )  // list length (11 algs × 2)
    ( _tls_u16 sa 2309 )  // mldsa65                0x0905
    ( _tls_u16 sa 2310 )  // mldsa87                0x0906
    ( _tls_u16 sa 2308 )  // mldsa44                0x0904
    ( _tls_u16 sa 1027 )  // ecdsa_secp256r1_sha256 0x0403
    ( _tls_u16 sa 2052 )  // rsa_pss_rsae_sha256    0x0804
    ( _tls_u16 sa 1025 )  // rsa_pkcs1_sha256       0x0401
    ( _tls_u16 sa 1283 )  // ecdsa_secp384r1_sha384 0x0503
    ( _tls_u16 sa 2053 )  // rsa_pss_rsae_sha384    0x0805
    ( _tls_u16 sa 2054 )  // rsa_pss_rsae_sha512    0x0806
    ( _tls_u16 sa 2055 )  // ed25519                0x0807
    ( _tls_u16 sa 1281 )  // rsa_pkcs1_sha384       0x0501
    ( _tls_u16 ext 13 )
    ( _blk16 ext sa )

    // supported_versions (0x002b): TLS 1.3 (0x0304) then TLS 1.2 (0x0303)
    : ( Vec u ) sv ( vec_new [u] )
    ( vec_push [u] sv # u 4 )
    ( _tls_u16 sv 772 )
    ( _tls_u16 sv 771 )
    ( _tls_u16 ext 43 )
    ( _blk16 ext sv )

    // ec_point_formats (0x000b): uncompressed — some TLS 1.2 servers require it
    : ( Vec u ) epf ( vec_new [u] )
    ( vec_push [u] epf # u 1 )
    ( vec_push [u] epf # u 0 )
    ( _tls_u16 ext 11 )
    ( _blk16 ext epf )

    // key_share (0x0033): a share for each group we offered, so whichever
    // one the server selects we already supplied a matching public key —
    // no HelloRetryRequest round trip.
    //
    // The X25519MLKEM768 share is the concatenation
    // `ML-KEM-768 encapsulation key ‖ X25519 public key` — 1184 + 32 =
    // 1216 bytes, ML-KEM first. That order is specific to this group
    // (SecP256r1MLKEM768 puts the classical part first) and getting it
    // backwards produces a handshake that fails only at Finished.
    //
    // It also makes the ClientHello roughly 1.5 kB, so it no longer fits
    // in one TCP segment. That is ordinary — every browser sending this
    // group has the same shape — but it does mean a path that silently
    // drops large handshake packets will now fail where it used to work.
    : ( Vec u ) ks ( vec_new [u] )
    : ( Vec u ) entry ( vec_new [u] )
    ? > ( vec_len [u] pqpub ) 0 {
        ( _tls_u16 entry 4588 )  // group X25519MLKEM768
        ( _tls_u16 entry + ( vec_len [u] pqpub ) 32 )  // 1216
        ( _tls_cat entry pqpub )
        ( _tls_cat entry pubkey )
    } {}
    ( _tls_u16 entry 29 )  // group x25519
    ( _tls_u16 entry 32 )  // key_exchange length
    ( _tls_cat entry pubkey )
    ( _tls_u16 entry 23 )  // group secp256r1
    ( _tls_u16 entry ( vec_len [u] p256pub ) )  // 65
    ( _tls_cat entry p256pub )
    ( _tls_u16 ks ( vec_len [u] entry ) )
    ( _tls_cat ks entry )
    ( _tls_u16 ext 51 )
    ( _blk16 ext ks )

    // application_layer_protocol_negotiation (0x0010), RFC 7301: the
    // protocols we speak, most preferred first — `alp_list` is the wire
    // form tls_alpn_pack makes of "h2 http/1.1", the same list the
    // server's listener takes. Only emitted when at least one protocol
    // was requested; otherwise the extension is omitted and the connect
    // behaves exactly as before.
    ? > ( vec_len [u] alp_list ) 0 {
        : ( Vec u ) alp ( vec_new [u] )
        ( _tls_u16 alp ( vec_len [u] alp_list ) )  // ProtocolNameList length
        ( _tls_cat alp alp_list )
        ( _tls_u16 ext 16 )
        ( _blk16 ext alp )
    } {}

    // ── resumption (RFC 8446 §4.2.9 + §4.2.11) ──
    // psk_key_exchange_modes goes in EVERY hello, offer or not: it is
    // how a client says it can resume, and §4.2.9 forbids a server from
    // sending a NewSessionTicket to a client that did not send it —
    // rustls obeys, so without this the client never received a ticket
    // from the Rust peer (openssl and our own server were lenient, which
    // hid it). psk_dhe_ke only — a resumed handshake still runs a fresh
    // (EC)DHE, so a ticket that leaks later never decrypts a recording of
    // this connection.
    : ( Vec u ) modes ( vec_new [u] )
    ( vec_push [u] modes # u 1 )  // list length
    ( vec_push [u] modes # u 1 )  // psk_dhe_ke
    ( _tls_u16 ext 45 )
    ( _blk16 ext modes )
    // Whatever the driver asked for (QUIC: quic_transport_parameters),
    // already wire-framed.
    ( _tls_cat ext ext_extra )
    // pre_shared_key MUST be the last extension: its binder is an HMAC
    // over the ClientHello up to (not including) the binders list, so
    // everything else has to be in place first. The binder bytes here
    // are a placeholder the caller overwrites once it has hashed the
    // truncated hello (see _psk_binder_over).
    ? > ( vec_len [u] psk_id ) 0 {
        : ( Vec u ) psk ( vec_new [u] )
        ( _tls_u16 psk + ( vec_len [u] psk_id ) 6 )  // identities: u16 len + id + u32 age
        ( _blk16 psk psk_id )
        ( _tls_u32 psk obf_age )
        ( _tls_u16 psk 33 )  // binders: u8 len + 32 bytes
        ( vec_push [u] psk # u 32 )
        : ~ i bk 0
        ~ < bk 32 { ( vec_push [u] psk # u 0 ) = bk + bk 1 }
        ( _tls_u16 ext 41 )
        ( _blk16 ext psk )
    } {}

    ( _blk16 body ext )

    // wrap as handshake message: type=1 (client_hello) + 3-byte length
    : ( Vec u ) hs ( vec_with_cap [u] + ( vec_len [u] body ) 4 )
    ( vec_push [u] hs # u 1 )
    ( _u24 hs ( vec_len [u] body ) )
    ( _tls_cat hs body )
    ^ hs
}

// Parse ServerHello (full handshake message bytes) → server x25519 pubkey.
@ __parse_server_hello ( Vec u ) msg → !( Vec u ) TlsErr {
    // [0]=type(2) [1..4]=len ; body starts at 4
    // body: ver(2) random(32) sid_len(1) sid cipher(2) comp(1) ext_len(2) ext...
    : ~ i p 4
    // HelloRetryRequest detection: random == special constant.
    ? ( __is_hrr msg ) { ^ @ !( Vec u ) TlsErr { F # TlsErr TlsHRR } } {}
    = p + p 2  // skip legacy_version
    = p + p 32  // skip random
    : i sidlen ( _t_bget msg p )
    = p + + p 1 sidlen
    : i cipher ( _rdint msg p 2 )
    = p + p 2
    ? & != cipher 4867 != cipher 4865 { ^ @ !( Vec u ) TlsErr { F # TlsErr TlsBadCipher } } {}
    = p + p 1  // skip compression method
    : i extlen ( _rdint msg p 2 )
    = p + p 2
    : i extend + p extlen
    : ~ ( Vec u ) found ( vec_new [u] )
    : ~ i got 0
    ~ < p extend {
        : i etype ( _rdint msg p 2 )
        : i elen ( _rdint msg + p 2 2 )
        : i edata + p 4
        ? == etype 51 {
            // key_share: group(2) ke_len(2) key_exchange
            : i klen ( _rdint msg + edata 2 2 )
            : ( Vec u ) key ( bytes_slice msg + edata 4 + + edata 4 klen )
            = found key
            = got 1
        } {}
        = p + + p 4 elen
    }
    ? == got 0 { ^ @ !( Vec u ) TlsErr { F # TlsErr TlsHandshake } } {}
    ^ @ !( Vec u ) TlsErr { T found }
}

// The ALPN protocol a TLS 1.2 ServerHello selects (the 1.3 ServerHello
// carries none: there it travels in EncryptedExtensions, __ee_alpn), or
// an empty Vec. Same walk as __parse_server_hello, stopping at extension
// 0x0010; the data is [list_len:2][name_len:1][name…].
@ __sh_alpn ( Vec u ) msg → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : i n ( vec_len [u] msg )
    ? < n 42 { ^ out } {}
    : ~ i p 38  // past type, len, version, random
    : i sidlen ( _t_bget msg p )
    = p + + p 1 sidlen
    = p + p 3  // cipher, compression
    ? > + p 2 n { ^ out } {}
    : i extlen ( _rdint msg p 2 )
    = p + p 2
    : i extend ? > + p extlen n n + p extlen
    ~ < p extend {
        ? > + p 4 extend { ^ out } {}
        : i etype ( _rdint msg p 2 )
        : i elen ( _rdint msg + p 2 2 )
        : i edata + p 4
        ? == etype 16 {
            ? & >= elen 3 <= + edata elen extend {
                : i nl ( _t_bget msg + edata 2 )
                : ~ i j 0
                ~ & < j nl < + + edata 3 j extend {
                    ( vec_push [u] out # u ( _t_bget msg + + edata 3 j ) )
                    = j + j 1
                }
            } {}
            ^ out
        } {}
        = p + + p 4 elen
    }
    ^ out
}

// The raw cipher suite the server selected (2-byte value).
@ __sh_suite ( Vec u ) msg → i {
    : i sidlen ( _t_bget msg 38 )
    ^ ( _rdint msg + 39 sidlen 2 )
}

// Negotiated TLS version (13/12) from the selected suite: the TLS 1.3
// suites (0x1301/0x1303) imply 1.3, the ECDHE suites imply 1.2.
@ __suite_version i suite → i {
    ^ ? | == suite 4865 == suite 4867 13 12
}

// Our AEAD code (0 ChaCha20 / 1 AES-128-GCM) for a selected suite.
@ __suite_cipher i suite → i {
    ^ ? | | == suite 4865 == suite 49195 == suite 49199 1 0
}

@ __is_hrr ( Vec u ) msg → b {
    // SHA-256("HelloRetryRequest") in the ServerHello random field.
    : i a ( _t_bget msg 6 )
    : i b ( _t_bget msg 7 )
    : i c2 ( _t_bget msg 8 )
    : i d ( _t_bget msg 9 )
    ^ & & & == a 207 == b 33 == c2 173 == d 116
}

// ── traffic-key derivation ────────────────────────────────────────
// From a traffic secret, derive (key, iv) and store on the conn for the
// given direction. dir 0 = server-read, 1 = client-write.
@ _set_keys inout TlsConnImpl c i dir ( Vec u ) secret → v {
    : ( Vec u ) retained ( bytes_slice secret 0 ( vec_len [u] secret ) )
    : ( Vec u ) emptyc ( vec_new [u] )
    : i klen ? == . c cipher 1 16 32
    // One prepared secret for both derivations (stdlib/std/hkdf.nu).
    : HmacSha256 sk ( hmac_sha256_key secret )
    : ( Vec u ) key ( hkdf_expand_label_prk sk `key` emptyc klen )
    : ( Vec u ) iv ( hkdf_expand_label_prk sk `iv` emptyc 12 )
    ? == dir 0 {
        = . c s_secret retained
        = . c s_gk ( __tls_gk . c cipher key )
        = . c s_key key
        = . c s_iv iv
        = . c s_seq 0
    } {
        = . c c_secret retained
        = . c c_gk ( __tls_gk . c cipher key )
        = . c c_key key
        = . c c_iv iv
        = . c c_seq 0
    }
    // A direction the kernel protects takes the new generation too (a
    // KeyUpdate): the socket cannot fall back to this record layer, so a
    // key the kernel refuses ends the connection.
    : i kd ? == dir 0 . c ktls_s . c ktls_c
    ? != kd 0 {
        ? != 0 ( nurl_ktls_set . c fd kd . c cipher ( vec_data [u] ? == dir 0 . c s_key . c c_key ) ( vec_data [u] ? == dir 0 . c s_iv . c c_iv ) 0 ) {
            = . c closed 1
        } {}
    } {}
}

// The prepared AES-GCM key for a traffic key — null for ChaCha20, whose
// key needs no schedule.
@ __tls_gk i cipher ( Vec u ) key → AesGcmKey {
    ? == cipher 1 { ^ ( aes_gcm_key_new key ) } {}
    ^ ( aes_gcm_key_new ( vec_new [u] ) )
}

// ── PSK key schedule pieces (shared by client and server) ─────────

// early_secret for a PSK: HKDF-Extract(salt = "", IKM = PSK).
@ _psk_early ( Vec u ) psk → ( Vec u ) {
    : ( Vec u ) empty ( vec_new [u] )
    : ( Vec u ) early ( hkdf_extract empty psk )
    ^ early
}

// The binder for a pre_shared_key offer (RFC 8446 §4.2.11.2): the
// Finished-style MAC under early_secret → "res binder" → "finished", over
// the transcript hash of the ClientHello TRUNCATED to `trunc_len` bytes —
// everything before the binders list. With the extension last that is
// `len - 35` (u16 binders length + u8 binder length + 32 bytes).
@ _psk_binder_over ( Vec u ) early ( Vec u ) ch i trunc_len → ( Vec u ) {
    : ( Vec u ) empty ( vec_new [u] )
    : ( Vec u ) ehash ( sha256_pure empty )
    : ( Vec u ) bkey ( derive_secret early `res binder` ehash )
    : ( Vec u ) fkey ( hkdf_expand_label bkey `finished` empty 32 )
    : ( Vec u ) trunc ( bytes_slice ch 0 trunc_len )
    : ( Vec u ) th ( sha256_pure trunc )
    : ( Vec u ) mac ( hmac_sha256_pure fkey th )
    ^ mac
}

// Constant-time compare of two 32-byte values (binders, Finished MACs).
@ _ct_eq32 ( Vec u ) a i aoff ( Vec u ) b → b {
    ? | < ( vec_len [u] a ) + aoff 32 < ( vec_len [u] b ) 32 { ^ F } {}
    : ~ i diff 0
    : ~ i k 0
    ~ < k 32 { = diff | diff ^^ ( _t_bget a + aoff k ) ( _t_bget b k ) = k + k 1 }
    ^ == diff 0
}

// Overwrite the last 32 bytes of `ch` (the binder placeholder) with `b`.
@ __ch_patch_binder ( Vec u ) ch ( Vec u ) b → v {
    : i off - ( vec_len [u] ch ) 32
    : *u d ( vec_data [u] ch )
    : ~ i k 0
    ~ < k 32 { = . d + off k # u ( _t_bget b k ) = k + k 1 }
}

// ── session state (client) ────────────────────────────────────────

// Opaque resumption state for a later connection: what the newest
// NewSessionTicket said plus the PSK derived from it. Empty when no
// ticket has arrived — the server sends it right after the handshake,
// inside the application-data stream, so it lands during the first
// tls_read. Hand the bytes to tls_connect_resume / tls_attach_resume;
// they are secret (they hold the PSK) and single-purpose.
@ tls_session_export TlsConn c__h → ( Vec u ) {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    : ( Vec u ) out ( vec_new [u] )
    ? == ( vec_len [u] . c tk_ticket ) 0 { ^ out } {}
    ( vec_push [u] out # u 1 )  // format version
    ( _tls_u32 out . c tk_age_add )
    ( _tls_u32 out . c tk_lifetime )
    ( _tls_u64 out . c tk_received_ms )
    ( _blk16 out . c tk_psk )
    ( _blk16 out . c tk_ticket )
    ^ out
}

// The runtime socket handle under the connection — for timeouts and
// readiness polling (nurl_tcp_set_timeout, nurl_tcp_err_kind, …).
@ tls_socket TlsConn c__h → i { ^ . ( __TlsConn_ptr c__h ) fd }

// T when the handshake used a ticket (no certificate was sent; the PSK
// authenticates the server as the one that issued it).
@ tls_is_resumed TlsConn c__h → b {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ == . c resumed 1
}

// RFC 8446 §§4.6.3, 7.2: rotate the indicated sender's keys and
// reset that direction's record sequence without retaining old generations.
@ _tls_rotate_keys inout TlsConnImpl c i dir → v {
    : ( Vec u ) empty ( vec_new [u] )
    : ( Vec u ) next ( hkdf_expand_label ? == dir 0 . c s_secret . c c_secret `traffic upd` empty 32 )
    ( _set_keys c dir next )
}

// Encoding joins the same FIFO as already prepared ciphertext. The KU
// itself uses the old write keys; all subsequent records use the new ones.
@ _tls_control_to inout TlsConnImpl c ( Vec u ) out i dir → v {
    ? != . c fatal_alert 0 {
        : ( Vec u ) alert ( vec_new [u] )
        ( vec_push [u] alert # u 2 ) ( vec_push [u] alert # u . c fatal_alert )
        ( _tls_seal_direction_to c out dir 21 alert )
        = . c fatal_alert 0 = . c update_pending 0 = . c closed 1
        ^
    } {}
    ? | != . c version 13 == . c update_pending 0 { ^ } {}
    : ( Vec u ) update ( vec_new [u] )
    ( vec_push [u] update # u 24 ) ( _u24 update 1 )
    ( vec_push [u] update # u 0 )
    ( _tls_seal_direction_to c out dir 22 update )
    ( _tls_rotate_keys c dir )
    = . c update_pending 0
}

@ _tls_flush_control inout TlsConnImpl c i dir → !v TlsErr {
    ? & == . c update_pending 0 == . c fatal_alert 0 { ^ @ !v TlsErr { T 0 } } {}
    : ( Vec u ) wire ( vec_new [u] )
    ( _tls_control_to c wire dir )
    : b sent ( _tls_send c wire )
    ? ! sent { = . c closed 1 ^ @ !v TlsErr { F TlsWrite } } {}
    ^ @ !v TlsErr { T 0 }
}

// Blocking readers send the fatal alert before returning the error.
// Try-read leaves it for the existing ordered writer; once encoded, reads
// report closed. Neither path emits further application data after failure.
@ _tls_post_fail inout TlsConnImpl c i peer i alert → !v TlsErr {
    = . c fatal_alert alert
    ? == . c read_nowait 0 {
        : !v TlsErr sent ( _tls_flush_control c - 1 peer )
        ?? sent { T _ → {} F _ → {} }
    } {}
    ^ @ !v TlsErr { F TlsProtocol }
}

// Post-handshake fragments are bounded and cannot cross content-type or
// key-generation boundaries. dir identifies the peer (0 server,1 client).
@ _tls_post_hs inout TlsConnImpl c ( Vec u ) inner i dir → !v TlsErr {
    ? | == ( vec_len [u] inner ) 0 > + ( vec_len [u] . c hsbuf ) ( vec_len [u] inner ) 262144 {
        ^ ( _tls_post_fail c dir 50 )
    } {}
    ( _tls_cat . c hsbuf inner )
    ~ >= ( vec_len [u] . c hsbuf ) 4 {
        : i have ( vec_len [u] . c hsbuf )
        : i kind ( _t_bget . c hsbuf 0 )
        : i mlen ( _rdint . c hsbuf 1 3 )
        ? | > mlen 262140 & != kind 24 | != dir 0 != kind 4 {
            ^ ( _tls_post_fail c dir 10 )
        } {}
        ? & == kind 24 != mlen 1 { ^ ( _tls_post_fail c dir 50 ) } {}
        ? < have + 4 mlen { ^ @ !v TlsErr { T 0 } } {}
        ? == kind 24 {
            // KU must end its record, so no bytes may follow it under old keys.
            : i request ( _t_bget . c hsbuf 4 )
            ? != have 5 { ^ ( _tls_post_fail c dir 10 ) } {}
            ? > request 1 { ^ ( _tls_post_fail c dir 47 ) } {}
            ( vec_clear [u] . c hsbuf )
            ( _tls_rotate_keys c dir )
            ? == request 1 { = . c update_pending 1 } {}
        } {
            : ( Vec u ) msg ( bytes_slice . c hsbuf 0 + 4 mlen )
            : ( Vec u ) rest ( bytes_slice . c hsbuf + 4 mlen have )
            = . c hsbuf rest
            ( __client_take_ticket c msg )
        }
    }
    ^ @ !v TlsErr { T 0 }
}

// NewSessionTicket body: u32 lifetime, u32 age_add, nonce<u8>, ticket<u16>,
// extensions<u16>. PSK = HKDF-Expand-Label(res_master, "resumption", nonce, 32).
@ __client_take_ticket inout TlsConnImpl c ( Vec u ) msg → v {
    ? == ( vec_len [u] . c res_master ) 0 { ^ } {}
    : i n ( vec_len [u] msg )
    ? < n 17 { ^ } {}
    : i lifetime ( _rdint msg 4 4 )
    : i age_add ( _rdint msg 8 4 )
    : i nlen ( _t_bget msg 12 )
    : i tp + 13 nlen
    ? > + tp 2 n { ^ } {}
    : i tlen ( _rdint msg tp 2 )
    ? | == tlen 0 > + + tp 2 tlen n { ^ } {}
    : ( Vec u ) nonce ( bytes_slice msg 13 tp )
    : ( Vec u ) psk ( hkdf_expand_label . c res_master `resumption` nonce 32 )
    = . c tk_ticket ( bytes_slice msg + tp 2 + + tp 2 tlen )
    = . c tk_psk psk
    = . c tk_age_add age_add
    = . c tk_lifetime lifetime
    = . c tk_received_ms ( now_ms )
}

// Does a ServerHello carry pre_shared_key (41) — i.e. did the server take
// our ticket? Layout after the 4-byte header: ver(2) random(32) sid<u8>
// cipher(2) compression(1) extensions<u16>.
@ __sh_has_psk ( Vec u ) msg → b {
    : ~ i p 38
    : i sidlen ( _t_bget msg p )
    = p + + p 1 sidlen
    = p + p 3
    : i extlen ( _rdint msg p 2 )
    = p + p 2
    : i extend + p extlen
    ~ < + p 4 + extend 1 {
        : i etype ( _rdint msg p 2 )
        : i elen ( _rdint msg + p 2 2 )
        ? == etype 41 { ^ T } {}
        = p + + p 4 elen
    }
    ^ F
}

// HMAC-based Finished verify_data over a traffic secret + transcript hash.
@ _finished_mac ( Vec u ) secret ( Vec u ) thash → ( Vec u ) {
    : ( Vec u ) emptyc ( vec_new [u] )
    : ( Vec u ) fkey ( hkdf_expand_label secret `finished` emptyc 32 )
    : ( Vec u ) mac ( hmac_sha256_pure fkey thash )
    ^ mac
}

// Establish a TLS 1.3 connection WITHOUT verifying the server
// certificate — encrypted but not authenticated (MITM-able). Use only
// for pinned/self-signed/testing cases. `tls_connect` (below) is the
// secure, verifying entry point. The presented chain, CertificateVerify
// signature and transcript hash are captured on the conn for the
// verifier.
@ tls_connect_insecure s host i port s server_name → !TlsConn TlsErr {
    : i raw ( nurl_tcp_connect host port )
    ^ ( tls_attach raw server_name )
}

// Run the TLS handshake over a socket that is ALREADY connected (a raw
// libc fd handle as returned by `nurl_tcp_connect`). This is what
// STARTTLS-style protocols need — PostgreSQL's SSLRequest, SMTP STARTTLS,
// IMAP/FTP — where the plaintext leg must exchange a few bytes before the
// channel is upgraded to TLS on the same socket. No certificate
// verification (see `tls_attach_verify` for the secure variant).
// Extract the server-selected ALPN protocol from an EncryptedExtensions
// handshake message (type 8). Returns the protocol bytes (e.g. "h2"), or
// an empty Vec if the server sent no ALPN extension. Message layout:
// [type:1][len:3][exts_len:2] then exts; ALPN ext (0x0010) data is
// [list_len:2][name_len:1][name…].
// Pack a space-separated protocol list ("h2 http/1.1") into ALPN wire
// form: [len:1][name] per entry, in the given order — the ProtocolNameList
// body of RFC 7301 §3.1, used by both the client's offer and the server's
// listener preference. Names longer than 255 bytes cannot be encoded and
// are dropped; empty tokens are skipped.
@ tls_alpn_pack s list → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : i n ( nurl_str_len list )
    : ~ i p 0
    ~ < p n {
        ~ & < p n == ( nurl_str_at list n p ) 32 { = p + p 1 }
        : i start p
        ~ & < p n != ( nurl_str_at list n p ) 32 { = p + p 1 }
        : i tl - p start
        ? & > tl 0 <= tl 255 {
            ( vec_push [u] out # u tl )
            : ~ i k start
            ~ < k p { ( vec_push [u] out # u ( nurl_str_at list n k ) ) = k + k 1 }
        } {}
    }
    ^ out
}

// T iff `sel` (a bare protocol name) is one of the entries of the
// space-separated offer `list`.
@ _alpn_offered s list ( Vec u ) sel → b {
    : ( Vec u ) packed ( tls_alpn_pack list )
    : b r ( _alpn_offered_packed packed sel )
    ^ r
}

// The same over an offer already in wire form.
@ _alpn_offered_packed ( Vec u ) packed ( Vec u ) sel → b {
    : i n ( vec_len [u] packed )
    : i sl ( vec_len [u] sel )
    : ~ i p 0
    : ~ b found F
    ~ & ! found < p n {
        : i tl ( _t_bget packed p )
        ? == tl sl {
            : ~ i k 0
            : ~ b same T
            ~ & same < k tl {
                ? != ( _t_bget packed + + p 1 k ) ( _t_bget sel k ) { = same F } {}
                = k + k 1
            }
            = found same
        } {}
        = p + + p 1 tl
    }
    ^ found
}

// Send a fatal alert (RFC 8446 §6) under the current write keys — during
// the server flight those are the handshake keys, so the peer can read
// it. Best effort: the connection is being torn down either way.
@ __send_alert inout TlsConnImpl c i desc → v {
    : ( Vec u ) alert ( vec_with_cap [u] 2 )
    ( vec_push [u] alert # u 2 )
    ( vec_push [u] alert # u desc )
    : !v TlsErr _w ( __send_encrypted c 21 alert )
}

@ __ee_alpn ( Vec u ) msg → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : i n ( vec_len [u] msg )
    ? < n 6 { ^ out } {}
    : i extlen ( _rdint msg 4 2 )
    : i end ? > + 6 extlen n n + 6 extlen
    : ~ i p 6
    ~ < p end {
        ? > + p 4 end { ^ out } {}
        : i et ( _rdint msg p 2 )
        : i elen ( _rdint msg + p 2 2 )
        : i edata + p 4
        ? == et 16 {
            ? >= elen 3 {
                : i nl ( _t_bget msg + edata 2 )
                : ~ i j 0
                ~ < j nl {
                    ( vec_push [u] out # u ( _t_bget msg + + edata 3 j ) )
                    = j + j 1
                }
            } {}
            ^ out
        } {}
        = p + + p 4 elen
    }
    ^ out
}

// ── the client handshake machine ──────────────────────────────────
//
// `CliHs` is the TLS 1.3 client handshake with no socket in it — the
// same split `std/tls_server.nu` gives the server in `SrvHs`: whole
// handshake messages go in, the messages to send come out, and the
// traffic secrets are read straight off the machine. Two drivers:
//
//   * `__tls_handshake` below (TCP): sends `out_ch` as a plaintext
//     record, feeds the ServerHello and then the encrypted server
//     flight message by message, installs the secrets as record keys,
//     sends `out_fin` under the handshake keys.
//   * `std/quic_tls.nu` (QUIC, RFC 9001, client role): CRYPTO frame
//     bytes per encryption level, packet keys from the same secrets,
//     the quic_transport_parameters extension carried through
//     `ext_out` / `ext_want` / `ext_in`.
//
//   ( _cli_hs_new server_name alpn sess ) → CliHs    `alpn` = "h2 http/1.1" (empty: no ALPN);
//                                                    `sess` = a tls_session_export blob (empty: none) —
//                                                    a usable one becomes the pre_shared_key offer
//   ( _cli_hs_set_ext h ext_out want )    → v        append `ext_out` (wire-framed extension(s)) to the
//                                                    ClientHello; require EE extension `want` (0 = none)
//   ( _cli_hs_set_compat h on )           → v        0 = no middlebox compatibility: an empty
//                                                    legacy_session_id (QUIC, RFC 9001 §8.4); default 1
//   ( _cli_hs_start h )                   → v        key shares + ClientHello into `out_ch`
//   ( _cli_hs_server_hello h sh )         → i        0 ok · alert description otherwise. With TLS 1.2
//                                                    chosen `version` is 12, nothing is derived, `sh`
//                                                    is kept, and the caller decides what to do
//   ( _cli_hs_message h m )               → i        EncryptedExtensions / CertificateRequest /
//                                                    Certificate / CertificateVerify / Finished; 0 ok
//                                                    · alert description. After the Finished `state`
//                                                    is 3 and out_fin, c_ap / s_ap, res_master are set
//   ( _cli_hs_message_as h m shown )      → i        …with a certificate to show, given with each message
//                                                    (it carries a closure, which the machine cannot keep)
//   ( _cli_hs_err h )                     → TlsErr   what a failure was, in the record layer's terms
//   ( _cli_hs_out_ch h ) … ( _cli_hs_s_ap h )         the machine's fields, read (Vecs lent)
//
// `state`: 0 new · 1 ClientHello built (awaiting ServerHello) · 2
// handshake secrets derived (awaiting the server flight) · 3 done ·
// 4 failed. A CliHs is a library handle (docs/MEMORY.md §7.6): its last
// owner releases it, so a handshake abandoned at any step leaks nothing.
// Every `( Vec u )` field is owned by the machine; a caller that wants to
// keep one copies (or, in this file, moves) it.
//
// The certificate is NOT verified here: `cert_msg`, `cv_scheme`,
// `cv_sig` and `th_cert` are captured for `tls_cert_verify`, exactly as
// the record layer has always done (`__verify_conn`). A resumed
// handshake captures nothing — the PSK authenticates the server.
//
// A server that asks for a client certificate gets the one given to
// _cli_hs_message_as, with the signature that proves its key, when it is of a
// kind the server takes; otherwise an empty Certificate message (RFC 8446
// §4.4.2), and whether to go on without one is the server's decision.

// The machine's state, behind the CliHs handle below. Sealed (`raw`):
// the handshake trusts its keys and buffers to be the ones it set.
raw : CliHsImpl {
    ( Vec u ) sni  // host bytes for server_name
    ( Vec u ) alpn  // ALPN offer, wire form (tls_alpn_pack)
    ( Vec u ) ext_out  // extra ClientHello extension(s), wire-framed
    i ext_want  // EncryptedExtensions extension type required (0 = none)
    ( Vec u ) ext_in  // its body once seen
    i ext_in_present
    i compat  // 1: TLS-over-TCP middlebox compatibility (a 32-byte legacy_session_id, RFC 8446 D.4);
    // 0: QUIC, where the session id MUST be empty (RFC 9001 §8.4)
    i state
    i err  // failure kind: 1 TlsHandshake 2 TlsProtocol 3 TlsBadCipher 4 TlsHRR
    Sha256 trh  // incremental transcript hash
    i cipher  // 0 ChaCha20-Poly1305 · 1 AES-128-GCM
    i version  // 13 / 12, known from the ServerHello on
    i kx_group  // 4588 X25519MLKEM768 · 29 x25519 · 23 secp256r1
    i resumed  // 1 when the server took the offered ticket
    i offer  // 1 when a ticket was offered
    ( Vec u ) x_priv  // X25519 ephemeral
    ( Vec u ) x_pub
    ( Vec u ) p256_priv  // P-256 ephemeral scalar
    ( Vec u ) pq_dk  // ML-KEM-768 decapsulation key
    ( Vec u ) random
    ( Vec u ) sessid
    ( Vec u ) tk_ticket  // the offered ticket and its PSK
    ( Vec u ) tk_psk
    i tk_age_add
    i tk_lifetime
    i tk_received_ms
    ( Vec u ) res_early  // early_secret(PSK) while offering
    ( Vec u ) alpn_sel  // what the server selected (checked against `alpn`)
    ( Vec u ) c_hs
    ( Vec u ) s_hs
    ( Vec u ) master
    ( Vec u ) c_ap
    ( Vec u ) s_ap
    ( Vec u ) res_master
    ( Vec u ) cert_msg  // raw Certificate message, for the verifier
    ( Vec u ) cv_sig  // CertificateVerify signature
    ( Vec u ) th_cert  // transcript hash through Certificate
    i cv_scheme  // CertificateVerify SignatureScheme
    ( Vec u ) out_ch  // the ClientHello, to send in the clear
    ( Vec u ) out_fin  // the client's last flight, to send under c_hs: the Finished, after an empty Certificate when one was asked for
    i ee_seen  // 1 once the server sent its EncryptedExtensions
    i cert_asked  // 1 once the server sent a CertificateRequest
    ( Vec u ) cert_ctx  // its certificate_request_context, echoed in the answer
    i cert_fits  // 1 once it said that it takes a signature of the kind that the client shows
    ( Vec u ) sh  // the ServerHello, kept only for a TLS 1.2 fallback
}

// A CliHs is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: CliHs { ( Shared CliHsImpl ) ctl }

@ CliHs_share CliHs h → CliHs { ^ @ CliHs { ( shared_clone [CliHsImpl] . h ctl ) } }

@ CliHs_drop sink CliHs h → v {}

@ __CliHs_ptr CliHs h → *CliHsImpl { ^ ( shared_ptr [CliHsImpl] . h ctl ) }

@ _cli_hs_new s server_name s alpn ( Vec u ) sess → CliHs {
    : ( Shared CliHsImpl ) h__box ( shared_zero [CliHsImpl] )
    : ~ * CliHsImpl h ( shared_ptr [CliHsImpl] h__box )
    = . h sni ( bytes_from_str server_name )
    = . h alpn ( tls_alpn_pack alpn )
    = . h ext_out ( vec_new [u] )
    = . h ext_want 0
    = . h ext_in ( vec_new [u] )
    = . h ext_in_present 0
    = . h compat 1
    = . h state 0
    = . h err 0
    // Incremental transcript hash, snapshotted at the checkpoints —
    // the server's machine hashes the same way.
    = . h trh ( sha256_init )
    = . h cipher 0
    = . h version 13
    = . h kx_group 0
    = . h resumed 0
    = . h offer 0
    = . h x_priv ( vec_new [u] )
    = . h x_pub ( vec_new [u] )
    = . h p256_priv ( vec_new [u] )
    = . h pq_dk ( vec_new [u] )
    = . h random ( vec_new [u] )
    = . h sessid ( vec_new [u] )
    = . h tk_ticket ( vec_new [u] )
    = . h tk_psk ( vec_new [u] )
    = . h tk_age_add 0
    = . h tk_lifetime 0
    = . h tk_received_ms 0
    = . h alpn_sel ( vec_new [u] )
    = . h c_hs ( vec_new [u] )
    = . h s_hs ( vec_new [u] )
    = . h master ( vec_new [u] )
    = . h c_ap ( vec_new [u] )
    = . h s_ap ( vec_new [u] )
    = . h res_master ( vec_new [u] )
    = . h cert_msg ( vec_new [u] )
    = . h cv_sig ( vec_new [u] )
    = . h th_cert ( vec_new [u] )
    = . h cv_scheme 0
    = . h out_ch ( vec_new [u] )
    = . h out_fin ( vec_new [u] )
    = . h ee_seen 0
    = . h cert_asked 0
    = . h cert_ctx ( vec_new [u] )
    = . h cert_fits 0
    = . h sh ( vec_new [u] )
    // A usable exported session becomes the pre_shared_key offer; the
    // server may still decline it (rotated ticket key, expired, or no
    // resumption at all), in which case the handshake is simply the
    // full one — nothing here is trusted until the ServerHello says
    // the ticket was taken.
    ? ( __cli_sess_load . h 0 sess ) {
        = . h offer 1
        = . h res_early ( _psk_early . h tk_psk )
    } { = . h res_early ( vec_new [u] ) }
    ^ @ CliHs { h__box }
}

@ _cli_hs_set_ext CliHs h__h ( Vec u ) ext_out i want → v {
    : *CliHsImpl h ( __CliHs_ptr h__h )
    ( vec_clear [u] . h ext_out )
    ( bytes_extend_bytes . h ext_out ext_out )
    = . h ext_want want
}

@ _cli_hs_set_compat CliHs h__h i on → v {
    : *CliHsImpl h ( __CliHs_ptr h__h )
    = . h compat on
}

// What the QUIC driver (std/quic_tls.nu) reads off the machine. Vecs are
// the machine's own, lent.
@ _cli_hs_state CliHs h → i { ^ . ( __CliHs_ptr h ) state }

@ _cli_hs_version CliHs h → i { ^ . ( __CliHs_ptr h ) version }

@ _cli_hs_cipher CliHs h → i { ^ . ( __CliHs_ptr h ) cipher }

@ _cli_hs_kx_group CliHs h → i { ^ . ( __CliHs_ptr h ) kx_group }

@ _cli_hs_resumed CliHs h → i { ^ . ( __CliHs_ptr h ) resumed }

@ _cli_hs_cv_scheme CliHs h → i { ^ . ( __CliHs_ptr h ) cv_scheme }

@ _cli_hs_out_ch CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) out_ch }

@ _cli_hs_out_fin CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) out_fin }

@ _cli_hs_ext_in CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) ext_in }

@ _cli_hs_alpn_sel CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) alpn_sel }

@ _cli_hs_cert_msg CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) cert_msg }

@ _cli_hs_cv_sig CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) cv_sig }

@ _cli_hs_th_cert CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) th_cert }

@ _cli_hs_c_hs CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) c_hs }

@ _cli_hs_s_hs CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) s_hs }

@ _cli_hs_c_ap CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) c_ap }

@ _cli_hs_s_ap CliHs h → ( Vec u ) { ^ . ( __CliHs_ptr h ) s_ap }

@ __cli_hs_fail inout CliHsImpl h i err i alert → i {
    = . h state 4
    = . h err err
    ^ alert
}

@ _cli_hs_err CliHs h__h → TlsErr {
    : ~ * CliHsImpl h ( __CliHs_ptr h__h )
    ^ ( __cli_hs_errk . h 0 )
}

@ __cli_hs_errk inout CliHsImpl h → TlsErr {
    ? == . h err 2 { ^ # TlsErr TlsProtocol } {}
    ? == . h err 3 { ^ # TlsErr TlsBadCipher } {}
    ? == . h err 4 { ^ # TlsErr TlsHRR } {}
    ^ # TlsErr TlsHandshake
}

// Load an exported session onto the machine as the offer for its
// handshake. F (and nothing loaded) for an empty, malformed or expired
// blob — the caller then simply does a full handshake.
@ __cli_sess_load inout CliHsImpl h ( Vec u ) sess → b {
    : i n ( vec_len [u] sess )
    ? | < n 21 != ( _t_bget sess 0 ) 1 { ^ F } {}
    : i age_add ( _rdint sess 1 4 )
    : i lifetime ( _rdint sess 5 4 )
    : i received ( _rdint sess 9 8 )
    : i plen ( _rdint sess 17 2 )
    : i tp + 19 plen
    ? > + tp 2 n { ^ F } {}
    : i tlen ( _rdint sess tp 2 )
    ? | == tlen 0 != + + tp 2 tlen n { ^ F } {}
    // RFC 8446 §4.6.1: a ticket is usable for ticket_lifetime seconds
    // (never more than 7 days); past that the server will decline it, so
    // do not offer it.
    : i age_ms - ( now_ms ) received
    ? | < age_ms 0 > age_ms * lifetime 1000 { ^ F } {}
    = . h tk_psk ( bytes_slice sess 19 tp )
    = . h tk_ticket ( bytes_slice sess + tp 2 n )
    = . h tk_age_add age_add
    = . h tk_lifetime lifetime
    = . h tk_received_ms received
    ^ T
}

// Fresh key shares for every group we offer and the ClientHello that
// carries them, into `out_ch`.
@ _cli_hs_start CliHs h__h → v {
    : ~ * CliHsImpl h ( __CliHs_ptr h__h )
    ( _cli_hs_start_in . h 0 )
}

@ _cli_hs_start_in inout CliHsImpl h → v {
    ? != . h state 0 { ^ } {}
    = . h x_priv ( _rand_bytes 32 )
    = . h x_pub ( x25519_base . h x_priv )
    = . h p256_priv ( _rand_bytes 32 )
    : ( Vec u ) p256pub ( p256_ecdh_keygen . h p256_priv )
    // ML-KEM-768 for the hybrid group. The decapsulation key stays on
    // the machine until the server's share arrives; the encapsulation
    // key travels in the ClientHello.
    : MlkemKeys pqkeys ( mlkem_keygen 768 )
    : ( Vec u ) pqpub ( bytes_slice ( mlkem_ek pqkeys ) 0 ( vec_len [u] ( mlkem_ek pqkeys ) ) )
    = . h pq_dk ( bytes_slice ( mlkem_dk pqkeys ) 0 ( vec_len [u] ( mlkem_dk pqkeys ) ) )
    = . h random ( _rand_bytes 32 )
    = . h sessid ( _rand_bytes ? != . h compat 0 32 0 )
    : ~ i obf_age 0
    ? == . h offer 1 {
        : i age - ( now_ms ) . h tk_received_ms
        = obf_age & + age . h tk_age_add 4294967295
    } {}
    : ( Vec u ) noid ( vec_new [u] )
    : ( Vec u ) ch ( __build_client_hello . h sni . h x_pub p256pub pqpub . h random . h sessid . h alpn . h ext_out ? == . h offer 1 . h tk_ticket noid obf_age )
    ? == . h offer 1 {
        : ( Vec u ) binder ( _psk_binder_over . h res_early ch - ( vec_len [u] ch ) 35 )
        ( __ch_patch_binder ch binder )
    } {}
    ( sha256_update . h trh ch )
    = . h out_ch ch
    = . h state 1
}

// The ServerHello: cipher and version, the server's key share, and the
// whole handshake key schedule. On success `state` is 2 and c_hs / s_hs
// are the handshake traffic secrets.
@ _cli_hs_server_hello CliHs h__h ( Vec u ) sh → i {
    : ~ * CliHsImpl h ( __CliHs_ptr h__h )
    ^ ( _cli_hs_server_hello_in . h 0 sh )
}

@ _cli_hs_server_hello_in inout CliHsImpl h ( Vec u ) sh → i {
    ? != . h state 1 { ^ ( __cli_hs_fail h 1 10 ) } {}
    // handshake type 2, and at least the fixed part of the body
    ? | < ( vec_len [u] sh ) 42 != ( _t_bget sh 0 ) 2 { ^ ( __cli_hs_fail h 1 50 ) } {}
    : i suite ( __sh_suite sh )
    = . h version ( __suite_version suite )
    = . h cipher ( __suite_cipher suite )
    ? == . h version 12 {
        // TLS 1.2: none of the 1.3 schedule applies. The hello is kept
        // for a caller that speaks 1.2 (the TCP record layer does);
        // QUIC refuses it.
        = . h sh ( bytes_slice sh 0 ( vec_len [u] sh ) )
        ^ 0
    } {}
    : ~ ( Vec u ) spub ( vec_new [u] )
    : ~ i bad 0
    : !( Vec u ) TlsErr spkr ( __parse_server_hello sh )
    ?? spkr {
        T k → { = spub k }
        F e → { = bad ?? e { TlsHRR → 4 TlsBadCipher → 3 _ → 1 } }
    }
    // A HelloRetryRequest is not taken up (every share is in the first
    // hello, so a server has no reason to send one): handshake_failure.
    // A suite or key_share we cannot use is illegal_parameter.
    ? != bad 0 { ^ ( __cli_hs_fail h bad ? == bad 4 40 47 ) } {}
    ( sha256_update . h trh sh )

    // The negotiated group is told by the server key-exchange length:
    // X25519 is 32 bytes, an uncompressed secp256r1 point is 65, and
    // the X25519MLKEM768 share is 1088 + 32 = 1120.
    //
    // For the hybrid group the shared secret handed to the key schedule
    // is `ML-KEM shared secret ‖ X25519 shared secret` — 64 bytes,
    // ML-KEM first, matching the order of the shares. Concatenation is
    // what makes it a hybrid worth having: HKDF-Extract over the pair
    // is at least as strong as either half, so the handshake survives
    // ML-KEM being broken *and* survives X25519 being broken.
    : i sl ( vec_len [u] spub )
    ? & & != sl 1120 != sl 65 != sl 32 { ^ ( __cli_hs_fail h 2 47 ) } {}
    = . h kx_group ? == sl 1120 4588 ? == sl 65 23 29
    : ( Vec u ) ecdhe ? == sl 1120
    ( __hybrid_shared . h pq_dk . h x_priv spub )
    ? == sl 65 ( p256_ecdh_shared . h p256_priv spub ) ( x25519 . h x_priv spub )
    // RFC 8446 §7.4.2 — abort if the ECDHE output is all-zero (peer sent
    // a low-order / small-subgroup point forcing a known shared secret).
    ? ( _all_zero ecdhe ) { ^ ( __cli_hs_fail h 2 47 ) } {}

    : ( Vec u ) z32 ( vec_with_cap [u] 32 )
    : ~ i zk 0
    ~ < zk 32 { ( vec_push [u] z32 # u 0 ) = zk + zk 1 }
    : ( Vec u ) empty ( vec_new [u] )
    : ( Vec u ) ehash ( sha256_pure empty )
    // The server took our ticket iff its ServerHello carries
    // pre_shared_key; then the early secret is the PSK's and no
    // Certificate / CertificateVerify will follow — the PSK is the proof
    // of identity (only the issuer of the ticket knows it).
    ? & == . h offer 1 ( __sh_has_psk sh ) { = . h resumed 1 } {}
    : ( Vec u ) early ? == . h resumed 1 ( bytes_slice . h res_early 0 32 ) ( hkdf_extract empty z32 )
    : ( Vec u ) derived1 ( derive_secret early `derived` ehash )
    // handshake_secret derives three secrets: prepared once.
    : ( Vec u ) hs_secret ( hkdf_extract derived1 ecdhe )
    : HmacSha256 hsk ( hmac_sha256_key hs_secret )
    : ( Vec u ) th_sh ( sha256_snapshot . h trh )
    = . h c_hs ( derive_secret_prk hsk `c hs traffic` th_sh )
    = . h s_hs ( derive_secret_prk hsk `s hs traffic` th_sh )
    : ( Vec u ) derived2 ( derive_secret_prk hsk `derived` ehash )
    = . h master ( hkdf_extract derived2 z32 )
    = . h state 2
    ^ 0
}

// Offset of the data of extension `want` within msg[es..ee), or -1.
@ __cli_find_ext ( Vec u ) msg i es i ee i want → i {
    : ~ i p es
    : ~ i found -1
    ~ & < + p 4 + ee 1 == found -1 {
        : i et ( _rdint msg p 2 )
        : i el ( _rdint msg + p 2 2 )
        ? == et want { = found + p 4 } { = p + + p 4 el }
    }
    ^ found
}

// Answer a CertificateRequest: the Certificate and, unless it is empty, the
// CertificateVerify, added to `flight` and to the transcript.
@ __cli_show_ident inout CliHsImpl h ( Vec u ) flight ? TlsShown ident → v {
    : i cl ( vec_len [u] . h cert_ctx )
    : ( Vec u ) body ( vec_new [u] )
    ( vec_push [u] body # u cl )
    ( _tls_cat body . h cert_ctx )
    ?? ident {
        T a → {
            ? != . h cert_fits 0 {
                : TlsIdent id ( arc_get [TlsIdent] . a id )
                ( _u24 body ( vec_len [u] . id chain ) )
                ( _tls_cat body . id chain )
                : ( Vec u ) cert ( _tls_hs_wrap 11 body )
                ( sha256_update . h trh cert )
                ( _tls_cat flight cert )
                : ( Vec u ) signed ( _tls_cv_content T ( sha256_snapshot . h trh ) )
                : ( Vec u ) verify ( _tls_hs_wrap 15 ( _tls_shown_sign a ( sha256_pure signed ) signed ) )
                ( sha256_update . h trh verify )
                ( _tls_cat flight verify )
                ^
            } {}
        }
        F → {}
    }
    ( _u24 body 0 )
    : ( Vec u ) none ( _tls_hs_wrap 11 body )
    ( sha256_update . h trh none )
    ( _tls_cat flight none )
}

// Is `scheme` in the list of SignatureSchemes at `at` (its length first)?
@ __cli_scheme_in ( Vec u ) m i at i scheme → b {
    : i end + + at 2 ( _rdint m at 2 )
    ? > end ( vec_len [u] m ) { ^ F } {}
    : ~ i k + at 2
    ~ <= + k 2 end {
        ? == ( _rdint m k 2 ) scheme { ^ T } {}
        = k + k 2
    }
    ^ F
}

// One message of the server's flight, under the handshake keys.
@ _cli_hs_message CliHs h__h ( Vec u ) m → i {
    : ~ * CliHsImpl h ( __CliHs_ptr h__h )
    ^ ( _cli_hs_message_in . h 0 m @ ?TlsShown { F } )
}

@ _cli_hs_message_as CliHs h__h ( Vec u ) m ? TlsShown ident → i {
    : ~ * CliHsImpl h ( __CliHs_ptr h__h )
    ^ ( _cli_hs_message_in . h 0 m ident )
}

@ _cli_hs_message_in inout CliHsImpl h ( Vec u ) m ? TlsShown ident → i {
    ? != . h state 2 { ^ ( __cli_hs_fail h 1 10 ) } {}
    ? < ( vec_len [u] m ) 4 { ^ ( __cli_hs_fail h 1 50 ) } {}
    : i t ( _t_bget m 0 )
    // Nothing but the flight belongs here: a hello, EndOfEarlyData, a
    // ticket or a KeyUpdate before the Finished is unexpected_message.
    ? | | | | == t 1 == t 2 == t 4 == t 5 == t 24 { ^ ( __cli_hs_fail h 1 10 ) } {}
    // EncryptedExtensions opens the flight, once (RFC 8446 §4.3.1).
    ? != == t 8 == . h ee_seen 0 { ^ ( __cli_hs_fail h 1 10 ) } {}

    ? == t 20 {
        // Finished: the MAC is over the transcript BEFORE this message.
        : ( Vec u ) th_cv ( sha256_snapshot . h trh )
        : ( Vec u ) expect ( _finished_mac . h s_hs th_cv )
        : b okfin ( _cmp_finished m expect )
        ? okfin {} { ^ ( __cli_hs_fail h 1 51 ) }
        ( sha256_update . h trh m )
        // application traffic secrets: transcript through the server
        // Finished
        : ( Vec u ) th_sf ( sha256_snapshot . h trh )
        // master_secret derives three secrets: prepared once.
        : HmacSha256 mk ( hmac_sha256_key . h master )
        = . h c_ap ( derive_secret_prk mk `c ap traffic` th_sf )
        = . h s_ap ( derive_secret_prk mk `s ap traffic` th_sf )
        // The client's flight: the Finished — after the Certificate a
        // CertificateRequest is owed, and the CertificateVerify of one that
        // is not empty; its MAC then covers them.
        : ( Vec u ) flight ( vec_with_cap [u] 48 )
        ? == . h cert_asked 1 { ( __cli_show_ident h flight ident ) } {}
        : ( Vec u ) cfin ( _finished_mac . h c_hs ( sha256_snapshot . h trh ) )
        : ( Vec u ) finmsg ( vec_with_cap [u] 36 )
        ( vec_push [u] finmsg # u 20 )
        ( _u24 finmsg 32 )
        ( _tls_cat finmsg cfin )
        // resumption_master_secret: transcript through our own Finished.
        // Every NewSessionTicket the server sends from here on derives
        // its PSK from this (see __client_take_ticket).
        ( sha256_update . h trh finmsg )
        : ( Vec u ) th_cf ( sha256_final . h trh )
        = . h res_master ( derive_secret_prk mk `res master` th_cf )
        ( bytes_extend_bytes flight finmsg )
        = . h out_fin flight
        = . h state 3
        ^ 0
    } {}

    ? == t 8 {
        = . h ee_seen 1
        // EncryptedExtensions — the negotiated ALPN. The server must
        // pick from OUR list (RFC 7301 §3.2); anything else is a
        // protocol violation answered with no_application_protocol.
        : ( Vec u ) sel ( __ee_alpn m )
        ? > ( vec_len [u] sel ) 0 {
            ? ( _alpn_offered_packed . h alpn sel ) {
                = . h alpn_sel sel
            } {
                ^ ( __cli_hs_fail h 1 120 )
            }
        } {}
        // The extension a driver requires (QUIC: transport parameters).
        ? != . h ext_want 0 {
            : i n ( vec_len [u] m )
            : i extlen ( _rdint m 4 2 )
            : i ee ? > + 6 extlen n n + 6 extlen
            : i xo ( __cli_find_ext m 6 ee . h ext_want )
            ? < xo 0 { ^ ( __cli_hs_fail h 1 109 ) } {}
            : i xl ( _rdint m - xo 2 2 )
            ? > + xo xl ee { ^ ( __cli_hs_fail h 1 50 ) } {}
            = . h ext_in_present 1
            ( vec_clear [u] . h ext_in )
            : ( Vec u ) xb ( bytes_slice m xo + xo xl )
            ( bytes_extend_bytes . h ext_in xb )
        } {}
    } {}
    ? == t 13 {
        // CertificateRequest: context(1+n), extensions(2+n). Once, ahead of
        // the server's Certificate, and never in a resumed handshake.
        ? | | == . h cert_asked 1 == . h resumed 1 > ( vec_len [u] . h cert_msg ) 0 { ^ ( __cli_hs_fail h 1 10 ) } {}
        : i cl ( _t_bget m 4 )
        ? > + 7 cl ( vec_len [u] m ) { ^ ( __cli_hs_fail h 1 50 ) } {}
        ? != + + 7 cl ( _rdint m + 5 cl 2 ) ( vec_len [u] m ) { ^ ( __cli_hs_fail h 1 50 ) } {}
        = . h cert_asked 1
        = . h cert_ctx ( bytes_slice m 5 + 5 cl )
        // signature_algorithms (13): what the server can check.
        : i at ( __cli_find_ext m + 7 cl ( vec_len [u] m ) 13 )
        ?? ident {
            T a → { ? & >= at 0 ( __cli_scheme_in m at ( _tls_ident_scheme ( arc_get [TlsIdent] . a id ) ) ) { = . h cert_fits 1 } {} }
            F → {}
        }
    } {}
    ? == t 11 {
        = . h cert_msg ( bytes_slice m 0 ( vec_len [u] m ) )
    } {}
    ? == t 15 {
        // CertificateVerify: the transcript through Certificate (before
        // this message), the scheme and the signature — for the verifier.
        ? < ( vec_len [u] m ) 8 { ^ ( __cli_hs_fail h 1 50 ) } {}
        = . h th_cert ( sha256_snapshot . h trh )
        = . h cv_scheme ( _rdint m 4 2 )
        : i siglen ( _rdint m 6 2 )
        ? > + 8 siglen ( vec_len [u] m ) { ^ ( __cli_hs_fail h 1 50 ) } {}
        = . h cv_sig ( bytes_slice m 8 + 8 siglen )
    } {}
    ( sha256_update . h trh m )
    ^ 0
}

// Send an alert record (RFC 8446 §6) the way the peer can read it right
// now: under the current write keys once there are any, in the clear
// before that. Best effort — the connection is being torn down.
@ __cli_say_alert inout TlsConnImpl c i desc → v {
    ? > ( vec_len [u] . c c_key ) 0 { ( __send_alert c desc ) ^ } {}
    : ( Vec u ) alert ( vec_with_cap [u] 2 )
    ( vec_push [u] alert # u 2 )
    ( vec_push [u] alert # u desc )
    : !v TlsErr _w ( _send_plain c 21 alert )
}

// The handshake machine is the caller's binding: it goes with that scope.
@ __cli_abort inout TlsConnImpl c TlsErr e → !v TlsErr {
    ( _tls_close_in c )
    ^ @ !v TlsErr { F e }
}

// Core client handshake over a socket: the record layer around `CliHs`.
// `alpn` is the space-separated list of ALPN protocols to offer, most
// preferred first (e.g. "h2 http/1.1"); empty means no ALPN extension
// is sent. The negotiated protocol (from the server's
// EncryptedExtensions, checked to be one we offered) is stored in
// `c.alpn_sel`.
@ __tls_handshake i raw s server_name s alpn ( Vec u ) sess → !TlsConn TlsErr {
    ^ ( __tls_handshake_until raw server_name alpn sess ( __cli_no_terms ) 0 )
}

// __tls_handshake bounded by `deadline_ns` (absolute nurl_monotonic_ns;
// 0 = none). Without one, each read waits up to 20 s — an unresponsive
// peer fails the handshake instead of blocking the client for ever.
// With one, the reads and writes share it: each read's timeout is what
// is left, the writes carry it as their write deadline, and a passed
// deadline fails the handshake (TlsRead / TlsWrite; the caller, who
// knows the deadline, reports it as a timeout). The 20 s read timeout
// is what the established connection keeps either way.
@ __tls_handshake_until i raw s server_name s alpn ( Vec u ) sess TlsClient how i deadline_ns → !TlsConn TlsErr {
    // The connection owns the socket from here, on every path: a connect
    // that failed is closed with it (it used to be left open).
    : TlsConn c__h ( _tls_conn_new raw )
    ? != ( nurl_tcp_err_kind raw ) 0 { ^ @ !TlsConn TlsErr { F # TlsErr TlsConnect } } {}
    ^ ( __tls_handshake_on c__h server_name alpn sess how deadline_ns )
}

// The client handshake on a connection made over a socket or a
// transport: its I/O knobs go to whichever it has.
@ __tls_handshake_on sink TlsConn c__h s server_name s alpn ( Vec u ) sess TlsClient how i deadline_ns → !TlsConn TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ? > deadline_ns 0 {
        = . c hs_deadline_ns deadline_ns
        ( _tls_io_write_deadline . c 0 deadline_ns )
    } {
        ( _tls_io_timeout . c 0 20000 )
    }
    // The handshake machine goes with this scope, on every path out of it.
    : CliHs hs__h ( _cli_hs_new server_name alpn sess )
    : ~ * CliHsImpl hs ( __CliHs_ptr hs__h )
    : !v TlsErr r ( __cli_connect . c 0 . hs 0 server_name how )
    ?? r {
        T _ → {
            // The established connection keeps no handshake deadline. (A
            // failed handshake has already closed the socket — touching
            // it then would be a use after free.)
            ? > deadline_ns 0 {
                = . c hs_deadline_ns 0
                ( _tls_io_write_deadline . c 0 0 )
                ( _tls_io_timeout . c 0 20000 )
            } {}
            ^ @ !TlsConn TlsErr { T c__h }
        }
        F e → ^ @ !TlsConn TlsErr { F e }
    }
}

// The client side of a handshake over transport `t` — std/net's adapter
// of a socket that is not the kernel's, a simulated network's — with
// every knob of tls_attach_full_until: the ALPN list ("" = none), a
// resumption session (empty = none), verification of the chain and the
// host name when `verify` is non-zero, and a deadline over the whole
// handshake (absolute monotonic ns; 0 = none). The connection owns `t`
// from here, on every path.
@ tls_attach_over sink %TlsTransport t s server_name s alpn ( Vec u ) sess i verify i deadline_ns → !TlsConn TlsErr {
    : !TlsConn TlsErr r ( __tls_handshake_on ( _tls_conn_over t ) server_name alpn sess ( __cli_no_terms ) deadline_ns )
    ? != verify 0 { ^ ( __verify_conn r server_name ) } {}
    ^ r
}

// ── a client's terms ──────────────────────────────────────────────
//
// How a client checks the server, and what it shows of itself: what
// tls_attach_with, tls_attach_over_with and std/net's tcp_starttls_with
// take. A new one is the safe one, and says nothing more than it has to:
//
//   : ~ TlsClient how ( tls_client_new )
//   = . how roots @ ?TlsRoots { T \ ( tls_roots_pem ca_pem ) }   trust this CA, not the system's
//   = . how check # TlsCheck TlsCheckChain       …and any name it vouches for
//   ( tls_client_show how id )                   a certificate, for a server that asks (tls_ident_pem)
//   = . how alpn ( string_from `h2 http/1.1` )   the protocols to offer, the preferred first
//
// tls_roots_pem answers an error when the PEM has no certificate. `roots` left
// F means the system's.
: | TlsCheck {
    TlsCheckNone  // no check: whoever is in between can be the server
    TlsCheckChain  // the chain ends in a trusted root; the name is not compared
    TlsCheckName  // …and the certificate is for the host's name
}

: TlsClient {
    TlsCheck check
    ? TlsRoots roots
    ? TlsShown ident
    String alpn
}

@ tls_client_new → TlsClient { ^ @ TlsClient { # TlsCheck TlsCheckName @ ?TlsRoots { F } @ ?TlsShown { F } ( string_new ) } }

// Show `id` to a server that asks for a certificate.
@ tls_client_show inout TlsClient how ( Arc TlsIdent ) id → v { = . how ident @ ?TlsShown { T ( tls_shown id ) } }

// The client side of a handshake over a runtime socket, on the terms of
// `how`, and the whole of it bounded by `deadline_ns` (absolute monotonic
// ns; 0 = none).
// requires: `raw` is a live runtime TCP handle the TlsConn then owns (as
// for every tls_attach*; a program reaches it through tcp_starttls_with).
// SAFETY: hands `raw` on to the TlsConn, which owns it from there and closes
// it on every path.
raw @ tls_attach_with i raw s server_name TlsClient how i deadline_ns → !TlsConn TlsErr {
    ^ ( __tls_handshake_until raw server_name ( string_data . how alpn ) ( vec_new [u] ) how deadline_ns )
}

// tls_attach_with over transport `t`, as tls_attach_over.
@ tls_attach_over_with sink %TlsTransport t s server_name TlsClient how i deadline_ns → !TlsConn TlsErr {
    ^ ( __tls_handshake_on ( _tls_conn_over t ) server_name ( string_data . how alpn ) ( vec_new [u] ) how deadline_ns )
}

// The terms of the functions that check afterwards, or not at all.
@ __cli_no_terms → TlsClient { ^ @ TlsClient { # TlsCheck TlsCheckNone @ ?TlsRoots { F } @ ?TlsShown { F } ( string_new ) } }

// The end of a handshake with a server that `how` does not trust. It comes
// before anything of the client's is sent: whoever asks for its certificate
// is known by then.
@ __cli_distrust inout TlsConnImpl c → !v TlsErr {
    ( __cli_say_alert c 42 )  // bad_certificate
    ^ ( __cli_abort c # TlsErr TlsBadCert )
}

@ __cli_named TlsClient how → b { ^ ?? . how check { TlsCheckName → T _ → F } }

@ __cli_checks TlsClient how → b { ^ ?? . how check { TlsCheckNone → F _ → T } }

// The record layer around the machine: ClientHello out, the server's
// flight in, Finished out, keys installed on `c`.
@ __cli_connect inout TlsConnImpl c inout CliHsImpl hs s server_name TlsClient how → !v TlsErr {
    // ── ClientHello ──
    ( _cli_hs_start_in hs )
    // The offered ticket stays on the connection: a resumed handshake
    // brings no certificate and need not bring a new ticket, and
    // tls_session_export still has to hand this one on.
    ? == . hs offer 1 {
        = . c tk_ticket ( bytes_slice . hs tk_ticket 0 ( vec_len [u] . hs tk_ticket ) )
        = . c tk_psk ( bytes_slice . hs tk_psk 0 ( vec_len [u] . hs tk_psk ) )
        = . c tk_age_add . hs tk_age_add
        = . c tk_lifetime . hs tk_lifetime
        = . c tk_received_ms . hs tk_received_ms
    } {}
    : !v TlsErr sw ( _send_plain c 22 . hs out_ch )
    ?? sw { T _ → {} F e → { ^ ( __cli_abort c e ) } }

    // ── ServerHello ──
    : !( Vec u ) TlsErr shr ( __next_hs c )
    : ( Vec u ) sh ?? shr { T m → m F e → { ^ ( __cli_abort c e ) } }
    : i shrc ( _cli_hs_server_hello_in hs sh )
    ? != shrc 0 {
        ( __cli_say_alert c shrc )
        ^ ( __cli_abort c ( __cli_hs_errk hs ) )
    } {}
    = . c version . hs version
    = . c cipher . hs cipher

    // ── TLS 1.2 fallback ──
    // The 1.2 path owns what it is handed, so it gets copies of the
    // machine's ephemerals and the hellos, and the machine goes.
    ? == . c version 12 {
        : ( Vec u ) priv ( bytes_slice . hs x_priv 0 ( vec_len [u] . hs x_priv ) )
        : ( Vec u ) cpub ( bytes_slice . hs x_pub 0 ( vec_len [u] . hs x_pub ) )
        : ( Vec u ) random ( bytes_slice . hs random 0 ( vec_len [u] . hs random ) )
        : ( Vec u ) sessid ( bytes_slice . hs sessid 0 ( vec_len [u] . hs sessid ) )
        : ( Vec u ) ch ( bytes_slice . hs out_ch 0 ( vec_len [u] . hs out_ch ) )
        : ( Vec u ) tr ( bytes_slice . hs out_ch 0 ( vec_len [u] . hs out_ch ) )
        ( _tls_cat tr sh )
        = . c kx_p256 ( bytes_slice . hs p256_priv 0 ( vec_len [u] . hs p256_priv ) )
        // ALPN under 1.2 is answered in the ServerHello itself. Without
        // this a load balancer that picked h2 there was spoken to in
        // HTTP/1.1 — and every request to it failed.
        : ( Vec u ) sel12 ( __sh_alpn sh )
        ? & > ( vec_len [u] sel12 ) 0 ( _alpn_offered_packed . hs alpn sel12 ) {
            = . c alpn_sel sel12
        } {}
        ^ ( __tls12_handshake c sh priv cpub random sessid ch tr server_name how )
    } {}
    = . c kx_group . hs kx_group
    = . c resumed . hs resumed

    // handshake keys: the client writes under c_hs, reads the server
    // under s_hs
    ( _set_keys c 0 . hs s_hs )
    ( _set_keys c 1 . hs c_hs )
    = . c enc_read 1

    // ── server flight: EE, Certificate, CertVerify, Finished ──
    : ~ i rc 0
    ~ & == rc 0 != . hs state 3 {
        : !( Vec u ) TlsErr mr ( __next_hs c )
        ?? mr {
            F e → { ^ ( __cli_abort c e ) }
            T msg → {
                // Everything the server proves itself with has come by its
                // Finished, which the client's own flight follows.
                ? & & == ( _t_bget msg 0 ) 20 != . hs resumed 1 ( __cli_checks how ) {
                    ? != 0 ( tls_cert_verify_as . hs cert_msg . hs cv_scheme . hs cv_sig . hs th_cert server_name ( __cli_named how ) . how roots ) { ^ ( __cli_distrust c ) } {}
                } {}
                = rc ( _cli_hs_message_in hs msg . how ident )
            }
        }
    }
    ? != rc 0 {
        ( __cli_say_alert c rc )
        ^ ( __cli_abort c ( __cli_hs_errk hs ) )
    } {}
    // what the verifier and the callers read off the connection
    = . c cert_msg . hs cert_msg
    = . hs cert_msg ( vec_new [u] )
    = . c cv_sig . hs cv_sig
    = . hs cv_sig ( vec_new [u] )
    = . c th_cert . hs th_cert
    = . hs th_cert ( vec_new [u] )
    = . c cv_scheme . hs cv_scheme
    = . c alpn_sel . hs alpn_sel
    = . hs alpn_sel ( vec_new [u] )

    // ── client Finished (under handshake keys) ──
    // change_cipher_spec for middlebox compatibility
    : ( Vec u ) ccs ( vec_with_cap [u] 1 )
    ( vec_push [u] ccs # u 1 )
    // (A deadline may have passed while the server was checked. What the client
    // has not sent, the server does not have: no handshake.)
    : !v TlsErr cw ( _send_plain c 20 ccs )
    ?? cw { T _ → {} F e → { ^ ( __cli_abort c e ) } }
    // (A long certificate chain takes more than one record.)
    : ~ i off 0
    : i flen ( vec_len [u] . hs out_fin )
    ~ < off flen {
        : i end ? > + off 16384 flen flen + off 16384
        : !v TlsErr fw ( __send_encrypted c 22 ( bytes_slice . hs out_fin off end ) )
        ?? fw { T _ → {} F e → { ^ ( __cli_abort c e ) } }
        = off end
    }

    // switch to application traffic keys
    ( _set_keys c 0 . hs s_ap )
    ( _set_keys c 1 . hs c_ap )
    = . c established 1
    = . c res_master . hs res_master
    = . hs res_master ( vec_new [u] )
    ( _tls_ktls_auto c )
    ^ @ !v TlsErr { T 0 }
}

// Upgrade an already-connected fd to TLS (no ALPN). Insecure: does not
// verify the certificate (see tls_attach_verify).
@ tls_attach i raw s server_name → !TlsConn TlsErr {
    : ( Vec u ) nosess ( vec_new [u] )
    : !TlsConn TlsErr r ( __tls_handshake raw server_name `` nosess )
    ^ r
}

// Like tls_attach but offers ALPN protocols ("h2" or a preference list
// "h2 http/1.1"). After a successful handshake the negotiated protocol is
// readable via tls_alpn_selected (empty if the server declined ALPN).
// Insecure variant.
@ tls_attach_alpn i raw s server_name s alpn → !TlsConn TlsErr {
    : ( Vec u ) nosess ( vec_new [u] )
    : !TlsConn TlsErr r ( __tls_handshake raw server_name alpn nosess )
    ^ r
}

// tls_attach with a resumption offer: `sess` is what tls_session_export
// returned from an earlier connection to the same server. If the server
// takes it the handshake is the abbreviated PSK one (no certificate, one
// round trip, no signature to verify) and tls_is_resumed answers T;
// otherwise this is exactly tls_attach. Insecure variant — see
// tls_connect_resume for the verifying one.
@ tls_attach_resume i raw s server_name ( Vec u ) sess → !TlsConn TlsErr {
    ^ ( __tls_handshake raw server_name `` sess )
}

// Unverified connect with a resumption offer (the tls_connect_insecure
// of resumption — pinned / self-signed / test servers).
@ tls_connect_insecure_resume s host i port s server_name ( Vec u ) sess → !TlsConn TlsErr {
    : i raw ( nurl_tcp_connect host port )
    ^ ( tls_attach_resume raw server_name sess )
}

// Verifying connect with a resumption offer. A resumed connection is
// authenticated by the PSK (the ticket's issuer is the server verified
// when the session was made); a declined offer falls back to the full
// handshake and the usual chain / hostname verification.
@ tls_connect_resume s host i port s server_name ( Vec u ) sess → !TlsConn TlsErr {
    : i raw ( nurl_tcp_connect host port )
    : !TlsConn TlsErr r ( tls_attach_resume raw server_name sess )
    ^ ( __verify_conn r server_name )
}

// The ALPN protocol the server selected, as an owned String ("" if none).
// The key-exchange group the server selected, as its IANA number:
//
//   4588  X25519MLKEM768   hybrid, post-quantum + X25519
//     29  x25519
//     23  secp256r1
//      0  not negotiated yet, or a TLS 1.2 handshake
//
// Worth checking rather than assuming: offering the hybrid group does
// not mean getting it, and the difference is the whole point. A server
// that has not deployed ML-KEM silently falls back to X25519, and the
// handshake looks identical from every other angle.
@ tls_group TlsConn c__h → i {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ . c kx_group
}

// The SignatureScheme of this connection's CertificateVerify: on a client,
// what the server signed with; on a server, what it chose to sign with
// (ecdsa_secp256r1_sha256 0x0403, rsa_pss_rsae_sha256 0x0804, mldsa44/65/87
// 0x0904–0x0906). 0 on a resumed handshake, which carries no certificate.
@ tls_cv_scheme TlsConn c__h → i {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ . c cv_scheme
}

// What a client captured for the verifier (lent; empty on a resumed
// handshake): the raw Certificate message, the CertificateVerify
// signature, and the transcript hash through the Certificate —
// `tls_cv_verify ( tls_cert_msg c ) ( tls_cv_scheme c ) ( tls_cv_sig c )
// ( tls_th_cert c )` re-checks the server's proof of key possession.
@ tls_cert_msg TlsConn c__h → ( Vec u ) { ^ . ( __TlsConn_ptr c__h ) cert_msg }

// The server's own certificate out of that message (DER); empty when there is
// none: a resumed session, a server's side.
@ tls_peer_cert TlsConn c__h → ( Vec u ) {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ? < ( vec_len [u] . c cert_msg ) 5 { ^ ( vec_new [u] ) } {}
    ^ ( tls_leaf_der . c cert_msg ? == . c version 12 1 0 )
}

@ tls_cv_sig TlsConn c__h → ( Vec u ) { ^ . ( __TlsConn_ptr c__h ) cv_sig }

@ tls_th_cert TlsConn c__h → ( Vec u ) { ^ . ( __TlsConn_ptr c__h ) th_cert }

// T when the negotiated group carries a post-quantum component, so the
// session's forward secrecy survives a future quantum adversary
// recording it today.
@ tls_is_post_quantum TlsConn c__h → b {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ == . c kx_group 4588
}

// True iff the negotiated ALPN protocol is exactly `proto` — the
// allocation-free form of tls_alpn_selected for the per-connection
// dispatch question ("is this h2?").
@ tls_alpn_is TlsConn c__h s proto → b {
    : ( Slice u ) proto_v ( slice_of_str proto )
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    : i n ( vec_len [u] . c alpn_sel )
    ? != n ( nurl_str_len proto ) { ^ F } {}
    : *u p ( vec_data [u] . c alpn_sel )
    : ~ i k 0
    ~ < k n {
        ? != # i . p k ( slice_byte proto_v k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ tls_alpn_selected TlsConn c__h → String {
    : *TlsConnImpl c ( __TlsConn_ptr c__h )
    : String s ( string_new )
    : i n ( vec_len [u] . c alpn_sel )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [u] . c alpn_sel k ) { T b → ( string_push_char s # i b ) F _ → {} }
        = k + k 1
    }
    ^ s
}

// Establish a verified TLS 1.3 connection (the secure default): complete
// the handshake, then verify the server's CertificateVerify signature,
// the certificate chain up to the system trust store, the validity
// window, and that `server_name` matches the leaf SANs. On any failure
// the connection is closed and TlsBadCert is returned.
// TLS 1.2 verification: the ServerKeyExchange signature (authenticating
// the ephemeral key to the leaf cert) + the certificate chain.
@ __verify12 inout TlsConnImpl c s hostname b named ? TlsRoots roots → i {
    : X509 leaf ( tls_leaf_cert . c cert_msg 1 )
    ? ! . leaf ok { ^ 2 } {}
    : i sk ( tls12_ske_verify leaf . c cv_scheme . c cv_sig . c th_cert )
    ? != sk 0 { ^ sk } {}
    ^ ( tls_chain_verify_as . c cert_msg 1 hostname named roots )
}

@ tls_connect s host i port s server_name → !TlsConn TlsErr {
    : !TlsConn TlsErr r ( tls_connect_insecure host port server_name )
    ^ ( __verify_conn r server_name )
}

// Verifying counterpart of `tls_attach`: upgrade an already-connected
// socket to TLS and verify the chain / hostname against the system trust
// store (the secure default for STARTTLS-style upgrades).
@ tls_attach_verify i raw s server_name → !TlsConn TlsErr {
    : !TlsConn TlsErr r ( tls_attach raw server_name )
    ^ ( __verify_conn r server_name )
}

// Verifying counterpart of tls_attach_alpn: offer an ALPN protocol AND
// verify the chain / hostname. The negotiated protocol is then readable
// with tls_alpn_selected.
@ tls_attach_alpn_verify i raw s server_name s alpn → !TlsConn TlsErr {
    : !TlsConn TlsErr r ( tls_attach_alpn raw server_name alpn )
    ^ ( __verify_conn r server_name )
}

// Every client knob in one call: upgrade an already-connected socket to
// TLS offering the ALPN list `alpn` ("" = none) AND the resumption
// session `sess` (empty = none), verifying the chain / hostname when
// `verify` is non-zero. The one-knob variants above are this with a
// blank somewhere; an HTTP client that wants to resume a session on the
// same connection it negotiates HTTP/2 over needs all of them at once.
@ tls_attach_full i raw s server_name s alpn ( Vec u ) sess i verify → !TlsConn TlsErr {
    ^ ( tls_attach_full_until raw server_name alpn sess verify 0 )
}

// tls_attach_full with the whole handshake bounded by `deadline_ns`, an
// absolute nurl_monotonic_ns (std/time.nu's monotonic_ns); 0 = none,
// which is tls_attach_full. A deadline that passes fails the handshake.
// requires: `raw` is a live runtime TCP handle the TlsConn then owns (as
// for every tls_attach*; a program reaches it through tcp_starttls).
// SAFETY: as tls_attach_with.
raw @ tls_attach_full_until i raw s server_name s alpn ( Vec u ) sess i verify i deadline_ns → !TlsConn TlsErr {
    : !TlsConn TlsErr r ( __tls_handshake_until raw server_name alpn sess ( __cli_no_terms ) deadline_ns )
    ? != verify 0 { ^ ( __verify_conn r server_name ) } {}
    ^ r
}

// tls_attach_full over a fresh TCP connection to host:port.
@ tls_connect_full s host i port s server_name s alpn ( Vec u ) sess i verify → !TlsConn TlsErr {
    : i raw ( nurl_tcp_connect host port )
    ^ ( tls_attach_full raw server_name alpn sess verify )
}

// Shared post-handshake verification used by both tls_connect and
// tls_attach_verify: check the certificate (TLS 1.3 CertificateVerify or
// TLS 1.2 ServerKeyExchange sig + chain + hostname) and close on failure.
@ __verify_conn sink ! TlsConn TlsErr r s server_name → !TlsConn TlsErr {
    : ?TlsRoots roots @ ?TlsRoots { F }
    ?? r {
        F e → { ^ @ !TlsConn TlsErr { F e } }
        T h → {
            : ~ * TlsConnImpl c ( __TlsConn_ptr h )
            // A resumed connection carries no certificate: the PSK it was
            // established from authenticates the server as the issuer of
            // the ticket, which was verified when that session was made.
            : i rc ? == . c resumed 1 0 ? == . c version 12 ( __verify12 . c 0 server_name T roots ) ( tls_cert_verify_as . c cert_msg . c cv_scheme . c cv_sig . c th_cert server_name T roots )
            ? == rc 0 {
                ^ @ !TlsConn TlsErr { T h }
            } {
                ( _tls_close_in . c 0 )
                ^ @ !TlsConn TlsErr { F # TlsErr TlsBadCert }
            }
        }
    }
}

// Compare a Finished message's verify_data (bytes 4..36) against expected.
@ _cmp_finished ( Vec u ) msg ( Vec u ) expect → b {
    ? < ( vec_len [u] msg ) 36 { ^ F } {}
    : ~ i diff 0
    : ~ i k 0
    ~ < k 32 { = diff | diff ^^ ( _t_bget msg + 4 k ) ( _t_bget expect k ) = k + k 1 }
    ^ == diff 0
}

// Cleanup paths on early/late handshake failure.
@ __fail inout TlsConnImpl c TlsErr e → !v TlsErr {
    ( _tls_close_in c )
    ^ @ !v TlsErr { F e }
}

// ── application data ──────────────────────────────────────────────
//
// A TLS record carries at most 2^14 bytes of plaintext (RFC 8446 §5.1,
// same limit in 1.2): peers MUST reject anything larger, and past 65535
// the record header's u16 length field wraps outright. Split
// application data into ≤16384-byte records.
@ tls_write TlsConn c__h ( Vec u ) data → !v TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_write_in . c 0 data )
}

@ _tls_write_in inout TlsConnImpl c ( Vec u ) data → !v TlsErr {
    ?? ( _tls_flush_control c 1 ) { T _ → {} F error → { ^ @ !v TlsErr { F error } } }
    ? != . c closed 0 { ^ @ !v TlsErr { F TlsClosed } } {}
    : i n ( vec_len [u] data )
    ? == . c version 12 {
        ? <= n 16384 { ^ ( __send_record_12 c 23 data ) } {}
        : ~ i off 0
        ~ < off n {
            : ~ i hi + off 16384
            ? > hi n { = hi n } {}
            : ( Vec u ) part ( bytes_slice data off hi )
            ?? ( __send_record_12 c 23 part ) { T _ → {} F e → { ^ @ !v TlsErr { F e } } }
            = off hi
        }
        ^ @ !v TlsErr { T 0 }
    } {}
    ^ ( _tls_write_records c 1 data data n T )
}

// `head`‖`body`[0, n) (or `data` alone when `single`) as ≤16384-byte
// application records under direction `dir`'s keys, sealed in place in
// txbuf and written out every 64 KB — so a large write is a few
// syscalls, and txbuf never holds more than one such batch.
@ _tls_write_records inout TlsConnImpl c i dir ( Vec u ) head ( Vec u ) body i n b single → !v TlsErr {
    ? != 0 ( _tls_ktls_of c dir ) {
        // The kernel cuts and seals the records: the plaintext goes to
        // the socket as it is, both buffers in one sendmsg.
        : b written ? single ( _tls_send c head ) ( _tls_send2 c head body )
        ? ! written { = . c closed 1 ^ @ !v TlsErr { F TlsWrite } } {}
        ^ @ !v TlsErr { T 0 }
    } {}
    : ( Vec u ) buf ( _tls_tx_take c )
    : ~ i off 0
    ~ < off n {
        : ~ i hi + off 16384
        ? > hi n { = hi n } {}
        ? single { ( _tls_rec_range_to c buf dir 23 head off hi ) } { ( _tls_rec_pair_to c buf dir 23 head body off hi ) }
        = off hi
        ? | >= off n >= ( vec_len [u] buf ) 65536 {
            : !v TlsErr r ( _tls_tx_flush c buf )
            ?? r { T _ → {} F e → { ( _tls_tx_put c buf ) ^ @ !v TlsErr { F e } } }
        } {}
    }
    ( _tls_tx_put c buf )
    ^ @ !v TlsErr { T 0 }
}

// Bytes [lo, hi) of the logical concatenation `head`‖`body`, as a fresh
// Vec — the record cutter behind tls_write2 / tls_server_write2. One
// memcpy per source touched; a range inside a single source is one.
// One spare byte of capacity: the sealers push the inner content-type
// byte onto this same Vec, and that must not be a reallocation.
@ _tls_pair_slice ( Vec u ) head ( Vec u ) body i lo i hi → ( Vec u ) {
    : i hn ( vec_len [u] head )
    : i bn ( vec_len [u] body )
    : ~ i a lo
    : ~ i z hi
    ? < a 0 { = a 0 } {}
    ? > z + hn bn { = z + hn bn } {}
    ? < z a { = z a } {}
    : ( Vec u ) out ( vec_with_cap [u] + 1 - z a )
    ? < a hn {
        : i h_hi ? < z hn z hn
        : *u hp ( vec_data [u] head )
        ( bytes_extend_raw out # s + # i hp a - h_hi a )
    } {}
    ? > z hn {
        : i b_lo ? > a hn - a hn 0
        : *u bp ( vec_data [u] body )
        ( bytes_extend_raw out # s + # i bp b_lo - - z hn b_lo )
    } {}
    ^ out
}

// Encode application records once for a nonblocking FIFO writer. The
// returned bytes own their storage; advancing the sequence belongs here,
// never in a retry of a partial socket write. No socket I/O occurs.
@ tls_prepare_write TlsConn c__h ( Vec u ) data → !( Vec u ) TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_prepare_write_in . c 0 data )
}

@ _tls_prepare_write_in inout TlsConnImpl c ( Vec u ) data → !( Vec u ) TlsErr {
    ? | != . c closed 0 != . c established 1 {
        ^ @ !( Vec u ) TlsErr { F TlsClosed }
    } {}
    ? & != . c fatal_alert 0 > ( vec_len [u] data ) 0 { ^ @ !( Vec u ) TlsErr { F TlsProtocol } } {}
    : ( Vec u ) wire ( vec_new [u] )
    ( _tls_control_to c wire 1 )
    : ~ i offset 0
    : i size ( vec_len [u] data )
    ~ < offset size {
        : i end ? < - size offset 16384 size + offset 16384
        ? == . c version 12 {
            : ( Vec u ) part ( bytes_slice data offset end )
            ( _tls_record12_to c wire 23 part )
        } { ( _tls_rec_range_to c wire 1 23 data offset end ) }
        = offset end
    }
    ^ @ !( Vec u ) TlsErr { T wire }
}

// Pair variant of tls_prepare_write: records cut from `head`‖`body` are
// sealed straight into `out`, the caller's ciphertext FIFO. No socket I/O.
@ tls_prepare_write2_to TlsConn c__h ( Vec u ) out ( Vec u ) head ( Vec u ) body → !v TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_prepare_write2_to_in . c 0 out head body )
}

@ _tls_prepare_write2_to_in inout TlsConnImpl c ( Vec u ) out ( Vec u ) head ( Vec u ) body → !v TlsErr {
    ? | != . c closed 0 != . c established 1 { ^ @ !v TlsErr { F TlsClosed } } {}
    : i n + ( vec_len [u] head ) ( vec_len [u] body )
    ? & != . c fatal_alert 0 > n 0 { ^ @ !v TlsErr { F TlsProtocol } } {}
    ( _tls_control_to c out 1 )
    : ~ i off 0
    ~ < off n {
        : ~ i hi + off 16384
        ? > hi n { = hi n } {}
        ? == . c version 12 {
            : ( Vec u ) part ( _tls_pair_slice head body off hi )
            ( _tls_record12_to c out 23 part )
        } { ( _tls_rec_pair_to c out 1 23 head body off hi ) }
        = off hi
    }
    ^ @ !v TlsErr { T 0 }
}

// Two-buffer variant of tls_write (client side of tcp_write_all2):
// records are cut from `head`‖`body` without joining the two first.
// TLS 1.3 assembles each record's plaintext straight from the pair;
// TLS 1.2 hands the AEAD a plaintext Vec, so it cuts one per record
// (the same one bytes_slice cut before).
@ tls_write2 TlsConn c__h ( Vec u ) head ( Vec u ) body → !v TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_write2_in . c 0 head body )
}

@ _tls_write2_in inout TlsConnImpl c ( Vec u ) head ( Vec u ) body → !v TlsErr {
    ?? ( _tls_flush_control c 1 ) { T _ → {} F error → { ^ @ !v TlsErr { F error } } }
    ? != . c closed 0 { ^ @ !v TlsErr { F TlsClosed } } {}
    : i n + ( vec_len [u] head ) ( vec_len [u] body )
    ? == . c version 12 {
        : ~ i off 0
        ~ < off n {
            : ~ i hi + off 16384
            ? > hi n { = hi n } {}
            : ( Vec u ) part ( _tls_pair_slice head body off hi )
            ?? ( __send_record_12 c 23 part ) { T _ → {} F e → { ^ @ !v TlsErr { F e } } }
            = off hi
        }
        ^ @ !v TlsErr { T 0 }
    } {}
    ^ ( _tls_write_records c 1 head body n F )
}

// Read up to `max` decrypted application bytes. Returns [] on clean EOF
// (close_notify). Post-handshake messages (tickets, key updates) are
// consumed transparently.
@ tls_read TlsConn c__h i max → !( Vec u ) TlsErr {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ^ ( _tls_read_in . c 0 max )
}

@ _tls_read_in inout TlsConnImpl c i max → !( Vec u ) TlsErr {
    : ( Vec u ) out ( vec_new [u] )
    : !i TlsErr r ( _tls_read_into_in c 0 out max )
    ?? r { T _ → ^ @ !( Vec u ) TlsErr { T out } F e → ^ @ !( Vec u ) TlsErr { F e } }
}

// Say close_notify (best effort) and close the socket. Safe to repeat;
// the connection's memory goes with its last owner.
@ tls_close TlsConn c__h → v {
    : ~ * TlsConnImpl c ( __TlsConn_ptr c__h )
    ( _tls_close_in . c 0 )
}

@ _tls_close_in inout TlsConnImpl c → v {
    ? != . c fatal_alert 0 {
        : !v TlsErr sent ( _tls_flush_control c 1 )
        ?? sent { T _ → {} F _ → {} }
    } {}
    ? == . c closed 0 {
        // best-effort close_notify alert (encrypted if established)
        ? == . c established 1 {
            : ( Vec u ) alert ( vec_with_cap [u] 2 )
            ( vec_push [u] alert # u 1 )
            ( vec_push [u] alert # u 0 )
            : !v TlsErr _w ? == . c version 12 ( __send_record_12 c 21 alert ) ( __send_encrypted c 21 alert )
        } {}
        = . c closed 1
    } {}
    // The socket goes now; the state goes with the handle's last owner.
    ? != . c tw 0 { ( tt_close ( __tt . c tw ) ) } {
        ? != . c owns_fd 0 { ( nurl_tcp_close . c fd ) = . c owns_fd 0 } {}
    }
}

// ══════════════════════════════════════════════════════════════════
//  TLS 1.2 fallback (RFC 5246 + RFC 5288 GCM + RFC 7905 ChaCha20)
// ══════════════════════════════════════════════════════════════════

// TLS 1.2 PRF (P_SHA256): PRF(secret, label, seed) over HMAC-SHA-256.
@ __prf12 ( Vec u ) secret s label ( Vec u ) seed i outlen → ( Vec u ) {
    : ( Vec u ) fs ( vec_new [u] )
    ( bytes_extend_str fs label )
    ( bytes_extend_bytes fs seed )
    : ( Vec u ) out ( vec_with_cap [u] ? > outlen 0 outlen 1 )
    : ~ ( Vec u ) a ( bytes_slice fs 0 ( vec_len [u] fs ) )
    ~ < ( vec_len [u] out ) outlen {
        : ( Vec u ) anew ( hmac_sha256_pure secret a )
        = a anew
        : ( Vec u ) cat ( bytes_slice a 0 ( vec_len [u] a ) )
        ( bytes_extend_bytes cat fs )
        : ( Vec u ) chunk ( hmac_sha256_pure secret cat )
        : ~ i j 0
        ~ & < j 32 < ( vec_len [u] out ) outlen { ( vec_push [u] out # u ( _t_bget chunk j ) ) = j + j 1 }
    }
    ^ out
}

// TLS 1.2 record AAD: seq(8) || type(1) || 0x0303 || plaintext_len(2).
@ __aad12 i seq i rtype i ptlen → ( Vec u ) {
    : ( Vec u ) a ( vec_with_cap [u] 13 )
    : ~ i k 0
    ~ < k 8 { ( vec_push [u] a # u & >> seq * 8 - 7 k 255 ) = k + k 1 }
    ( vec_push [u] a # u rtype )
    ( vec_push [u] a # u 3 )
    ( vec_push [u] a # u 3 )
    ( _tls_u16 a ptlen )
    ^ a
}

// AES-GCM nonce: 4-byte salt || 8-byte explicit (= seq).
@ __nonce12_aes ( Vec u ) iv4 i seq → ( Vec u ) {
    : ( Vec u ) n ( vec_with_cap [u] 12 )
    : ~ i k 0
    ~ < k 4 { ( vec_push [u] n # u ( _t_bget iv4 k ) ) = k + k 1 }
    : ~ i b 0
    ~ < b 8 { ( vec_push [u] n # u & >> seq * 8 - 7 b 255 ) = b + b 1 }
    ^ n
}

// ChaCha20 nonce (RFC 7905): 12-byte IV XOR (0^4 || seq).
@ __nonce12_chacha ( Vec u ) iv12 i seq → ( Vec u ) {
    : ( Vec u ) n ( vec_with_cap [u] 12 )
    : ~ i k 0
    ~ < k 12 { ( vec_push [u] n # u ( _t_bget iv12 k ) ) = k + k 1 }
    : ~ i b 0
    ~ < b 8 {
        : i sb & >> seq * 8 - 7 b 255
        ( vec_set [u] n + 4 b # u ^^ ( _t_bget n + 4 b ) sb )
        = b + b 1
    }
    ^ n
}

// Send one TLS 1.2 record of `content` (real content type `rtype`).
@ _tls_record12_to inout TlsConnImpl c ( Vec u ) out i rtype ( Vec u ) content → v {
    : i ptlen ( vec_len [u] content )
    : ( Vec u ) aad ( __aad12 . c c_seq rtype ptlen )
    : ( Vec u ) body ( vec_new [u] )
    ? == . c cipher 1 {
        : ( Vec u ) nonce ( __nonce12_aes . c c_iv . c c_seq )
        : ( Vec u ) sealed ( aes_gcm_seal . c c_gk nonce aad content )
        // explicit nonce (= seq) is prepended on the wire
        : ~ i b 0
        ~ < b 8 { ( vec_push [u] body # u & >> . c c_seq * 8 - 7 b 255 ) = b + b 1 }
        ( _tls_cat body sealed )
    } {
        : ( Vec u ) nonce ( __nonce12_chacha . c c_iv . c c_seq )
        : ( Vec u ) sealed ( aead_encrypt . c c_key nonce aad content )
        ( _tls_cat body sealed )
    }
    ( vec_push [u] out # u rtype )
    ( vec_push [u] out # u 3 )
    ( vec_push [u] out # u 3 )
    ( _tls_u16 out ( vec_len [u] body ) )
    ( _tls_cat out body )
    = . c c_seq + . c c_seq 1
}

@ __send_record_12 inout TlsConnImpl c i rtype ( Vec u ) content → !v TlsErr {
    : ( Vec u ) record ( vec_new [u] )
    ( _tls_record12_to c record rtype content )
    : b written ( _tls_send c record )
    ? ! written { = . c closed 1 } {}
    ^ ? written @ !v TlsErr { T 0 } @ !v TlsErr { F TlsWrite }
}

// Decrypt a TLS 1.2 record body (real type `rtype`) → plaintext.
@ __decrypt_record_12 inout TlsConnImpl c i rtype ( Vec u ) body → ?( Vec u ) {
    : ?( Vec u ) pt ? == . c cipher 1 {
        : i explen 8
        : ( Vec u ) nonce ( vec_with_cap [u] 12 )
        : ~ i k 0
        ~ < k 4 { ( vec_push [u] nonce # u ( _t_bget . c s_iv k ) ) = k + k 1 }
        : ~ i e 0
        ~ < e 8 { ( vec_push [u] nonce # u ( _t_bget body e ) ) = e + e 1 }
        : ( Vec u ) ct ( bytes_slice body 8 ( vec_len [u] body ) )
        : i ptlen - ( vec_len [u] ct ) 16
        : ( Vec u ) aad ( __aad12 . c s_seq rtype ptlen )
        : ?( Vec u ) r ( aes_gcm_open . c s_gk nonce aad ct )
        r
    } {
        : ( Vec u ) nonce ( __nonce12_chacha . c s_iv . c s_seq )
        : i ptlen - ( vec_len [u] body ) 16
        : ( Vec u ) aad ( __aad12 . c s_seq rtype ptlen )
        : ?( Vec u ) r ( aead_decrypt . c s_key nonce aad body )
        r
    }
    = . c s_seq + . c s_seq 1
    ^ pt
}

// Derive the TLS 1.2 key block and install client/server write keys.
@ __tls12_setkeys inout TlsConnImpl c ( Vec u ) master ( Vec u ) crand ( Vec u ) srand → v {
    : ( Vec u ) seed ( vec_new [u] )
    ( bytes_extend_bytes seed srand )
    ( bytes_extend_bytes seed crand )
    : i klen ? == . c cipher 1 16 32
    : i ivlen ? == . c cipher 1 4 12
    : i need + * 2 klen * 2 ivlen
    : ( Vec u ) kb ( __prf12 master `key expansion` seed need )
    : ( Vec u ) ck ( bytes_slice kb 0 klen )
    : ( Vec u ) sk ( bytes_slice kb klen * 2 klen )
    : ( Vec u ) civ ( bytes_slice kb * 2 klen + * 2 klen ivlen )
    : ( Vec u ) siv ( bytes_slice kb + * 2 klen ivlen + * 2 klen * 2 ivlen )
    = . c c_gk ( __tls_gk . c cipher ck )
    = . c s_gk ( __tls_gk . c cipher sk )
    = . c c_key ck
    = . c s_key sk
    = . c c_iv civ
    = . c s_iv siv
    = . c c_seq 0
    = . c s_seq 0
}

// A handshake message in the clear, in as many records as it takes. (What
// cannot be written is noticed by the read that follows.)
@ __send_plain_all inout TlsConnImpl c ( Vec u ) msg → !v TlsErr {
    : i n ( vec_len [u] msg )
    : ~ i off 0
    ~ < off n {
        : i end ? > + off 16384 n n + off 16384
        : !v TlsErr w ( _send_plain c 22 ( bytes_slice msg off end ) )
        ?? w { T _ → {} F e → { ^ @ !v TlsErr { F e } } }
        = off end
    }
    ^ @ !v TlsErr { T 0 }
}

// The kind of the identity's key is in the certificate_types of a TLS 1.2
// CertificateRequest: rsa_sign 1, ecdsa_sign 64. (ML-DSA has none there.)
@ __cli_type_in ( Vec u ) m TlsIdent id → b {
    : i type ? == . id keytype 0 64 ? == . id keytype 1 1 -1
    : i n ( _t_bget m 4 )
    : ~ i k 0
    ~ < k n { ? == ( _t_bget m + 5 k ) type { ^ T } {} = k + k 1 }
    ^ F
}

// Drive the TLS 1.2 handshake after ServerHello. Consumes all the passed
// buffers. On success returns the established (encrypted) connection;
// the certificate chain + ServerKeyExchange signature material are
// captured on `c` for the verifier (cv_sig / cv_scheme / th_cert).
@ __tls12_handshake inout TlsConnImpl c ( Vec u ) sh ( Vec u ) priv ( Vec u ) cpub ( Vec u ) random ( Vec u ) sessid ( Vec u ) ch ( Vec u ) tr s server_name TlsClient how → !v TlsErr {
    : ( Vec u ) srand ( bytes_slice sh 6 38 )
    // M1: we always offer TLS 1.3 in supported_versions, so negotiating 1.2
    // here means a possible forced downgrade — abort on the RFC 8446 sentinel.
    ? ( __downgrade_sentinel srand ) {
        ^ ( __fail c # TlsErr TlsProtocol )
    } {}

    // ── server flight 1: Certificate, ServerKeyExchange, ServerHelloDone ──
    : ~ ( Vec u ) spub ( vec_new [u] )
    : ~ i kx_type 3  // curve_type from ServerKeyExchange: 3 named_curve
    : ~ i kx_curve 29  // named_curve from ServerKeyExchange: 29 x25519, 23 secp256r1
    : ~ i err 0
    : ~ i done 0
    : ~ b cert_asked F
    : ~ b cert_fits F
    ~ & == done 0 == err 0 {
        : !( Vec u ) TlsErr mr ( __next_hs c )
        ?? mr {
            F _ → { = err 1 }
            T msg → {
                : i t ( _t_bget msg 0 )
                ? == t 11 {
                    = . c cert_msg ( bytes_slice msg 0 ( vec_len [u] msg ) )
                } {}
                ? == t 12 {
                    // ServerKeyExchange: curve_type(1) curve(2) pklen(1) pk sig_scheme(2) siglen(2) sig
                    = kx_type ( _t_bget msg 4 )
                    = kx_curve ( _rdint msg 5 2 )
                    : i pklen ( _t_bget msg 7 )
                    = spub ( bytes_slice msg 8 + 8 pklen )
                    : i sp + 8 pklen
                    = . c cv_scheme ( _rdint msg sp 2 )
                    : i siglen ( _rdint msg + sp 2 2 )
                    = . c cv_sig ( bytes_slice msg + sp 4 + + sp 4 siglen )
                    // signed data = client_random || server_random || ecdhe_params
                    : ( Vec u ) signed ( vec_new [u] )
                    ( bytes_extend_bytes signed random )
                    ( bytes_extend_bytes signed srand )
                    : ( Vec u ) eparams ( bytes_slice msg 4 + 8 pklen )
                    ( _tls_cat signed eparams )
                    = . c th_cert signed
                } {}
                ? == t 13 {
                    // certificate_types(1+n), then supported_signature_algorithms.
                    = cert_asked T
                    ?? . how ident {
                        T a → { = cert_fits & ( __cli_type_in msg ( arc_get [TlsIdent] . a id ) ) ( __cli_scheme_in msg + 5 ( _t_bget msg 4 ) ( _tls_ident_scheme ( arc_get [TlsIdent] . a id ) ) ) }
                        F → {}
                    }
                } {}
                ? == t 14 { = done 1 } {}
                ( _tls_cat tr msg )
            }
        }
    }
    ? | == err 1 == ( vec_len [u] spub ) 0 {
        ^ ( __fail c # TlsErr TlsHandshake )
    } {}
    // RFC 8422 §5.4: a named curve we offered, and a public key of that
    // curve's size — 32 bytes for x25519, an uncompressed 65-byte point
    // for secp256r1. Any other curve was never offered, and a key of the
    // wrong size (a length byte that lies, a message cut short) is no
    // key: refused here, not read past.
    : i want_pk ? == kx_curve 29 32 ? == kx_curve 23 65 0
    ? | | != kx_type 3 == want_pk 0 != ( vec_len [u] spub ) want_pk {
        ^ ( __fail c # TlsErr TlsHandshake )
    } {}
    // Before the client says who it is.
    ? ( __cli_checks how ) {
        ? != 0 ( __verify12 c server_name ( __cli_named how ) . how roots ) { ^ ( __cli_distrust c ) } {}
    } {}

    // ── ECDHE + master secret ──
    // Curve chosen by the server's ServerKeyExchange: secp256r1 (P-256,
    // 23) or x25519 (29). Stock TLS-1.2 servers (e.g. OpenSSL with the
    // default ssl_ecdh_curve=prime256v1) pick P-256, so both are handled.
    : i is_p256 == kx_curve 23
    : ( Vec u ) ckpub ? is_p256 ( p256_ecdh_keygen . c kx_p256 ) cpub
    : ( Vec u ) pms ? is_p256 ( p256_ecdh_shared . c kx_p256 spub ) ( x25519 priv spub )
    // RFC 8422 §5.11 / RFC 7748 §6.1: an all-zero x25519 secret (a
    // low-order server point) and a P-256 point off the curve (an empty
    // secret) end the handshake instead of keying it.
    ? ( _all_zero pms ) {
        ^ ( __fail c # TlsErr TlsHandshake )
    } {}
    : ( Vec u ) cs_seed ( vec_new [u] )
    ( bytes_extend_bytes cs_seed random )
    ( bytes_extend_bytes cs_seed srand )
    : ( Vec u ) master ( __prf12 pms `master secret` cs_seed 48 )
    ( __tls12_setkeys c master random srand )

    // ── Certificate, when the server asked for one: the client's, or an
    // empty list when it has none the server takes (RFC 5246 §7.4.6) ──
    ? cert_asked {
        : ( Vec u ) chain ?? . how ident { T a → ? cert_fits ( _tls_chain12 . ( arc_get [TlsIdent] . a id ) chain ) ( vec_new [u] ) F → ( vec_new [u] ) }
        : ( Vec u ) list ( vec_new [u] )
        ( _u24 list ( vec_len [u] chain ) )
        ( _tls_cat list chain )
        : ( Vec u ) cert ( _tls_hs_wrap 11 list )
        ?? ( __send_plain_all c cert ) { T _ → {} F e → { ^ ( __fail c e ) } }
        ( _tls_cat tr cert )
    } {}

    // ── ClientKeyExchange (plaintext handshake) ──
    // body = pubkey_len(1) || pubkey ; handshake length = 1 + len(pubkey)
    : i cklen ( vec_len [u] ckpub )
    : ( Vec u ) cke ( vec_with_cap [u] + cklen 5 )
    ( vec_push [u] cke # u 16 )
    ( _u24 cke + cklen 1 )
    ( vec_push [u] cke # u cklen )
    ( _tls_cat cke ckpub )
    : !v TlsErr ckw ( _send_plain c 22 cke )
    ?? ckw { T _ → {} F e → { ^ ( __fail c e ) } }
    ( _tls_cat tr cke )

    // ── CertificateVerify: everything so far, signed (RFC 5246 §7.4.8) ──
    ? & cert_asked cert_fits {
        ?? . how ident {
            T a → {
                : ( Vec u ) verify ( _tls_hs_wrap 15 ( _tls_shown_sign a ( sha256_pure tr ) tr ) )
                ?? ( __send_plain_all c verify ) { T _ → {} F e → { ^ ( __fail c e ) } }
                ( _tls_cat tr verify )
            }
            F → {}
        }
    } {}

    // ── ChangeCipherSpec + client Finished (encrypted) ──
    : ( Vec u ) ccs ( vec_with_cap [u] 1 )
    ( vec_push [u] ccs # u 1 )
    : !v TlsErr cw ( _send_plain c 20 ccs )
    ?? cw { T _ → {} F e → { ^ ( __fail c e ) } }

    : ( Vec u ) th_c ( sha256_pure tr )
    : ( Vec u ) cfin_vd ( __prf12 master `client finished` th_c 12 )
    : ( Vec u ) finmsg ( vec_with_cap [u] 16 )
    ( vec_push [u] finmsg # u 20 )
    ( _u24 finmsg 12 )
    ( _tls_cat finmsg cfin_vd )
    : !v TlsErr fw ( __send_record_12 c 22 finmsg )
    ?? fw { T _ → {} F e → { ^ ( __fail c e ) } }
    ( _tls_cat tr finmsg )

    // ── server ChangeCipherSpec + Finished ──
    : ( Vec u ) th_s ( sha256_pure tr )
    : ( Vec u ) sfin_exp ( __prf12 master `server finished` th_s 12 )
    : ~ i serr 0
    : ~ i sdone 0
    ~ & == sdone 0 == serr 0 {
        : !TlsRecord TlsErr rr ( _read_record c )
        ?? rr {
            F _ → { = serr 1 }
            T rec → {
                ? == . rec rtype 20 {
                } {
                    ?? ( __decrypt_record_12 c . rec rtype . rec body ) {
                        T inner → {
                            // inner = Finished handshake msg: [20][len3][verify_data]
                            // L5: compare the 12-byte verify_data in constant
                            // time (OR-accumulate XOR diffs, no early exit).
                            : ~ i diff ? >= ( vec_len [u] inner ) 16 0 1
                            : ~ i vi 0
                            ~ < vi 12 { = diff | diff ^^ ( _t_bget inner + 4 vi ) ( _t_bget sfin_exp vi ) = vi + vi 1 }
                            ? == diff 0 { = sdone 1 } { = serr 1 }
                        }
                        F _ → { = serr 1 }
                    }
                }
            }
        }
    }

    ? == serr 1 { ( _tls_close_in c ) ^ @ !v TlsErr { F # TlsErr TlsHandshake } } {}
    = . c established 1
    ^ @ !v TlsErr { T 0 }
}
