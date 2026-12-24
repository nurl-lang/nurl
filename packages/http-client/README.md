# http-client

An HTTP client for NURL over the standard library's client stack: one
`HttpClient` that speaks HTTP/2, HTTP/1.1 or HTTP/3 as the server offers,
pools connections per origin, can resume TLS sessions, follows redirects,
keeps a cookie jar and decodes compressed bodies.

**Status:** stable. **Requires:** NURL 0.107.0 or later.

## Install

```toml
[dependencies]
http-client = "^0.3"
```

## Example

```nurl
$ `stdlib/core/io.nu`
$ `deps/http-client/src/http_client.nu`

@ main → i {
    : HttpClient c ( http_client_new )
    ?? ( http_client_get c `https://example.org/` ) {
        T r → { ( nurl_print_int ( http_client_status r ) ) }
        F e → { ( nurl_eprintln ( http_client_err_name e ) ) }
    }
    ^ 0
}
```

`examples/fetch.nu` is a small command-line fetcher on the same API.

## What one client gives you, with nothing configured

| Feature | How |
| --- | --- |
| **Automatic protocol** | an `https` origin is dialled with ALPN `h2 http/1.1`; whichever the server picks is what the client speaks — HTTP/2 multiplexed, or HTTP/1.1 with keep-alive. Plaintext `http` is HTTP/1.1. |
| **HTTP/3** | a response carrying `Alt-Svc: h3=":443"` moves the origin's next request onto QUIC (`stdlib/ext/http3_client.nu`, pure NURL: Retry, Version Negotiation, NEW_TOKEN, HANDSHAKE_DONE all honoured); `http_client_set_h3 c 1` tries QUIC first without waiting for Alt-Svc, `2` never uses it. A QUIC attempt that fails (no UDP path, a middlebox, a server that stopped) falls back to TCP for that origin and stays there. |
| **Post-quantum TLS** | the stdlib client offers X25519MLKEM768 first and verifies ML-DSA (44/65/87) certificate chains, so a post-quantum server is used as such automatically. `http_client_last_pq c` reports it. |
| **Connection pooling** | one live connection per `(scheme, host, port)` — the h2 connection is multiplexed, the h1 connection is kept alive and reused, the h3 connection carries every request as its own QUIC stream. |
| **TLS session resumption** | with `http_client_set_resume c T`, tickets cached per host are offered on the next connection, so a repeat visit skips the certificate and the signature. A new client has it off (see Limits). |
| **Redirects** | 3xx are followed (up to 10 by default); a 303, and a 301/302 on a POST, become a bodyless GET, exactly as browsers do. Relative `Location`s resolve per RFC 3986 §5.2. |
| **Cookies** | a built-in RFC 6265 jar stores `Set-Cookie` and sends `Cookie` on matching requests. |
| **Compression** | `Accept-Encoding: gzip, deflate` is offered and the body is decoded; the decoded size is capped by `http_client_set_body_max` (unlimited by default). |

## Configuration

Defaults: certificates verified, redirects followed (at most 10), a 30 s
timeout (per read and write on HTTP/1.1; for the whole response on HTTP/3,
which then retries the request over TCP), bodies decoded, no
body cap, user agent `nurl-http-client/0.1`, HTTP/3 after `Alt-Svc`, TLS
session resumption off, the kernel's dialer.

<!-- doctest-file-prelude
$ `deps/http-client/src/http_client.nu`
: HttpClient c ( http_client_new )
-->
```nurl
: HttpClient c ( http_client_new )
( http_client_set_verify c F )          // pinned / self-signed / test servers
( http_client_set_h3 c 1 )              // QUIC first (0: after Alt-Svc — default; 2: never)
( http_client_set_timeout c 5000 )      // ms; 0 = none on HTTP/1.1, 10 s handshake / 60 s response on HTTP/3
( http_client_set_total_timeout c 20000 ) // ms for the whole request, connecting and redirects included; 0 = none (default)
( http_client_set_follow c F )          // hand a 3xx back instead of following it
( http_client_set_max_redirects c 3 )
( http_client_set_decompress c F )       // leave bodies as the wire carried them
( http_client_set_body_max c 1048576 )   // cap the decoded body; larger → HcTooLarge
( http_client_set_user_agent c `myapp/1.0` )
( http_client_set_resume c T )           // offer cached TLS sessions (F: every connection is a full handshake)
( http_client_set_dialer c ( net_dialer_kernel ) )  // how plaintext origins are reached (std/net NetDialer)
```

`http_client_set_dialer` takes any `NetDialer`: the kernel's (the default)
or a node of a simulated network (`netsim_dialer net node`,
`stdlib/std/net_sim.nu`), which runs the same client over the simulated
wire. For `https` the handshake runs over the dialed connection and offers
HTTP/1.1 only; HTTP/3 is not tried through a dialer other than the
kernel's.

`http_client_jar c` returns a copy of the cookie jar; `http_client_set_jar
c jar` replaces it (to seed a session cookie).

## Verbs

<!-- doctest-prelude
: s url `https://example.org/`
: s method `GET`
: s content_type `text/plain`
: ( Vec u ) body ( vec_new [u] )
: ( Vec Header ) headers ( vec_new [Header] )
: ( Vec Header ) others ( vec_new [Header] )
: ( Vec ( Slice u ) ) pieces ( vec_new [( Slice u )] )
-->
```nurl
( http_client_get    c url )
( http_client_head   c url )
( http_client_delete c url )
( http_client_post   c url body content_type )   // body is a ( Vec u ), borrowed
( http_client_put    c url body content_type )
( http_client_patch  c url body content_type )
( http_client_post_str c url `{"a":1}` `application/json` )
( http_client_request c method url headers body ) // full control; headers consumed
( http_client_request_pieces c method url others pieces ) // …a body in several places
```

Every call returns `!HttpResponse HttpClientErr`: the standard library's
`HttpResponse` (the type the `http` server package builds), read with
`http_client_status`, `http_client_header` and `http_client_body_str`. The
errors are `HcConnect`, `HcTimeout`, `HcTls`, `HcDns`, `HcInvalidUrl`,
`HcProtocol`, `HcTooManyRedirects`, `HcTooLarge`, `HcDecode` and
`HcOther`; `http_client_err_name e` names one.

## Memory model

`http_client_new` returns an `HttpClient` handle. Every copy of it (a
struct field, a `Vec` element, a closure capture) is the same client, and
its last owner closes every pooled connection and releases the pool, the
cookie jar and the rest. `http_client_free` is an optional early release.
A request holds the client for its length, so requests through one client
run one at a time; a client per thread runs them in parallel.

## Connection facts

```nurl
( http_client_last_proto c )   // 1 HTTP/1.1, 2 HTTP/2, 3 HTTP/3, 0 none yet
( http_client_last_pq c )      // T when the last key exchange was post-quantum
```

## Limits

- One live connection per origin.
- HTTP/3 only over the kernel's dialer.
- The read/write deadline is not applied to HTTP/2 connections: an HTTP/2
  server that stops sending blocks the request.
- `http_client_new` starts with TLS session resumption off and
  `http_client_last_pq` reading T before the first request (the two
  defaults are swapped in the constructor).
- The package is the glue; TLS, HTTP/1.1, HTTP/2, HTTP/3 and the codecs
  are the standard library's (`stdlib/ext/http_pure.nu`,
  `stdlib/ext/http3_client.nu`, …).

## Tests

`./tests/client_test.sh` builds a server on the `http` package and drives
the facade against it over plaintext, TLS (HTTP/2 by ALPN) and QUIC
(HTTP/3 after Alt-Svc, and QUIC-first): protocol selection, connection
reuse, redirects and the redirect cap, cookies, gzip decoding, POST
bodies, post-quantum key exchange, and the fall-back to TCP when no UDP
listener answers. Requires `openssl` (to mint a test certificate) and
`curl` (readiness probe).
