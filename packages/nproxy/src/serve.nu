// packages/nproxy/src/serve.nu — listeners, connections, the request loop.
//
// Concurrency is the fiber runtime's (std/async.nu): every runtime worker
// thread — one per core unless NURL_WORKERS says otherwise — runs accept
// fibers on every listener and the connections' own fibers, and a fiber
// waiting on a socket costs its stack's touched pages and the
// connection's buffers, nothing more. How many connections are served at
// once is bounded by the platform (descriptors, memory), not by threads:
// `sv_raise_nofile` lifts the descriptor limit to its hard ceiling at
// start, as nginx's worker_rlimit_nofile does.
//
// A connection: the TLS handshake runs on its own fiber (so handshakes
// overlap), then requests are read, routed and answered one after another
// on the buffers made when it opened, pipelined requests included.
//
// Stopping (SIGTERM, SIGINT): the listeners close, a request under way
// finishes (answered with Connection: close), and once none is left —
// or `drain_ms` has passed — the process ends; the kernel then closes
// the connections that were waiting for their next request (ctx.nu).
//
// Certificates (certs.nu): each TLS address serves its servers'
// certificates, chosen by the name a client asks for. Files changed on
// disk are loaded again within a second (at once on SIGHUP) and served
// from the next handshake on, over TCP and QUIC alike.

$ `deps/otel/src/otel.nu`
$ `stdlib/ext/prometheus.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/signal.nu`
$ `stdlib/std/sysinfo.nu`
$ `head.nu`
$ `chunked.nu`
$ `config.nu`
$ `upstream.nu`
$ `log.nu`
$ `certs.nu`
$ `autocert.nu`
$ `ctx.nu`
$ `proxy.nu`
$ `static.nu`
$ `h2.nu`
$ `stdlib/ext/http2_mux.nu`
$ `stdlib/ext/server_stream.nu`
$ `stdlib/ext/http3_server.nu`
$ `stdlib/std/udp.nu`

// ── reading a request head ─────────────────────────────────────────

// Read until `rb` holds a whole head: its end, or -1 (closed / failed /
// timed out: no answer), -2 (too large: 431), -3 (stopping: closed
// unanswered). The request counts as busy from its first byte; on an end
// and on -2 (whose answer is still to be written) it still does, on the
// others no longer. A head has client_header_timeout_ms to arrive whole,
// from its first bytes on, however they are spread out (over TLS records
// too).
@ __sv_read_head Rt rt inout Cx cx ( Vec u ) rb → i {
    : Drain d . rt drain
    : ~ b counted F
    ? > ( vec_len [u] rb ) 0 {
        ( atomic_add . d busy 1 )
        = counted T
        ? != ( atomic_load . d phase ) 0 { ( atomic_sub . d busy 1 ) ^ -3 } {}
    } {}
    : i max . . rt cfg max_head
    : ~ i scanned 0
    : ~ i deadline 0
    ~ T {
        : i have ( vec_len [u] rb )
        ? > have 0 {
            : i end ( hd_find_end ( slice_from_vec [u] rb ) scanned )
            ? >= end 0 {
                // (clearing gives the socket its idle timeout back)
                ? != deadline 0 { ( tcp_set_read_deadline . cx c 0 ) } {}
                ? > end max { ^ -2 } {}
                ^ end
            } {}
            ? >= have max { ^ -2 } {}
            = scanned ? > have 3 - have 3 0
        } {}
        // (the clock is read only when a head did not come in one piece)
        // The deadline bounds each read as a whole, a TLS record that
        // comes in pieces too (std/net.nu tcp_set_read_deadline).
        ? == deadline 0 {
            = deadline + ( monotonic_ms ) . . rt cfg header_ms
            ( tcp_set_read_deadline . cx c deadline )
        } {}
        : i room - max have
        : i want ? < room 4096 room 4096
        ?? ( tcp_read_into . cx c rb want ) {
            T _ → {}
            F _ → {
                ? counted { ( atomic_sub . d busy 1 ) } {}
                ^ -1
            }
        }
        // the first byte of a request: busy now, unless stopping
        ? ! counted {
            ( atomic_add . d busy 1 )
            = counted T
            ? != ( atomic_load . d phase ) 0 { ( atomic_sub . d busy 1 ) ^ -3 } {}
        } {}
    }
    ^ -1
}

// Consume a request body nobody will read (a static or return location
// that was sent one), so the next request on the connection is found. F:
// it cannot be (chunked, or too long to wait for) — the connection closes.
@ __sv_skip_body inout Cx cx ( Vec u ) rb ReqHead h → b {
    ? . h chunked { ^ F } {}
    ? <= . h clen 0 { ^ T } {}
    : ~ i left . h clen
    : i have ( vec_len [u] rb )
    ? >= have left {
        ( bytes_drop_front rb left )
        ^ T
    } {}
    ( vec_clear [u] rb )
    = left - left have
    ? > left 1048576 { ^ F } {}
    ~ > left 0 {
        ( vec_clear [u] rb )
        : i want ? < left 16384 left 16384
        ?? ( cx_read_into cx rb want ) { T _ → {} F _ → { ^ F } }
        = left - left ( vec_len [u] rb )
    }
    ( vec_clear [u] rb )
    ^ T
}

// ── the request loop ───────────────────────────────────────────────

@ __sv_metrics inout Cx cx b openmetrics b close b head_only → b {
    : String text ( prometheus_text openmetrics )
    ( sv_head_start cx 200 )
    : ( Vec u ) o . cx out
    ( bytes_extend_str o `Content-Type: ` )
    ( bytes_extend_str o ? openmetrics `application/openmetrics-text; version=1.0.0; charset=utf-8` `text/plain; version=0.0.4; charset=utf-8` )
    ( bytes_extend_str o `\r\nContent-Length: ` )
    ( bytes_push_int o ( string_len text ) )
    ( bytes_extend_str o ? close `\r\nConnection: close\r\n\r\n` `\r\n\r\n` )
    ? ! head_only { ( bytes_extend_slice o ( string_bytes text ) ) } {}
    = . cx status 200
    = . cx sent 0
    ? ! ( cx_write cx o ) { ^ F } {}
    ? ! head_only { = . cx sent ( string_len text ) } {}
    ^ T
}

// One request whose head ends at `end` in `rb`, answered. T: the
// connection closes after it.
@ __sv_one Rt rt inout Cx cx ( Vec u ) rb i end → b {
    : i started ( monotonic_ms )
    : ( Slice u ) b ( slice_from_vec [u] rb )
    : ReqHead h ?? ( hd_parse_request b end . cx hs ) {
        T x → x
        F code → {
            ( sv_simple cx code `` `` T F )
            ^ T
        }
    }
    ( sv_log_begin rt cx b h )
    : b told ( tel_on )
    ? told { ( tel_begin . cx tel b . cx hs h . cx ip . cx proto . cx tls . ( arc_get [Telemetry] . . rt cfg telemetry ) trust_callers ) } {}
    : b head_only == . h method ( hd_method_head )
    // a body over the limit is refused before any location answers
    ? ( px_too_big rt h ) {
        ( sv_simple cx 413 `` `` T head_only )
        ( sv_log_end rt cx started )
        ^ T
    } {}
    : b stopping != ( atomic_load . . rt drain phase ) 0
    : VServer vs ( vec_at [VServer] . . rt cfg servers ( sv_pick_server rt . cx li b h ) )
    : i te + . h t_off . h t_len
    ? ! ( sv_normalize cx b . h p_off - te . h p_off != . h p_off . h t_off ) {
        ( sv_simple cx 400 `` `` T head_only )
        ( sv_log_end rt cx started )
        ^ T
    } {}
    // the CA's http-01 request for a token an order waits on (autocert.nu),
    // on a plain address, before any location
    ? & . . rt cfg acme_on ! . ( vec_at [Listen] . . rt cfg listens . cx li ) tls {
        ?? ( au_answer . rt acme_answers . cx npath ) {
            T ka → {
                : b cl | . h close stopping
                : b ok ( sv_simple cx 200 ( string_data ka ) `` cl head_only )
                ( sv_log_end rt cx started )
                ? | ! ok cl { ^ T } {}
                ( bytes_drop_front rb . h len )
                ^ ! ( __sv_skip_body cx rb h )
            }
            F → {}
        }
    } {}
    : i lk ( sv_pick_location vs . cx npath )
    : ~ ReqHead hh h
    = . hh close | . h close stopping
    ? < lk 0 {
        : b ok ( sv_simple cx 404 `` `` . hh close head_only )
        ( sv_log_end rt cx started )
        ? | ! ok . hh close { ^ T } {}
        ( bytes_drop_front rb . h len )
        ^ ! ( __sv_skip_body cx rb h )
    } {}
    : Location loc ( vec_at [Location] . vs locs lk )
    ? told { ( tel_located . cx tel vs . loc path ) } {}
    ? . hh upgrade { ? ( __sv_no_tunnel rt cx loc head_only started ) { ^ T } {} } {}
    ? == . loc action ( act_proxy ) {
        : b close ( px_handle rt cx rb hh . loc upstream . loc cache . loc websocket )
        ( sv_log_end rt cx started )
        ^ close
    } {}
    // static and return locations: the head (and any body) is spent here
    : ~ b close . hh close
    ? == . loc action ( act_static ) {
        // (the call first: `|` would not make it when close is set)
        : b sc ( st_serve cx b hh loc . . rt cfg max_ranges )
        = close | close sc
    } {}
    ? == . loc action ( act_purge ) {
        : b pc ( pc_purge rt cx b hh loc head_only )
        = close | close pc
    } {}
    ? == . loc action ( act_metrics ) {
        : b ok ( __sv_metrics cx ( hd_accepts_openmetrics b . cx hs . h nhdr ) close head_only )
        = close | close ! ok
    } {}
    ? == . loc action ( act_return ) {
        : b ok ( sv_simple cx . loc code ( string_data . loc body ) ( string_data . loc redirect ) close head_only )
        = close | close ! ok
    } {}
    ( sv_log_end rt cx started )
    ? close { ^ T } {}
    ( bytes_drop_front rb . h len )
    ^ ! ( __sv_skip_body cx rb h )
}

@ __sv_idle inout Cx cx ( Vec u ) rb → v {
    ( vec_shrink_to_fit [u] rb )
    ( vec_clear [u] . cx ub )
    ( vec_shrink_to_fit [u] . cx ub )
    ( vec_clear [i] . cx hs )
    ( vec_shrink_to_fit [i] . cx hs )
    ( vec_clear [u] . cx out )
    ( vec_shrink_to_fit [u] . cx out )
    ( vec_clear [u] . cx npath )
    ( vec_shrink_to_fit [u] . cx npath )
    ( vec_clear [i] . cx cn )
    ( vec_shrink_to_fit [i] . cx cn )
    // (the upstream head's table and the access-log line: the next
    // response and the next log line fill them again)
    ( vec_clear [i] . cx uhs )
    ( vec_shrink_to_fit [i] . cx uhs )
    ( vec_clear [u] . cx line )
    ( vec_shrink_to_fit [u] . cx line )
    ( vec_clear [ByteRange] . cx rg )
    ( vec_shrink_to_fit [ByteRange] . cx rg )
}

// Wait for the next request's first bytes. A connection that is busy
// keeps its buffers from one request to the next; one that stays quiet
// for 100 ms gives them back to the allocator and waits out the rest of
// its idle time holding nothing but its fiber's stack pages and a few
// hundred bytes of state — the read buffer's own reservation included
// (tcp_read_into keeps none for a buffer with no memory while it waits).
// Releasing them on every wait instead measured 8 % more CPU a request.
// (A socket's timeout is a number the fiber's waits read: setting it
// costs no system call.) F: the connection is done.
// Over TLS one read waits at most its timeout as a whole (std/tls.nu
// __fill), so a peer dripping a record's bytes holds neither stage past
// its time. A request whose first record came only partly by the end
// has begun all the same (tcp_read_pending): it gets the header timeout
// to finish in, as a plain request whose first byte came does.
@ __sv_await Rt rt inout Cx cx ( Vec u ) rb → b {
    : i idle . . rt cfg idle_ms
    : i hold ? < idle 100 idle 100
    ( tcp_set_timeout . cx c hold )
    : !i NetErr r ( tcp_read_into . cx c rb 4096 )
    ( tcp_set_timeout . cx c idle )
    ?? r {
        T _ → { ^ T }
        F e → { ? ! ( net_is_timeout e ) { ^ F } {} }
    }
    ? <= idle hold { ^ ( tcp_read_pending . cx c ) } {}
    ( __sv_idle cx rb )
    ( tcp_set_timeout . cx c - idle hold )
    : b ok ?? ( tcp_read_into . cx c rb 4096 ) {
        T _ → T
        F e → & ( net_is_timeout e ) ( tcp_read_pending . cx c )
    }
    ( tcp_set_timeout . cx c idle )
    ^ ok
}

// What every request needs, taken once (a no-op while it is held).
@ __sv_busy inout Cx cx → v {
    ( vec_reserve [i] . cx hs 160 )
    ( vec_reserve [u] . cx out 1024 )
    ( vec_reserve [u] . cx npath 256 )
}

// A stream's upgrade is an extended CONNECT (h2.nu: a stream's own
// fields cannot say Connection or Upgrade). Where no tunnel can open it is
// refused, `501`: any 2xx would tell the client one had. T: refused.
@ __sv_no_tunnel Rt rt inout Cx cx Location loc b head_only i started → b {
    ? | == . cx proto 1 & == . loc action ( act_proxy ) . loc websocket { ^ F } {}
    : b _r ( sv_simple cx 501 `` `` T head_only )
    ( sv_log_end rt cx started )
    ^ T
}

// The requests of an HTTP/1.x connection. T: it opened with the HTTP/2
// preface instead (prior knowledge, h2c), which `rb` now starts with.
@ __sv_requests Rt rt inout Cx cx ( Vec u ) rb → b {
    : Drain d . rt drain
    : b h2c & . . rt cfg http2 ! . cx tls
    : ~ b first T
    ~ T {
        // a stop that began while the last request was under way
        ? != ( atomic_load . d phase ) 0 { ^ F } {}
        ? == ( vec_len [u] rb ) 0 {
            ? ! ( __sv_await rt cx rb ) { ^ F } {}
        } {}
        : i end ( __sv_read_head rt cx rb )
        ? == end -2 {
            // still busy while the answer goes out: a stop waits for it
            ( sv_simple cx 431 `` `` T F )
            ( atomic_sub . d busy 1 )
            ^ F
        } {}
        ? < end 0 { ^ F } {}
        // (the preface's first line reads as a head of its own)
        ? & first & h2c ( h2_is_preface rb ) {
            ( atomic_sub . d busy 1 )
            ^ T
        } {}
        = first F
        ( __sv_busy cx )
        : b close ( __sv_one rt cx rb end )
        ( atomic_sub . d busy 1 )
        ? close { ^ F } {}
    }
    ^ F
}

// ── HTTP/2 and HTTP/3 (h2.nu) ──────────────────────────────────────

// One request stream (`proto` 2: HTTP/2, 3: HTTP/3), on its own fiber.
// `ip`: the client's address (empty: the stream's transport says).
@ __sv_mux_stream ( Arc Rt ) a ( Vec u ) ip b tls i li i proto ServerStream st → v {
    : Rt rt ( arc_get [Rt] a )
    : Drain d . rt drain
    // a request counts as under way from here, as a first byte does on
    // HTTP/1.1 (ctx.nu "stopping"); one that sees the stop is refused,
    // which tells the client it may retry it elsewhere (§8.7)
    ( atomic_add . d busy 1 )
    ? != ( atomic_load . d phase ) 0 {
        ( sstream_reset st ? == proto 3 ( h3_err_request_rejected ) ( h2_err_refused_stream ) )
        ( atomic_sub . d busy 1 )
        ^ v
    } {}
    // …and stays under way until the stream is over — its answer sent,
    // not just queued — which the connection's loop says (a stop waits
    // for it as for an HTTP/1.1 answer being written)
    ( sstream_count_until_done st . d busy )
    : ( Vec Header ) req ( sstream_take_request st )
    : ( Vec u ) rb ( vec_with_cap [u] 512 )
    : i fl ( h2_head req ( sstream_has_body st ) rb )
    ? < fl 0 {
        ( sstream_reset st ? == proto 3 ( h3_err_message_error ) ( h2_err_protocol_error ) )
        ^ v
    } {}
    : ( Vec u ) peer ( vec_new [u] )
    ? == ( vec_len [u] ip ) 0 { ( cx_host_of ( string_bytes ( sstream_peer st ) ) peer ) } { ( bytes_extend_bytes peer ip ) }
    : ( Vec u ) alt ( bytes_from_str ( string_data ( vec_at [String] . rt altsvc li ) ) )
    : ~ Cx cx ( cx_new_mux peer tls li ( ServerStream_share st ) proto != & fl 1 0 != & fl 2 0 . . rt cfg idle_ms alt )
    : i end ( vec_len [u] rb )
    ? > end . . rt cfg max_head {
        : b _s ( sv_simple cx 431 `` `` F . cx h2head )
    } {
        ( vec_reserve [i] . cx hs 160 )
        ( vec_reserve [u] . cx out 1024 )
        : b _c ( __sv_one rt cx rb end )
    }
    ( cx_h2_finish cx )
}

// Serve connection `cx` as HTTP/2 until it ends. `carry`: what was read
// of it already (the preface on), empty after an ALPN choice.
@ sv_h2 ( Arc Rt ) a inout Cx cx sink ( Vec u ) carry → v {
    : Rt rt ( arc_get [Rt] a )
    // (extended CONNECT: a WebSocket over a stream, h2.nu)
    : H2MuxOpts o @ H2MuxOpts { . . rt cfg max_body . . rt cfg idle_ms 65536 . . rt cfg header_ms T }
    : ( Arc Rt ) a2 ( arc_clone [Rt] a )
    : ( Arc Rt ) a3 ( arc_clone [Rt] a )
    : ( Vec u ) ip ( vec_clone [u] . cx ip )
    : b tls . cx tls
    : i li . cx li
    : H2Connection hc ?? ( h2_conn_new_buffered_ext ( TcpConn_share . cx c ) carry ? > . o body_max 0 . o body_max ( h2_default_max_body_bytes ) . o ext_connect ) {
        T x → x
        F _ → { ^ v }
    }
    : H2Mux mux ( h2mux_new \ ServerStream st → v { ( __sv_mux_stream a2 ip tls li 2 st ) } )
    // the loop's Waker, where a stop can reach it (__sv_house)
    : Waker lw2 ( h2mux_waker mux )
    ( locked_with [( Vec Waker )] . rt h2loops \ ( Vec Waker ) ws → v { ( vec_push [Waker] ws ( Waker_share lw2 ) ) } )
    : !v H2ConnErr _r ( h2mux_run mux hc o \ → b { ^ != ( atomic_load . . ( arc_get [Rt] a3 ) drain phase ) 0 } )
    ( locked_with [( Vec Waker )] . rt h2loops \ ( Vec Waker ) ws → v {
        : i n ( vec_len [Waker] ws )
        : ~ i k 0
        ~ < k n {
            ? ( waker_same ( vec_at [Waker] ws k ) lw2 ) {
                : ?Waker _gone ( vec_remove [Waker] ws k )
                break
            } {}
            = k + k 1
        }
    } )
}

// HTTP/3 on TLS listener `li`'s address, over UDP: a QUIC listener
// whose request streams run as HTTP/2's do (__sv_mux_stream). Its loop
// is a fiber of its own; the handshake is the QUIC stack's TLS 1.3 with
// the same certificate and the X25519MLKEM768 group first.
// The UDP sockets of TLS listener `li`'s HTTP/3: one per QUIC loop, `want`
// of them sharing the port (SO_REUSEPORT) when more than one is asked
// for. A platform that cannot share one (the unikernel's stack, the wasm
// host) gets the one it can bind.
@ __sv_h3_socks Rt rt i li i want → !( Vec UdpSocket ) String {
    : Listen l ( vec_at [Listen] . . rt cfg listens li )
    : UdpBindOpts o @ UdpBindOpts { > want 1 }
    : ( Vec UdpSocket ) socks ( vec_new [UdpSocket] )
    ~ < ( vec_len [UdpSocket] socks ) want {
        ?? ( udp_bind_opts ( string_data . l host ) . l port o ) {
            T x → { ( vec_push [UdpSocket] socks x ) }
            F e → {
                ? > ( vec_len [UdpSocket] socks ) 0 { break } {}
                : String m ( string_from `cannot bind UDP for HTTP/3 on ` )
                ( string_append m . l host )
                ( string_push_char m 58 )
                ( string_push_int m . l port )
                ( string_push_str m `: ` )
                ( string_push_str m ( net_err_name e ) )
                ^ @ !( Vec UdpSocket ) String { F m }
            }
        }
    }
    ^ @ !( Vec UdpSocket ) String { T socks }
}

// An HTTP/3 address's credentials: TLS listener `li`'s, shared by its
// QUIC loops, and given new certificates when they are renewed.
: H3Creds { i li QuicCreds creds }

// One QUIC loop of TLS listener `li` on `sock`, which it takes.
@ __sv_h3 ( Arc Rt ) a i li sink UdpSocket sock QuicCreds creds → !H3Server String {
    : Rt rt ( arc_get [Rt] a )
    : ( Arc Rt ) a2 ( arc_clone [Rt] a )
    : SsHandler hd ( ssh_new \ ServerStream st → v { ( __sv_mux_stream a2 ( vec_new [u] ) T li 3 st ) } )
    : H3Server srv ( http3_server_new_streams sock creds ( tls_alpn_pack `h3` ) ( http3_default_tp ) hd ? > . . rt cfg max_body 0 . . rt cfg max_body 0 65536 )
    // a request's head has the time an HTTP/1.1 head has
    ( http3_server_set_header_ms srv . . rt cfg header_ms )
    // a WebSocket over a stream (RFC 9220): h2.nu, proxy.nu __px_switch
    ( http3_server_set_ext_connect srv T )
    ^ @ !H3Server String { T srv }
}

// On a stop, an HTTP/3 listener says GOAWAY on every connection: the
// streams under way finish, new ones go elsewhere (RFC 9114 §5.2).
@ __sv_h3_watch ( Arc Rt ) a H3Server srv → v {
    : Rt rt ( arc_get [Rt] a )
    ~ == ( atomic_load . . rt drain phase ) 0 { ( sleep_ms 100 ) }
    ( http3_server_drain srv )
    // the stop waits until the loop has sent them (or its own deadline)
    ~ ! ( http3_server_drain_sent srv ) { ( sleep_ms 5 ) }
    ( atomic_sub . . rt drain h3_wait 1 )
}

// One accepted connection, on its own fiber.
@ sv_conn ( Arc Rt ) a i li TcpConn c0 → v {
    : Rt rt ( arc_get [Rt] a )
    : TcpListener l ( vec_at [TcpListener] . rt listeners li )
    // the handshake as a whole has the head's time (std/tls bounds it by
    // the socket's timeout): a client that never says hello lets go of
    // its socket and fiber then
    ( tcp_set_timeout c0 . . rt cfg header_ms )
    : TcpConn c ?? ( tcp_conn_complete_tls l c0 ) { T x → x F _ → { ^ v } }
    ( tcp_set_timeout c . . rt cfg idle_ms )
    : ?TelConnection _open ? ( metric_collecting ) @ ?TelConnection { T ( tel_connection ) } @ ?TelConnection { F }
    : ~ Cx cx ( cx_new c . ( vec_at [Listen] . . rt cfg listens li ) tls li )
    ( bytes_extend_slice . cx altsvc ( string_bytes ( vec_at [String] . rt altsvc li ) ) )
    // HTTP/2 by ALPN (the listener offers it when the configuration says)
    ? & . cx tls ( tcp_alpn_is . cx c `h2` ) {
        ( sv_h2 a cx ( vec_new [u] ) )
        ( tcp_close_conn . cx c )
        ^ v
    } {}
    : ( Vec u ) rb ( vec_new [u] )
    ? ( __sv_requests rt cx rb ) { ( sv_h2 a cx rb ) } {}
    // (the connection is the context's now)
    ( tcp_close_conn . cx c )
}

@ __sv_accept_loop ( Arc Rt ) a i li → v {
    : Rt rt ( arc_get [Rt] a )
    : Drain d . rt drain
    : TcpListener l ( vec_at [TcpListener] . rt listeners li )
    ~ T {
        ?? ( tcp_accept_transport l ) {
            T c → {
                : ( Arc Rt ) a2 ( arc_clone [Rt] a )
                ( spawn_owned \ → v { ( sv_conn a2 li c ) } )
            }
            F e → {
                // a stopped listener ends the loop; anything else (a
                // descriptor shortage, a reset before accept) is one
                // connection's trouble
                ? != ( atomic_load . d phase ) 0 { ^ v } {}
                ?? e { NetClosed → { ^ v } _ → { ( sleep_ms 1 ) } }
            }
        }
    }
}

// ── housekeeping: signals, the log, the stop ───────────────────────

// The certificates' files changed (or SIGHUP, `force`): load them again,
// and give every TLS address — its TCP listener and its HTTP/3
// credentials — the sites it serves from the next handshake on.
@ __sv_certs_refresh Rt rt Certs certs ( Vec H3Creds ) h3 b force → v {
    ? == ( certs_refresh certs force ) 0 { ^ } {}
    : i nl ( vec_len [TcpListener] . rt listeners )
    : ~ i li 0
    ~ < li nl {
        ? . ( vec_at [Listen] . . rt cfg listens li ) tls {
            : ( Arc TlsSites ) s ( certs_sites certs . rt cfg li )
            : b _set ( tcp_listener_set_sites ( vec_at [TcpListener] . rt listeners li ) s )
            : i nh ( vec_len [H3Creds] h3 )
            : ~ i k 0
            ~ < k nh {
                : H3Creds e ( vec_at [H3Creds] h3 k )
                ? == . e li li { ( quic_creds_set_sites . e creds s ) } {}
                = k + k 1
            }
        } {}
        = li + li 1
    }
}

@ __sv_house ( Arc Rt ) a i drain_ms Certs certs ( Vec H3Creds ) h3 → v {
    : Rt rt ( arc_get [Rt] a )
    : Drain d . rt drain
    : i sigterm ( signal_constant `SIGTERM` )
    : i sigint ( signal_constant `SIGINT` )
    : i sighup ( signal_constant `SIGHUP` )
    : ~ i ticks 0
    : ~ i stop_at 0
    ~ T {
        ( sleep_ms 100 )
        = ticks + ticks 1
        ? == % ticks 10 0 { ( log_tick . rt log ) } {}
        ? == stop_at 0 {
            : ~ b stop F
            : ~ b hup F
            : ~ i sg ( signal_poll )
            ~ >= sg 0 {
                ? | == sg sigterm == sg sigint { = stop T } {}
                ? & > sighup 0 == sg sighup { = hup T } {}
                = sg ( signal_poll )
            }
            // renewed certificates: looked for every second, at once on SIGHUP
            ? | hup == % ticks 10 0 { ( __sv_certs_refresh rt certs h3 hup ) } {}
            ? stop {
                ( atomic_store . d phase 1 )
                : i nl ( vec_len [TcpListener] . rt listeners )
                : ~ i k 0
                ~ < k nl {
                    ( tcp_shutdown_listener ( vec_at [TcpListener] . rt listeners k ) )
                    = k + k 1
                }
                // every HTTP/2 connection's loop looks at the stop now
                ( locked_with [( Vec Waker )] . rt h2loops \ ( Vec Waker ) ws → v {
                    : i n ( vec_len [Waker] ws )
                    : ~ i k 0
                    ~ < k n {
                        ( waker_wake ( vec_at [Waker] ws k ) )
                        = k + k 1
                    }
                } )
                = stop_at + ( monotonic_ms ) drain_ms
            } {}
        } {
            // the last request under way has been answered, or the
            // drain's time is up: the process ends, and the kernel
            // closes every connection still open
            ? | & == ( atomic_load . d busy ) 0 == ( atomic_load . d h3_wait ) 0 >= ( monotonic_ms ) stop_at {
                ( log_tick . rt log )
                ( nurl_exit 0 )
            } {}
        }
    }
}

// ── start ──────────────────────────────────────────────────────────

@ __sv_listen Config cfg Certs certs i li → !TcpListener NetErr {
    : Listen l ( vec_at [Listen] . cfg listens li )
    : s host ( string_data . l host )
    ? ! . l tls { ^ ( tcp_listen_with host . l port ( tcp_listen_opts_default ) ) } {}
    ^ ( tcp_listen_tls_sites host . l port ( tcp_listen_default_backlog ) ( certs_sites certs cfg li ) ? . cfg http2 `h2 http/1.1` `http/1.1` )
}

// Bind every listening address of `cfg`. Err: which one failed and why.
@ sv_bind Config cfg Certs certs → !( Vec TcpListener ) String {
    : ( Vec TcpListener ) out ( vec_new [TcpListener] )
    : i n ( vec_len [Listen] . cfg listens )
    : ~ i k 0
    ~ < k n {
        : Listen l ( vec_at [Listen] . cfg listens k )
        : s host ( string_data . l host )
        : !TcpListener NetErr r ( __sv_listen cfg certs k )
        ?? r {
            T lst → { ( vec_push [TcpListener] out lst ) }
            F e → {
                : String m ( string_from `cannot listen on ` )
                ( string_append m . l host )
                ( string_push_char m 58 )
                ( string_push_int m . l port )
                ( string_push_str m `: ` )
                ( string_push_str m ( net_err_name e ) )
                ^ @ !( Vec TcpListener ) String { F m }
            }
        }
        = k + k 1
    }
    ^ @ !( Vec TcpListener ) String { T out }
}

// Where to, and everything else, the OTEL_* variables say (packages/otel).
@ __sv_otel Telemetry t → Otel {
    : ~ OtelConfig c ( otel_config ( string_data . t service ) )
    ? ! . t traces { = . c traces @ OtelExporter { OtelExporterNone } } {}
    ? ! . t metrics { = . c metrics @ OtelExporter { OtelExporterNone } } {}
    ^ ( otel_start_with c )
}

// Serve `cfg` until stopped. `workers` 0 = one per core.
@ sv_run Config cfg i workers i drain_ms → !v String {
    // (Before anything is told: what is not sent when the process ends, by
    // exit or a signal, is sent then.)
    : Telemetry told ( arc_get [Telemetry] . cfg telemetry )
    : ?Otel _otel ? . told on @ ?Otel { T ( __sv_otel told ) } @ ?Otel { F }
    ? . told scraped { ( prometheus_start ) } {}
    // every connection is a descriptor (two when proxied): as many as the
    // host lets this process hold
    : ?i _fds ( sys_fd_limit_raise )
    ( runtime_init workers )
    : i nw ( runtime_worker_count )
    : Certs certs ?? ( certs_load cfg ) { T x → x F m → { ^ @ !v String { F m } } }
    : ( Vec TcpListener ) ls ?? ( sv_bind cfg certs ) { T x → x F m → { ^ @ !v String { F m } } }
    : AccessLog log ?? ( log_open ( string_data . cfg access_log ) nw ) { T x → x F m → { ^ @ !v String { F m } } }
    : ( Vec UpRt ) ups ( vec_new [UpRt] )
    : i nu ( vec_len [Upstream] . cfg upstreams )
    : ~ i k 0
    ~ < k nu {
        ( vec_push [UpRt] ups ( up_rt_new ( vec_at [Upstream] . cfg upstreams k ) ) )
        = k + k 1
    }
    // (counted before the runtime takes the listeners)
    : i nl ( vec_len [TcpListener] ls )
    // what each TLS listener tells its clients of HTTP/3 on its port
    : ( Vec String ) alts ( vec_new [String] )
    : ~ i q 0
    ~ < q nl {
        : Listen lq ( vec_at [Listen] . cfg listens q )
        : String alt ( string_new )
        ? & . cfg http3 . lq tls {
            ( string_push_str alt `Alt-Svc: h3=":` )
            ( string_push_int alt . lq port )
            ( string_push_str alt `"; ma=86400\r\n` )
        } {}
        ( vec_push [String] alts alt )
        = q + q 1
    }
    : ( Vec Cache ) zones ( vec_new [Cache] )
    : i nz ( vec_len [CacheZone] . cfg caches )
    : ~ i zi 0
    ~ < zi nz {
        ( vec_push [Cache] zones ( ch_new ( vec_at [CacheZone] . cfg caches zi ) ) )
        = zi + zi 1
    }
    : ( Arc Rt ) a ( arc_new [Rt] @ Rt { cfg ups ls log ( drain_new ) alts ( locked_new [( Vec Waker )] ( vec_new [Waker] ) ) zones ( locked_new [( Vec String )] ( vec_new [String] ) ) } )
    // HTTP/3 listeners: a QUIC loop per worker on each address, each a
    // fiber with a UDP socket of its own (SO_REUSEPORT: the kernel gives
    // each client's datagrams to one of them), steered by connection ID
    // (quic_server_steer: what a loop gets for another goes to it)
    : Rt rt0 ( arc_get [Rt] a )
    // each HTTP/3 address's credentials, kept for the certificates' renewal
    : ( Vec H3Creds ) h3 ( vec_new [H3Creds] )
    = q 0
    ~ < q nl {
        ? & . . rt0 cfg http3 . ( vec_at [Listen] . . rt0 cfg listens q ) tls {
            // the same certificates as the address's TCP listener
            : QuicCreds creds ( quic_creds_sites ( certs_sites certs . rt0 cfg q ) )
            ( vec_push [H3Creds] h3 @ H3Creds { q ( QuicCreds_share creds ) } )
            // (two loops a worker: the kernel spreads clients over the
            // sockets by a hash of their addresses, so a few loops get
            // more than their share; twice as many, smaller shares even
            // out, and the runtime moves a loop to whichever worker is
            // free — measured on 64 connections: 86 k req/s steady on 3
            // workers, against 65–91 k with one loop each)
            : ( Vec UdpSocket ) socks ?? ( __sv_h3_socks rt0 q * 2 ? > nw 0 nw 1 ) { T x → x F m → { ^ @ !v String { F m } } }
            : i n3 ( vec_len [UdpSocket] socks )
            : QuicSteer g ( quic_steer_new n3 )
            : ~ i k3 0
            ~ < k3 n3 {
                : UdpSocket sock ?? ( vec_pop [UdpSocket] socks ) { T x → x F → ( udp_socket_none ) }
                : H3Server srv ?? ( __sv_h3 a q sock creds ) { T x → x F m → { ^ @ !v String { F m } } }
                ? > n3 1 { ( http3_server_steer srv g k3 ) } {}
                ( atomic_add . . rt0 drain h3_wait 1 )
                : H3Server srv2 ( H3Server_share srv )
                ( spawn_owned \ → v { ( http3_server_run srv2 ) } )
                : H3Server srv3 ( H3Server_share srv )
                : ( Arc Rt ) a4 ( arc_clone [Rt] a )
                ( spawn_owned \ → v { ( __sv_h3_watch a4 srv3 ) } )
                = k3 + k3 1
            }
        } {}
        = q + q 1
    }
    : i sigterm ( signal_constant `SIGTERM` )
    : i sigint ( signal_constant `SIGINT` )
    ( signal_install sigterm \ i sg → v {} )
    ( signal_install sigint \ i sg → v {} )
    // SIGHUP: the certificates are read again (where the platform has it)
    : i sighup ( signal_constant `SIGHUP` )
    ? > sighup 0 { ( signal_install sighup \ i sg → v {} ) } {}
    = k 0
    ~ < k nl {
        : i li k
        : ~ i j 0
        ~ < j nw {
            : ( Arc Rt ) a2 ( arc_clone [Rt] a )
            ( spawn_owned \ → v { ( __sv_accept_loop a2 li ) } )
            = j + j 1
        }
        = k + k 1
    }
    : ( Arc Rt ) a3 ( arc_clone [Rt] a )
    ( spawn_owned \ → v { ( __sv_house a3 drain_ms certs h3 ) } )
    // certificates from an ACME CA, issued and renewed (autocert.nu)
    ? . . rt0 cfg acme_on {
        : ( Arc Rt ) a5 ( arc_clone [Rt] a )
        ( spawn_owned \ → v { ( au_run a5 ) } )
    } {}
    ( runtime_run )
    ^ @ !v String { T 0 }
}
