// stdlib/ext/http3_server.nu — HTTP/3 on a UDP socket: the QUIC
// listener (`std/quic_server.nu`) with an HTTP/3 connection per QUIC
// connection, all requests handed to the same `( @ HttpResponse
// HttpRequest )` handler the HTTP/1.1 and HTTP/2 paths use.
//
//   ( http3_server_new sock creds alpn_prefs tp handler body_max ) → H3Server
//   ( http3_server_run s )                                         → v   the loop (a fiber or a thread)
//   ( http3_server_stop s )                                        → v
//   ( http3_server_drain s )                                       → v   GOAWAY to every connection
//   ( http3_server_drain_sent s )                                  → b   …and the loop has sent them
//   ( http3_server_set_header_ms s ms )                            → v   streaming mode: a head's deadline
//   ( http3_server_set_ext_connect s on )                          → v   streaming mode: RFC 9220 offered
//   ( http3_server_steer s g idx )                                 → v   loop `idx` of several on one address
//                                                                        (quic_server_steer: a socket each, SO_REUSEPORT)
//   ( http3_server_accepted s )                                    → i   QUIC connections accepted so far
//   ( http3_server_free s )                                        → v   early release (optional: the last
//                                                                        owner of an H3Server releases it)
//   ( http3_creds_load cert_path key_path )                        → QuicCreds    empty on error (http3_creds_ok F)
//                                                                                 (EC P-256, RSA or ML-DSA PEM)
//   ( http3_default_tp )                                           → QuicTp       the limits this server advertises
//
// `stdlib/ext/http_server.nu` / `packages/http` call these to put HTTP/3
// next to a TLS listener; a program that wants HTTP/3 alone calls them
// directly (see examples/h3_server.nu).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/udp.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/quic_tp.nu`
$ `stdlib/std/quic_conn.nu`
$ `stdlib/std/quic_server.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http3_conn.nu`
$ `stdlib/ext/server_stream.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/atomic.nu`

// The HTTP/3 connection over each QUIC connection, keyed by the QUIC
// connection's identity (its rcbox address) while the listener has it.
: H3ServerImpl {
    QuicServer qs
    ( HashMap i H3Conn ) h3s
    ( @ HttpResponse HttpRequest ) handler
    i body_max
    Atomic draining  // http3_server_drain: 1 = every connection gets GOAWAY
    Atomic goaway_left  // draining: connections looked at whose GOAWAY has not gone out yet
    // streaming mode (http3_server_new_streams): every request on a fiber
    // of its own, answered by `hd` through a ServerStream
    i smode
    SsHandler hd
    i cap
    Atomic header_ms  // streaming mode: a request head is whole within this (0: no bound)
    Atomic ext_connect  // 1: streaming mode: extended CONNECT offered (http3_server_set_ext_connect)
}

// An H3Server is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy (the thread running it, the one that stops it) is the same
// server, and the last owner releases the listener and its connections.
: H3Server { ( Shared H3ServerImpl ) ctl }

// SAFETY: the connection table is reached by the QUIC loop alone (__h3s_event),
// which runs once (QuicServer, itself Sync); what other threads set or read is
// Atomic; the handler and the rest stay as made, before the handle exists. Not
// derived: the state lies behind an address.
% Sync H3Server {}

@ H3Server_share H3Server h → H3Server { ^ @ H3Server { ( shared_clone [H3ServerImpl] . h ctl ) } }

@ H3Server_drop sink H3Server h → v {}

@ __H3Server_ptr H3Server h → *H3ServerImpl { ^ ( shared_ptr [H3ServerImpl] . h ctl ) }

@ __h3s_map_set ( HashMap i H3Conn ) m i key H3Conn h → v {
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    : ?H3Conn _old ( map_set [i H3Conn] m key ( H3Conn_share h ) hf ef )
    ?? _old { T _ → {} F _ → {} }
}

@ __h3s_map_del ( HashMap i H3Conn ) m i key → v {
    : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
    : ?H3Conn _old ( map_remove [i H3Conn] m key hf ef )
    ?? _old { T _ → {} F _ → {} }
}

@ __h3s_event * H3ServerImpl s QuicConn qc i ev → v {
    : i key # i . qc ctl
    ? == ev 1 {
        ? != . s smode 0 {
            // a connection's streams wake the listener's loop for it
            : QuicServer qs ( QuicServer_share . s qs )
            : i ck ( quic_server_conn_key qc )
            : SsQueue q ( ssq_new_poke \ → v { ( quic_server_post qs ck ) } )
            : H3Conn h ( h3_conn_new_streams qc . s body_max ( SsHandler_share . s hd ) q . s cap != 0 ( atomic_load . s ext_connect ) )
            ( h3_conn_set_header_ms h ( atomic_load . s header_ms ) )
            ? != 0 ( atomic_load . s draining ) { ( h3_conn_goaway h ) } {}
            ( __h3s_map_set . s h3s key h )
            ^
        } {}
        : H3Conn h ( h3_conn_new qc . s body_max )
        ? != 0 ( atomic_load . s draining ) { ( h3_conn_goaway h ) } {}
        ( __h3s_map_set . s h3s key h )
        ^
    } {}
    ? == ev 2 {
        : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
        : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
        ?? ( map_get [i H3Conn] . s h3s key hf ef ) {
            T h → {
                // A draining server says GOAWAY on each connection's next
                // event (h3_conn_goaway is once per connection).
                ? != 0 ( atomic_load . s draining ) { ( __h3s_drain_turn s h ) } {}
                ? != . s smode 0 { ( h3_conn_on_readable_streams h ) } { ( h3_conn_on_readable h . s handler ) }
            }
            F → {}
        }
        ^
    } {}
    ? == ev 4 {
        : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
        : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
        ?? ( map_get [i H3Conn] . s h3s key hf ef ) {
            T h → {
                // (a drain's turn reaches a buffered connection too)
                ? != 0 ( atomic_load . s draining ) { ( __h3s_drain_turn s h ) } {}
                ? != . s smode 0 { ( h3_conn_pump h ) } {}
            }
            F → {}
        }
        ^
    } {}
    ? == ev 3 {
        : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
        : ( @ b i i ) ef \ i a i b → b { ^ ( eq_int a b ) }
        ?? ( map_get [i H3Conn] . s h3s key hf ef ) {
            T h → {
                ? != . s smode 0 { ( h3_conn_close_streams h ) } {}
                // (a connection that closes owes no GOAWAY)
                ? != 0 ( atomic_load . s draining ) {
                    : i _o ( atomic_add . s goaway_left ( h3_conn_drain_note h T ) )
                } {}
            }
            F → {}
        }
        ( __h3s_map_del . s h3s key )
    } {}
}

// A draining server's turn on a connection: GOAWAY (once), and the count
// of those not yet out kept in step. Its bytes leave when the turn
// returns, so the turn after sees them gone out: the drain's own second
// turn (quic_server_post_all), or, when QUIC could not send them yet (no
// credit), the turn an ACK or a timer brings.
@ __h3s_drain_turn * H3ServerImpl s H3Conn h → v {
    ( h3_conn_goaway h )
    : i _o ( atomic_add . s goaway_left ( h3_conn_drain_note h F ) )
}

// The socket is the server's from here on (quic_server_new).
@ http3_server_new sink UdpSocket sock QuicCreds creds ( Vec u ) alpn_prefs QuicTp tp ( @ HttpResponse HttpRequest ) handler i body_max → H3Server {
    : ( Shared H3ServerImpl ) s__box ( shared_zero [H3ServerImpl] )
    : *H3ServerImpl s ( shared_ptr [H3ServerImpl] s__box )
    = . s h3s ( map_new [i H3Conn] )
    = . s handler handler
    = . s body_max body_max
    = . s draining ( atomic_new 0 )
    = . s goaway_left ( atomic_new 0 )
    = . s header_ms ( atomic_new 0 )
    = . s ext_connect ( atomic_new 0 )
    // The listener's event closure points back at this server without
    // owning it: the server owns the listener, which owns the closure.
    : ( @ v QuicConn i ) ev \ QuicConn qc i e → v { ( __h3s_event s qc e ) }
    = . s qs ( quic_server_new sock creds alpn_prefs tp ev )
    ^ @ H3Server { s__box }
}

// http3_server_new in streaming mode: each request stream gets a fiber of
// its own, on which `hd` answers it through a ServerStream
// (stdlib/ext/server_stream.nu) as it goes — the body read as it comes,
// the answer written as it is made — so one slow request holds no other
// back, on its connection or the listener. `cap`: the body bytes a
// stream holds either way before its peer or its handler waits.
@ http3_server_new_streams sink UdpSocket sock QuicCreds creds ( Vec u ) alpn_prefs QuicTp tp sink SsHandler hd i body_max i cap → H3Server {
    : ( Shared H3ServerImpl ) s__box ( shared_zero [H3ServerImpl] )
    : *H3ServerImpl s ( shared_ptr [H3ServerImpl] s__box )
    = . s h3s ( map_new [i H3Conn] )
    = . s handler \ HttpRequest r → HttpResponse { ^ ( response_new 500 ) }
    = . s body_max body_max
    = . s draining ( atomic_new 0 )
    = . s goaway_left ( atomic_new 0 )
    = . s header_ms ( atomic_new 0 )
    = . s ext_connect ( atomic_new 0 )
    = . s smode 1
    = . s hd hd
    = . s cap cap
    : ( @ v QuicConn i ) ev \ QuicConn qc i e → v { ( __h3s_event s qc e ) }
    = . s qs ( quic_server_new sock creds alpn_prefs tp ev )
    ^ @ H3Server { s__box }
}

// Streaming mode: a request's head must be whole within `ms` of its first
// byte (0, the default: no bound but QUIC's idle timeout), or the stream
// is refused (H3_REQUEST_INCOMPLETE). For the connections that come after.
@ http3_server_set_header_ms H3Server s__h i ms → v {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ( atomic_store . s header_ms ms )
}

// Streaming mode: offer extended CONNECT (RFC 9220, a WebSocket over a
// request stream). The handler then gets such a request — `:method
// CONNECT` with `:protocol` — and opens the tunnel by answering it with a
// 2xx; the stream's DATA is the tunnel's both ways from then on. For the
// connections that come after.
@ http3_server_set_ext_connect H3Server s__h b on → v {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ( atomic_store . s ext_connect ? on 1 0 )
}

// One of several loops on one address, each with a UDP socket of its own
// bound with SO_REUSEPORT (udp_bind_opts): this one is `idx` of `g`'s
// (quic_steer_new). Its connection IDs name it, and a datagram the
// kernel gives another loop comes back to it. Before http3_server_run.
@ http3_server_steer H3Server s__h QuicSteer g i idx → v {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ( quic_server_steer . s qs g idx )
}

@ http3_server_run H3Server s__h → v {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ( quic_server_run . s qs )
}

@ http3_server_stop H3Server s__h → v {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ( quic_server_stop . s qs )
}

// Begin a graceful stop: every connection is sent GOAWAY (RFC 9114 §5.2)
// now — the loop gets a turn for each, an idle one too — so new requests
// go elsewhere, and those in flight finish. Safe from any thread;
// `http3_server_stop` still ends the loop.
@ http3_server_drain H3Server s__h → v {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ( atomic_store . s draining 1 )
    ( quic_server_post_all . s qs )
}

// Has every connection's GOAWAY gone out since http3_server_drain — each
// looked at (the drain's turn for all of them has run) and QUIC has sent
// it? A peer that never lets it out (no credit, gone silent) keeps this F:
// a stop bounds its wait with a deadline of its own.
@ http3_server_drain_sent H3Server s__h → b {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ^ & ( quic_server_post_all_done . s qs ) == ( atomic_load . s goaway_left ) 0
}

@ http3_server_accepted H3Server s__h → i {
    : *H3ServerImpl s ( __H3Server_ptr s__h )
    ^ ( quic_server_accepted . s qs )
}

// Let go of `s` now rather than at the end of its owner's scope.
@ http3_server_free sink H3Server s → v {}

// The same certificate / key files the TLS listener takes, through the
// same loader (`std/net.nu` `_load_tls_ident`: fullchain PEM; EC P-256,
// RSA or ML-DSA key auto-detected, and prepared for signing once).
@ http3_creds_load s cert_path s key_path → QuicCreds {
    ^ ?? ( _load_tls_ident cert_path key_path ) {
        T id → ( quic_creds_ident id )
        F _ → ( quic_creds_none )
    }
}

// Did the files load? F for the empty credentials http3_creds_load
// answers when the certificate or the key cannot be read or parsed.
@ http3_creds_ok QuicCreds k → b { ^ ( quic_creds_ok k ) }

// Add the second, ML-DSA identity `tcp_listen_tls_dual` serves on the TCP
// side, so QUIC connections get the same per-ClientHello choice
// (RFC 8446 §4.4.2.2). F when the files do not load or the key is not
// an ML-DSA key — the same refusal the TCP listener makes.
@ http3_creds_add_pq QuicCreds k s pq_cert_path s pq_key_path → b {
    ^ ?? ( _load_tls_ident pq_cert_path pq_key_path ) {
        T id → {
            ? != ( tls_ident_keytype id ) 2 { ^ F } {}
            ( quic_creds_set_pq_ident k id )
            T
        }
        F _ → F
    }
}

// Limits: 30 s idle, 1 MiB connection window, 256 KiB per stream,
// 100 request streams, 3 unidirectional (control + 2 QPACK).
@ http3_default_tp → QuicTp {
    : QuicTp tp ( quic_tp_new )
    ( quic_tp_set_max_idle_timeout tp 30000 )
    ( quic_tp_set_max_udp_payload_size tp 1350 )
    ( quic_tp_set_initial_max_data tp 1048576 )
    ( quic_tp_set_initial_max_stream_data_bidi_local tp 262144 )
    ( quic_tp_set_initial_max_stream_data_bidi_remote tp 262144 )
    ( quic_tp_set_initial_max_stream_data_uni tp 262144 )
    ( quic_tp_set_initial_max_streams_bidi tp 100 )
    ( quic_tp_set_initial_max_streams_uni tp 3 )
    ^ tp
}
