# Changelog

All notable changes to `nproxy` are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.4.4] — 2026-12-30

Requires NURL 0.108.0.

### Changed

- An HTTP/3 loop has its UDP socket to itself, as NURL 0.108.0 asks.

### Fixed

- With several HTTP/3 loops on one address, a loop could be handed a datagram by
  one already running while it was still being set up: it then used a waker that
  was just being freed.

## [0.4.3] — 2026-12-30

Requires NURL 0.108.0.

### Changed

- The spans of a request are reached by `trace_async_ref`, as NURL 0.108.0 asks.

## [0.4.2] — 2026-12-29

Requires NURL 0.106.0.

### Performance

- **A POST, PUT or DELETE on a cached location no longer goes through the whole
  zone.** It took out the responses of its URL by looking at every entry of both
  tiers, with the zone locked: 15 million instructions with 16 000 responses
  stored, and more with more. The responses of a URL are chained now, which
  makes it 34 thousand, however many there are. So does a response whose Vary
  changed. A hit and a store cost what they did.

### Changed

- **`max_mem` counts the keys too**: the key each response in memory is stored
  under, which has the request's values of the fields that Vary names, and the
  URLs that either tier has responses for. The URLs on disk get half of
  `max_mem` at most, and the oldest responses leave the disk for that: with the
  default of 64 MB and 65 536 entries, only where URLs are longer than 448 bytes
  on average.

## [0.4.1] — 2026-12-25

Requires NURL 0.106.0 (std/net's `NetReset`).

### Fixed

- **A response that an upstream's reset cut short is not passed off as whole** (AGORA-1737). A body without a length ends with the upstream's connection. After a reset, too, an HTTP/1.1 client got the last chunk, an HTTP/2 client the end of the stream, and the cache an object. The client's connection or stream is now ended without them, and nothing is stored.

## [0.4.0] — 2026-12-24

Requires NURL 0.106.0 (`stdlib/std/metric.nu`, `stdlib/std/trace.nu`'s
spans), and the package `otel`.

### Added

- **Metrics for Prometheus** (AGORA-1589, for AGORA-1232): `[global] metrics`
  or a location with `metrics = true`. Requests by server, location, method,
  status and protocol with their duration, attempts at each upstream server,
  open connections.
- **Traces** (AGORA-1589, for AGORA-1232): `[telemetry]` sends a span for each
  request and one for each attempt at an upstream to an OpenTelemetry
  backend, and the upstream is told the trace. A client's own trace is linked
  to, or goes on with `trust_callers = true`.

### Fixed

- `nproxy --version` prints the package's version. It said 0.2.0.
- The task that renews certificates changed the ACME session through a second
  name of it, so a field that an order replaced was released twice when the
  task ended (AGORA-1772).

## [0.3.0] — 2026-12-15

### Changed

- **Break: a request goes to the server with the exact host name, then
  the longest wildcard** (AGORA-1228). Host routing took the first server
  in the file whose name matched, so `*.example.com` listed before
  `api.example.com` took its requests. It now takes the exact name first,
  then the longest `*.suffix` (a tie goes to the first), which is nginx's
  order and the one a TLS client's certificate is chosen by. Migration:
  only a configuration that relied on a wildcard listed first shadowing
  an exact name changes; move that exact name into the wildcard's server.

### Added

- **Several TLS sites on one address, chosen by SNI** (AGORA-1228).
  TLS servers sharing a `listen` address no longer need one
  certificate: each server's pair is shown to clients asking for one of
  its `server_name`s (exact, then the longest wildcard) over HTTP/1.1,
  HTTP/2 and HTTP/3; others get the address's first server's, or with
  `strict_sni = true` an `unrecognized_name` alert. HTTP/3 now also
  serves a server's ML-DSA twin, as TCP did.
- **Certificates renewed without a restart** (AGORA-1228). Changed
  certificate files are read again within a second, at once on SIGHUP.
  New connections get the new pair and those under way keep theirs. A
  pair that does not load is logged and the old one stays. `nproxy -t`
  loads every pair and refuses a key that is not its certificate's.
- **Certificates from an ACME CA** (AGORA-1228). `[acme]` names a CA
  (`directory`, `email`, `state`), and a server with `tls_acme = true`
  has its certificate issued for all of its names over http-01, renewed
  in the CA's ARI window or at two thirds of its life, and served without
  a restart. A self-signed one stands in until the first is issued, or
  while a pair does not load, which is then issued again. Each server
  keeps its own retry schedule.
  Tested against pebble in CI (`tests/acme_test.sh`).

- **A response cache** (AGORA-1231): `[[cache]]` zones in shared
  memory (LRU within `max_mem` and `max_entries`), named by a proxying
  location's `cache = "zone"`. The RFC 9111 decisions are
  stdlib/ext/http_cache.nu's. Storability is a shared cache's; freshness
  comes from s-maxage, max-age, Expires, or a heuristic capped at
  `heuristic_max_s`. A stale entry with a validator is revalidated and a
  `304` refreshes it. Within stale-while-revalidate the stale entry
  answers and a fiber revalidates it in the background. stale-if-error,
  max-stale, min-fresh, `no-cache` and `Pragma: no-cache` are honoured.
  A `purge = "zone"` location is the zone's purge endpoint (`PURGE` or
  `DELETE`, one URL or a `*` prefix).
  A zone's `path` adds a disk tier: a file per stored response (its body
  sent by sendfile), read back at start so the cache survives a
  restart, within `max_disk`. Byte ranges are answered from a stored
  `200` (ext/http_range.nu: one range, multipart, `416`, If-Range).
  Zone overrides: `ignore_cache_control` (freshness from `default_ttl_s`;
  `private`, `no-store` and Set-Cookie are still never stored) and
  `min_uses`. An RFC 9111 conformance suite
  (`tests/cache_conformance.sh`, 144 cases ported from cache-tests.fyi,
  deviations in `tests/CONFORMANCE.md`) runs in CI. Vary is
  supported, and HEAD and conditional requests are answered from a
  stored GET. Concurrent misses make one upstream request
  (`lock_timeout_ms`). An unsafe method invalidates the key. Answers
  carry `Cache-Status` (RFC 9211) and hits `Age`. Bodies are kept as they
  stream. A hit serves about 95–100 k req/s against 56–58 k for a small
  static file on the same box; a proxied request to a location without
  a cache takes no more work than before (BASELINE.md).
  `tests/cache_test.sh` checks it end to end.

- **WebSockets through the proxy** (AGORA-1229): an HTTP/1.1 upgrade
  (`Connection: upgrade` with an `Upgrade` field) goes on to the
  upstream, and its `101` joins the two connections into one tunnel
  (stdlib/ext/tunnel.nu) until a side closes or nothing moves for
  `[global] websocket_idle_timeout_ms` (default 3 600 000). Over HTTP/2
  (RFC 8441) and HTTP/3 (RFC 9220) an extended CONNECT is offered: it
  goes up as the HTTP/1.1 upgrade it stands for (with a
  `Sec-WebSocket-Key` of nproxy's own), and the upstream's `101` is the
  client's `200`, the stream's DATA the tunnel. A location's
  `websocket = false` passes no upgrade (an extended CONNECT there gets
  `501`); `Upgrade: h2c` is never passed on; a `101` nobody asked for is
  a `502`. An open tunnel does not hold up a stop. The access log line
  comes when the tunnel ends, with status `101` (`200` on a stream).

- **HTTP/3 on every core** (AGORA-1230): two QUIC loops per worker on
  each TLS address, each with a UDP socket of its own (SO_REUSEPORT), the
  connections steered by connection ID — a datagram that reaches another
  loop after the client's address changed is handed to its own.

### Performance

- **HTTP/3**: 25 µs CPU per fixed answer on one worker (was 42), and
  three workers serve 2.2× what one does (was 0.76×: one loop an address,
  the streams moved away from it). With the same client shape (64
  connections, one request at a time) HTTP/3 now costs what HTTP/2 does.
  `bench/h3load.nu` runs its connections on fibers, and the client's own
  2 ms wait per request is gone (stdlib).
- **HTTP/2**: 11 % less CPU per fixed answer, 14 % less per static file
  (HPACK's static table found by name, not walked).
- The access log's time field is made once a second on an HTTP/1.1
  connection, as the `Date` value is, not for every request: 2 % to 6 %
  fewer instructions per request (proxied, static file, fixed answer).

## [0.2.0] — 2026-12-11

Requires NURL 0.101.0 (`stdlib/ext/toml_env.nu`, `stdlib/ext/server_stream.nu`, `stdlib/ext/http2_mux.nu`, `http3_server_new_streams`, `stdlib/ext/http_range.nu`, `std/waker.nu` and the runtime's wakeable I/O park).

### Added

- **The environment.** `NPROXY_CONFIG`, `NPROXY_WORKERS` and
  `NPROXY_DRAIN_MS` stand for `-c`, `-w` and `--drain-ms`, and a flag
  given wins. The configuration file's `${NAME}` and `${NAME:-default}`
  are filled from the environment before it is parsed. An unset
  variable with no default is an error naming its line, and a value
  inside a quoted string is escaped, so it cannot add a key.
- **A unikernel build.** nproxy boots as a PVH image
  (`unikernel/build_unikernel.sh`) and serves HTTP/1.1, HTTP/2, HTTP/3,
  TLS and proxies over the guest's own network stack.
  `tests/unikernel_test.sh` boots it under QEMU and asks it all of
  these from the host.

- **HTTP/3 to clients**, over QUIC on every TLS address (the same port,
  UDP; `[global] http3`, default true), with `Alt-Svc: h3=":port"` on the
  TCP side. Streams run on fibers of their own through the same handlers
  (stdlib/ext/http3_server.nu streaming mode), the PQ hybrid group is
  first in the handshake, and a stop sends GOAWAY and drains. The access
  log says `HTTP/3.0`. `bench/h3load.nu` is a small HTTP/3 load
  generator, since oha does not speak HTTP/3 yet.

- **HTTP/2 to clients**: ALPN `h2` on TLS addresses and prior-knowledge
  h2c on plain ones, beside HTTP/1.1 (`[global] http2`, default true).
  Every stream runs on its own fiber (stdlib/ext/http2_mux.nu) through
  the same handlers as HTTP/1.1. Response heads become HEADERS without
  their connection-specific fields, and chunked upstream bodies are
  decoded into DATA. A body cut short is a RST_STREAM. Request bodies
  are flow controlled up to the upstream, and one without a
  content-length goes upstream chunked. `:authority` is the Host, and
  cookie fields are joined. The access log says `HTTP/2.0`. On a stop,
  GOAWAY goes out and the streams under way finish. h2spec: 145/146 on
  h2c (the invalid-preface test meets the HTTP/1.1 side of the port).

- **Byte ranges** (RFC 9110 §14) for static files: `206` by `sendfile`
  of the range, `multipart/byteranges` for several (each part by
  `sendfile`), `416` with `Content-Range: bytes */length`, `If-Range`
  by strong `ETag` (a date gets the whole file), and `Accept-Ranges:
  bytes` on every whole answer. Overlapping and nearby ranges are
  merged. The new `[global] max_ranges` (default 64; 0 turns ranges
  off) caps how many one `Range` field may ask for. The parsing and
  framing are the standard library's (`stdlib/ext/http_range.nu`).

### Performance

- Request heads are checked by bit-map character classes (tchar,
  reg-name bytes): a shift and a mask per byte instead of a chain of
  compares, about 2 % fewer user-space instructions per request. With
  the standard library's cached `posix_const`, a static file costs 13 %
  fewer.

## [0.1.0] — 2026-12-10

Requires NURL 0.100.0 (`sys_fd_limit_raise`, `monotonic_ms`, `pfile_stat`, `PFILE_READ_NOWAIT`, `tcp_set_read_deadline`, `tcp_read_into` giving back an empty buffer's memory while it waits and telling a TLS read's timeout from a failure, and the TLS server's handshake bounded by the socket's timeout).

### Added

- The first release: a post-quantum web server and reverse proxy.
  - TLS 1.3 with the X25519MLKEM768 hybrid key exchange, and an ML-DSA
    certificate beside a classical one, each client shown the one it
    verifies. One certificate per TLS address: choosing one by SNI is not
    in std/tls yet, and the configuration check refuses what would need it.
  - Reverse proxying to upstream groups: round robin or least
    connections, keep-alive pools checked before each use, passive health
    checks. A request is retried only if its method is idempotent and none
    of its body was streamed yet. Bodies stream in every framing, chunked
    ones decoded for HTTP/1.0 clients, read-to-close ones chunked for
    HTTP/1.1 clients. Hop-by-hop fields, including those named in
    `Connection:`, are dropped. `X-Forwarded-*` and `X-Real-IP` are added.
  - Static files by sendfile, with `ETag`, `Last-Modified`, `304`s and
    `412`s (`If-Match`, `If-Unmodified-Since`), index files, directory
    redirects and hidden dotfiles. Locations use `root` or `alias`; an
    alias serves only below a segment boundary of its path. A path with a
    backslash (`%5c`) is refused on every platform: Windows' file API
    takes it for a separator and resolves `..` across it.
  - Fixed answers and redirects, with a final status (200-599; a 1xx is
    refused by the configuration check). A 205 has no content and says
    `Content-Length: 0`.
  - `Expect: 100-continue` is recognised as a member of a list. A
    response in a transfer coding other than chunked is refused (502) only
    when it has a body: a HEAD's or a 304's may name one.
  - A connection idle for 100 ms gives back every request-sized buffer,
    the upstream head's field table and the access-log line included.
  - Strict HTTP/1.1 parsing that refuses the request-smuggling shapes.
    Pipelining is supported.
  - An access log (nginx's `combined` without the referer and
    user-agent, plus the time taken), and a graceful stop on SIGTERM or
    SIGINT.
  - Timeouts: `client_header_timeout_ms` bounds a request head (over TLS
    too, however its records are spread) and the TLS handshake as a whole, `client_idle_timeout_ms` the wait between
    requests. Deadlines are kept by the monotonic clock.
  - A configuration checked key by key: unknown keys and values of the
    wrong type are errors.
    An upstream's name is a host name (letters, digits, `-`, `.`, `_`,
    `~`), since it is the `Host` sent for a request that has none.
  - `--gen-cert NAME` writes a self-signed ECDSA + ML-DSA pair.
