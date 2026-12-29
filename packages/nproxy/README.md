# nproxy

A post-quantum web server and reverse proxy, written in pure NURL.

- **TLS 1.3 with post-quantum security on both halves.** The key exchange
  is the X25519MLKEM768 hybrid. The server can hold an ML-DSA certificate
  beside a classical one and shows each client the one it can verify. No
  OpenSSL: the handshake, ML-KEM, ML-DSA and the record layer are the
  standard library's.
- **Reverse proxy.** Upstream groups balance by round robin or least
  connections. Each server keeps a keep-alive pool. A failing server is
  rested for a while (passive health checks). A pooled connection is
  checked before use, and one the upstream closed, or one with bytes
  nobody asked for waiting on it, is not used. A request is sent again
  (on a fresh connection, or to the next server) only when it may be
  repeated: its method is idempotent (not POST, PATCH, CONNECT or an
  unknown one) and none of its body was streamed yet. Any other request
  that fails gets a `502`. Bodies stream both ways, in length-delimited,
  chunked or read-to-close framing, and are never gathered in memory. An
  HTTP/1.0 client gets a chunked body decoded, and an HTTP/1.1 client
  gets a read-to-close body in chunks, so a truncated one is never
  passed off as whole. Hop-by-hop fields are dropped, including those a
  `Connection:` field names, and `X-Forwarded-For`, `X-Real-IP` and
  `X-Forwarded-Proto` are added.
- **Static files.** Files go out by `sendfile` with `ETag`,
  `Last-Modified` and `304`s. A directory serves its index file, and a
  directory asked for without a trailing slash redirects to one. The
  redirect keeps the query. Dotfiles stay hidden (except under
  `/.well-known/`), and `..`, escaped or not, cannot climb out of the
  root. Symbolic links inside the root are followed, as nginx follows
  them by default: whoever controls the root controls where they lead.
  `If-None-Match` lists are compared weakly, tag by tag, and `If-Match`
  and `If-Unmodified-Since` answer `412` when they fail, in RFC 9110's
  order. An `alias` location whose path has no trailing slash serves only
  below a segment boundary: `/pub` reaches `/pub/a`, never `/pubfoo`, a
  sibling of the directory. The `ETag` is
  the modification time to the nanosecond and the length, so a file
  replaced with one of the same length gets a new tag when its stored
  modification time changes. A deploy that keeps timestamps (`cp -p`,
  `rsync -t`) and a length keeps the old tag too: give such assets
  versioned names. A FIFO or device
  under the root is refused without the open waiting on it.
- **Byte ranges** (RFC 9110 §14). A GET with one `Range` field gets a
  `206` of that range, sent by `sendfile` from its offset. Several
  ranges get a `multipart/byteranges` body whose parts each go by
  `sendfile` too, with a boundary drawn from the OS's random source. A
  set with no byte in the file gets a `416` with `Content-Range: bytes
  */length`. `If-Range` must name the file as it is by its strong
  `ETag`; otherwise, a date included, the whole file goes (whole-second
  dates cannot tell two versions written within one second apart). Overlapping or nearby ranges are merged, so a request
  cannot make an answer larger than the file plus its framing, and a
  field with more than `max_ranges` ranges (default 64) is ignored.
  Range requests pass through the proxy untouched, `206`s back.
- **Fixed answers.** A location can return a status with a body, or a
  redirect.
- **Virtual servers** are chosen by `Host` (letters compared without
  case): the server with the exact name, else the one with the longest
  `*.suffix` over it, the first in the file on a tie, as nginx orders
  them; or by an absolute-form target's authority.
  **Locations** are matched as exact paths first, then by the longest
  prefix.
- **Many certificates on one address (SNI).** Each TLS server on an
  address brings its own certificate (and ML-DSA twin), and a client is
  shown the one whose `server_name` matches the name it asks for:
  exact names first, then the longest `*.suffix`. The same choice is
  made over HTTP/1.1, HTTP/2 and HTTP/3. A name no server has gets the
  address's first server's certificate, or the handshake fails
  (`unrecognized_name`) with `strict_sni = true`. Session tickets are
  bound to the name they were issued for.
- **Certificates renewed without a restart.** Certificate files changed
  on disk (modification time, size or inode, so a symlink swap counts)
  are read again within a second, and at once on SIGHUP. New
  connections get the new certificate, and a handshake under way keeps
  the one it began with, so no connection is dropped. A pair that does
  not load (a key that is not the certificate's, a file half written) is
  logged and the old pair stays. `nproxy -t` loads every pair, so it
  also catches a key that does not match its certificate.
- **Certificates from an ACME CA (Let's Encrypt).** A server with
  `tls_acme = true` gets its certificate from the CA named in `[acme]`
  (RFC 8555): an account (its key made on first start and kept), an order
  for all of the server's names, each proved over http-01 (answered on
  the plain address before any location), and the certificate written to
  the state directory, its key owner-only. It is renewed in the CA's
  renewal window (ARI, RFC 9773) or two thirds into its life, and served
  from the next connection on, as any renewal. Until the first one
  arrives a self-signed certificate is shown, and the same holds for a
  pair left unloadable by a write the process did not live to finish,
  which is issued again. A failure is logged and tried again for that
  server after a minute, then less often, up to hourly. The account key
  (`account.pem`) is made only when there is none: one that cannot be
  read is reported, never replaced. Servers whose first names match share
  their files, so they must have the same `server_name`s.
- **Strict HTTP/1.1.** Request smuggling is refused at the parser:
  `Content-Length` together with `Transfer-Encoding`, differing
  `Content-Length`s, unknown codings, whitespace before a colon, line
  folding, bare CR and control bytes in a field. `Host` must be a host
  (a name, or an IPv6/IPvFuture literal) with a numeric port, a target
  holds no fragment, and chunk extensions and trailers follow their
  grammar.
- **Every core, as many connections as the host allows.** Each connection
  is a fiber on the M:N runtime, with one worker thread per core. At start
  the open-descriptor limit is raised to the hard limit
  (`sys_fd_limit_raise`). Heads are parsed in place in the connection's
  buffer, and a connection's buffers are reused from one request to the next.
- **Graceful stop.** On SIGTERM or SIGINT the listeners close. Requests
  under way finish, answered with `Connection: close`, within `--drain-ms`.
- **An access log**, buffered per worker and flushed every second. A line
  is nginx's `combined` format without the referer and user-agent
  fields, followed by the time taken in seconds. The target is escaped
  as nginx escapes it:

  ```
  203.0.113.7 - - [09/Dec/2026:14:03:12 +0000] "GET /a HTTP/1.1" 200 512 0.004
  ```
- **A strict configuration.** An unknown key, or a value of the wrong
  type, is an error that `nproxy -t` reports. A default is never quietly
  put in its place.

- **HTTP/2** (RFC 9113) to clients: by ALPN (`h2`) on TLS addresses
  and by prior knowledge (h2c) on plain ones, beside HTTP/1.1 on the
  same address (`[global] http2 = false` turns it off). The standard
  library's HTTP/2 layer does the protocol: framing, HPACK, flow
  control both ways and the flood limits. Every stream runs on a fiber
  of its own, so a stream waiting on a slow upstream holds no other
  stream back. A stream is served by the same routing, static, return
  and proxy code as an HTTP/1.1 request. A chunked upstream body is
  decoded into DATA, and a body cut short is a `RST_STREAM`, never an
  answer passed off as whole. Request bodies are flow controlled: the
  window goes back to the client only as the upstream takes the bytes.
  Upstreams stay HTTP/1.1 with their keep-alive pools. h2spec passes
  145 of its 146 tests. The one it fails sends an invalid preface,
  which a port that also speaks HTTP/1.1 answers as an HTTP/1.1
  request (`400`).

- **HTTP/3** (RFC 9114) over QUIC on every TLS address, on the same port
  over UDP (`[global] http3 = false` turns it off). The answers on the TCP
  side carry `Alt-Svc: h3=":port"`. The handshake is the standard
  library's QUIC TLS 1.3, with X25519MLKEM768 first. Request streams run as
  HTTP/2's do: a fiber each, through the same handlers, and bodies stream
  both ways under QUIC's flow control. A stop says GOAWAY on every
  connection and lets the streams under way finish. Each address has two
  QUIC loops per worker, each with a UDP socket of its own bound with
  SO_REUSEPORT: the kernel gives every client's datagrams to one of them,
  and the runtime runs a loop on whichever worker is free. A loop's
  connection IDs name it, so a datagram that reaches another loop — the
  client's address changed (a NAT rebinding), and its new address hashes
  to another socket — is handed to the owner, not dropped. Where a socket
  cannot share its port (the wasm host), the one loop it can bind serves
  the address. There is no eBPF steering program: the in-process
  hand-over is the path a datagram on the wrong socket takes.

- **WebSockets** (and any HTTP/1.1 upgrade) through the proxy. A request
  with `Connection: upgrade` and an `Upgrade` field keeps both on its way
  up, and the upstream's `101` joins the two connections into one
  tunnel (stdlib/ext/tunnel.nu), both ways at once, until either side
  closes or nothing moves for `websocket_idle_timeout_ms` (default an
  hour). Over HTTP/2 (RFC 8441) and HTTP/3 (RFC 9220) a client opens a
  WebSocket with an extended CONNECT: nproxy offers it in its SETTINGS,
  sends the upstream the HTTP/1.1 upgrade it stands for (with a
  `Sec-WebSocket-Key` of its own), answers the client's `200` when the
  upstream switches, and the stream's DATA is the tunnel. Each tunnel
  is one fiber doing all of its I/O, so a TLS connection is never read
  and written from two places at once. A side is read again only once
  its last bytes went out, so a slow reader holds its writer back and
  memory stays bounded. `websocket = false` on a location passes no
  upgrade (an extended CONNECT there gets a `501`), `Upgrade: h2c` is
  never passed on, and a `101` that nobody asked for is a `502`. An open
  tunnel does not hold up a stop. The access log line comes when the
  tunnel ends: status `101` (`200` on a stream), the bytes sent to the
  client and the tunnel's lifetime.

- **A response cache** (RFC 9111) per location, in shared memory: a
  `[[cache]]` zone (a byte budget and an entry count, LRU) that a
  location names with `cache = "zone"`. What may be stored, for how
  long, and when a stored response may answer follow RFC 9111 for a
  shared cache (stdlib/ext/http_cache.nu): `private`, `no-store`,
  `Set-Cookie` and `Vary: *` are never stored, Authorization only with
  `public`, `must-revalidate` or `s-maxage`; freshness from s-maxage,
  max-age, Expires, or a capped heuristic. A stale entry with a
  validator is revalidated (`If-None-Match` / `If-Modified-Since`), and
  a `304` refreshes it. Within stale-while-revalidate a stale entry
  answers at once and a fiber revalidates it in the background.
  stale-if-error, max-stale, min-fresh, `no-cache` and `Pragma: no-cache`
  are honoured.
  Responses vary by their `Vary` fields. HEAD and conditional requests
  are answered from a stored GET. Concurrent misses on one key make one
  upstream request; the others wait for it, up to `lock_timeout_ms`. A
  successful POST, PUT, DELETE or PATCH makes the key's entries stale.
  Every answer through a cached location carries `Cache-Status`
  (RFC 9211) and a hit carries `Age`. Bodies are kept as they stream to
  the client, never gathered first. A response over `max_object` is
  passed on, not kept. A location with `purge = "zone"` is that zone's
  purge endpoint: `PURGE` (or `DELETE`) of its prefix plus a path makes
  that URL's entries stale, and a trailing `*` does so for every URL it
  begins. The answer is `200 purged N` or `404`. Put it on an address
  only operators reach.

  With `path` set, a zone has a disk tier as well: every stored response
  is also a file there (named by its key's SHA-256, written whole or not
  at all), its body sent by sendfile. The files are read back at start,
  so the cache survives a restart, and `max_disk` bounds them (least
  recently used first). Purges and invalidations remove their files.

  A Range request a stored `200` can answer gets its bytes from it
  (`206`, multipart for several ranges, `416`, If-Range honoured); one
  with nothing stored goes to the upstream as it is, and is not stored.

## Use

```sh
nproxy --gen-cert example.com      # a self-signed ECDSA + ML-DSA pair, for trying it out
nproxy -t -c nproxy.toml           # check a configuration
nproxy -c nproxy.toml              # serve (-w N worker threads; default one per core)
```

```toml
[global]
access_log = "/var/log/nproxy/access.log"   # or "-" (stdout), "off"
client_idle_timeout_ms = 60000
client_header_timeout_ms = 30000
max_head_bytes = 16384
max_body_bytes = 0                           # 0 = no limit
max_ranges = 64                              # 0 turns range requests off
http2 = true                                 # h2 by ALPN on TLS, h2c on plain addresses
http3 = true                                 # HTTP/3 (UDP, same port) beside TLS addresses
metrics = "127.0.0.1:9113"                   # /metrics for Prometheus, on an address of its own

[telemetry]                                  # traces and metrics to an OpenTelemetry backend
service = "edge"                             # this proxy's name there
trust_callers = false                        # true: a client's trace goes on here

[[upstream]]
name = "app"
servers = ["127.0.0.1:8081", "127.0.0.1:8082"]
balance = "least_conn"                       # or "round_robin" (default)
keepalive = 64
connect_timeout_ms = 3000
read_timeout_ms = 60000
max_fails = 1
fail_timeout_ms = 10000

[[cache]]                                    # a response cache zone (RFC 9111)
name = "main"
max_mem = 67108864                           # bytes of responses held in memory, with their keys; the
                                             #   URLs of the disk tier count too, up to half of it
max_entries = 65536
max_object = 8388608                         # a larger response is passed on, not stored
heuristic_max_s = 86400                      # the longest heuristic freshness (Last-Modified)
lock_timeout_ms = 5000                       # how long a miss waits for another's fill of its key
path = "/var/cache/nproxy"                   # optional disk tier: survives a restart
max_disk = 1073741824                        # bytes of files in it
ignore_cache_control = false                 # true: freshness is default_ttl_s, not the response's
default_ttl_s = 600                          #   Cache-Control / Expires (private, no-store still refused)
min_uses = 1                                 # store a response once its key was asked this many times

[[server]]
listen = ["0.0.0.0:443"]
server_name = ["example.com", "*.example.com"]
tls_cert = "example.com.pem"                 # classical (ECDSA P-256 or RSA)
tls_key = "example.com.key"
tls_pq_cert = "example.com-mldsa.pem"        # optional ML-DSA certificate
tls_pq_key = "example.com-mldsa.key"
location = [
  { path = "/", proxy_pass = "app" },
  { path = "/api/", proxy_pass = "app", cache = "main" },
  { path = "/static/", alias = "/srv/www" },  # /static/a → /srv/www/a
  { path = "/img/", root = "/srv" },          # /img/a → /srv/img/a
  { exact = "/health", return = 200, body = "ok\n" },
  { exact = "/metrics", metrics = true },     # the same text as [global] metrics
  { path = "/old/", return = 301, location = "https://example.com/" },
]

[[server]]
listen = ["0.0.0.0:80"]
location = [ { path = "/", return = 308, location = "https://example.com/" } ]

[acme]                                       # certificates from a CA, for servers with tls_acme
directory = "https://acme-v02.api.letsencrypt.org/directory"
email = "ops@example.com"
state = "/var/lib/nproxy/acme"

[[server]]                                   # its certificate issued and renewed by [acme]
listen = ["0.0.0.0:443"]
server_name = ["blog.example.net", "www.blog.example.net"]
tls_acme = true                              # the CA proves each name on port 80 (http-01)
location = [ { path = "/", proxy_pass = "app" } ]

[[server]]                                   # another site on the same address: its own certificate (SNI)
listen = ["0.0.0.0:443"]
server_name = ["shop.example.org"]
tls_cert = "shop.example.org.pem"
tls_key = "shop.example.org.key"
location = [ { path = "/", proxy_pass = "app" } ]

[[server]]                                   # operators only: the purge endpoint has no authentication
listen = ["127.0.0.1:8081"]
location = [ { path = "/_purge/", purge = "main" } ]  # PURGE /_purge/api/x, PURGE /_purge/api/*
```

`src/config.nu` documents every key.

### The environment

Every option has a variable, and a flag given wins over it:

| variable | flag | default |
|---|---|---|
| `NPROXY_CONFIG` | `-c` | `nproxy.toml` |
| `NPROXY_WORKERS` | `-w` | one per core |
| `NPROXY_DRAIN_MS` | `--drain-ms` | `10000` |

Any value in the file may come from the environment: `${NAME}`, or
`${NAME:-default}` when it may be unset or empty. `$${` is a literal
`${`.

```toml
[[upstream]]
name = "app"
servers = ["${APP_HOST}:${APP_PORT:-8080}"]
keepalive = ${KEEPALIVE:-64}
```

A variable with no default that is not set is an error that names it
and its line (`line 3: ${APP_HOST} is not set`), and `nproxy -t`
reports it. Inside a quoted string the value is escaped, so it cannot
end the string or add a key. A literal string (`'…'`) has no escapes,
so a value holding a quote is refused there. Comments are not looked
at. The filling is `stdlib/ext/toml_env.nu`'s, for any TOML document.

### Traces and metrics

`[global] metrics` opens an address that answers `/metrics` in Prometheus'
text format or, for who asks, OpenMetrics:

- `http_server_request_duration_seconds`: how many requests and how long
  they took, by server name, location, method, status and protocol.
- `http_client_request_duration_seconds`: the same for each attempt at an
  upstream server, by its host and port, with the kind of error where there
  was no answer.
- `nproxy_connections`: connections with clients that are open.

Whoever reaches that address reads them: keep it off the open net.

`[telemetry]` sends these numbers, and a trace of every request, to an
OpenTelemetry backend (`packages/otel`). The standard `OTEL_*` variables say
where to and how: `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_TRACES_SAMPLER` and the
others. A request has a server span named after its location (`GET /api/`) and
a client span for each attempt at an upstream, and the upstream gets the
request with that span in its `traceparent`. By default a client is a
stranger: its trace is linked to, its `tracestate` and `baggage` stop here,
and it does not decide what is sampled. With `trust_callers = true` its trace
goes on.

A query, a body and the fields of a request but `User-Agent` are in neither.
A backend that is slow or gone holds no request up. Without `[telemetry]` the
trace fields of a request pass through as they came.

### As a unikernel

nproxy has no C dependency, so it also boots as a unikernel: a
bootable x86-64 PVH image (QEMU microvm, Firecracker, cloud-hypervisor,
Unikraft Cloud), about 3.6 MB, with the configuration, certificates and
files baked in — or the files served from a mounted volume (below).

```sh
cd packages/nproxy && nurlpkg install         # its dependencies, into ./deps
../../unikernel/build_unikernel.sh src/main.nu --fs ./root -o nproxy.elf
NURL_APPEND='NPROXY_CONFIG=/nproxy.toml UPSTREAM=10.0.2.2:8081' \
  ../../unikernel/run_qemu.sh nproxy.elf -t 0 -- -m 256 \
  -netdev user,id=n0,hostfwd=tcp::8080-:8080,hostfwd=tcp::8443-:8443,hostfwd=udp::8443-:8443 \
  -device virtio-net-device,netdev=n0
```

`./root` becomes the guest's read-only `/`: `/nproxy.toml`, the
certificate files and any static root. The kernel command line's
`key=value` pairs are the guest's environment, so `NPROXY_CONFIG` and
the file's `${NAME}` references come from there. The guest gets its
address by DHCP, and the access log (`"-"`) goes to the console. All
of HTTP/1.1, HTTP/2, HTTP/3, TLS and proxying work there, over the
unikernel's own TCP/UDP stack. `/metrics` and `[telemetry]` work too, the `OTEL_*` variables
on the command line. A guest has no signals, so it stops when
the hypervisor stops it, without the graceful drain. It has one vCPU
(`unikernel/README.md` states the limits).

The same image runs on Unikraft Cloud, deployed with `packages/ukcloud`
and no Docker image. The platform's edge terminates TLS on its public
ports, so the edge talks to nproxy's plain listener, and nproxy's own
post-quantum TLS serves the other instances over the private network:

```sh
UKC_TOKEN=… ukcloud deploy nproxy.elf web --port 443:8080 \
  --env NPROXY_CONFIG=/nproxy.toml --env UPSTREAM=app.internal:8081
```

Static files can live on a volume instead of in the image. Build the
image with `--disk` (it links the volume layer), attach the volume at
deployment, and point a `root` or `alias` under its mount point
(`ukcloud volume create www --size 64`, then `ukcloud volume import
www ./site` fills it):

```sh
../../unikernel/build_unikernel.sh src/main.nu --fs ./root --disk -o nproxy.elf
UKC_TOKEN=… ukcloud deploy nproxy.elf web --port 443:8080 \
  --env NPROXY_CONFIG=/nproxy.toml --env UPSTREAM=app.internal:8081 \
  --volume www:/www
```

`tests/unikraft_cloud_test.sh` is that deployment end to end (opt-in,
needs a token). It imports its site into a fresh volume, then covers
static files from the volume (a file, a directory index, a 304 on the
ETag, a byte range, Last-Modified from the import) and a proxied answer
through the edge, and a pqc guest that probes nproxy's TLS listener and sees
X25519MLKEM768.

## Performance

Measured against nginx 1.29 on one machine (Intel i7-5930K, 6 cores /
12 threads, Linux 7.0), over loopback with a 14-byte body. Each server
gets 3 worker threads pinned to the same 3 cores. The upstream (NURL's
own benchmark server) runs on 3 other cores and the load generator on
the remaining 6. nginx is the official Debian image (glibc, OpenSSL
3.5.5) in Docker with host networking, configured as below. The load
generator is `oha` for requests and `bench/handshakes.nu` for
post-quantum handshakes, since oha's TLS stack only negotiates X25519.

| requests / second (p99) | nproxy | nginx |
|---|---:|---:|
| HTTP, proxied, 50 connections | **87 600** (0.9 ms) | 66 600 (2.0 ms) |
| HTTP, proxied, 256 connections | **88 100** (3.6 ms) | 70 000 (7.2 ms) |
| HTTP, fixed answer, 256 connections | **155 100** (2.1 ms) | 130 600 (3.8 ms) |
| HTTPS, fixed answer, 256 connections | **131 400** (2.6 ms) | 75 000 (6.5 ms) |
| HTTPS, proxied, 256 connections | **77 100** (4.2 ms) | 47 300 (9.9 ms) |
| HTTP, cache hit, 50 connections | **106 100** (1.3 ms) | 67 700 (**1.1 ms**) |
| HTTP, cache hit, 256 connections | **105 700** (7.6 ms) | 67 900 (**4.3 ms**) |
| TLS handshakes, X25519 + ECDSA (oha) | **9 580** | 4 510 |
| TLS handshakes, X25519MLKEM768 + ECDSA | **7 290** | 4 110 |
| TLS handshakes, X25519MLKEM768 + ML-DSA-65 | 4 310 | — |

The cache rows store one 8-byte response (`max-age=60`) and ask for it
200 000 times: nproxy's `[[cache]]` zone against nginx's `proxy_cache`,
both warmed (`bench/cache_vs_nginx.sh`). nproxy answers more requests,
and nginx's tail latency is lower. `bench/cache_soak.sh` holds the
budgets under load: 120 s of requests, each for a new key (1.4 million
misses, fills and evictions), grew nproxy's RSS by 7 MB against an 8 MB
`max_mem`, and the disk tier stayed under its 16 MB `max_disk`.

Both servers ran at about 300 % CPU in the handshake rows. For
reference, the upstream alone serves about 146 000 requests a second
here.

| memory (RSS) | nproxy | nginx |
|---|---:|---:|
| at start | **2.4 MB** | 105 MB |
| 10 000 idle keep-alive connections | **58 MB** | 111 MB |
| 50 000 idle keep-alive connections | 265 MB | **132 MB** |

nginx's start-up figure is what `worker_connections 65536` allocates in
advance. Past that, nginx adds about 0.5 KB per idle connection and
nproxy about 5.3 KB: 4 KB is the connection fiber's stack, and the rest
is its state. So nproxy uses less memory up to about 19 000 connections
and nginx uses less beyond that. A connection quiet for 100 ms gives its
buffers back to the allocator, and its next request takes them again.

WebSocket tunnels, on the same machine (2 worker threads, upstream and
clients on loopback, `packages/nproxy/tests/support/ws_probe.nu`):

| WebSocket | through nproxy | direct |
|---|---:|---:|
| 100 MB each way, 64 KiB messages, 8 in flight | **0.48 s** | 0.48 s |
| … the same over TLS (`wss`) | 0.65 s | — |
| 10 000 idle tunnels: memory | 30 KB each | — |
| 10 000 idle tunnels: CPU | none (0.8 ms in 2 s) | — |
| 10 000 tunnels opened (5 clients) | 1.7 s | 1.1 s |
| 10 000 tunnels' clients gone: all closed | 0.7 s | — |

An idle tunnel's 30 KB is two connections' state (the client's and the
upstream's), the fiber that waits on the upstream's side, and the 16 KiB
read buffer the tunnel reserves as it opens — counted in the 30 KB only for
the pages that bytes have touched, as the measure is resident memory. An echo with one message in
flight pays the extra hop (2.1 s for 100 MB against 1.7 s direct).

<details><summary>the nginx configuration</summary>

```nginx
worker_processes 3;
worker_cpu_affinity 001000 010000 100000;
events { worker_connections 65536; use epoll; }
http {
  access_log off;
  upstream app { server 127.0.0.1:18080; keepalive 512; }
  server {
    listen 127.0.0.1:18095 reuseport;
    location / { proxy_pass http://app; proxy_http_version 1.1; proxy_set_header Connection ""; }
    location = /health { return 200 "Hello, World!\n"; }
  }
  server {
    listen 127.0.0.1:18496 ssl reuseport;
    ssl_certificate localhost.pem;
    ssl_certificate_key localhost.key;
    ssl_protocols TLSv1.3;
    ssl_ecdh_curve X25519MLKEM768:X25519;
    ssl_session_tickets off;
    ssl_session_cache off;
    location / { proxy_pass http://app; proxy_http_version 1.1; proxy_set_header Connection ""; }
    location = /health { return 200 "Hello, World!\n"; }
  }
}
```

nproxy used the equivalent `nproxy.toml` (`access_log = "off"`,
`keepalive = 512`).
</details>

## Tests

`tests/deps.sh` links the packages nproxy needs, from beside it, where
`nurlpkg install` would put them, and `tests/build.sh` builds a program with
them; the scripts do so themselves. They build with this checkout's compiler,
or with an installed toolchain's `nurl` that `$NURL` names.

```sh
./nurl.sh packages/nproxy/tests/head_test.nu /tmp/t && /tmp/t     # parser, chunked scanner
./nurl.sh packages/nproxy/tests/config_test.nu /tmp/t && /tmp/t   # configuration
packages/nproxy/tests/nproxy_test.sh                              # end to end (needs curl)
packages/nproxy/tests/cache_test.sh                               # the response cache, end to end
packages/nproxy/tests/cache_cost.sh                               # its index against a walk, and what a change to a URL costs (needs valgrind)
packages/nproxy/tests/cache_conformance.sh                        # the cache against RFC 9111 (tests/CONFORMANCE.md)
packages/nproxy/tests/telemetry_test.py                           # traces and metrics (needs tests/requirements.txt)
packages/nproxy/tests/unikernel_test.sh                           # the same program as a unikernel guest (needs qemu)
packages/nproxy/tests/unikraft_cloud_test.sh                      # …on Unikraft Cloud (needs UKC_TOKEN; opt-in)
```

The end-to-end test starts nproxy in front of `tests/support/upstream.nu` and
checks the routing, static files, proxying (headers, bodies, framings,
connection reuse, a dead upstream), the smuggling refusals, pipelining,
TLS (the hybrid group and the ML-DSA certificate, through
`tests/support/tls_probe.nu`), three hosts on one TLS address each shown
its own certificate over HTTP/1.1, HTTP/2 and HTTP/3, a certificate
renewed on disk under a live connection, the access log and the graceful
stop.

`tests/acme_test.sh` runs nproxy against pebble, Let's Encrypt's test CA
(`PEBBLE_DIR` names its binaries and test certificates): a certificate
issued over http-01 for two names, renewed when due by the same process,
and kept across a restart.

## Layout

| file | what |
|---|---|
| `src/head.nu` | the in-place HTTP/1.x head parser: the field table, the framing rules |
| `src/chunked.nu` | a resumable chunked-body scanner (finds where a body ends) |
| `src/config.nu` | the TOML configuration, resolved once into plain data |
| `src/upstream.nu` | upstream state shared by every worker: picks, pools, health |
| `src/ctx.nu` | the connection context, path normalisation, server and location choice |
| `src/proxy.nu` | proxying one request: the forwarded head, bodies, retries |
| `src/cache.nu` | the response cache's zones: entries, keys, coalescing, the byte budget |
| `src/proxy_cache.nu` | the cache in the proxy's exchange: lookup, revalidation, keeping a body |
| `src/static.nu` | static files |
| `src/log.nu` | the access log |
| `src/telemetry.nu` | what is told of a request: its spans and how long it took |
| `src/serve.nu` | listeners, the request loop, the stop |
| `src/main.nu` | the command |
