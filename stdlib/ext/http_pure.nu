// stdlib/ext/http_pure.nu — a pure-NURL HTTP/1.1 client.
//
// No libcurl, no FFI beyond the libc TCP socket and the pure-NURL TLS
// stack (stdlib/std/tls.nu). This is the transport + parser that
// stdlib/ext/http.nu drives: one code path handles both the buffered
// `http_request`/`http_get`/… calls and the pull-based `http_stream_*`
// streaming API, so chunked decoding, redirects, header parsing and the
// TLS-vs-plaintext split are all written once here.
//
// Design:
//   * HttpConn         — unified transport: TLS (https) or raw TCP (http).
//   * HttpStreamState  — a handle on the state of an in-flight response
//                        (an rcbox; every copy is the same stream, the
//                        last owner closes a transport still held and
//                        releases the rest). The buffered perform path
//                        opens one, pumps it to EOF, and assembles a
//                        C-ABI NurlHttpResponse from it; the streaming
//                        path hands it out inside http.nu's HttpStream.
//   * Incremental, blocking reads: each pump does ONE socket read and
//     feeds a stateful chunked-transfer decoder, so SSE / chunked bodies
//     stream live rather than buffering to completion.
//
//   * Connection reuse: `hp_stream_open` (URL in, redirects followed) is
//     the one-shot path and asks the server to close; `hp_stream_open_on`
//     runs one exchange over a caller-owned HttpConn with keep-alive, and
//     `hp_stream_release` hands the transport back when the response left
//     it reusable (framed body fully read, no `Connection: close`, no
//     stray bytes) — the pool an HTTP client builds on.
//   * Timeouts: `hp_conn_set_timeout` puts a read/write deadline on the
//     connection (tcp_set_timeout; the TLS socket's own on https), and a
//     deadline that fires surfaces as error 2 (timeout), distinct from a
//     dead peer.
//   * Dialing: a plaintext transport is a std/net TcpConn that a
//     NetDialer made (`hp_conn_open_with`; `hp_conn_open` is the kernel's
//     dialer), so the same client runs over a simulated network
//     (std/net_sim.nu's netsim_dialer). TLS is the kernel's only, until a
//     TLS connection can run over a dialed one (#250).
//
// Error codes are the NURL_HTTP_ERR_* integers from stdlib/runtime_ffi.c
// (0 ok, 1 connect, 2 timeout, 3 tls, 4 dns, 5 invalid-url, 6 other,
// 7 response body over the caller's cap, 8 invalid header), so http.nu
// maps them straight onto HttpErr without translation. 8 is a request
// whose headers cannot be formed: a header blob that is not header lines,
// or a User-Agent with a control byte (hp_headers_ok) — refused before
// anything is sent, so a value cannot end its line and start a header of
// its own.
//
//   ( hp_header_name_ok s name )   → b  a header name: 1+ RFC 9110 token bytes
//   ( hp_header_value_ok s value ) → b  no control byte but tab (no CR, no LF)
//   ( hp_headers_ok s blob )       → b  "Name: value" lines, each ended by CRLF or LF

$ `stdlib/core/marker.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/url.nu`
$ `stdlib/std/trace.nu`
$ `stdlib/ext/http_span.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/time.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/mem.nu`

// tls_* come from tls.nu; the rest (malloc/strdup/nurl_*) are builtins.

// ── Transport ───────────────────────────────────────────────────────

// Sealed (`raw`): `tcp` and `tc` may be null handles (the other kind's).
raw : HttpConnImpl {
    i is_tls
    TcpConn tcp  // plaintext connection; a null handle on TLS
    b live  // the plaintext connection is open (hp_conn_close ends it)
    TlsConn tc  // TLS connection; a null handle on plaintext / once closed
    String skey  // "host:port" — the session-cache key for this transport
    i each_ms  // hp_conn_set_timeout's; 0 = none
    i until  // hp_conn_set_deadline's, monotonic ns; 0 = none
}

// The last owner closes a transport nobody closed (hp_conn_close).
% Drop HttpConnImpl {
    @ drop HttpConnImpl x → v { ( __hp_conn_shut . x is_tls . x tcp . x live . x tc . x skey ) }
}

// An HttpConn is a handle on its transport in an rcbox
// (stdlib/core/rcbox.nu): every copy — the caller's, the one a stream or
// a pool keeps — is the same connection, and the last owner closes it.
: HttpConn { ( Shared HttpConnImpl ) ctl }

// Its drop closes something the outside world sees (stdlib/core/marker.nu).
% Resource HttpConn {}

@ HttpConn_share HttpConn h → HttpConn { ^ @ HttpConn { ( shared_clone [HttpConnImpl] . h ctl ) } }

@ HttpConn_drop sink HttpConn h → v {}

@ __HttpConn_ptr HttpConn h → *HttpConnImpl { ^ ( shared_ptr [HttpConnImpl] . h ctl ) }

@ __hp_conn_new i is_tls sink TcpConn tcp sink TlsConn tc String skey → HttpConn {
    ^ @ HttpConn { ( shared_new [HttpConnImpl] @ HttpConnImpl { is_tls tcp == is_tls 0 tc skey 0 0 } ) }
}

@ __hp_no_tcp → TcpConn { ^ @ TcpConn { ( shared_null [TcpConnImpl] ) } }

@ __hp_no_tls → TlsConn { ^ @ TlsConn { ( shared_null [TlsConnImpl] ) } }

// ── TLS session cache ───────────────────────────────────────────────
//
// A process-wide, per-host store of the resumption state a server hands
// out (tls_session_export), so that the next https request to the same
// host:port offers the ticket and gets the abbreviated handshake — no
// certificate, no signature — without the caller doing anything. The
// ticket arrives with the first response bytes; the export happens when
// the transport closes; the offer happens at the next open. An expired
// or declined entry costs nothing: the handshake falls back to the full
// one, and the fresh ticket from that connection replaces the entry.
//
// Bounded (HP_SESS_MAX entries, oldest evicted) and never shared across
// hosts. Guarded by a mutex — clients run from several threads and
// fibers — and created on first use through the runtime's publish-once
// slot (shared_publish_once, id 2), so concurrent first users agree on
// one cache without a lock to bootstrap.
: HpSess {
    String key
    ( Vec u ) blob
}

: HpSessCache {
    Mutex mu
    ( Vec HpSess ) items
}

@ __hp_sess_cache → *HpSessCache {
    : *HpSessCache made ( shared_published [HpSessCache] 2 )
    ? != # i made 0 { ^ made } {}
    // A thread that loses the race to publish releases its own candidate;
    // the winner's is the process's for good.
    ^ ( shared_publish_once [HpSessCache] 2 ( shared_new [HpSessCache] @ HpSessCache { ( mutex_new ) ( vec_new [HpSess] ) } ) )
}

@ __hp_sess_key s host i port → String {
    : String k ( string_from host )
    ( string_push_str k `:` )
    ( string_push_int k port )
    ^ k
}

// A copy of the stored session for `key`, or an empty Vec.
@ __hp_sess_get String key → ( Vec u ) {
    : *HpSessCache c ( __hp_sess_cache )
    : ( Vec u ) out ( vec_new [u] )
    ( mutex_lock . c mu )
    : i n ( vec_len [HpSess] . c items )
    : *HpSess d ( vec_data [HpSess] . c items )
    : ~ i k 0
    ~ < k n {
        : HpSess e . d k
        ? ( string_eq . e key key ) {
            ( bytes_extend_bytes out . e blob )
            = k n
        } { = k + k 1 }
    }
    ( mutex_unlock . c mu )
    ^ out
}

// Store (or replace) the session for `key`. Both arguments are BORROWED.
@ __hp_sess_put String key ( Vec u ) blob → v {
    : *HpSessCache c ( __hp_sess_cache )
    : ( Vec u ) copy ( vec_with_cap [u] ( vec_len [u] blob ) )
    ( bytes_extend_bytes copy blob )
    ( mutex_lock . c mu )
    : i n ( vec_len [HpSess] . c items )
    : *HpSess d ( vec_data [HpSess] . c items )
    : ~ i at -1
    : ~ i k 0
    ~ & < at 0 < k n {
        : HpSess e . d k
        ? ( string_eq . e key key ) { = at k } {}
        = k + k 1
    }
    ? >= at 0 {
        // vec_set drops the entry it replaces.
        ( vec_set [HpSess] . c items at @ HpSess { ( string_clone key ) copy } )
    } {
        ? >= n 64 {
            ?? ( vec_remove [HpSess] . c items 0 ) { T _old → {} F _ → {} }
        } {}
        ( vec_push [HpSess] . c items @ HpSess { ( string_clone key ) copy } )
    }
    ( mutex_unlock . c mu )
}

// Map a TlsErr onto a NURL_HTTP_ERR_* code.
@ __hp_tls_err i e → i {
    // TlsErr tag order in tls.nu: TlsConnect(0) TlsHandshake(1) TlsDecrypt(2)
    // TlsRead(3) TlsWrite(4) TlsClosed(5) TlsAlert(6) TlsProtocol(7)
    // TlsBadCipher(8) TlsHRR(9) TlsBadCert(10).
    ? == e 0 { ^ 1 } {}  // connect failure
    ? == e 3 { ^ 6 } {}  // read
    ? == e 4 { ^ 6 } {}  // write
    ? == e 5 { ^ 6 } {}  // closed
    ^ 3  // everything else → TLS handshake / cert / protocol
}

// Open a transport to host:port. is_https selects the TLS stack; verify
// chooses verify-full vs the insecure (no cert check) escape hatch.
@ hp_conn_open i is_https s host i port s sni i verify → !HttpConn i {
    ^ ( hp_conn_open_with ( net_dialer_kernel ) is_https host port sni verify )
}

// The same, the transport dialed through `d` (std/net NetDialer) — the
// kernel's, or a simulated network's. https runs over what `d` dials too
// (TLS over std/net's transports, agora #250).
@ hp_conn_open_with NetDialer d i is_https s host i port s sni i verify → !HttpConn i {
    : String skey ( __hp_sess_key host port )
    ? != is_https 0 {
        // Offer the cached session, if any: an empty blob is exactly
        // the full handshake, a declined one falls back to it.
        : ( Vec u ) sess ( __hp_sess_get skey )
        : !TlsConn TlsErr r ? ( net_dialer_is_kernel d ) ? != verify 0
        ( tls_connect_resume host port sni sess )
        ( tls_connect_insecure_resume host port sni sess ) ( __hp_tls_dialed d host port sni sess verify )
        ?? r {
            F e → ^ @ !HttpConn i { F ( __hp_tls_err # i e ) }
            T tc → ^ @ !HttpConn i { T ( __hp_conn_new 1 0 tc skey ) }
        }
    } {}
    ?? ( net_dial d host port 0 ) {
        T tcp → { ^ @ !HttpConn i { T ( __hp_conn_new 0 tcp ( __hp_no_tls ) skey ) } }
        F _ → { ^ @ !HttpConn i { F 1 } }
    }
}

// TLS to host:port over a connection `d` dials (not the kernel's).
@ __hp_tls_dialed NetDialer d s host i port s sni ( Vec u ) sess i verify → !TlsConn TlsErr {
    ?? ( net_dial d host port 0 ) {
        T conn → { ^ ( tls_attach_conn conn sni `` sess != verify 0 0 ) }
        F _ → { ^ @ !TlsConn TlsErr { F # TlsErr TlsConnect } }
    }
}

// A TLS write or read failed: 1 when it was the deadline. A connection
// over another transport has no socket to ask, and reports its timeouts
// as failures.
@ __hp_tls_timed_out TlsConn tc → b {
    : i fd ( tls_socket tc )
    ^ & > fd 0 == ( nurl_tcp_err_kind fd ) 7
}

// Wrap a TLS connection the caller established itself (for instance
// with an ALPN offer, see tls_attach_full) as an HttpConn. The session
// ticket it receives is cached for host:port when the conn closes, like
// the ones hp_conn_open opens.
@ hp_conn_from_tls TlsConn tc s host i port → HttpConn {
    ^ ( __hp_conn_new 1 ( __hp_no_tcp ) tc ( __hp_sess_key host port ) )
}

// Wrap a plaintext connection the caller dialed itself as an HttpConn.
@ hp_conn_from_tcp TcpConn tcp s host i port → HttpConn {
    ^ ( __hp_conn_new 0 tcp ( __hp_no_tls ) ( __hp_sess_key host port ) )
}

// The cached resumption session for host:port (empty when none): what a
// caller dialing TLS itself offers, so its handshakes resume too.
@ hp_session_lookup s host i port → ( Vec u ) {
    : String key ( __hp_sess_key host port )
    : ( Vec u ) sess ( __hp_sess_get key )
    ^ sess
}

// Store a session exported from a connection the caller closed itself.
@ hp_session_store s host i port ( Vec u ) blob → v {
    ? == ( vec_len [u] blob ) 0 { ^ v } {}
    : String key ( __hp_sess_key host port )
    ( __hp_sess_put key blob )
}

// Read/write deadline in milliseconds for every socket operation on
// this transport (0 = none). A deadline that fires reads back as error
// 2 (timeout) from hp_conn_read_some / the stream state.
@ hp_conn_set_timeout HttpConn c__h i ms → v {
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    = . c each_ms ms
    ? & != . c until 0 != . c is_tls 0 { ( tls_set_deadline . c tc . c until ms ) ^ } {}
    ( __hp_socket_timeout c ms )
}

// A time, on the monotonic clock in ns, after which no operation on this
// transport goes on (0 = none): each one waits for what is left of it or for
// its own hp_conn_set_timeout, whichever is less, and a deadline that has
// passed is a timeout too.
@ hp_conn_set_deadline HttpConn c__h i until → v {
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    ? == until . c until { ^ } {}
    = . c until until
    ? != . c is_tls 0 { ( tls_set_deadline . c tc until . c each_ms ) ^ } {}
    ? . c live {
        ( tcp_set_read_deadline . c tcp / until 1000000 )
        ( tcp_set_write_deadline . c tcp until )
    } {}
}

@ __hp_late * HttpConnImpl c → b { ^ && != . c until 0 >= ( monotonic_ns ) . c until }

// What an operation that failed over TLS answers: `late` when it was for want
// of time.
@ __hp_tls_failed * HttpConnImpl c i late i otherwise → i {
    ^ ? || ( __hp_late c ) ( __hp_tls_timed_out . c tc ) late otherwise
}

@ __hp_socket_timeout * HttpConnImpl c i ms → v {
    ? != . c is_tls 0 {
        : i fd ( tls_socket . c tc )
        ? > fd 0 { ( nurl_tcp_set_timeout fd ms ) } { ( tls_transport_set_timeout . c tc ms ) }
        ^ v
    } {}
    ? . c live { ( tcp_set_timeout . c tcp ms ) } {}
}

// Write all of `data` to the transport. Returns 0 on success, else a
// NURL_HTTP_ERR_* code.
@ hp_conn_write HttpConn c__h ( Vec u ) data → i {
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    ? ( __hp_late c ) { ^ 2 } {}
    ? != . c is_tls 0 {
        ?? ( tls_write . c tc data ) {
            T _ → ^ 0
            F _ → ^ ( __hp_tls_failed c 2 6 )
        }
    } {}
    // std/net's writer is context-aware: on a fiber an EAGAIN parks on
    // the reactor instead of blocking the worker.
    ? ! . c live { ^ 6 } {}
    ?? ( tcp_write_all . c tcp data ) {
        T _ → { ^ 0 }
        F e → { ^ ?? e { NetTimeout → 2 _ → 6 } }
    }
}

// `head`, then `body`, as one message. Returns what hp_conn_write does.
@ __hp_write2 HttpConn c__h ( Vec u ) head ( Vec u ) body → i {
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    ? ( __hp_late c ) { ^ 2 } {}
    ? != . c is_tls 0 {
        ?? ( tls_write2 . c tc head body ) {
            T _ → ^ 0
            F _ → ^ ( __hp_tls_failed c 2 6 )
        }
    } {}
    ? ! . c live { ^ 6 } {}
    ?? ( tcp_write_all2 . c tcp head body ) {
        T _ → { ^ 0 }
        F e → { ^ ?? e { NetTimeout → 2 _ → 6 } }
    }
}

// A request, its body from where it lies: only a piece too short to be worth
// a write of its own is copied, behind what goes before it. (`head` is used up.)
: i __HP_SHORT_PIECE 2048

@ __hp_write_request HttpConn c__h ( Vec u ) head ( Vec ( Slice u ) ) body → i {
    ~ piece body {
        ? < . piece len __HP_SHORT_PIECE { ( bytes_extend_slice head piece ) } {
            : i werr ( __hp_write2 c__h head ( vec_borrow_raw [u] . piece data . piece len ) )
            ? != werr 0 { ^ werr } {}
            ( vec_clear [u] head )
        }
    }
    ^ ? > ( vec_len [u] head ) 0 ( hp_conn_write c__h head ) 0
}

@ __hp_pieces_len ( Vec ( Slice u ) ) body → i {
    : ~ i n 0
    ~ piece body { = n + n . piece len }
    ^ n
}

// A body that lies in one place; none of a null or an empty one.
@ __hp_one_piece * u p i n → ( Vec ( Slice u ) ) {
    : ( Vec ( Slice u ) ) out ( vec_new [( Slice u )] )
    ? & != # i p 0 > n 0 { ( vec_push [( Slice u )] out ( slice_from_raw [u] p n ) ) } {}
    ^ out
}

// Read one chunk from the transport, appending to `acc`. Returns:
//   1  → bytes were appended
//   0  → clean end of stream (EOF)
//  -1  → transport error
//  -2  → the read deadline (hp_conn_set_timeout) fired
@ hp_conn_read_some HttpConn c__h ( Vec u ) acc → i {
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    ? ( __hp_late c ) { ^ -2 } {}
    ? != . c is_tls 0 {
        ?? ( tls_read . c tc 16384 ) {
            F _ → ^ ( __hp_tls_failed c -2 -1 )
            T chunk → {
                : i got ( vec_len [u] chunk )
                ? > got 0 { ( bytes_extend_bytes acc chunk ) } {}
                ^ ? > got 0 1 0
            }
        }
    } {}
    // Straight into acc's spare capacity (tcp_read_into), context-aware:
    // on a fiber an EAGAIN parks on the reactor, honouring the
    // hp_conn_set_timeout deadline, instead of holding the worker.
    ? ! . c live { ^ -1 } {}
    ?? ( tcp_read_into . c tcp acc 16384 ) {
        T n → { ^ ? > n 0 1 0 }
        F e → { ^ ?? e { NetClosed → 0 NetTimeout → -2 _ → -1 } }
    }
}

// Can a connection that has waited carry another request? Not one the server
// has closed meanwhile, nor one with bytes on it that nobody asked for: the
// next request would take them for its answer. (A TLS session ticket is
// neither, and is taken in here.) Waits for nothing.
@ hp_conn_reusable HttpConn c__h → b {
    ? == 0 # i . c__h ctl { ^ F } {}
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    : ( Vec u ) stray ( vec_new [u] )
    ? != . c is_tls 0 {
        ? == 0 # i . . c tc ctl { ^ F } {}
        ^ ?? ( tls_try_read_into . c tc stray 1 ) { T n → == n 0 F _ → F }
    } {}
    ^ & . c live ?? ( tcp_try_read_into . c tcp stray 1 ) { T n → == n 0 F _ → F }
}

// Close the transport now (every copy of the handle sees it closed)
// rather than with its last owner. Closing twice is harmless.
@ hp_conn_close HttpConn c__h → v {
    ? == 0 # i . c__h ctl { ^ v } {}
    : *HttpConnImpl c ( __HttpConn_ptr c__h )
    ( __hp_conn_shut . c is_tls . c tcp . c live . c tc . c skey )
    = . c live F
    // the closed TLS connection leaves the transport (a store through the
    // pointer drops nothing, so it is taken out first)
    = . c tc ( __hp_no_tls )
}

@ __hp_conn_shut i is_tls TcpConn tcp b live TlsConn tc String skey → v {
    ? != is_tls 0 {
        ? != # i . tc ctl 0 {
            // Keep the ticket this connection received for the next one.
            : ( Vec u ) blob ( tls_session_export tc )
            ? > ( vec_len [u] blob ) 0 { ( __hp_sess_put skey blob ) } {}
            ( tls_close tc )
        } {}
    } {
        ? live { ( tcp_close_conn tcp ) } {}
    }
}

// ── Streaming response state ─────────────────────────────────────────

: HttpStreamStateImpl {
    HttpConn conn
    ( Vec u ) raw  // bytes read from socket, not yet decoded
    i rawpos  // decode cursor into `raw`
    ( Vec u ) body  // decoded body bytes available to hand out
    ( Vec String ) hnames  // response header names
    ( Vec String ) hvalues  // response header values (parallel to hnames)
    i headers_done
    i chunked  // 1 = Transfer-Encoding: chunked
    i chunk_state  // 0 need-size, 1 in-body, 3 need-crlf, 4 trailers, 2 done
    i chunk_remaining
    i has_clen  // 1 = a Content-Length header was present
    i content_remaining  // bytes of body still expected (Content-Length)
    i eof  // transport hit EOF
    i finished  // body fully decoded
    i status
    i err_kind
    i conn_close  // 1 = the transport cannot carry another request (Connection: close, HTTP/1.0, read-to-EOF body)
    i no_body  // 1 = this response has no body by definition (HEAD, 1xx, 204, 304)
    i body_max  // decoded-body cap in bytes; 0 = unlimited; over → err 7
    i body_total  // decoded body bytes handed out so far (against body_max)
    TraceAsyncSpan span  // the request's, which ends with this state; none where the caller keeps its own
}

// A HttpStreamState is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: HttpStreamState { ( Shared HttpStreamStateImpl ) ctl }

@ HttpStreamState_share HttpStreamState h → HttpStreamState { ^ @ HttpStreamState { ( shared_clone [HttpStreamStateImpl] . h ctl ) } }

@ HttpStreamState_drop sink HttpStreamState h → v {}

@ __HttpStreamState_ptr HttpStreamState h → *HttpStreamStateImpl { ^ ( shared_ptr [HttpStreamStateImpl] . h ctl ) }

// ── small byte / text helpers ───────────────────────────────────────

@ __hp_byte ( Vec u ) v i idx → i {
    : *u d ( vec_data [u] v )
    ^ # i . d idx
}

@ __hp_hexval i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}  // 0-9
    ? & >= c 97 <= c 102 { ^ + 10 - c 97 } {}  // a-f
    ? & >= c 65 <= c 70 { ^ + 10 - c 65 } {}  // A-F
    ^ -1
}

// ASCII-lowercased copy of `in`, in one reserved write (a byte per push
// grew the buffer from nothing, about seven reallocations a request).
@ __hp_to_lower s in → String {
    : i n ( nurl_str_len in )
    : String out ( string_with_cap + n 1 )
    ? > n 0 {
        : *u p # *u in
        : *u w ( string_reserve_at out n )
        : ~ i k 0
        ~ < k n {
            : i ch & # i . p k 255
            = . w k # u ? & >= ch 65 <= ch 90 + ch 32 ch
            = k + k 1
        }
        ( string_commit out n )
    } {}
    ^ out
}

// ── request building ────────────────────────────────────────────────

// T iff the caller's header blob already carries a `name:` line (case-
// insensitive, at a line start) — then the default for that header is
// the caller's business, not ours.
@ _hp_blob_has s blob s lname → b {
    ? | == # i blob 0 == ( nurl_str_len blob ) 0 { ^ F } {}
    // Compared in place, ASCII case folded per byte, line start by line
    // start: no lowercased copy of the blob for each name asked.
    : i ln ( nurl_str_len blob )
    : i nl ( nurl_str_len lname )
    : *u bp # *u blob
    : *u np # *u lname
    : ~ i k 0
    : ~ b hit F
    ~ & ! hit <= + k nl ln {
        : ~ i j 0
        : ~ b same T
        ~ & same < j nl {
            : i ch & # i . bp + k j 255
            ? != ? & >= ch 65 <= ch 90 + ch 32 ch & # i . np j 255 { = same F } {}
            = j + j 1
        }
        ? & same < + k nl ln { = hit == & # i . bp + k nl 255 58 } {}
        // to the next line start (index ln is the string's NUL)
        ~ & < k ln != & # i . bp k 255 10 { = k + k 1 }
        = k + k 1
    }
    ^ hit
}

// A header name's byte: RFC 9110's tchar (letters, digits and
// ! # $ % & ' * + - . ^ _ ` | ~).
@ __hp_tchar i c → b {
    ? | | & >= c 48 <= c 57 & >= c 65 <= c 90 & >= c 97 <= c 122 { ^ T } {}
    ? | | | == c 33 == c 35 | == c 36 == c 37 | | == c 38 == c 39 | == c 42 == c 43 { ^ T } {}
    ^ | | | == c 45 == c 46 | == c 94 == c 95 | | == c 96 == c 124 == c 126
}

// A header value's byte: anything but a control byte (tab is one's).
@ __hp_vchar i c → b { ^ ! | & < c 32 != c 9 == c 127 }

@ hp_header_name_ok s name → b {
    : ( Slice u ) sv ( slice_of_str name )
    : i n ( slice_len [u] sv )
    ? == n 0 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? ( __hp_tchar ( slice_byte sv k ) ) {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ hp_header_value_ok s v → b {
    ? == # i v 0 { ^ T } {}
    : ( Slice u ) sv ( slice_of_str v )
    : i n ( slice_len [u] sv )
    : ~ i k 0
    ~ < k n {
        ? ( __hp_vchar ( slice_byte sv k ) ) {} { ^ F }
        = k + k 1
    }
    ^ T
}

// Whether `blob` (null: none) is header lines: each a name of token
// bytes, `:`, a value with no control byte but tab, ended by CRLF or LF
// (the last line may be unended). A CR that does not end a line, a line
// with no name or no colon, and an empty line (which would end the header
// block there, the rest read as a body) are not.
@ hp_headers_ok s blob → b {
    ? == # i blob 0 { ^ T } {}
    : ( Slice u ) sv ( slice_of_str blob )
    : i n ( slice_len [u] sv )
    : ~ i k 0
    ~ < k n {
        : i from k
        ~ & < k n ( __hp_tchar ( slice_byte sv k ) ) { = k + k 1 }
        ? | == k from >= k n { ^ F } {}
        ? != ( slice_byte sv k ) 58 { ^ F } {}
        = k + k 1
        : ~ b eol F
        ~ & < k n ! eol {
            : i c ( slice_byte sv k )
            ? == c 13 {
                ? & < + k 1 n == ( slice_byte sv + k 1 ) 10 {} { ^ F }
                = k + k 1
                = eol T
            } {
                ? == c 10 { = eol T } { ? ( __hp_vchar c ) {} { ^ F } }
            }
            = k + k 1
        }
    }
    ^ T
}

// Build the raw request bytes for one request. body_ptr/body_len carry an
// arbitrary (possibly binary) body; "" / 0 for none. headers_blob is the
// caller's CRLF-delimited "Name: Value" lines (Content-Type, Authorization,
// …) — Host / User-Agent / Content-Length are added here, Accept-Encoding
// (identity: this layer decodes nothing) and Connection unless the blob
// already carries them. `keepalive` 0 asks the server to close after this
// response (the one-shot path); 1 leaves the HTTP/1.1 default, persistent.
@ __hp_request_head s method s host i port i is_https s target
i body_len s headers_blob s ua i keepalive → ( Vec u ) {
    : ( Vec u ) req ( vec_new [u] )
    ( bytes_extend_str req method )
    ( bytes_extend_str req ` ` )
    ( bytes_extend_str req target )
    ( bytes_extend_str req ` HTTP/1.1\r\n` )

    // Host header — include the port unless it is the scheme default.
    ( bytes_extend_str req `Host: ` )
    ( bytes_extend_str req host )
    : i defport ? != is_https 0 443 80
    ? != port defport {
        ( bytes_extend_str req `:` )
        ( bytes_extend_str req ( nurl_str_int port ) )
    } {}
    ( bytes_extend_str req `\r\n` )

    // User-Agent: `ua` unless the caller's blob already names one.
    ? & > ( nurl_str_len ua ) 0 ! ( _hp_blob_has headers_blob `user-agent` ) {
        ( bytes_extend_str req `User-Agent: ` )
        ( bytes_extend_str req ua )
        ( bytes_extend_str req `\r\n` )
    } {}
    // This layer decodes nothing, so refuse compressed bodies unless the
    // caller negotiates (and decodes) an encoding itself.
    ? ( _hp_blob_has headers_blob `accept-encoding` ) {} {
        ( bytes_extend_str req `Accept-Encoding: identity\r\n` )
    }
    ? & == keepalive 0 ! ( _hp_blob_has headers_blob `connection` ) {
        ( bytes_extend_str req `Connection: close\r\n` )
    } {}

    ? > body_len 0 {
        ( bytes_extend_str req `Content-Length: ` )
        ( bytes_extend_str req ( nurl_str_int body_len ) )
        ( bytes_extend_str req `\r\n` )
    } {}

    // Caller headers verbatim.
    ? & != # i headers_blob 0 != ( nurl_str_len headers_blob ) 0 {
        ( bytes_extend_str req headers_blob )
        // Ensure a terminating CRLF if the blob did not end with one.
        : i hl ( nurl_str_len headers_blob )
        ? | < hl 2 != ( nurl_str_at headers_blob hl - hl 1 ) 10 {
            ( bytes_extend_str req `\r\n` )
        } {}
    } {}

    ( bytes_extend_str req `\r\n` )
    ^ req
}

// ── header parsing ──────────────────────────────────────────────────

// Find the end of the header block (index just past "\r\n\r\n") in raw
// at/after `from`, or -1 if not present yet.
@ __hp_find_header_end ( Vec u ) raw i from → i {
    : i n ( vec_len [u] raw )
    ? < - n from 4 { ^ -1 } {}
    : *u d ( vec_data [u] raw )
    : ~ i k from
    ~ <= k - n 4 {
        ? & & == # i . d k 13 == # i . d + k 1 10
        & == # i . d + k 2 13 == # i . d + k 3 10 {
            ^ + k 4
        } {}
        = k + k 1
    }
    ^ -1
}

// Parse status line + headers from raw[rawpos..hdr_end] into the state,
// and settle the framing facts the body decoder and the connection pool
// live by: HTTP/1.0 or `Connection: close` → the transport dies after
// this response; HEAD / 1xx / 204 / 304 → no body follows (RFC 9112
// §6.3); neither Content-Length nor chunked → body runs to EOF, so the
// transport dies too.
@ __hp_parse_headers * HttpStreamStateImpl st i hdr_end → v {
    : *u d ( vec_data [u] . st raw )
    : i from . st rawpos
    : String block ( string_from_bytes # *u + # i d from - hdr_end from )
    : ( Vec String ) lines ( string_split block `\r\n` )
    : i nl ( vec_len [String] lines )
    : ~ b keep_alive_hdr F

    // Status line: "HTTP/1.1 200 OK".
    ? > nl 0 {
        : String sl0 ( __hp_vec_string_at lines 0 )
        : s sld ( string_data sl0 )
        : i sp ( nurl_str_find sld ` ` )
        ? >= sp 0 {
            : s rest # s + # i sld + sp 1
            = . st status ( nurl_str_to_int rest )
        } {}
        ? ( nurl_str_starts sld `HTTP/1.0` ) { = . st conn_close 1 } {}
    } {}

    : ~ i li 1
    ~ < li nl {
        : String ln ( __hp_vec_string_at lines li )
        : s lnd ( string_data ln )
        : i lnlen ( nurl_str_len lnd )
        ? > lnlen 0 {
            : i colon ( nurl_str_find lnd `:` )
            ? > colon 0 {
                : s name ( nurl_str_slice lnd 0 colon )
                // Trim a single leading space after the colon.
                : i vstart ? & < + colon 1 lnlen == ( nurl_str_at lnd lnlen + colon 1 ) 32 + colon 2 + colon 1
                : s value ( nurl_str_slice lnd vstart - lnlen vstart )
                ( vec_push [String] . st hnames ( string_from name ) )
                ( vec_push [String] . st hvalues ( string_from value ) )

                : String lname ( __hp_to_lower name )
                : s lnm ( string_data lname )
                ? ( nurl_str_eq lnm `transfer-encoding` ) {
                    : String lval ( __hp_to_lower value )
                    ? >= ( nurl_str_find ( string_data lval ) `chunked` ) 0 {
                        = . st chunked 1
                    } {}
                } {}
                ? ( nurl_str_eq lnm `content-length` ) {
                    = . st has_clen 1
                    = . st content_remaining ( nurl_str_to_int value )
                } {}
                ? ( nurl_str_eq lnm `connection` ) {
                    : String lval ( __hp_to_lower value )
                    ? >= ( nurl_str_find ( string_data lval ) `close` ) 0 { = . st conn_close 1 } {}
                    ? >= ( nurl_str_find ( string_data lval ) `keep-alive` ) 0 { = keep_alive_hdr T } {}
                } {}
            } {}
        } {}
        = li + li 1
    }

    = . st rawpos hdr_end
    = . st headers_done 1

    // HTTP/1.0 with an explicit keep-alive stays open (we sent 1.1).
    : i sc . st status
    ? & == . st conn_close 1 keep_alive_hdr {
        ? ( __hp_status_no_body sc ) { = . st conn_close 0 } { ? | != . st has_clen 0 != . st chunked 0 { = . st conn_close 0 } {} }
    } {}
    ? | != . st no_body 0 ( __hp_status_no_body sc ) {
        = . st no_body 1
        = . st finished 1
    } {
        ? & == . st chunked 0 == . st has_clen 0 {
            = . st conn_close 1  // body is delimited by EOF
        } {}
        ? & != . st has_clen 0 <= . st content_remaining 0 { = . st finished 1 } {}
    }
}

// Responses that carry no body whatever the headers say (RFC 9112 §6.3
// rules 1-2): informational, 204 No Content, 304 Not Modified.
@ __hp_status_no_body i sc → b {
    ? & >= sc 100 < sc 200 { ^ T } {}
    ^ | == sc 204 == sc 304
}

@ __hp_vec_string_at ( Vec String ) v i idx → String {
    ?? ( vec_get [String] v idx ) {
        T x → ^ x
        F _ → ^ ( string_new )
    }
}

// ── decode steps ────────────────────────────────────────────────────

// Move already-consumed bytes out of `raw` to keep it bounded on long
// streams: raw[rawpos..] moves to the front, in place; rawpos resets to 0.
@ __hp_compact * HttpStreamStateImpl st → v {
    : i pos . st rawpos
    ? < pos 65536 { ^ v } {}
    : i n ( vec_len [u] . st raw )
    : i rest ? > n pos - n pos 0
    ? > rest 0 {
        : *u d ( vec_data [u] . st raw )
        ( nurl_memmove # s d # s + # i d pos rest )
    } {}
    ( vec_set_len [u] . st raw rest )
    = . st rawpos 0
}

// Decode whatever is currently available in raw[rawpos..] into body.
// Advances rawpos and updates chunk / content state.
@ __hp_decode_available * HttpStreamStateImpl st → v {
    ? != . st chunked 0 { ( __hp_decode_chunked st ) ^ v } {}
    // Identity body: copy everything available, honouring Content-Length.
    : i n ( vec_len [u] . st raw )
    : i avail - n . st rawpos
    ? <= avail 0 { ^ v } {}
    : i take ? != . st has_clen 0 ? < avail . st content_remaining avail . st content_remaining avail
    ? > take 0 {
        : *u d ( vec_data [u] . st raw )
        ( bytes_extend_raw . st body # s + # i d . st rawpos take )
        = . st rawpos + . st rawpos take
        = . st body_total + . st body_total take
        ? != . st has_clen 0 {
            = . st content_remaining - . st content_remaining take
            ? <= . st content_remaining 0 { = . st finished 1 } {}
        } {}
    } {}
}

@ __hp_decode_chunked * HttpStreamStateImpl st → v {
    : ~ b looping T
    ~ looping {
        : i n ( vec_len [u] . st raw )
        : i state . st chunk_state
        ? == state 2 { = . st finished 1 = looping F } {
            ? == state 0 {
                // Need a full "size[;ext]\r\n" line.
                : i nl ( __hp_find_crlf . st raw . st rawpos )
                ? < nl 0 {
                    ? > - n . st rawpos ( __hp_max_chunk_line ) { ( __hp_chunk_fail st ) } {}
                    = looping F
                } {
                    : i size ( __hp_parse_chunk_size st . st rawpos nl )
                    ? < size 0 {
                        ( __hp_chunk_fail st )
                        = looping F
                    } {
                        = . st rawpos + nl 2
                        ? == size 0 {
                            = . st chunk_state 4
                        } {
                            = . st chunk_remaining size
                            = . st chunk_state 1
                        }
                    }
                }
            } {
                ? == state 1 {
                    : i avail - n . st rawpos
                    ? <= avail 0 { = looping F } {
                        : i take ? < avail . st chunk_remaining avail . st chunk_remaining
                        : *u d ( vec_data [u] . st raw )
                        ( bytes_extend_raw . st body # s + # i d . st rawpos take )
                        = . st rawpos + . st rawpos take
                        = . st body_total + . st body_total take
                        = . st chunk_remaining - . st chunk_remaining take
                        ? <= . st chunk_remaining 0 { = . st chunk_state 3 } {}
                    }
                } {
                    ? == state 3 {
                        // consume the CRLF that terminates a chunk body —
                        // exactly CRLF (RFC 9112 §7.1): anything else means
                        // the size line lied, and the bytes after it are not
                        // the next chunk.
                        : i avail - n . st rawpos
                        ? < avail 2 { = looping F } {
                            : *u d ( vec_data [u] . st raw )
                            ? & == # i . d . st rawpos 13 == # i . d + . st rawpos 1 10 {
                                = . st rawpos + . st rawpos 2
                                = . st chunk_state 0
                            } {
                                ( __hp_chunk_fail st )
                                = looping F
                            }
                        }
                    } {
                        // state 4: the trailer section after the last
                        // chunk (RFC 9112 §7.1.2) — zero or more field
                        // lines, then an empty line. Trailer fields are
                        // consumed and dropped; the empty line ends the
                        // message, and only then is the transport clean.
                        : i nl ( __hp_find_crlf . st raw . st rawpos )
                        ? < nl 0 {
                            ? > - n . st rawpos ( __hp_max_chunk_line ) { ( __hp_chunk_fail st ) } {}
                            = looping F
                        } {
                            : b empty == nl . st rawpos
                            = . st rawpos + nl 2
                            ? empty { = . st chunk_state 2 } {}
                        }
                    }
                } } }
    }
}

// Index of the next CRLF at/after `from` in raw, or -1.
@ __hp_find_crlf ( Vec u ) raw i from → i {
    : i n ( vec_len [u] raw )
    ? < n 2 { ^ -1 } {}
    : *u d ( vec_data [u] raw )
    : ~ i k from
    ~ <= k - n 2 {
        ? & == # i . d k 13 == # i . d + k 1 10 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// The longest chunk-size or trailer line accepted (the server side's
// __read_crlf_line cap). Without one, a peer that never sends the CRLF
// grows `raw` without bound — body_max counts decoded body bytes only.
@ __hp_max_chunk_line → i { ^ 8192 }

// A malformed chunked body: the response fails (error 6) and the
// transport is not reused — where the next message starts is unknown.
@ __hp_chunk_fail * HttpStreamStateImpl st → v {
    = . st err_kind 6
    = . st conn_close 1
    = . st finished 1
}

// Parse the hex chunk size in raw[from..crlf]: 1*HEXDIG, then optional
// whitespace and `;` extensions (RFC 9112 §7.1.1). -1 for anything else
// — no digits, junk after them, or a size past 2^48. The ceiling matters:
// unchecked, `* size 16` wraps i64 on the 17th digit, and a negative
// chunk_remaining turned the copy in state 1 into a negative-length read
// before the buffer (found by tools/fuzz `http1resp`). 2^48 is far above
// any body and far below the wrap, as in http_request.nu's _parse_hex_size.
@ __hp_parse_chunk_size * HttpStreamStateImpl st i from i crlf → i {
    : *u d ( vec_data [u] . st raw )
    : ~ i size 0
    : ~ i digits 0
    : ~ i k from
    : ~ b stop F
    ~ & < k crlf ! stop {
        : i hv ( __hp_hexval # i . d k )
        ? < hv 0 { = stop T } {
            ? > size 0xFFFFFFFFFFFF { ^ -1 } {}
            = size + * size 16 hv
            = digits + digits 1
            = k + k 1
        }
    }
    ? == digits 0 { ^ -1 } {}
    // BWS before `;` (RFC 9112 §7.1.1); then the line must end or extend.
    ~ & < k crlf | == # i . d k 32 == # i . d k 9 { = k + k 1 }
    ? & < k crlf != # i . d k 59 { ^ -1 } {}
    ^ size
}

// ── stream lifecycle ────────────────────────────────────────────────

// Pump: decode what is already buffered; when that neither completes
// the body nor yields new body bytes, do ONE socket read and decode
// again. Sets finished/eof/err on the state. Decoding first matters on
// a keep-alive connection: the body usually arrives with the headers,
// and a read issued before decoding it would wait for bytes the server
// — itself waiting for our next request — will never send.
@ hp_stream_pump HttpStreamState st__h → v { ( __hp_pump ( __HttpStreamState_ptr st__h ) ) }

@ __hp_pump * HttpStreamStateImpl st → v {
    ? != . st finished 0 { ^ v } {}
    ( __hp_pump_on st )
    // (The answer had come, and is not whole.)
    ? != . st err_kind 0 { ( http_client_span_failed . . st span span ( __hp_err_word . st err_kind ) ) } {}
}

@ __hp_pump_on * HttpStreamStateImpl st → v {
    ? != . st err_kind 0 { = . st finished 1 ^ v } {}
    : i had ( vec_len [u] . st body )
    ( __hp_decode_available st )
    ? & > . st body_max 0 > . st body_total . st body_max {
        = . st err_kind 7
        = . st finished 1
        ^ v
    } {}
    ? | != . st finished 0 > ( vec_len [u] . st body ) had { ( __hp_compact st ) ^ v } {}
    : i r ( hp_conn_read_some . st conn . st raw )
    ? < r 0 {
        = . st err_kind ? == r -2 2 6
        = . st finished 1
        ^ v
    } {}
    ? == r 0 {
        = . st eof 1
        = . st conn_close 1
        // Flush whatever remains, then we are done. A framed body cut
        // short by EOF is an error, not a short body.
        ( __hp_decode_available st )
        ? & != . st has_clen 0 > . st content_remaining 0 { = . st err_kind 6 } {}
        ? & != . st chunked 0 != . st chunk_state 2 { = . st err_kind 6 } {}
        = . st finished 1
        ^ v
    } {}
    ( __hp_decode_available st )
    ? & > . st body_max 0 > . st body_total . st body_max {
        = . st err_kind 7
        = . st finished 1
        ^ v
    } {}
    ( __hp_compact st )
}

// The most response-head bytes accepted before the final header block
// ends: interim 1xx heads, status line and fields (curl's per-response
// ceiling, order of magnitude).
@ __hp_max_header_bytes → i { ^ 262144 }

// Drive reads until the final response's headers are parsed (or the
// transport dies). Interim 1xx responses (100 Continue, 103 Early Hints)
// are consumed and skipped — RFC 9110 §15.2, a client must be able to
// receive any number of them before the final response. Returns 0 on
// success, else a NURL_HTTP_ERR_* code.
@ __hp_read_headers * HttpStreamStateImpl st → i {
    : ~ b looping T
    ~ looping {
        : i he ( __hp_find_header_end . st raw . st rawpos )
        ? >= he 0 {
            ( __hp_parse_headers st he )
            ? ( __hp_interim st ) {} { = looping F }
        } {
            // A header block that never ends — or an endless run of 1xx
            // heads, which are consumed but stay in `raw` — would grow it
            // (and the rescan) without bound.
            ? > ( vec_len [u] . st raw ) ( __hp_max_header_bytes ) { ^ 6 } {}
            : i r ( hp_conn_read_some . st conn . st raw )
            ? < r 0 { ^ ? == r -2 2 6 } {}
            ? == r 0 {
                // EOF before headers completed.
                : i he2 ( __hp_find_header_end . st raw . st rawpos )
                ? >= he2 0 {
                    ( __hp_parse_headers st he2 )
                    ? ( __hp_interim st ) { ^ 6 } { = looping F }
                } { ^ 6 }
            } {}
        }
    }
    ^ 0
}

// After parsing a header block: T when it was an interim 1xx (other than
// 101 Switching Protocols, which ends HTTP/1.1 on the connection) — the
// block is dropped and the state reset so the next one parses fresh.
@ __hp_interim * HttpStreamStateImpl st → b {
    : i sc . st status
    ? | < sc 100 >= sc 200 { ^ F } {}
    ? == sc 101 { ^ F } {}
    // vec_clear drops the strings and keeps the capacity.
    ( vec_clear [String] . st hnames )
    ( vec_clear [String] . st hvalues )
    = . st headers_done 0
    = . st finished 0
    = . st no_body 0
    = . st conn_close 0
    = . st chunked 0
    = . st has_clen 0
    = . st content_remaining 0
    = . st status 0
    ^ T
}

@ __hp_state_new sink HttpConn c → HttpStreamState {
    ^ @ HttpStreamState { ( shared_new [HttpStreamStateImpl] @ HttpStreamStateImpl {
            c ( vec_new [u] ) 0 ( vec_new [u] ) ( vec_new [String] ) ( vec_new [String] )
            0 0 0 0 0 0 0 0 0 0 0 0 0 0 ( trace_async_none )
        } ) }
}

// A stream that never reached a server: finished, carrying `err`.
@ __hp_failed_state i err → HttpStreamState {
    : HttpStreamState h ( __hp_state_new @ HttpConn { ( shared_null [HttpConnImpl] ) } )
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr h )
    = . st err_kind err
    = . st finished 1
    ^ h
}

// The transport, taken out of the state, which is finished from here and
// holds none.
@ __hp_take_conn * HttpStreamStateImpl st → HttpConn {
    = . st finished 1
    ^ ( mem_replace [HttpConn] . st conn @ HttpConn { ( shared_null [HttpConnImpl] ) } )
}

// Cap the decoded body; a response that grows past it ends with error 7
// (the transport is then unusable — the rest of the body is unread).
@ hp_stream_set_body_max HttpStreamState st__h i max → v {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    = . st body_max max
}

// One request/response exchange over the caller's transport, HTTP/1.1
// keep-alive semantics (no `Connection: close` from us). The stream takes
// the transport over until hp_stream_release hands it back. No redirects:
// a redirect is a complete response like any other, and the caller —
// who owns the transport and the per-origin pool — decides where the
// next request goes. `host`/`port`/`is_https` shape the Host header;
// `target` is the request-target ("/path?query"). Headers are read
// before this returns; the state is never null. Afterwards
// hp_stream_release gives the transport back if it is still usable.
@ hp_stream_open_on sink HttpConn conn s method s host i port i is_https s target
* u body_ptr i body_len s headers_blob s ua → HttpStreamState {
    ^ ( hp_stream_open_on_pieces conn method host port is_https target ( __hp_one_piece body_ptr body_len ) headers_blob ua )
}

// The same with a request body that lies in several places: its pieces, in
// order, are sent from there, not put together first.
@ hp_stream_open_on_pieces sink HttpConn conn s method s host i port i is_https s target
( Vec ( Slice u ) ) body s headers_blob s ua → HttpStreamState {
    : HttpStreamState h ( __hp_state_new conn )
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr h )
    // (a request that cannot be formed is not sent)
    ? & ( hp_headers_ok headers_blob ) ( hp_header_value_ok ua ) {} {
        = . st err_kind 8
        = . st finished 1
        ^ h
    } {}
    ? ( nurl_str_eq method `HEAD` ) { = . st no_body 1 } {}
    : ( Vec u ) head ( __hp_request_head method host port is_https target ( __hp_pieces_len body ) headers_blob ua 1 )
    : i werr ( __hp_write_request . st conn head body )
    ? != werr 0 {
        = . st err_kind werr
        = . st finished 1
        ^ h
    } {}
    : i herr ( __hp_read_headers st )
    ? != herr 0 {
        = . st err_kind herr
        = . st finished 1
    } {}
    ^ h
}

// The same with the request body as a Vec (lent: the request is written
// before this returns).
@ hp_stream_open_on_vec sink HttpConn conn s method s host i port i is_https s target
( Vec u ) body s headers_blob s ua → HttpStreamState {
    ^ ( hp_stream_open_on conn method host port is_https target ( vec_data [u] body ) ( vec_len [u] body ) headers_blob ua )
}

// Detach the transport from a finished stream: Some(conn) when the
// response left it reusable — body fully decoded, no error, no
// `Connection: close`, no EOF-delimited body, and no stray bytes after
// the body — else the transport is closed here. Either way the stream
// holds no transport afterwards.
@ hp_stream_release HttpStreamState st__h → ?HttpConn {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    : b clean & & == . st err_kind 0 != . st finished 0 == . st conn_close 0
    : b drained == . st rawpos ( vec_len [u] . st raw )
    ? & clean drained { ^ @ ?HttpConn { T ( __hp_take_conn st ) } } {}
    ( hp_conn_close ( __hp_take_conn st ) )
    ^ @ ?HttpConn { F # HttpConn 0 }
}

// What a transport's error is called in a span.
@ __hp_err_word i kind → s {
    ^ ? == kind 1 `connect` ? == kind 2 `timeout` ? == kind 3 `tls` ? == kind 4 `dns` ? == kind 7 `too_large` `_OTHER`
}

// Do the header lines name a trace?
@ __hp_names_a_trace s blob → b {
    : ( Slice u ) all ( slice_of_str blob )
    : ~ i at 0
    ~ <= + at 12 . all len {
        ? && == 116 | 32 ( slice_byte all at ) ( string_starts_with ( string_to_lower ( string_from_slice all at 12 ) ) `traceparent:` ) { ^ T } {}
        ~ && < at . all len != 10 ( slice_byte all at ) { = at + at 1 }
        = at + at 1
    }
    ^ F
}

// The header lines with those of trace `c` instead of any that are there.
@ _hp_headers_traced s blob SpanContext c → String {
    : ( Slice u ) all ( slice_of_str blob )
    : String out ( string_with_cap + . all len 80 )
    : ~ i at 0
    ~ < at . all len {
        : ~ i end at
        ~ && < end . all len != 10 ( slice_byte all end ) { = end + end 1 }
        : i next ? < end . all len + end 1 end
        : String line ( string_to_lower ( string_from_slice all at ? < - next at 12 - next at 12 ) )
        ? || ( string_starts_with line `traceparent:` ) ( string_starts_with line `tracestate:` ) {} {
            ( string_push_window out all at - next at )
        }
        = at next
    }
    // (The last line may come without its end.)
    ? && > ( string_len out ) 0 != 10 ( string_get out - ( string_len out ) 1 ) { ( string_push_str out `\r\n` ) } {}
    ( trace_context_push_headers out c )
    ^ out
}

// Open a stream: parse the URL, connect, send the request, read headers,
// following redirects up to `maxredir` when `follow` is set. A 303, and a
// 301/302 answering a POST, turn the next request into a body-less GET
// (RFC 9110 §15.4.4 / §15.4.2-3 — what every browser does); 307/308
// replay method and body. A redirect to another origin takes no credentials
// along (_hp_redirect_drops). `timeout_ms` > 0 is the per-socket-operation
// deadline (error 2 when it fires). Returns the stream's state (never
// null); transport failures are recorded in the state's err_kind
// with finished=1.
@ hp_stream_open s method s url * u body_ptr i body_len s headers_blob
i follow i maxredir i verify s ua i timeout_ms → HttpStreamState {
    : ~ String cur_url ( string_from url )
    : ~ String cur_method ( string_from method )
    : ~ String cur_headers ( string_from headers_blob )
    : ~ * u cur_body body_ptr
    : ~ i cur_len body_len
    : ~ i redirects 0
    : ~ HttpStreamState result @ HttpStreamState { ( shared_null [HttpStreamStateImpl] ) }
    : ~ b looping T
    // (a request that cannot be formed is not sent)
    ? & ( hp_headers_ok headers_blob ) ( hp_header_value_ok ua ) {} { ^ ( __hp_failed_state 8 ) }

    ~ looping {
        : ?Url maybe ( url_parse ( string_data cur_url ) )
        ?? maybe {
            F _ → {
                = result ( __hp_failed_state 5 )
                = looping F
            }
            T u → {
                : i is_https ( nurl_str_eq ( string_data . u scheme ) `https` )
                : i port ( url_port_or_default u )
                : String tgt ( url_request_target u )
                // (Each hop is a request of its own, and has a span of its own.)
                : TraceAsyncSpan span ( http_client_span ( string_data cur_method ) ( string_data . u scheme ) ( string_data . u host ) port ( string_data tgt ) redirects )
                : !HttpConn i co ( hp_conn_open is_https ( string_data . u host ) port ( string_data . u host ) verify )
                ?? co {
                    F e → {
                        ( http_client_span_failed . span span ( __hp_err_word e ) )
                        = result ( __hp_failed_state e )
                        = looping F
                    }
                    T conn → {
                        ? > timeout_ms 0 { ( hp_conn_set_timeout conn timeout_ms ) } {}
                        : HttpStreamState h ( __hp_state_new conn )
                        : *HttpStreamStateImpl st ( __HttpStreamState_ptr h )
                        ? ( nurl_str_eq ( string_data cur_method ) `HEAD` ) { = . st no_body 1 } {}
                        : SpanContext trace ( http_client_context span ( __hp_names_a_trace ( string_data cur_headers ) ) )
                        : String traced ? ( span_context_valid trace ) ( _hp_headers_traced ( string_data cur_headers ) trace ) ( string_new )
                        : ( Vec u ) head ( __hp_request_head ( string_data cur_method ) ( string_data . u host ) port is_https ( string_data tgt ) cur_len
                        ? ( span_context_valid trace ) ( string_data traced ) ( string_data cur_headers ) ua 0 )
                        = . st span span
                        : i werr ( __hp_write_request . st conn head ( __hp_one_piece cur_body cur_len ) )
                        ? != werr 0 {
                            ( http_client_span_failed . . st span span ( __hp_err_word werr ) )
                            = . st err_kind werr
                            = . st finished 1
                            = result h
                            = looping F
                        } {
                            : i herr ( __hp_read_headers st )
                            ? != herr 0 {
                                ( http_client_span_failed . . st span span ( __hp_err_word herr ) )
                                = . st err_kind herr
                                = . st finished 1
                                = result h
                                = looping F
                            } {
                                : i sc . st status
                                ( http_client_span_done . . st span span sc `1.1` )
                                : b is_redir & != follow 0 ( __hp_is_redirect sc )
                                : String loc ( __hp_find_location st )
                                : b have_loc > ( string_len loc ) 0
                                : b can_redir < redirects ? >= maxredir 0 maxredir 32
                                ? & & is_redir have_loc can_redir {
                                    : ?String nu ( _hp_resolve_redirect u ( string_data loc ) )
                                    ?? nu {
                                        F _ → { = result h = looping F }
                                        T nus → {
                                            ( hp_stream_close h )
                                            : b elsewhere ?? ( url_parse ( string_data nus ) ) { T v → ! ( _hp_same_origin u v ) F → T }
                                            = cur_url nus
                                            = redirects + redirects 1
                                            : b to_get | == sc 303 & | == sc 301 == sc 302 != 0 ( nurl_str_eq ( string_data cur_method ) `POST` )
                                            = cur_headers ( __hp_redirect_headers ( string_data cur_headers ) elsewhere to_get )
                                            ? & to_get == 0 ( nurl_str_eq ( string_data cur_method ) `HEAD` ) {
                                                = cur_method ( string_from `GET` )
                                                = cur_body # *u 0
                                                = cur_len 0
                                            } {}
                                        }
                                    }
                                } {
                                    = result h
                                    = looping F
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    ^ result
}

// The same scheme, host and port?
@ _hp_same_origin Url a Url b → b {
    ^ && ( __hp_same_word . a scheme . b scheme ) && ( __hp_same_word . a host . b host )
    == ( url_port_or_default a ) ( url_port_or_default b )
}

// Does a header of the first request stay behind when a redirect is
// followed? What says who the caller is goes to the origin it was meant for
// and to no other (`elsewhere`: the next one is another), and what describes
// a body goes with the body (`bodyless`: there is none any more).
@ _hp_redirect_drops s name b elsewhere b bodyless → b {
    : String n ( string_to_lower ( string_from name ) )
    ? && elsewhere || ( __hp_is n `authorization` ) || ( __hp_is n `cookie` ) ( __hp_is n `proxy-authorization` ) { ^ T } {}
    ^ && bodyless || ( string_starts_with n `content-` ) ( __hp_is n `transfer-encoding` )
}

@ __hp_same_word String a String b → b {
    ^ ( string_eq ( string_to_lower ( string_clone a ) ) ( string_to_lower ( string_clone b ) ) )
}

@ __hp_is String a s b → b { ^ != 0 ( nurl_str_eq ( string_data a ) b ) }

// The header lines a redirect takes along.
@ __hp_redirect_headers s blob b elsewhere b bodyless → String {
    : ( Slice u ) all ( slice_of_str blob )
    : String out ( string_with_cap . all len )
    : ~ i at 0
    ~ < at . all len {
        : ~ i colon at
        ~ && < colon . all len && != 58 ( slice_byte all colon ) != 10 ( slice_byte all colon ) { = colon + colon 1 }
        : ~ i end colon
        ~ && < end . all len != 10 ( slice_byte all end ) { = end + end 1 }
        : i next ? < end . all len + end 1 end
        ? ! ( _hp_redirect_drops ( string_data ( string_from_slice all at - colon at ) ) elsewhere bodyless ) {
            ( string_push_window out all at - next at )
        } {}
        = at next
    }
    ^ out
}

@ __hp_is_redirect i sc → b {
    ? | | == sc 301 == sc 302 == sc 303 { ^ T } {}
    ? | == sc 307 == sc 308 { ^ T } {}
    ^ F
}

// Return the Location header value as an owned String ("" if absent).
@ __hp_find_location * HttpStreamStateImpl st → String {
    : i n ( vec_len [String] . st hnames )
    : ~ i k 0
    ~ < k n {
        : String nm ( __hp_vec_string_at . st hnames k )
        : String lnm ( __hp_to_lower ( string_data nm ) )
        : i hit ( nurl_str_eq ( string_data lnm ) `location` )
        ? != hit 0 {
            : String v ( __hp_vec_string_at . st hvalues k )
            ^ ( string_from ( string_data v ) )
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// Resolve a Location against the current URL — RFC 3986 §5.2 reference
// resolution: absolute URLs as they are, "//host/x" takes the scheme,
// "/x" the origin, and a relative path merges with the base path's
// directory; "?q" keeps the base path; dot segments are removed; a
// fragment never travels to the server.
@ _hp_resolve_redirect Url base s loc → ?String {
    : i ll ( nurl_str_len loc )
    ? == ll 0 { ^ @ ?String { F # String 0 } } {}
    ? | ( nurl_str_starts loc `http://` ) ( nurl_str_starts loc `https://` ) {
        ^ @ ?String { T ( __hp_strip_fragment loc ) }
    } {}
    : String out ( string_new )
    ( string_push_str out ( string_data . base scheme ) )
    ( string_push_str out `:` )
    ? ( nurl_str_starts loc `//` ) {
        ( string_push_str out loc )
        : String r ( __hp_strip_fragment ( string_data out ) )
        ^ @ ?String { T r }
    } {}
    ( string_push_str out `//` )
    ( string_push_str out ( string_data . base host ) )
    : i port . base port
    ? >= port 0 {
        ( string_push_str out `:` )
        ( string_push_str out ( nurl_str_int port ) )
    } {}
    : s bpath ( string_data . base path )
    ? == ( nurl_str_at loc ll 0 ) 63 {
        // "?query": the base path, new query.
        ( string_push_str out ? > ( nurl_str_len bpath ) 0 bpath `/` )
        ( string_push_str out loc )
    } {
        : String merged ( string_new )
        ? == ( nurl_str_at loc ll 0 ) 47 {
            ( string_push_str merged loc )
        } {
            // Directory of the base path (through its last "/"), then loc.
            : i bl ( nurl_str_len bpath )
            : ~ i cut - bl 1
            ~ & >= cut 0 != ( nurl_str_at bpath bl cut ) 47 { = cut - cut 1 }
            ? >= cut 0 { ( string_push_str merged ( nurl_str_slice bpath 0 + cut 1 ) ) } { ( string_push_str merged `/` ) }
            ( string_push_str merged loc )
        }
        : String dotless ( __hp_remove_dot_segments ( string_data merged ) )
        ( string_push_str out ( string_data dotless ) )
    }
    : String r ( __hp_strip_fragment ( string_data out ) )
    ^ @ ?String { T r }
}

@ __hp_strip_fragment s in → String {
    : i h ( nurl_str_find in `#` )
    ^ ? >= h 0 ( string_from ( nurl_str_slice in 0 h ) ) ( string_from in )
}

// RFC 3986 §5.2.4 on "path?query": "." and ".." segments are resolved in
// the path part; the query rides along untouched.
@ __hp_remove_dot_segments s in → String {
    : ( Slice u ) in_v ( slice_of_str in )
    : i q ( nurl_str_find in `?` )
    : i plen ? >= q 0 q ( nurl_str_len in )
    : ( Vec String ) segs ( vec_new [String] )
    : ~ i k 0
    : ~ b trailing_slash F
    ~ < k plen {
        : ~ i e k
        ~ & < e plen != ( slice_byte in_v e ) 47 { = e + e 1 }
        : s seg ( nurl_str_slice in k - e k )
        ? ( nurl_str_eq seg `..` ) {
            : i n ( vec_len [String] segs )
            ? > n 0 { ?? ( vec_pop [String] segs ) { T x → {} F _ → {} } } {}
            = trailing_slash T
        } {
            ? ( nurl_str_eq seg `.` ) { = trailing_slash T } {
                ? > - e k 0 { ( vec_push [String] segs ( string_from seg ) ) = trailing_slash F } { = trailing_slash T }
            }
        }
        = k + e 1
    }
    : String out ( string_new )
    : i n ( vec_len [String] segs )
    ? == n 0 { ( string_push_str out `/` ) } {}
    : ~ i i 0
    ~ < i n {
        ( string_push_str out `/` )
        : String sg ( __hp_vec_string_at segs i )
        ( string_push_str out ( string_data sg ) )
        = i + i 1
    }
    ? & > n 0 | trailing_slash == ( slice_byte in_v - plen 1 ) 47 { ( string_push_str out `/` ) } {}
    ? >= q 0 { ( string_push_str out ( nurl_str_slice in q - ( nurl_str_len in ) q ) ) } {}
    ^ out
}

// Close the transport now rather than with the state's last owner. The
// state itself (status, headers, body read so far) stays readable.
@ hp_stream_close HttpStreamState st__h → v {
    ( hp_conn_close ( __hp_take_conn ( __HttpStreamState_ptr st__h ) ) )
}

// ── buffered perform ────────────────────────────────────────────────

// A finished buffered request: the status, the transport's error (0 when
// there was none), the response headers and the body. The body keeps one
// NUL after its last byte, not counted in body_len, so a text body reads
// as a C string in place.
: HpResult {
    i status
    i err_kind
    ( Vec String ) hnames
    ( Vec String ) hvalues
    ( Vec u ) body
    i body_len
}

// Run a full request to completion and hand back what it produced. The
// stream's last owner (h, at return) closes the transport; the headers and
// the body move out of it.
@ hp_perform s url s method * u body_ptr i body_len s headers_blob
i follow i maxredir i verify s ua i timeout_ms → HpResult {
    : HttpStreamState h ( hp_stream_open method url body_ptr body_len headers_blob follow maxredir verify ua timeout_ms )
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr h )

    // Pump body to completion.
    ~ == . st finished 0 { ( __hp_pump st ) }

    ? != . st err_kind 0 {
        : ( Vec u ) none ( vec_with_cap [u] 1 )
        ( vec_push [u] none # u 0 )
        ^ @ HpResult { 0 . st err_kind ( vec_new [String] ) ( vec_new [String] ) none 0 }
    } {}

    : ( Vec u ) body ( mem_replace [( Vec u )] . st body ( vec_new [u] ) )
    : i blen ( vec_len [u] body )
    ( vec_push [u] body # u 0 )
    : ( Vec String ) hn ( mem_replace [( Vec String )] . st hnames ( vec_new [String] ) )
    : ( Vec String ) hv ( mem_replace [( Vec String )] . st hvalues ( vec_new [String] ) )
    ^ @ HpResult { . st status 0 hn hv body blen }
}

// ── streaming accessors (driven by http.nu's http_stream_* wrappers) ──

@ hp_stream_status HttpStreamState st__h → i {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ . st status
}

@ hp_stream_err_kind HttpStreamState st__h → i {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ . st err_kind
}

// Did the connection fail before a byte of the answer came? A request on a
// connection that was used before meets this when the server closed it at the
// same moment (RFC 9112 §9.3.1); one that may be sent twice is sent again on
// a new connection.
@ hp_stream_unanswered HttpStreamState st__h → b {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ & == . st err_kind 6 == ( vec_len [u] . st raw ) 0
}

@ hp_stream_finished HttpStreamState st__h → i {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ . st finished
}

// 1 when the response declared (or framed) the transport as single-use.
@ hp_stream_conn_close HttpStreamState st__h → i {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ . st conn_close
}

// Take ownership of the fully-decoded body, leaving the stream with a
// fresh empty one. For the buffered/facade path that assembles its own
// response object after pumping to completion.
@ hp_stream_body_take HttpStreamState st__h → ( Vec u ) {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ ( mem_replace [( Vec u )] . st body ( vec_new [u] ) )
}

// The decoded body bytes not yet handed out — the stream's own buffer,
// lent: valid while the stream is, until the next pump or take.
@ hp_stream_body HttpStreamState st__h → ( Vec u ) {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ . st body
}

// Headers are parsed at open; this just reports the status (0 if the
// transport never produced one).
@ hp_stream_pump_headers HttpStreamState st__h → i {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ . st status
}

@ hp_stream_header_count HttpStreamState st__h → i {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ^ ( vec_len [String] . st hnames )
}

// Borrowed view into the stored header name — valid while the stream is.
@ hp_stream_header_name HttpStreamState st__h i idx → s {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ?? ( vec_get [String] . st hnames idx ) {
        T s → ^ ( string_data s )
        F _ → ^ ``
    }
}

@ hp_stream_header_value HttpStreamState st__h i idx → s {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ?? ( vec_get [String] . st hvalues idx ) {
        T s → ^ ( string_data s )
        F _ → ^ ``
    }
}

// Pull the next slice of decoded body bytes. Each call does at most the
// reads needed to surface some data, so SSE / chunked bodies stream live.
// None at end-of-stream (or on error — consult hp_stream_err_kind).
@ hp_stream_next_bytes HttpStreamState st__h → ?( Vec u ) {
    : *HttpStreamStateImpl st ( __HttpStreamState_ptr st__h )
    ~ & == ( vec_len [u] . st body ) 0 == . st finished 0 { ( __hp_pump st ) }
    : i bl ( vec_len [u] . st body )
    ? == bl 0 { ^ @ ?( Vec u ) { F # ( Vec u ) 0 } } {}
    ^ @ ?( Vec u ) { T ( mem_replace [( Vec u )] . st body ( vec_new [u] ) ) }
}

@ hp_stream_next_str HttpStreamState st__h → ?String {
    ?? ( hp_stream_next_bytes st__h ) {
        T v → {
            : String s ( bytes_to_str v )
            ^ @ ?String { T s }
        }
        F _ → ^ @ ?String { F # String 0 }
    }
}
