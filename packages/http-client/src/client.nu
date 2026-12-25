// http-client/client.nu — the ergonomic HttpClient facade over the
// stdlib client stack.
//
// The stdlib ships a complete client toolkit — pure-NURL TLS 1.3 (with
// X25519MLKEM768 hybrid key exchange and ML-DSA certificate chains), an
// HTTP/1.1 keep-alive client (http_pure.nu), a multiplexed HTTP/2 client
// (http2_client.nu), an RFC 6265 cookie jar (cookies.nu), and gzip /
// deflate (compress.nu). What every program re-invents is the glue that
// wires them into one thing: pick the protocol the server actually
// offers, pool the connection to reuse it, carry cookies, follow
// redirects, decode the body.
//
// `HttpClient` collapses that into one object:
//
//     : HttpClient c ( http_client_new )
//     ?? ( http_client_get c `https://example.org/` ) {
//         T r → { ( nurl_print_int . r status ) }
//         F e → { ( nurl_eprintln ( http_client_err_name e ) ) }
//     }
//
// Protocol selection is automatic and needs nothing configured: an
// https origin is dialled with ALPN "h2 http/1.1", and whichever the
// server picks is what the client speaks — HTTP/2 multiplexed over one
// connection, or HTTP/1.1 with keep-alive. A server that advertises
// HTTP/3 (`Alt-Svc: h3=":443"`) gets the next request over QUIC
// (`ext/http3_client.nu`), and a QUIC attempt that fails falls back to
// TCP for that origin (`http_client_set_h3`: 0 follow Alt-Svc — the
// default, 1 try QUIC first, 2 never). The negotiated protocol (1, 2 or
// 3) and whether the key exchange was post-quantum are readable after
// each request (`http_client_last_proto` / `http_client_last_pq`).
//
// Memory model: `http_client_new` returns an `HttpClient` handle. Every
// copy of it is the same client, and its last owner closes every pooled
// connection and releases the pool, the cookie jar and the rest — nothing
// to free (`http_client_free` is an optional early release). A returned
// `HttpResponse` is the caller's, dropped with its binding.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/url.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_pure.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_watch.nu`
$ `stdlib/ext/http2_client.nu`
$ `stdlib/ext/http3_client.nu`
$ `stdlib/ext/cookies.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/core/option.nu`
$ `stdlib/core/slice.nu`

// ── Errors ────────────────────────────────────────────────────────────
//
// One error type for the whole client — the h1 transport, the h2
// transport and TLS all fold into these.
: | HttpClientErr {
    HcConnect  // TCP / TLS connect failed
    HcTimeout  // a read or write passed the deadline
    HcTls  // TLS handshake or certificate verification failed
    HcDns  // hostname did not resolve
    HcInvalidUrl  // malformed URL or a scheme other than http/https
    HcProtocol  // the peer broke framing (bad h2/h1 response)
    HcTooManyRedirects  // the redirect chain passed max_redirects
    HcTooLarge  // the response body passed the size cap
    HcDecode  // a Content-Encoding body would not decompress
    HcOther
}

// Case-insensitive ASCII equality of a header name against a lowercase
// literal — the client's own copy so it needs nothing file-private from
// http_request.nu.
@ _hc_eq_ci s a s b → b {
    : ( Slice u ) a_v ( slice_of_str a )
    : i la ( nurl_str_len a )
    ? != la ( nurl_str_len b ) { ^ F } {}
    : ~ i k 0
    : ~ b ok T
    ~ & ok < k la {
        : ~ i ca ( slice_byte a_v k )
        : ~ i cb ( nurl_str_get b k )
        ? & >= ca 65 <= ca 90 { = ca + ca 32 } {}
        ? & >= cb 65 <= cb 90 { = cb + cb 32 } {}
        ? != ca cb { = ok F } {}
        = k + k 1
    }
    ^ ok
}

@ http_client_err_name HttpClientErr e → s {
    ^ ?? e {
        HcConnect → `HcConnect`
        HcTimeout → `HcTimeout`
        HcTls → `HcTls`
        HcDns → `HcDns`
        HcInvalidUrl → `HcInvalidUrl`
        HcProtocol → `HcProtocol`
        HcTooManyRedirects → `HcTooManyRedirects`
        HcTooLarge → `HcTooLarge`
        HcDecode → `HcDecode`
        HcOther → `HcOther`
    }
}

// ── Pooled origin ─────────────────────────────────────────────────────
//
// One live connection per (scheme, host, port). `proto` records what the
// origin negotiated: 0 nothing yet, 1 HTTP/1.1, 2 HTTP/2, 3 HTTP/3. For
// h2 the pooled connection is the multiplexed H2Client; for h1 it is one
// idle keep-alive HttpConn, present only while it is not lent to a
// request; for h3 it is the QUIC connection in an H3Client handle, beside
// whatever TCP connection the origin still holds. Each is an option: an
// absent connection is F, never a made-up handle.
: HcOriginImpl {
    String key  // "scheme://host:port"
    String host
    i port
    i is_https
    i proto
    ? H2Client h2
    ? HttpConn h1
    i pq  // 1 = the TLS key exchange for this origin was post-quantum
    ? H3Client h3
    i alt_h3_port  // the port an Alt-Svc named for h3 (0 none seen)
    i alt_h3_until  // ... valid until this wall-clock second
    i h3_failed  // 1 = a QUIC attempt failed here; TCP from now on
    i pq_tcp  // the TCP connection's post-quantum evidence, kept beside h3's
}

// An origin's record closes the connections it still holds when it goes
// (the pool is its only owner, so it goes with the client): h2 and h1 are
// sockets the record owns, the QUIC connection is told goodbye. The
// compiler then releases the fields (drop glue).
% Drop HcOriginImpl {
    @ drop HcOriginImpl o → v {
        ?? . o h2 { T c → { ( h2_client_disconnect c ) } F → {} }
        ?? . o h1 { T c → { ( hp_conn_close c ) } F → {} }
        ?? . o h3 { T c → { ( h3_client_close c ) } F → {} }
    }
}

// ── Client ────────────────────────────────────────────────────────────
: HttpClientImpl {
    CookieJar jar
    ( Vec HcOriginImpl ) origins  // one record per origin; a request checks its origin's out
    i verify  // verify TLS chains (1) or not (0)
    i follow  // follow redirects (1) or return the 3xx (0)
    i max_redirects
    i timeout_ms  // per read/write deadline; 0 = none
    i total_ms  // the whole request, redirects included; 0 = none
    i until  // …the one under way: monotonic ns; 0 = none
    i decompress  // request + decode gzip/deflate (1) or leave bodies raw (0)
    i body_max  // response body cap in bytes; 0 = unlimited
    String ua
    i h3_mode  // 0 follow Alt-Svc (default) · 1 try QUIC first · 2 never
    i resume  // offer cached TLS sessions (1, default) or always run the full handshake (0)
    // Evidence from the most recent request.
    i last_proto  // 1 h1, 2 h2, 3 h3, 0 none yet
    i last_pq  // 1 = post-quantum key exchange
    NetDialer dialer  // how a plaintext origin is reached (std/net); the kernel's by default
}

// An HttpClient is a handle on its state in a Locked (stdlib/std/thread.nu):
// every copy is the same client, on any thread, and the last owner
// releases it — the pool (each origin's record closes its connections),
// the cookie jar and the user agent. A request checks the state out for
// its length, so requests through one client run one at a time (they
// share its connections and its jar); a client per thread runs them in
// parallel.
: HttpClient { ( Locked HttpClientImpl ) l }

@ HttpClient_share HttpClient h → HttpClient { ^ @ HttpClient { ( Locked_share [HttpClientImpl] . h l ) } }

@ HttpClient_drop sink HttpClient h → v {}

@ http_client_new → HttpClient {
    ^ @ HttpClient { ( locked_new [HttpClientImpl] @ HttpClientImpl {
            ( cookie_jar_new ) ( vec_new [HcOriginImpl] ) 1 1 10 30000 0 0 1 0
            ( string_from `nurl-http-client/0.1` ) 0 0 0 1 ( net_dialer_kernel ) } ) }
}

// ── Configuration (chainable-by-mutation) ─────────────────────────────

// Skip TLS certificate / hostname verification. For pinned, self-signed
// or test servers only — an unverified connection authenticates nothing.
@ http_client_set_verify HttpClient c__h b on → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c verify ? on 1 0
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// Follow 3xx redirects (default) or hand the 3xx response back.
@ http_client_set_follow HttpClient c__h b on → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c follow ? on 1 0
    ( locked_restore [HttpClientImpl] . c__h l c )
}

@ http_client_set_max_redirects HttpClient c__h i n → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c max_redirects n
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// Reach plaintext origins through `d` (std/net NetDialer) instead of the
// kernel's TCP — say, a node of a simulated network (std/net_sim.nu's
// netsim_dialer), so the same client runs over it unchanged. Connections
// the client already holds stay as they are. https runs over the dialed
// connection too (TLS over std/net's transports), as HTTP/1.1; HTTP/3
// (UDP) is not tried through another dialer — never a quiet detour over
// the real network.
@ http_client_set_dialer HttpClient c__h NetDialer d → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c dialer ( NetDialer_share d )
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// Per read/write deadline in milliseconds (0 = none). A stalled server
// answers HcTimeout instead of hanging.
@ http_client_set_timeout HttpClient c__h i ms → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c timeout_ms ms
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// The longest a whole request may take, in milliseconds (0 = no limit, the
// default): the name lookup, the connection, the TLS handshake, every
// redirect, and the last byte of the body. A server that sends one byte now
// and then keeps every read within http_client_set_timeout; this ends it,
// with HcTimeout.
@ http_client_set_total_timeout HttpClient c__h i ms → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c total_ms ms
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// What a step of the request may still take, in ms: the total's rest or
// `ms`, whichever is less (0 = no limit), and never 0 for a rest that is up.
@ __hc_left HttpClientImpl c i ms → i {
    ? == . c until 0 { ^ ms } {}
    : i left / - . c until ( monotonic_ns ) 1000000
    : i some ? < left 1 1 left
    ^ ? & > ms 0 < ms some ms some
}

@ __hc_late HttpClientImpl c → b { ^ & != . c until 0 >= ( monotonic_ns ) . c until }

// Offer and decode gzip/deflate bodies (default) or leave the body as
// the wire carried it (the caller then owns Content-Encoding).
@ http_client_set_decompress HttpClient c__h b on → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c decompress ? on 1 0
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// Cap the (decoded) response body; a larger body answers HcTooLarge.
@ http_client_set_body_max HttpClient c__h i n → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c body_max n
    ( locked_restore [HttpClientImpl] . c__h l c )
}

@ http_client_set_user_agent HttpClient c__h s ua → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c ua ( string_from ua )
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// The protocol / key-exchange facts of the most recent request.
// HTTP/3: 0 (default) use QUIC once an origin's response has advertised
// it with `Alt-Svc: h3=...`; 1 try QUIC first on every https origin
// (falling back to TCP when the attempt fails); 2 never.
@ http_client_set_h3 HttpClient c__h i mode → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c h3_mode mode
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// Offer the cached TLS session on a new connection (default) or never:
// off, every connection runs the full handshake — certificate, signature
// and all — which is what a client that must not be linkable across
// connections wants, and what a benchmark of the full handshake needs.
@ http_client_set_resume HttpClient c__h b on → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c resume ? on 1 0
    ( locked_restore [HttpClientImpl] . c__h l c )
}

@ http_client_last_proto HttpClient c__h → i {
    : HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    : i r . c last_proto
    ( locked_restore [HttpClientImpl] . c__h l c )
    ^ r
}

@ http_client_last_pq HttpClient c__h → b {
    : HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    : b r != . c last_pq 0
    ( locked_restore [HttpClientImpl] . c__h l c )
    ^ r
}

// A copy of the cookie jar (to inspect); http_client_set_jar replaces it
// (to seed a session cookie).
@ http_client_jar HttpClient c__h → CookieJar {
    : HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    : CookieJar j ( mem_dup . c jar )
    ( locked_restore [HttpClientImpl] . c__h l c )
    ^ j
}

@ http_client_set_jar HttpClient c__h sink CookieJar jar → v {
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c jar jar
    ( locked_restore [HttpClientImpl] . c__h l c )
}

// ── Origin pool ───────────────────────────────────────────────────────

@ __hc_origin_key s scheme s host i port → String {
    : String k ( string_from scheme )
    ( string_push_str k `://` )
    ( string_push_str k host )
    ( string_push_str k `:` )
    ( string_push_int k port )
    ^ k
}

// The pool's index of the origin for `key`, or -1.
@ __hc_find_origin HttpClientImpl c s key → i {
    : i n ( vec_len [HcOriginImpl] . c origins )
    : ( Slice HcOriginImpl ) d ( slice_from_vec [HcOriginImpl] . c origins )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data . ( slice_at [HcOriginImpl] d k ) key ) key ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Check the origin record for scheme://host:port out of the pool (a new
// one, with no connection, when there is none yet); __hc_origin_put puts
// it back. The pool's order is nobody's business, so taking is a swap
// with the last record and a pop, and putting back a push.
@ __hc_origin_take inout HttpClientImpl c s scheme s host i port → HcOriginImpl {
    : String key ( __hc_origin_key scheme host port )
    : i ex ( __hc_find_origin c ( string_data key ) )
    ? >= ex 0 {
        : b _s ( vec_swap [HcOriginImpl] . c origins ex - ( vec_len [HcOriginImpl] . c origins ) 1 )
        ?? ( vec_pop [HcOriginImpl] . c origins ) { T o → { ^ o } F → {} }
    } {}
    ^ @ HcOriginImpl { key ( string_from host ) port ? != 0 ( nurl_str_eq scheme `https` ) 1 0 0
        @ ?H2Client { F } @ ?HttpConn { F } 0 @ ?H3Client { F } 0 0 0 0 }
}

@ __hc_origin_put inout HttpClientImpl c sink HcOriginImpl o → v {
    ( vec_push [HcOriginImpl] . c origins o )
}

// Close whatever connection an origin holds (called on error / teardown).
@ __hc_origin_drop_conn inout HcOriginImpl o → v {
    : ?H2Client h2 ( mem_replace [? H2Client] . o h2 @ ?H2Client { F } )
    ?? h2 { T c → { ( h2_client_disconnect c ) } F → {} }
    : ?HttpConn h1 ( mem_replace [? HttpConn] . o h1 @ ?HttpConn { F } )
    ?? h1 { T c → { ( hp_conn_close c ) } F → {} }
    ( __hc_origin_drop_h3 o )
    = . o proto 0
}

// The QUIC connection is done (failed, or the client is closing it): it is
// let go of now rather than with the record.
@ __hc_origin_drop_h3 inout HcOriginImpl o → v {
    : ?H3Client h3 ( mem_replace [? H3Client] . o h3 @ ?H3Client { F } )
    ?? h3 { T c → { ( h3_client_close c ) } F → {} }
}

// ── Establishing a connection for an origin ───────────────────────────

// TLS to host:port, the lookup and both handshakes within the request's time.
// HTTP/2's reader polls a socket, so a dialer other than the kernel's is
// offered HTTP/1.1 alone.
@ __hc_tls_dialed HttpClientImpl c s host i port ( Vec u ) sess → !TlsConn TlsErr {
    : s alpn ? ( net_dialer_is_kernel . c dialer ) `h2 http/1.1` `http/1.1`
    ?? ( net_dial . c dialer host port ( __hc_left c 0 ) ) {
        T conn → { ^ ( tls_attach_conn conn host alpn sess != . c verify 0 . c until ) }
        F _ → { ^ @ !TlsConn TlsErr { F # TlsErr TlsConnect } }
    }
}

// Ensure the origin has a usable connection, negotiating the protocol on
// first contact. Returns 0 on success, else an HttpClientErr-shaped code
// (mapped by __hc_conn_err). An https origin is dialled with ALPN
// "h2 http/1.1" and offered its cached TLS session; the negotiated ALPN
// decides h2 vs h1. Plaintext http is HTTP/1.1 only.
@ __hc_ensure_conn HttpClientImpl c inout HcOriginImpl o → i {
    ? | ( opt_is_some [H2Client] . o h2 ) ( opt_is_some [HttpConn] . o h1 ) { ^ 0 } {}
    ? != . o is_https 0 {
        : ( Vec u ) sess ? != . c resume 0 ( hp_session_lookup ( string_data . o host ) . o port ) ( vec_new [u] )
        : !TlsConn TlsErr tr ( __hc_tls_dialed c ( string_data . o host ) . o port sess )
        ( vec_free [u] sess )
        ?? tr {
            F e → { ^ ? ( __hc_late c ) 2 ?? e { TlsBadCert → 3 TlsConnect → 1 _ → 3 } }
            T tc → {
                = . o pq_tcp ? ( tls_is_post_quantum tc ) 1 0
                : b is_h2 ( tls_alpn_is tc `h2` )
                ? is_h2 {
                    : TcpConn conn ( tcp_conn_from_tls tc )
                    : !H2Client H2ClientErr hr ( h2_client_attach conn )
                    ?? hr {
                        F _ → { ^ 6 }  // the failed client closed the conn
                        T cl → {
                            = . o h2 @ ?H2Client { T cl }
                            = . o proto 2
                            ^ 0
                        }
                    }
                } {
                    : HttpConn hc ( hp_conn_from_tls tc ( string_data . o host ) . o port )
                    ( hp_conn_set_timeout hc . c timeout_ms )
                    = . o h1 @ ?HttpConn { T hc }
                    = . o proto 1
                    ^ 0
                }
            }
        }
    } {}
    // Plaintext HTTP/1.1, dialed through the client's dialer.
    ?? ( net_dial . c dialer ( string_data . o host ) . o port ( __hc_left c 0 ) ) {
        F _ → { ^ ? ( __hc_late c ) 2 1 }
        T tcp → {
            : HttpConn conn ( hp_conn_from_tcp tcp ( string_data . o host ) . o port )
            ( hp_conn_set_timeout conn . c timeout_ms )
            = . o h1 @ ?HttpConn { T conn }
            = . o proto 1
            ^ 0
        }
    }
}

@ __hc_conn_err i code → HttpClientErr {
    ? == code 1 { ^ # HttpClientErr HcConnect } {}
    ? == code 2 { ^ # HttpClientErr HcTimeout } {}
    ? == code 3 { ^ # HttpClientErr HcTls } {}
    ? == code 4 { ^ # HttpClientErr HcDns } {}
    ? == code 5 { ^ # HttpClientErr HcInvalidUrl } {}
    ? == code 6 { ^ # HttpClientErr HcProtocol } {}
    ? == code 7 { ^ # HttpClientErr HcTooLarge } {}
    ? == code 9 { ^ # HttpClientErr HcDecode } {}
    ^ # HttpClientErr HcOther
}

// ── Header assembly ───────────────────────────────────────────────────

// Build the request header blob for the h1 transport: the caller's
// headers, then a Cookie line (from the jar) and Accept-Encoding when
// decompression is on and the caller did not set them.
@ __hc_h1_headers HttpClientImpl c s host s path i is_https ( Vec Header ) user → String {
    : String blob ( string_new )
    : i n ( vec_len [Header] user )
    : ( Slice Header ) d ( slice_from_vec [Header] user )
    : ~ i k 0
    ~ < k n {
        : Header h ( slice_at [Header] d k )
        ( string_push_str blob ( string_data . h name ) )
        ( string_push_str blob `: ` )
        ( string_push_str blob ( string_data . h value ) )
        ( string_push_str blob `\r\n` )
        = k + k 1
    }
    ? ! ( __hc_user_has user `cookie` ) {
        : String ck ( cookie_jar_header . c jar host path ? != is_https 0 T F ( now_seconds ) )
        ? > ( string_len ck ) 0 {
            ( string_push_str blob `Cookie: ` )
            ( string_push_str blob ( string_data ck ) )
            ( string_push_str blob `\r\n` )
        } {}
        ( string_free ck )
    } {}
    ? & != . c decompress 0 ! ( __hc_user_has user `accept-encoding` ) {
        ( string_push_str blob `Accept-Encoding: gzip, deflate\r\n` )
    } {}
    ^ blob
}

@ __hc_user_has ( Vec Header ) user s lname → b {
    : i n ( vec_len [Header] user )
    : ( Slice Header ) d ( slice_from_vec [Header] user )
    : ~ i k 0
    : ~ b hit F
    ~ & ! hit < k n {
        : Header h ( slice_at [Header] d k )
        ? ( _hc_eq_ci ( string_data . h name ) lname ) { = hit T } {}
        = k + k 1
    }
    ^ hit
}

// ── One request over an origin (no redirects, no cookie storage) ──────
//
// Returns the unified HttpResponse or an HttpClientErr. `user` headers
// are BORROWED-consumed (freed here). `body` is BORROWED.
@ __hc_do inout HttpClientImpl c inout HcOriginImpl o s method s path ( Vec Header ) user ( Vec ( Slice u ) ) body → !HttpResponse HttpClientErr {
    // HTTP/3 first when the origin advertised it (or QUIC-first was asked
    // for), unless a QUIC attempt already failed here.
    ? & & & != . o is_https 0 != . c h3_mode 2 == . o h3_failed 0 ( net_dialer_is_kernel . c dialer ) {
        : b want | == . c h3_mode 1 & > . o alt_h3_port 0 > . o alt_h3_until ( now_seconds )
        ? & want ! ( opt_is_some [H3Client] . o h3 ) { ( __hc_h3_connect c o ) } {}
        ? & want ( opt_is_some [H3Client] . o h3 ) {
            = . c last_proto 3
            = . c last_pq . o pq
            : ~ i h3e 0
            ?? ( __hc_do_h3 c o method path user ( __hc_joined body ) ) {
                T r → { ( __hc_free_headers user ) ^ ( __hc_decode_response c r method ) }
                F e → { = h3e e }
            }
            ? == h3e 4 { ( __hc_free_headers user ) ^ @ !HttpResponse HttpClientErr { F # HttpClientErr HcTooLarge } } {}
            // the connection is gone, timed out, broke or refused the
            // request: TCP for this origin from now on
            ( __hc_origin_drop_h3 o )
            = . o h3_failed 1
        } {}
    } {}
    // A kept connection may have ended while it waited: it is looked at
    // before it is used. One that ends just then takes the request with it,
    // which goes once more, on a new connection, if doing it twice is doing
    // it once.
    : ~ b kept ?? . o h1 { T x → ( hp_conn_reusable x ) F → F }
    ? & ( opt_is_some [HttpConn] . o h1 ) ! kept { ( __hc_origin_drop_conn o ) } {}
    ~ T {
        : i ce ( __hc_ensure_conn c o )
        ? != ce 0 {
            ( __hc_free_headers user )
            ^ @ !HttpResponse HttpClientErr { F ( __hc_conn_err ce ) }
        } {}
        = . c last_proto . o proto
        = . c last_pq . o pq_tcp
        ? == . o proto 2 {
            ^ ( __hc_do_h2 c o method path user ( __hc_joined body ) )
        } {}
        : ~ b unanswered F
        : !HttpResponse HttpClientErr r ( __hc_do_h1 c o method path user body unanswered )
        ? ! & & kept unanswered ( __hc_idempotent method ) {
            ( __hc_free_headers user )
            ^ r
        } {}
        = kept F
    }
}

// Does asking twice do what asking once does (RFC 9110 §9.2.2)?
@ __hc_idempotent s method → b {
    ? | != 0 ( nurl_str_eq method `GET` ) != 0 ( nurl_str_eq method `HEAD` ) { ^ T } {}
    ? | != 0 ( nurl_str_eq method `PUT` ) != 0 ( nurl_str_eq method `DELETE` ) { ^ T } {}
    ^ | != 0 ( nurl_str_eq method `OPTIONS` ) != 0 ( nurl_str_eq method `TRACE` )
}

// ── HTTP/3 ────────────────────────────────────────────────────────────

// Dial QUIC to the origin (on the Alt-Svc port when one was named). A
// failed attempt marks the origin TCP-only.
@ __hc_h3_connect HttpClientImpl c inout HcOriginImpl o → v {
    : i port ? > . o alt_h3_port 0 . o alt_h3_port . o port
    : i tmo ( __hc_left c ? > . c timeout_ms 0 . c timeout_ms 10000 )
    : H3Client cl ( h3_client_connect ( string_data . o host ) port ( string_data . o host ) . c verify tmo )
    // a null handle: the name did not resolve or no socket was bound; a
    // handshake that did not complete is released with `cl`
    ? ! ( h3_client_ok cl ) { = . o h3_failed 1 ^ } {}
    ? ! ( h3_client_connected cl ) { = . o h3_failed 1 ^ } {}
    ? > . c body_max 0 { ( h3_client_set_body_max cl . c body_max ) } {}
    = . o pq ? ( h3_client_is_pq cl ) 1 0
    = . o h3 @ ?H3Client { T cl }
}

// One request over the origin's QUIC connection. `user` is borrowed —
// the caller still owns it, so a failure can retry over TCP with the
// same list. The error is the H3ClientErr code (see ext/http3_client.nu).
@ __hc_do_h3 HttpClientImpl c HcOriginImpl o s method s path ( Vec Header ) user ( Vec u ) body → !HttpResponse i {
    : ( Vec Header ) hs ( __hc_clone_headers user )
    ? ! ( __hc_hlist_has hs `cookie` ) {
        : String ck ( cookie_jar_header . c jar ( string_data . o host ) path T ( now_seconds ) )
        ? > ( string_len ck ) 0 { ( vec_push [Header] hs ( header_new `cookie` ( string_data ck ) ) ) } {}
        ( string_free ck )
    } {}
    ? & != . c decompress 0 ! ( __hc_hlist_has hs `accept-encoding` ) {
        ( vec_push [Header] hs ( header_new `accept-encoding` `gzip, deflate` ) )
    } {}
    ? ! ( __hc_hlist_has hs `user-agent` ) {
        ( vec_push [Header] hs ( header_new `user-agent` ( string_data . c ua ) ) )
    } {}
    : i tmo ( __hc_left c ? > . c timeout_ms 0 . c timeout_ms 60000 )
    : !HttpResponse i rr ?? . o h3 {
        T h3 → ( h3_client_request h3 method `https` ( string_data . o host ) path hs body tmo )
        F → @ !HttpResponse i { F 0 }
    }
    ( __hc_free_headers hs )
    ?? rr {
        F e → { ^ @ !HttpResponse i { F e } }
        T resp → { ^ @ !HttpResponse i { T resp } }
    }
}

// `Alt-Svc` (RFC 7838): remember an h3 alternative on the same host —
// `h3=":443"; ma=86400` — for the origin; `clear` forgets it. An
// alternative on another host is not followed (its certificate would
// have to be checked for THIS origin; the same host is the common case).
@ __hc_capture_alt_svc inout HcOriginImpl o HttpResponse r → v {
    : String v ( __hc_header_value . r headers `alt-svc` )
    : s av ( string_data v )
    : ( Slice u ) av_v ( slice_of_str av )
    : i n ( nurl_str_len av )
    ? == n 0 { ^ } {}
    ? ( _hc_eq_ci av `clear` ) { = . o alt_h3_port 0 ^ } {}
    : ~ i p 0
    : ~ i found_port 0
    : ~ i ma 86400
    : ~ i done 0
    ~ & == done 0 < p n {
        // one alternative: proto "=" quoted-authority *( ";" param )
        ~ & < p n | == ( slice_byte av_v p ) 32 == ( slice_byte av_v p ) 44 { = p + p 1 }
        : i ps p
        ~ & < p n != ( slice_byte av_v p ) 61 { = p + p 1 }
        : i pe p
        ? >= p n { = done 1 } {
            = p + p 1
            : b is_h3 & == - pe ps 2 & == ( slice_byte av_v ps ) 104 == ( slice_byte av_v + ps 1 ) 51
            // the authority, in quotes: [host]:port
            : ~ i port 0
            : ~ i same_host T
            ? & < p n == ( slice_byte av_v p ) 34 {
                = p + p 1
                ? & < p n != ( slice_byte av_v p ) 58 { = same_host F } {}
                ~ & < p n != ( slice_byte av_v p ) 58 { = p + p 1 }
                ? < p n { = p + p 1 } {}
                ~ & < p n & >= ( slice_byte av_v p ) 48 <= ( slice_byte av_v p ) 57 { = port + * port 10 - ( slice_byte av_v p ) 48 = p + p 1 }
                ~ & < p n != ( slice_byte av_v p ) 34 { = p + p 1 }
                ? < p n { = p + p 1 } {}
            } {}
            // parameters up to the next comma: ma=N is the one we read
            : ~ i this_ma 86400
            ~ & < p n != ( slice_byte av_v p ) 44 {
                ? & == ( slice_byte av_v p ) 109 & < + p 2 n & == ( slice_byte av_v + p 1 ) 97 == ( slice_byte av_v + p 2 ) 61 {
                    = p + p 3
                    : ~ i mv 0
                    ~ & < p n & >= ( slice_byte av_v p ) 48 <= ( slice_byte av_v p ) 57 { = mv + * mv 10 - ( slice_byte av_v p ) 48 = p + p 1 }
                    = this_ma mv
                } { = p + p 1 }
            }
            ? is_h3 { ? same_host { ? & > port 0 == found_port 0 { = found_port port = ma this_ma } {} } {} } {}
        }
    }
    ? > found_port 0 {
        = . o alt_h3_port found_port
        = . o alt_h3_until + ( now_seconds ) ma
    } {}
}

@ __hc_free_headers ( Vec Header ) user → v {
    ( vec_free [Header] user )
}

// HTTP/1.1 over the pooled keep-alive connection. `unanswered`: it failed
// before a byte of an answer came.
@ __hc_do_h1 HttpClientImpl c inout HcOriginImpl o s method s path ( Vec Header ) user ( Vec ( Slice u ) ) body inout b unanswered → !HttpResponse HttpClientErr {
    : String blob ( __hc_h1_headers c ( string_data . o host ) path . o is_https user )
    // Detach the pooled conn; hp_stream_release re-pools it if reusable.
    // The stream owns it from here (hp_stream_close closes it), so the
    // record's field is emptied: its drop must not see it again.
    : ?HttpConn held ( mem_replace [? HttpConn] . o h1 @ ?HttpConn { F } )
    : HttpConn conn ?? held { T x → x F → {
            ( string_free blob )
            ^ @ !HttpResponse HttpClientErr { F # HttpClientErr HcConnect }
        } }
    ( hp_conn_set_deadline conn . c until )
    : HttpStreamState st ( hp_stream_open_on_pieces conn method ( string_data . o host ) . o port . o is_https path body ( string_data blob ) ( string_data . c ua ) )
    ( string_free blob )
    ? > . c body_max 0 { ( hp_stream_set_body_max st . c body_max ) } {}
    ~ == ( hp_stream_finished st ) 0 { ( hp_stream_pump st ) }
    : i ek ( hp_stream_err_kind st )
    ? != ek 0 {
        = unanswered ( hp_stream_unanswered st )
        ( hp_stream_close st )
        = . o proto 0
        ^ @ !HttpResponse HttpClientErr { F ( __hc_stream_err ek ) }
    } {}
    : !HttpResponse HttpClientErr r ( __hc_response_from_stream c st method )
    // Re-pool the connection when the response left it reusable.
    ?? ( hp_stream_release st ) {
        T back → { = . o h1 @ ?HttpConn { T back } }
        F _ → { = . o proto 0 }
    }
    ^ r
}

@ __hc_stream_err i ek → HttpClientErr {
    ? == ek 1 { ^ # HttpClientErr HcConnect } {}
    ? == ek 2 { ^ # HttpClientErr HcTimeout } {}
    ? == ek 3 { ^ # HttpClientErr HcTls } {}
    ? == ek 7 { ^ # HttpClientErr HcTooLarge } {}
    ^ # HttpClientErr HcProtocol
}

// Assemble an HttpResponse (status, headers, body) from a finished h1
// stream, decoding the body if it is compressed and decompression is on.
@ __hc_response_from_stream HttpClientImpl c HttpStreamState st s method → !HttpResponse HttpClientErr {
    : HttpResponse r ( response_new ( hp_stream_status st ) )
    : i hc ( hp_stream_header_count st )
    : ~ i k 0
    ~ < k hc {
        ( response_add_header r ( hp_stream_header_name st k ) ( hp_stream_header_value st k ) )
        = k + k 1
    }
    ( vec_free [u] . r body )
    = . r body ( hp_stream_body_take st )
    ^ ( __hc_decode_response c r method )
}

// ── HTTP/2 over the pooled multiplexed connection ─────────────────────
@ __hc_do_h2 HttpClientImpl c inout HcOriginImpl o s method s path ( Vec Header ) user ( Vec u ) body → !HttpResponse HttpClientErr {
    // Pseudo-headers are added by h2_client_submit; we pass the regular
    // header list, adding Cookie / Accept-Encoding like the h1 path.
    : ( Vec Header ) hs ( vec_new [Header] )
    : i n ( vec_len [Header] user )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [Header] user k ) { T h → ( vec_push [Header] hs h ) F _ → {} }
        = k + k 1
    }
    ( vec_free [Header] user )
    ? ! ( __hc_hlist_has hs `cookie` ) {
        : String ck ( cookie_jar_header . c jar ( string_data . o host ) path ? != . o is_https 0 T F ( now_seconds ) )
        ? > ( string_len ck ) 0 { ( vec_push [Header] hs ( header_new `cookie` ( string_data ck ) ) ) } {}
        ( string_free ck )
    } {}
    ? & != . c decompress 0 ! ( __hc_hlist_has hs `accept-encoding` ) {
        ( vec_push [Header] hs ( header_new `accept-encoding` `gzip, deflate` ) )
    } {}
    ? ! ( __hc_hlist_has hs `user-agent` ) {
        ( vec_push [Header] hs ( header_new `user-agent` ( string_data . c ua ) ) )
    } {}
    : ( Vec u ) bcopy ( vec_new [u] )
    ( bytes_extend_bytes bcopy body )
    // a share of the connection: an error below drops the record's
    : H2Client h2 ?? . o h2 { T x → ( H2Client_share x ) F → {
            ( __hc_free_headers hs )
            ^ @ !HttpResponse HttpClientErr { F # HttpClientErr HcConnect }
        } }
    : s scheme ? != . o is_https 0 `https` `http`
    : !i H2ClientErr sr ( h2_client_submit h2 method scheme ( string_data . o host ) path hs bcopy )
    ( __hc_free_headers hs )
    ?? sr {
        F e → { ( __hc_origin_drop_conn o ) ^ @ !HttpResponse HttpClientErr { F ( __hc_h2_err c e ) } }
        T sid → {
            ? != . c until 0 { ?? ( h2_client_set_stream_deadline h2 sid . c until ) { T _ → {} F _ → {} } } {}
            : !v H2ClientErr rr ( h2_client_run_until_complete h2 )
            ?? rr {
                F e → { ( __hc_origin_drop_conn o ) ^ @ !HttpResponse HttpClientErr { F ( __hc_h2_err c e ) } }
                T _ → {
                    : !HttpResponse H2ClientErr tr ( h2_client_take_response h2 sid )
                    ?? tr {
                        F e → { ^ @ !HttpResponse HttpClientErr { F ( __hc_h2_err c e ) } }
                        T resp → { ^ ( __hc_decode_response c resp method ) }
                    }
                }
            }
        }
    }
}

@ __hc_h2_err HttpClientImpl c H2ClientErr e → HttpClientErr {
    ? ( __hc_late c ) { ^ # HttpClientErr HcTimeout } {}
    ^ ?? e {
        H2CConnect → # HttpClientErr HcConnect
        H2CTls → # HttpClientErr HcTls
        H2CAlpn → # HttpClientErr HcTls
        _ → # HttpClientErr HcProtocol
    }
}

@ __hc_hlist_has ( Vec Header ) hs s lname → b {
    : i n ( vec_len [Header] hs )
    : ( Slice Header ) d ( slice_from_vec [Header] hs )
    : ~ i k 0
    : ~ b hit F
    ~ & ! hit < k n {
        : Header h ( slice_at [Header] d k )
        ? ( _hc_eq_ci ( string_data . h name ) lname ) { = hit T } {}
        = k + k 1
    }
    ^ hit
}

// All transports share this owning response decoder. Malformed compressed
// content is a protocol error; compressed output beyond the configured cap
// is HcTooLarge. On failure the response is freed, never returned encoded.
@ __hc_decode_response HttpClientImpl c sink HttpResponse r s method → !HttpResponse HttpClientErr {
    ? & > . c body_max 0 > ( vec_len [u] . r body ) . c body_max {
        ( http_response_free r )
        ^ @ !HttpResponse HttpClientErr { F HcTooLarge }
    } {}
    // HEAD and no-content statuses carry representation metadata without
    // an encoded payload; an absent gzip member there is not corruption.
    ? | == . c decompress 0 | != 0 ( nurl_str_eq method `HEAD` )
    | == . r status 204 == . r status 304 {
        ^ @ !HttpResponse HttpClientErr { T r }
    } {}
    : String enc ( __hc_header_value . r headers `content-encoding` )
    : s ed ( string_data enc )
    ? | ( _hc_eq_ci ed `gzip` ) ( _hc_eq_ci ed `deflate` ) {
        : !( Vec u ) CompressErr dr ? ( _hc_eq_ci ed `gzip` )
        ( gzip_decompress_max . r body . c body_max )
        ( zlib_decompress_max . r body . c body_max )
        ?? dr {
            T out → {
                ( vec_free [u] . r body )
                = . r body out
                ( __hc_strip_encoding r )
                : String length ( string_new )
                ( string_push_int length ( vec_len [u] . r body ) )
                ( response_set_header r `Content-Length` ( string_data length ) )
            }
            F error → {
                ( string_free enc )
                ( http_response_free r )
                : HttpClientErr mapped ?? error {
                    CompressBufTooSmall → # HttpClientErr HcTooLarge
                    _ → # HttpClientErr HcProtocol
                }
                ^ @ !HttpResponse HttpClientErr { F mapped }
            }
        }
    } {}
    ^ @ !HttpResponse HttpClientErr { T r }
}

// Drop the Content-Encoding header once we have decoded the body, so the
// caller does not double-decode.
@ __hc_strip_encoding HttpResponse r → v {
    : i n ( vec_len [Header] . r headers )
    : ( Slice Header ) d ( slice_from_vec [Header] . r headers )
    : ~ i idx -1
    : ~ i k 0
    ~ & == idx -1 < k n {
        : Header h ( slice_at [Header] d k )
        ? ( _hc_eq_ci ( string_data . h name ) `content-encoding` ) { = idx k } {}
        = k + k 1
    }
    ? >= idx 0 {
        ?? ( vec_remove [Header] . r headers idx ) { T x → ( header_free x ) F _ → {} }
    } {}
}

@ __hc_header_value ( Vec Header ) hs s lname → String {
    : i n ( vec_len [Header] hs )
    : ( Slice Header ) d ( slice_from_vec [Header] hs )
    : ~ i k 0
    ~ < k n {
        : Header h ( slice_at [Header] d k )
        ? ( _hc_eq_ci ( string_data . h name ) lname ) { ^ ( string_from ( string_data . h value ) ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// ── Cookie capture ────────────────────────────────────────────────────

// Store every Set-Cookie of a response into the jar.
@ __hc_capture_cookies inout HttpClientImpl c HttpResponse r s host s path → v {
    : i n ( vec_len [Header] . r headers )
    : ( Slice Header ) d ( slice_from_vec [Header] . r headers )
    : ~ i k 0
    ~ < k n {
        : Header h ( slice_at [Header] d k )
        ? ( _hc_eq_ci ( string_data . h name ) `set-cookie` ) {
            : b _s ( cookie_jar_set . c jar ( string_data . h value ) host path ( now_seconds ) )
        } {}
        = k + k 1
    }
}

// ── The public request path (redirects + cookies) ─────────────────────

@ __hc_is_redirect i sc → b {
    ? | | == sc 301 == sc 302 == sc 303 { ^ T } {}
    ^ | == sc 307 == sc 308
}

// Send `method` to `url` with `body` and the caller's `headers`, following
// redirects and carrying cookies. `headers` is consumed (freed); `body` is
// borrowed.
@ http_client_request HttpClient c s method s url sink ( Vec Header ) headers ( Vec u ) body → !HttpResponse HttpClientErr {
    : ( Vec ( Slice u ) ) whole ( vec_new [( Slice u )] )
    ? > ( vec_len [u] body ) 0 { ( vec_push [( Slice u )] whole ( slice_from_vec [u] body ) ) } {}
    ^ ( http_client_request_pieces c method url headers whole )
}

// The same with a body that lies in several places, its pieces in order. Over
// HTTP/1.1 each is sent from where it is; over HTTP/2 and 3 they are put
// together first.
@ http_client_request_pieces HttpClient c__h s method s url sink ( Vec Header ) headers ( Vec ( Slice u ) ) body → !HttpResponse HttpClientErr {
    // (A line break in a value would begin a header of its own.)
    ~ h headers {
        ? && ( hp_header_name_ok ( string_data . h name ) ) ( hp_header_value_ok ( string_data . h value ) ) {} { ^ @ !HttpResponse HttpClientErr { F HcOther } }
    }
    // The client is checked out for the whole request (redirects included)
    // and back in before the result is returned.
    : ~ HttpClientImpl c ( locked_take [HttpClientImpl] . c__h l )
    = . c until ? > . c total_ms 0 + ( monotonic_ns ) * . c total_ms 1000000 0
    : ~ String cur_url ( string_from url )
    : ~ String cur_method ( string_from method )
    : ~ i redirects 0
    : ~ b bodyless F  // a redirect turned the request into a GET
    : ( Vec ( Slice u ) ) none ( vec_new [( Slice u )] )
    : ~ i result_kind 0  // 0 pending, 1 ok, 2 err
    : ~ i err_code 0
    : ~ HttpResponse out ( response_new 0 )
    : ~ b looping T

    ~ looping {
        : ?Url maybe ( url_parse ( string_data cur_url ) )
        ?? maybe {
            F _ → {
                = result_kind 2
                = err_code 5
                = looping F
            }
            T u → {
                : s scheme ( string_data . u scheme )
                ? & == 0 ( nurl_str_eq scheme `http` ) == 0 ( nurl_str_eq scheme `https` ) {
                    ( url_free u )
                    = result_kind 2
                    = err_code 5
                    = looping F
                } {
                    : i port ( url_port_or_default u )
                    : String tgt ( url_request_target u )
                    : ~ HcOriginImpl o ( __hc_origin_take c scheme ( string_data . u host ) port )
                    // Copy the header list per attempt (each __hc_do consumes it).
                    : ( Vec Header ) attempt ( __hc_clone_headers headers )
                    // (Each redirect is a request of its own.)
                    : HttpWatched watched ( http_sends ( string_data cur_method ) scheme ( string_data . u host ) port ( string_data tgt ) redirects )
                    ( __hc_along attempt watched )
                    : !HttpResponse HttpClientErr rr ( __hc_do c o ( string_data cur_method ) ( string_data tgt ) attempt ? bodyless none body )
                    ?? rr {
                        F e → {
                            ( http_failed watched ?? e { HcProtocol → 10 _ → ( __hc_err_code e ) } )
                            = result_kind 2
                            = err_code ( __hc_err_code e )
                            = looping F
                        }
                        T resp → {
                            ( http_came watched . resp status ? == . c last_proto 3 `3` ? == . c last_proto 2 `2` `1.1` )
                            ( __hc_capture_cookies c resp ( string_data . u host ) ( string_data tgt ) )
                            ? != . o is_https 0 { ( __hc_capture_alt_svc o resp ) } {}
                            : i sc . resp status
                            : String loc ( __hc_header_value . resp headers `location` )
                            : b redir & & != . c follow 0 ( __hc_is_redirect sc ) > ( string_len loc ) 0
                            : b can < redirects . c max_redirects
                            ? & redir can {
                                : ?String nu ( _hp_resolve_redirect u ( string_data loc ) )
                                ?? nu {
                                    F _ → { ( http_response_free out ) = result_kind 1 = out resp = looping F }
                                    T nus → {
                                        ( http_response_free resp )
                                        : b elsewhere ?? ( url_parse ( string_data nus ) ) { T v → ! ( _hp_same_origin u v ) F → T }
                                        ( string_free cur_url )
                                        = cur_url nus
                                        = redirects + redirects 1
                                        // 303, and 301/302 on a POST, become a bodyless GET.
                                        : b to_get | == sc 303 & | == sc 301 == sc 302 != 0 ( nurl_str_eq ( string_data cur_method ) `POST` )
                                        ? & to_get == 0 ( nurl_str_eq ( string_data cur_method ) `HEAD` ) {
                                            ( string_free cur_method )
                                            = cur_method ( string_from `GET` )
                                        } {}
                                        ? to_get { = bodyless T } {}
                                        ( vec_retain [Header] headers \ Header h → b { ^ ! ( _hp_redirect_drops ( string_data . h name ) elsewhere bodyless ) } )
                                    }
                                }
                            } {
                                ? & redir ! can {
                                    ( http_response_free resp )
                                    = result_kind 2
                                    = err_code 100  // too many redirects
                                } {
                                    ( http_response_free out )
                                    = result_kind 1
                                    = out resp
                                }
                                = looping F
                            }
                        }
                    }
                    ( __hc_origin_put c o )
                    ( string_free tgt )
                    ( url_free u )
                }
            }
        }
    }
    ( __hc_free_headers headers )
    ( string_free cur_url )
    ( string_free cur_method )
    ( locked_restore [HttpClientImpl] . c__h l c )
    ? == result_kind 1 {
        ^ @ !HttpResponse HttpClientErr { T out }
    } {
        ( http_response_free out )
        ^ @ !HttpResponse HttpClientErr { F ? == err_code 100 # HttpClientErr HcTooManyRedirects ( __hc_conn_err err_code ) }
    }
}

// The headers as whoever hears of the request wants them.
@ __hc_along ( Vec Header ) headers HttpWatched w → v {
    ? == 0 g_http_watch { ^ } {}
    : String lines ( string_new )
    ~ h headers {
        ( string_append lines . h name )
        ( string_push_str lines `: ` )
        ( string_append lines . h value )
        ( string_push_str lines `\r\n` )
    }
    : ( Vec String ) wanted ( string_split ( http_along w ( string_data lines ) ) `\r\n` )
    ? < ( vec_len [String] wanted ) 2 { ^ } {}
    ( vec_clear [Header] headers )
    ~ line wanted {
        ?? ( string_index_of line `: ` ) {
            T colon → {
                : String name ( string_substr line 0 colon )
                ( vec_push [Header] headers ( header_new ( string_data name ) ( string_data ( string_substr line + colon 2 - ( string_len line ) + colon 2 ) ) ) )
            }
            F → {}
        }
    }
}

@ __hc_err_code HttpClientErr e → i {
    ^ ?? e {
        HcConnect → 1
        HcTimeout → 2
        HcTls → 3
        HcDns → 4
        HcInvalidUrl → 5
        HcTooLarge → 7
        HcProtocol → 6
        HcTooManyRedirects → 100
        HcOther → 8
        HcDecode → 9
    }
}

@ __hc_joined ( Vec ( Slice u ) ) pieces → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ~ piece pieces { ( bytes_extend_slice out piece ) }
    ^ out
}

@ __hc_clone_headers ( Vec Header ) hs → ( Vec Header ) {
    : ( Vec Header ) out ( vec_new [Header] )
    : i n ( vec_len [Header] hs )
    : ( Slice Header ) d ( slice_from_vec [Header] hs )
    : ~ i k 0
    ~ < k n {
        : Header h ( slice_at [Header] d k )
        ( vec_push [Header] out ( header_new ( string_data . h name ) ( string_data . h value ) ) )
        = k + k 1
    }
    ^ out
}

// ── Convenience verbs ─────────────────────────────────────────────────

@ http_client_get HttpClient c s url → !HttpResponse HttpClientErr {
    ^ ( __hc_bodyless c `GET` url )
}

@ http_client_head HttpClient c s url → !HttpResponse HttpClientErr {
    ^ ( __hc_bodyless c `HEAD` url )
}

@ http_client_delete HttpClient c s url → !HttpResponse HttpClientErr {
    ^ ( __hc_bodyless c `DELETE` url )
}

// A verb with no request body (an empty one, lent to the request).
@ __hc_bodyless HttpClient c s method s url → !HttpResponse HttpClientErr {
    : ( Vec u ) empty ( vec_new [u] )
    ^ ( http_client_request c method url ( vec_new [Header] ) empty )
}

// POST/PUT/PATCH with a body and a Content-Type. `body` is borrowed.
@ http_client_post HttpClient c s url ( Vec u ) body s content_type → !HttpResponse HttpClientErr {
    ^ ( __hc_body_verb c `POST` url body content_type )
}

@ http_client_put HttpClient c s url ( Vec u ) body s content_type → !HttpResponse HttpClientErr {
    ^ ( __hc_body_verb c `PUT` url body content_type )
}

@ http_client_patch HttpClient c s url ( Vec u ) body s content_type → !HttpResponse HttpClientErr {
    ^ ( __hc_body_verb c `PATCH` url body content_type )
}

@ __hc_body_verb HttpClient c s method s url ( Vec u ) body s content_type → !HttpResponse HttpClientErr {
    : ( Vec Header ) hs ( vec_new [Header] )
    ? > ( nurl_str_len content_type ) 0 { ( vec_push [Header] hs ( header_new `content-type` content_type ) ) } {}
    ^ ( http_client_request c method url hs body )
}

// Post a string body (text / JSON).
@ http_client_post_str HttpClient c s url s body s content_type → !HttpResponse HttpClientErr {
    : ( Vec u ) b ( bytes_from_str body )
    ^ ( http_client_post c url b content_type )
}

// ── Response helpers (over the unified HttpResponse) ──────────────────

@ http_client_status HttpResponse r → i { ^ . r status }

// The response body as a borrowed String view (valid until free).
@ http_client_body_str HttpResponse r → String {
    ^ ( bytes_to_str . r body )
}

@ http_client_header HttpResponse r s name → String {
    ^ ( __hc_header_value . r headers name )
}

// ── Teardown ──────────────────────────────────────────────────────────

// Let go of `c` now rather than at the end of its owner's scope.
@ http_client_free sink HttpClient c → v {}
