# Networking

NURL reaches the network through a socket layer in the C runtime
(`nurl_tcp_*` / `nurl_udp_*` / `nurl_dns_*`), with no framework and no
libcurl. TCP, UDP and DNS are dual-stack IPv4/IPv6, and their waits park a
fiber instead of blocking its worker (see [`ASYNC.md`](ASYNC.md)).

- **TCP server** — `tcp_listen` / `tcp_listen_tls` + `tcp_accept`, with a full
  HTTP server stack on top (`stdlib/ext/http_*`: HTTP/1.1 and HTTP/2 on
  every listener, routing, static files, middleware, multipart,
  WebSockets, TLS with ALPN; see
  [HTTPS / TLS](#https--tls), [HTTP/2](#http2) and [HTTP/3](#http3) below).
  `tcp_listen_with host port @ TcpListenOpts { backlog reuse_port }` sets
  the accept-queue length (default `tcp_listen_default_backlog`, 4096,
  clamped by the kernel to `somaxconn`) and `SO_REUSEPORT` (several
  listeners — or processes, e.g. an old and a new release during a
  restart — on one address, the kernel spreading connections across
  them; on Windows it is `SO_REUSEADDR`, which shares the port without
  spreading the connections). [`ASYNC.md` §3](ASYNC.md) describes
  `server_run_async` and stopping a server.
- **TCP client** — `tcp_connect` (plain) / `tcp_connect_tls` (TLS client
  handshake with SNI; the `verify` flag turns on peer-certificate chain +
  host-name verification against the system trust store — the primitive
  behind any outbound TLS application). `tcp_connect_timeout host port ms`
  bounds the whole connect — name lookup and TCP handshake — and reports
  `NetTimeout` once `ms` passes. `tcp_connect_tls_timeout host port sni
  verify alpn sess ms` is the TLS form: one deadline over the lookup, the
  TCP handshake and the TLS handshake, `NetTimeout` wherever it runs
  out; `tls_attach_full_until` is the same for a socket already open. Every address a name resolves to is tried in order until
  one connects. The system `getaddrinfo` resolves names, so `/etc/hosts`,
  nsswitch and `resolv.conf` apply; a numeric address never reaches it.
  On a fiber neither the lookup nor the handshake holds the worker
  ([`ASYNC.md` §3](ASYNC.md)); on a thread both block. A refused connect is
  `NetOther`. A failed TCP connect under `tcp_connect_tls*` reports its own
  error (`NetTimeout`, `NetOther`, …) rather than `NetTlsHandshake`.
- **UDP** (`stdlib/std/udp.nu`) — `udp_bind` (an empty host is the
  dual-stack wildcard), `udp_connect`, `udp_send_to` / `udp_recv_from`, connected-mode `udp_send` /
  `udp_recv`, broadcast and multicast (`udp_join_group` /
  `udp_leave_group` / `udp_set_multicast_ttl` / `udp_set_multicast_loop`). Sync + fiber-aware async on
  every send/recv. A `UdpSocket` is a shared handle that closes itself when
  its last owner goes, as a `TcpConn` does; `udp_close` stops it early, and
  every copy then sees it closed. Address-carrying variants for a datagram-per-packet
  transport: `udp_recv_into` / `udp_recv_into_deadline` receive into a
  caller-owned buffer and report the peer as a 24-byte `udp_addr_*`
  value (no allocation, no name lookup per datagram; the deadline form
  parks with a timeout inside a fiber and applies `SO_RCVTIMEO` on a
  thread), `udp_send_addr` sends to such an address, `udp_addr_resolve`
  builds one from host:port once per peer, `udp_setsockopt_int` sets the
  integer options `posix_const` names (`SO_REUSEPORT`, `UDP_SEGMENT`,
  `IP_TOS`, …) after the bind; `udp_bind_opts` (`UdpBindOpts reuse_port`)
  sets SO_REUSEPORT before it, so several sockets share a port and the
  kernel spreads their peers over them (Linux, the BSDs and the
  unikernel's stack; on Windows it is SO_REUSEADDR, and one of the
  sockets gets the datagrams; the wasm host takes no options), and
  `udp_send_batch` sends datagrams to many peers in calls of up to 64
  (sendmmsg on Linux; one `sendto` each elsewhere). The same encoding is produced by the in-process
  unikernel stack, so peers compare as bytes on every runtime.
- **Sockets by number** (`stdlib/std/hostio.nu`) — for a server that is to
  have a certificate (`nurl --certify`). A socket or a file is an `i` the
  runtime looks up in a table of its own, and every call takes numbers, texts
  and whole buffers: `host_udp_open` / `host_udp_recv` (up to 64 datagrams at
  once) / `host_udp_reply`, `host_tcp_open` / `host_accept` / `host_read` /
  `host_write`, `host_file_open`, `host_poll`, `host_close`, signals
  (`host_catch_signals`, `host_signal`), `host_run_as` and `host_random`. A
  number that names nothing open is an error. UDP can only answer: a reply
  goes to the senders of the last batch, and no call sends to an address or
  opens a connection, so a program with these calls alone cannot. The
  certificate assumes one row for each call it uses
  ([`docs/dev/CERTIFICATE.md`](dev/CERTIFICATE.md)). POSIX only: on Windows
  and WASI every opening call fails.
- **DNS** (`stdlib/std/dns.nu`) — system-resolver wrappers over
  `getaddrinfo` / `getnameinfo`. `dns_resolve host → !( Vec String ) NetErr`
  lists the addresses in the resolver's order; `dns_resolve_port host port`
  formats each entry as `"ip:port"` (IPv4) or `"[ip]:port"` (IPv6, RFC
  3986); `dns_reverse ip → ?String` is `None` when the address has no name.
  On a fiber these lookups, and the ones inside `udp_connect`,
  `udp_send_to` and `udp_addr_resolve`, run on the runtime's resolver
  threads with the fiber parked, as for `tcp_connect`.

TCP writes can share an absolute operation budget with
`tcp_set_write_deadline(conn, monotonic_ns)`. Zero clears it, and
`tcp_write_deadline` returns the current value so a caller can save and
restore an earlier bound. The deadline covers short writes, TLS records
and fiber waits; partial progress never extends it. The independent
read/idle timeout remains configured through `tcp_set_timeout`.

Reads get the same kind of bound with
`tcp_set_read_deadline(conn, monotonic_ms)` (milliseconds, from
`std/time.nu`'s `monotonic_ms`; zero clears it). A read waits at most
until then and fails with `NetTimeout` after it, however the peer spreads
its bytes: over TLS a record that arrives in pieces is bounded as a whole,
kTLS receive included. `tcp_read_into`, `tcp_read_chunk` and
`tcp_read_chunk_async` keep it, taking what is left of it again before
every wait. A deadline set before `tcp_starttls` or `tcp_starttls_server`
bounds the TLS reads after the upgrade too. The socket timeout still
bounds each wait when it is sooner. The deadline bounds reads only: a
read that does not wait (`tcp_try_read_into`) still takes what is there
after it has passed, and a write keeps the socket's own timeout.

`tcp_set_send_buffer(conn, bytes)` requests the underlying socket's send
buffer size on POSIX and Windows. It accepts 1 through 2147483647 bytes;
the kernel may adjust the request. Providers without native buffer tuning
return `NetOther`. The setting also applies to TLS connections.

For full duplex protocols, `tcp_prepare_write` returns owned wire bytes
without sending them. Keep these buffers in FIFO order and advance a byte
offset with `tcp_try_write_wire`; zero means would block. Encoding a TLS
record advances its sequence once, so retry the same buffer rather than
encoding it again. `tcp_try_read_into` appends available plaintext, returns
zero when more ciphertext is needed, and retains partial TLS records.
`tcp_wait_io` waits for read, write, or either direction, including buffered
TLS plaintext. After each try-read, append `tcp_prepare_control` output to
the same FIFO, even when no application bytes arrived: a TLS 1.3 KeyUpdate
request can require a response. Both peer directions rotate their receive
keys on KeyUpdate; the response uses the previous write keys before the
next generation and resets that direction's sequence. A terminal write
error requires closing the connection.
These APIs work on native sockets, the WASI socket provider, and the
freestanding socket layer.

## Simulated network — `stdlib/std/net_sim.nu`

A `TcpListener` or `TcpConn` need not be an operating-system socket.
`std/net` has a **transport seam**: a handle made over an object of a
type that implements the `NetTransport` trait sends every `tcp_*`
operation to that object, and everything written against the handles —
`HttpServer`, the `HttpApp` facade, a protocol client that takes a
`TcpConn` — runs over it unchanged. The simulated network is the
transport the standard library ships: a `NetSim` is a set of nodes, each
a whole sans-IO TCP/IP stack (`stdlib/net/`: Ethernet, ARP, IPv4, TCP and
the socket layer), whose frames travel between the nodes over the seeded
bus of `stdlib/dist/sim.nu` — with its drops, latency, jitter and
partitions. No socket is opened. An HTTP server
is served the same way: hand the listener to `http_app_serve`
(packages/http) or `server_new`, on a thread or a fiber of its own.

```nurl
$ `stdlib/std/net_sim.nu`

@ main → i {
    // 2 nodes, seed 7, no loss, 1 ms latency, no jitter
    : NetSim net ( netsim_new 2 7 0 1 0 )
    : TcpListener l ?? ( netsim_listen net 0 80 ) { T x → x F _ → { ^ 1 } }
    ?? ( netsim_connect net 1 `10.0.0.1` 80 2000 ) {
        T c → {
            ?? ( tcp_accept l ) {
                T s → {
                    : !v NetErr w ( tcp_write_str c `ping` )
                    : ( Vec u ) got ( vec_new [u] )
                    // "ping", over the simulated wire
                    : !i NetErr r ( tcp_read_into s got 64 )
                }
                F _ → {}
            }
        }
        F _ → {}
    }
    ( netsim_partition net 0 1 )  // every frame between the nodes is lost
    ( netsim_heal net 0 1 )  // TCP's own retransmission carries on
    ^ 0
}
```

Node `k` answers to `10.0.0.<k+1>`. `netsim_listen net node port`
(port 0 picks a free one) and `netsim_connect net node host port ms`
give the same results and the same `NetErr`s as the kernel's sockets:
a taken port is `NetAddrInUse`, a refused connect `NetClosed`, a deadline
`NetTimeout`, a peer's close `NetClosed` after everything it sent was
read, a reset `NetReset`. `http_app_serve app listener` (packages/http) serves a listener the
caller made, so a test serves the very app `main` builds.

Waiting is the runtime's: a fiber parks and a thread blocks, for as long
as the next thing that can change the answer — the bus's next delivery, a
node's next TCP timer, or the caller's deadline — and whoever waits moves
the network (delivers what is due, runs the timers that fired). The clock
is the runtime's monotonic clock, so on a hosted runtime a simulated
exchange runs in real time. On the simulation runtime
([SIMULATION.md](SIMULATION.md#seeds)) the same code runs on virtual time,
reproducibly by seed.

`std/net` does not import the simulator, so a program that makes no
simulated network does not pay for one. The constructors `tcp_conn_over` / `tcp_listener_over` are `raw`: a transport
must hold nothing that can reach a `TcpConn` or `TcpListener` (a
connection is stored into thread-shared handles such as the HTTP server's
drain table, and a cycle through it would never be freed), which the
standard library's transports keep and a program's own must vouch for in
`unsafe` code.

TLS runs over a simulated network as over the kernel's sockets. std/tls.nu
reads and writes its records through a `TlsTransport` when a connection
has no runtime socket, and std/net adapts its transports to it, so the
handshakes, the ciphers and the sessions are the same code.
`netsim_listen_tls net node port id alpn` is a TLS listener (identity
`id` from `tls_ident_pem`, in memory). Hand it to `http_app_serve` and an
HttpApp answers HTTPS on the simulated wire. `tcp_starttls` upgrades a
simulated connection in place, and `tcp_starttls_until` bounds the whole
handshake by a deadline (`NetTimeout` when it passes, which is how a
partition mid-handshake shows). `tls_accept_conn_ident` takes the server
side of one. Such a connection never hands its keys to the kernel
(kTLS), and `tls_socket` is 0 for it.

A node can also crash: `netsim_crash net node` takes every socket it has
at once, with no FIN, and the node is straight back up, empty, as a host
that rebooted. [SIMULATION.md](SIMULATION.md) puts the pieces together:
a web service and its database under a partition and a crash-restart,
checked by invariants.

### Clients: a dialer chosen at construction

A server is handed its listener; a client dials by itself, so it takes a
**`NetDialer`** (`std/net`) when it is made: how it reaches a server. The
kernel's (`net_dialer_kernel`, the default — `tcp_connect_timeout`,
allocating nothing) or a node of a simulated network (`netsim_dialer net
node`). The client code is the same either way:

```nurl
$ `stdlib/std/net_sim.nu`
$ `packages/http-client/src/http_client.nu`
$ `packages/psql/src/pg.nu`

@ main → i {
    : NetSim net ( netsim_new 3 11 0 1 0 )
    // … an HttpApp served on node 1 (http_app_serve), a PostgreSQL on node 2 …
    : HttpClient hc ( http_client_new )
    ( http_client_set_dialer hc ( netsim_dialer net 0 ) )
    : !HttpResponse HttpClientErr r ( http_client_get hc `http://10.0.0.2/hello/sim` )
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( string_from `10.0.0.3` )
    = . cfg dialer ( netsim_dialer net 0 )
    : !PgConn PgError pc ( pg_connect cfg )
    ^ 0
}
```

`http_client_set_dialer` (packages/http-client), a `PgConfig`'s `dialer` field
(packages/psql) and `redis_connect_with`
(packages/redis) take one; `net_dial d host port timeout_ms` is the call
underneath. TLS runs over a dialed connection too: an
`https` request through http-client goes over what the dialer connected
(HTTP/1.1 there; HTTP/3 is not tried, because it would leave the dialer's
network), and psql's SSLRequest and upgrade run
over it as over a socket. `tls_attach_conn conn name alpn sess verify
deadline` is the client handshake over any connection, returning its
`TlsConn`; `tcp_starttls_server conn id alpn` is the server's side of an
in-place upgrade.
`net_dialer_over` makes a dialer of any `% NetDialer` implementation; like
`tcp_conn_over` it is `raw`.
`compiler/tests/net_sim_clients.nu` runs http-client and psql (against a
minimal PostgreSQL server) over a `NetSim`.

## MQTT 5.0 client — `stdlib/ext/mqtt.nu`

An MQTT 5.0 client on the TCP/TLS layer. `mqtt_connect` and
`mqtt_connect_cfg` connect over **TLS** (brokers listen on 8883 for it), and
the `MqttConfig.tls_verify` field (default **on**) controls certificate
verification. `mqtt_connect_ws` and `mqtt_connect_ws_cfg` connect over a
WebSocket instead: `wss://`, always verified, or plaintext `ws://`.

```nurl
$ `stdlib/ext/mqtt.nu`

@ main → i {
    : !MqttClient MqttErr r ( mqtt_connect
        `broker.example.com` 8883 `client-id` `user` `pass` )
    ?? r {
        T cl → {
            : !v MqttErr s ( mqtt_subscribe cl `sensors/#` )
            ?? s { T → {} F e → {} }
            : !v MqttErr p ( mqtt_publish1 cl `sensors/temp` `21.4` )
            ?? p { T → {} F e → {} }
            ( mqtt_disconnect cl )
            ^ 0
        }
        F e → { ( nurl_eprint ( mqtt_err_name e ) ) ^ 1 }
    }
}
```

What it covers:

- MQTT 5.0 CONNECT via a configurable `MqttConfig` — Last Will, session
  expiry, clean-start, keep-alive (default 60 s) and `tls_verify` (turn it
  off only for a self-signed broker on a trusted network).
- PUBLISH at **QoS 0 / 1 / 2** (full PUBREC/PUBREL/PUBCOMP exchange), the
  `retain` flag, and MQTT 5 user properties.
- SUBSCRIBE / UNSUBSCRIBE at a chosen max QoS, including multi-topic
  `mqtt_subscribe_many` (one packet, N filters); `mqtt_receive` returns
  inbound messages and auto-acknowledges QoS 1/2. **Inbound QoS 2 is
  exactly-once** — a DUP retransmit is acknowledged but delivered once.
- A **framed packet reader** — a packet split across TCP segments, or several
  packets in one segment, is reassembled correctly.
- Keep-alive (`mqtt_ping` / deadline-aware `mqtt_keepalive_tick`), a rotating
  packet-id allocator, `mqtt_reconnect`, and `mqtt_listen` — a background
  reader thread that feeds inbound messages through a channel while the
  application does other work.
- Typed errors (`MqttErr`): transport faults are distinct from broker
  rejections (`MqttBadAuth`, `MqttNotAuthorized`, …).

Calls are synchronous: one publish is in flight at a time.

## HTTPS / TLS

| Capability | Notes |
|---|---|
| **TLS server-side** — `tcp_listen_tls host port cert_path key_path → !TcpListener NetErr` | An `HttpServer` takes this listener in place of `tcp_listen`'s. |
| **TLS client-side** — `tcp_connect_tls host port server_name verify` | Client handshake with SNI; `verify` enables peer-certificate chain + host-name verification against the system trust store — or against `$SSL_CERT_FILE` when that is set, which **replaces** the system bundle (OpenSSL semantics) and fails closed if unreadable. |
| **A client's own terms** — `tcp_starttls_with conn server_name how deadline_ns`, `how` a `TlsClient` (`tls_client_new`) | `. how roots @ ?TlsRoots { T \ ( tls_roots_pem pem ) }` trusts a private CA, or one server's own certificate, in place of the system's store; `. how check` is `TlsCheckName` (the default), `TlsCheckChain` (any name the roots vouch for) or `TlsCheckNone`; `tls_client_show how id` gives a certificate and key (`tls_ident_pem`: EC P-256, RSA, ML-DSA) for a server that asks for one, in TLS 1.3 and 1.2, and only after the server has passed the check; `. how alpn` the protocols to offer. On a connection just made it is TLS from the first byte; one that is TLS already is refused (`NetTlsHandshake`), as nobody checked it on these terms. `tcp_tls_peer_cert conn` is the server's certificate, for channel binding. |
| Protocol versions — TLS 1.3; the client alone falls back to TLS 1.2 | The server is TLS 1.3 only. The client's 1.2 path offers only ECDHE + AEAD suites and aborts on the RFC 8446 §4.1.3 downgrade sentinel. TLS 1.0 / 1.1 / SSL 3.0 are not implemented. |
| **SNI** (RFC 6066 §3) — `tcp_listen_tls_sites host port backlog sites alpn`, `tcp_tls_add_sni listener hostname cert key` | A listener serves a `TlsSites` (std/tls_server.nu): certificate sets, each a classical identity and an optional ML-DSA twin, and the host names that pick them, exact names first, then the longest `*.suffix` wildcard (any depth). A name that matches nothing, or no SNI, gets set 0; with `strict` on, the handshake fails with `unrecognized_name` (112). `tcp_tls_add_sni` adds a name and its pair to a running listener. Session tickets are bound to the name they were issued under. QUIC takes the same sites: `quic_creds_sites`. |
| **ALPN** (RFC 7301) — `tcp_listen_tls_with_alpn host port backlog cert key "h2 http/1.1"`; `tcp_alpn_protocol conn` | Server-side selection in the pure TLS 1.3 server: the first protocol in the listener's order that the client also offered, announced in EncryptedExtensions; a client offering ALPN with nothing in common is refused with a fatal `no_application_protocol` alert; no ALPN from the client negotiates nothing (`""`). Required by HTTP/2-over-TLS (RFC 9113 §3.3). |
| **Mutual TLS (mTLS)** — `tcp_tls_require_client_cert listener ca_bundle strict?`; `tcp_peer_cert_subject conn` | The client's side is above. The server never asks for a client certificate: `tcp_tls_require_client_cert` always returns `NetOther`, so no caller believes mTLS is enforced, and `tcp_peer_cert_subject` returns an empty String. |
| **Live cert reload** — `tcp_listener_set_sites listener sites`, `tcp_tls_reload listener hostname cert key`, `quic_creds_set_sites creds sites` | Replaces what a running listener serves: new connections get the new certificates, and a handshake under way keeps the sites it began with (each holds a count on them). `tcp_tls_reload` swaps one name's pair (`""`: the default set, keeping its ML-DSA twin). A pair whose key is not its certificate's is refused when it is loaded (`NetTlsKeyLoad`), so a renewal caught half written leaves the old pair serving. |
| **Certificates from an ACME CA** (RFC 8555) — `acme_new dir key opt`, `acme_account a contact`, `acme_issue a names key publish unpublish replaces`, `acme_renewal_at a pem now` (stdlib/ext/acme.nu) | A client of Let's Encrypt and any RFC 8555 CA: the account (ES256 JWS, `jwk` then `kid`), an order for every name, each proved over http-01 (the server publishes the key authorization through the two closures), finalize with a P-256 CSR, and the PEM chain. Renewal follows the CA's suggested window (ARI, RFC 9773), else two thirds of the life; a renewal order names the certificate it replaces. nproxy runs it for `tls_acme = true` servers. |

### Pure-NURL TLS (no OpenSSL)

TLS is a **pure-NURL TLS 1.3 client and server** in the standard library
([`std/tls.nu`](../stdlib/std/tls.nu) / `std/tls_server.nu`; full design in
[`docs/CRYPTO.md`](CRYPTO.md)), with no `libssl` or OpenSSL: a program that
uses it links `libc` only. It negotiates ChaCha20-Poly1305 / AES-128-GCM.
`tcp_starttls` upgrades an
already-connected `TcpConn` in safe code and verifies it the same way, which is
what STARTTLS-style protocols need (`tls_accept_conn` accepts on a `TcpConn`;
the low-level raw-descriptor `tls_attach*` and `tls_accept*` helpers are `raw`
for `unsafe` callers).

**Post-quantum.** Key exchange prefers X25519MLKEM768 (hybrid ML-KEM-768)
on both the client and the server, falling back to X25519 / P-256 for a
peer without it; `tcp_is_post_quantum conn` says which. Authentication can
be post-quantum too: the server accepts an ML-DSA (FIPS 204) leaf, either
alone (`tcp_listen_tls` with an ML-DSA PKCS#8 key — the key form is
auto-detected) or **beside** a classical leaf with `tcp_listen_tls_dual host
port backlog cert key pq_cert pq_key alpn`, in which case every ClientHello
is shown the leaf its `signature_algorithms` can verify (RFC 8446
§4.4.2.2) — ML-DSA to the clients that list it, ECDSA / RSA to the rest.
The selection is made on the handshake state the QUIC server shares, so
HTTP/3 gets it as well. `tcp_tls_sig_scheme conn` reports the scheme a
connection was signed with. The client offers `mldsa44/65/87` first and
verifies ML-DSA chains (`std/tls_verify.nu`).

**The record layer** seals and opens each record where it lies: outgoing
records are built in a per-connection buffer and sealed in place,
incoming ones are opened inside the receive buffer and their plaintext
copied once — straight into the caller's buffer with `tcp_read_into` /
`tls_read_into` / `tls_server_read_into`. The AES-GCM key of each traffic
secret is prepared once (round keys and GHASH powers, rebuilt on
KeyUpdate), and a steady-state record allocates nothing. On a CPU with
AES-NI and PCLMULQDQ the server prefers AES-128-GCM (hardware crypto
tier, docs/spec.md §4.1b); elsewhere ChaCha20-Poly1305.

### kTLS and sendfile (opt-in, Linux)

After the pure-NURL handshake a connection can hand its TLS 1.3 record
protection to the kernel: `tcp_tls_ktls conn` / `tls_ktls conn` (or every
connection, with `NURL_KTLS=1` in the environment or
`tls_ktls_default T`). It returns what the kernel now protects — 1 the
write side, 2 the read side, 3 both, 0 neither — and a direction that
cannot go keeps the userspace record layer, so it is always safe to ask.
Requirements: Linux **6.14 or later** (the kernel must take a new key in
an installed direction, which KeyUpdate needs — older kernels are
refused rather than broken by the first KeyUpdate) and the `tls` ULP
(`modprobe tls`; an unprivileged process cannot load it). A read side
goes only when no partial record is buffered; it follows once the buffer
drains. Under kTLS, alerts, KeyUpdate and NewSessionTicket travel as
records of their own type (`TLS_SET_RECORD_TYPE` / `TLS_GET_RECORD_TYPE`),
`tls_key_update conn request_peer` works in both modes, and kernel and
userspace ends interoperate in either combination
(`compiler/tests/tls_ktls.nu`).

`tcp_sendfile conn file off len` sends a `PFile` range: on plain TCP and
on a TLS connection whose write side the kernel seals it is sendfile(2) —
the bytes never enter the process — and otherwise it reads 64 KB slices
into one reused buffer and writes them through the record layer. (The
runtime blocks the SIGPIPE sendfile would raise on a closed peer; every
other socket write passes `MSG_NOSIGNAL`. A kTLS socket can also flush
queued records later — in `close()`, after the peer has gone — where no
call can mask the signal, so a process that installs kTLS sets SIGPIPE to
ignored unless the program has its own handler; write errors then come
back as EPIPE, as they do on every socket write.)

**Why it is opt-in.** For a body in memory the kernel path costs more CPU
than the userspace record layer: the kernel copies the plaintext into
separate pages and pushes each record to TCP on its own, where NURL seals
in place and writes 64 KB at a time. A large body in one call also holds
the socket lock, so the window updates that arrive meanwhile wait and the
connection stalls. kTLS is for `tcp_sendfile`, which a userspace record
layer cannot do without reading the file into the process, and for NIC TLS
offload. Measure on the deployment hardware before turning it on.

## HTTP/2

Every HTTP server listener — `server_run`, `server_run_pool`,
`server_run_async`, and so the `packages/http` HttpApp facade
(`http_app_listen` / `http_app_listen_tls`) — serves **HTTP/2 (RFC 9113 +
HPACK, RFC 7541) alongside HTTP/1.1**, with the same
`( @ HttpResponse HttpRequest )` handler, the same routes and middleware,
the same DoS gate, idle timeout and body limit. Nothing in application
code chooses a protocol; the connection does:

| How a client reaches HTTP/2 | What decides | Where |
|---|---|---|
| TLS, ALPN `h2` (RFC 9113 §3.3) | `http_app_listen_tls` advertises `h2 http/1.1`; per connection `tcp_alpn_is conn "h2"` routes to the HTTP/2 state machine before a byte is parsed | browsers, `curl --http2`, `oha --http2` over https |
| Cleartext, prior knowledge (§3.4) | the keep-alive loop recognises the 24-byte `PRI * HTTP/2.0` preface in the first bytes and hands the connection — bytes and all — to `h2_conn_new_buffered`; anything else is HTTP/1.1 | `curl --http2-prior-knowledge`, `h2load`, `oha --http2` over http |
| `Upgrade: h2c` | not implemented — deprecated by RFC 9113 | — |

On a cleartext port shared with HTTP/1.1 a first line that is neither the
preface nor HTTP gets HTTP/1.1's `400 Bad Request`; h2spec's §3.5/2
("invalid connection preface") expects a GOAWAY there and is the one case
the shared-port run fails, by design. Over ALPN-`h2` the connection is
HTTP/2 from its first byte and the GOAWAY is sent.

The implementation is pure NURL: `stdlib/ext/http2_frame.nu` (framing,
buffered reads), `http2_hpack.nu` (static + dynamic table, Huffman),
`http2_conn.nu` (connection + stream state machine, flow control, request
assembly, response emission), `http2_client.nu` (multiplexed client:
`h2_client_connect_tls` / `h2_client_connect_h2c`, `h2_client_submit`).
`http2_serve` (`stdlib/ext/http2_server.nu`) drives one HTTP/2 connection
for a program with its own accept loop (`examples/h2c_server.nu`).

For RPCs and incremental bodies, `h2_conn_next` returns one owned `H2Event`
per frame: headers, DATA, trailers, reset, GOAWAY, close, or control progress.
The connection retains no DATA body. `h2_conn_next_until` and
`h2_conn_new_until` take an absolute monotonic deadline; a read timeout keeps
partial frame bytes so another stream can continue after an RPC expires.
An event is dropped with its binding (`h2_event_free` releases one early). The response APIs
`h2_stream_headers`, `h2_stream_data`, and `h2_stream_trailers` keep metadata,
message bytes, and final status separate. DATA returns the accepted byte
count; after zero credit, process another event and retry the unsent suffix.
Each operation takes the connection `inout`, preserving flow-control and
compression state. A write error requires closing the connection because a
partially emitted HTTP/2 frame cannot be retried as a new frame.

The buffered HttpApp adapter uses the same dispatcher and queues responses
while waiting for flow credit. It continues to process other streams,
SETTINGS, PING, and cancellation without truncating an outstanding response.
Request and queued response bodies share a 64 MiB connection bound, in
addition to the configured per-request body limit and 256-stream cap.

CI runs `tools/h2spec_gate.sh`: h2spec 2.6.0 against the HttpApp TLS
listener and the HTTP/2-only example (146/146, strict 147/147) and the
shared plaintext port (145/146 with §3.5/2 pinned by name), then curl to
confirm the negotiated protocol. `bench/run_http2.sh` measures performance;
the results are in
[`bench/HTTP2_RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/HTTP2_RESULTS.md).

Limits: the HttpApp handler runs synchronously inside the connection's
frame loop, one stream at a time — a slow handler delays the other streams
on that connection (each connection is its own fiber, so other connections
are unaffected). The incremental event API permits streaming application
work. **`ext/http2_mux.nu`** is the other shape: `h2mux_serve` (or
`h2mux_new` / `h2mux_run`) runs every stream on a fiber of its own, its
handler reading the request body and writing the answer through a
`ServerStream` (`ext/server_stream.nu`) as they go, under HTTP/2 flow
control both ways, so one slow stream holds no other back. nproxy serves
HTTP/2 that way.
Server push is disabled; servers do not send the client-only
`SETTINGS_ENABLE_PUSH` setting. The HttpApp WebSocket upgrade hooks remain
HTTP/1.1-only. **Extended CONNECT** (RFC 8441, a WebSocket over an HTTP/2
stream) is offered with `H2MuxOpts ext_connect` (or
`h2_conn_new_buffered_ext`): the server's SETTINGS say
`SETTINGS_ENABLE_CONNECT_PROTOCOL`, a request `:method CONNECT` with
`:protocol` reaches the handler (`sstream_is_tunnel`), and a `2xx` answer
opens the tunnel — the stream's DATA both ways, with no body limit over
it. HTTP/3 offers the same (RFC 9220) with `http3_server_set_ext_connect`
on a server made by `http3_server_new_streams` (the streaming mode: a tunnel
needs a stream its handler reads and writes as it goes), called before
`http3_server_run`; the ordinary HTTP/3 server never offers it.
The clients open one with `h2_client_open_protocol` (after
`h2_client_ext_connect` says the server takes it) and
`h3_client_open_protocol` / `h3_client_stream_send` /
`h3_client_stream_recv`. **`ext/tunnel.nu`** joins two connections
(`tunnel_tcp`), or a stream and a connection (`tunnel_stream`), both ways
at once on one fiber: what a proxy does after a `101` or a `200` to an
extended CONNECT. An idle HTTP/2
connection whose deadline fires is closed with GOAWAY(NO_ERROR).

## HTTP/3

Every TLS listener made by `http_app_listen_tls` also serves **HTTP/3
(RFC 9114) over QUIC (RFC 9000 / 9001 / 9002)**: the same host:port is
bound over UDP, a QUIC loop runs on a thread of its own, and every request
reaches the same router and handler as HTTP/1.1 and HTTP/2. The TCP side
announces it — every HTTP/1.1 and HTTP/2 response from that listener
carries `Alt-Svc: h3=":port"; ma=86400` (RFC 9114 §3.1.1) — so a browser
or `curl --http3` moves over on its next request. `http_app_set_http3 a 0`
keeps a listener TCP-only; if the UDP port cannot be bound (or the
credentials cannot be loaded for QUIC) the listener logs `HTTP/3 off` and
keeps serving over TCP.

The whole stack is pure NURL. `std/quic_packet.nu` (packet protection,
header protection, Initial secrets, Retry tag — byte-exact against RFC 9001
Appendix A), `std/quic_frame.nu`, `std/quic_tp.nu` (transport parameters),
`std/quic_tls.nu` (RFC 9001 §4: the TLS 1.3 handshake fed from CRYPTO
frames — the same message-level machine `std/tls_server.nu` uses for TCP;
the client side has its twin, `CliHs` in `std/tls.nu`, which the TCP
record layer and `QuicTlsCli` in the same file both drive),
`std/quic_recovery.nu` (RFC 9002: RTT, loss detection, PTO, NewReno),
`std/quic_conn.nu` (the connection: every frame, stream states, both
flow-control levels, connection IDs, key update, close/drain, idle,
anti-amplification), `std/quic_server.nu` (UDP listener, connection table,
Version Negotiation); the same connection in its client role
(`quic_conn_new_client`, `quic_conn_open_bidi` — Retry, Version
Negotiation, NEW_TOKEN and HANDSHAKE_DONE handled, certificate verified
through `std/tls_verify.nu`) with `std/quic_client.nu` as its socket and
loop (`quic_client_connect` / `_wait_readable` / `_close`) and
`ext/http3_client.nu` on top — an HTTP/3 client (`h3_client_connect` /
`h3_client_request`) that `packages/http-client` switches to when a
response advertises `Alt-Svc: h3`; `ext/http3_qpack.nu` (RFC 9204, static table +
literals — this endpoint advertises a zero-size dynamic table),
`ext/http3_frame.nu`, `ext/http3_conn.nu` (control / QPACK streams,
request streams → `HttpRequest`), `ext/http3_server.nu`. A program that
wants HTTP/3 alone calls `http3_server_new` directly (see
`examples/h3_server.nu`).

CI runs `tools/h3spec_gate.sh`: h3spec 0.1.13 — 34 QUIC-transport and 15
HTTP/3 + QPACK error cases — against the HttpApp TLS listener (49/49), and
a check of `Alt-Svc` on the TCP responses. Where the `ymuski/curl-http3`
docker image is present it also makes one `curl --http3-only` request.
`bench/run_http3.sh` (`h2load --h3` from an nghttp2 image built with
ngtcp2 + nghttp3) measures performance; the results are in
[`bench/HTTP3_RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/HTTP3_RESULTS.md).

An Initial's source address may be forged. While 1,024 connections of a loop
(`QUIC_RETRY_AT`, `quic_server_set_retry_at`) wait for their peer to prove
its address, the server opens no more of them: it answers an Initial by a
Retry (RFC 9000 §8.1.2) and keeps nothing. A client comes back with the
Retry's token, which is good for its address, for that one connection and
for 15 seconds, and is connected one round trip later. Below the limit
nobody gets a Retry. `quic_server_retried` counts them.

Limits of the server: no 0-RTT, no NEW_TOKEN frames, no `preferred_address`, no stateless-reset emission, no ECN
marking, no path migration beyond following a validated peer address, no
server push, no extended CONNECT in the ordinary (buffered) server mode —
the streaming mode offers it on request (above); 1-RTT packets that arrive before the
client's Finished are dropped (the peer's PTO resends them); the HttpApp
handler runs synchronously inside the connection's loop, as it does for
HTTP/2. `http3_server_new_streams` is the streaming mode: every request
stream on a fiber of its own through the same `ServerStream` as
`ext/http2_mux.nu`, bodies streamed both ways under QUIC flow control,
GOAWAY on a drain, and a deadline for a request's head. That deadline is
off by default: set a positive one with `http3_server_set_header_ms`
before `http3_server_run`. Without it nothing bounds a head that never
completes: QUIC's idle timeout closes only a connection that goes quiet,
and a client that keeps sending other traffic keeps it open. One QUIC loop
serves an `HttpApp` listener. A program that runs `http3_server_new*`
itself can run several loops on one address, each on its own
socket sharing the port (`udp_bind_opts`; Linux, the BSDs and the
unikernel spread clients over them) (`quic_steer_new` +
`http3_server_steer`): a
loop's connection IDs name it, and a datagram that reaches another
loop is handed over.
The QUIC transport (`quic_conn_new_server`, `quic_conn_recv` /
`quic_conn_send`, streams) is sans-IO and reusable without HTTP/3.
