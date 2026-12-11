### Added

- **WebSocket and upgrade tunnels** (AGORA-1229). `stdlib/ext/tunnel.nu`
  joins two connections (`tunnel_tcp`), or a multiplexed request stream
  and a connection (`tunnel_stream`), into one byte tunnel, both ways at
  once on one fiber: a TLS connection is never read and written from two
  places, a side is read again only once its last bytes went out (a
  slow reader holds back its writer, and memory stays bounded), and the
  tunnel ends when a side closes, fails or nothing moves for its idle
  bound. `sstream_try_write` and `sstream_waker` let a stream's writer
  go without waiting.
- **Extended CONNECT over HTTP/2 (RFC 8441) and HTTP/3 (RFC 9220).** A
  server offers it (`H2MuxOpts ext_connect`, `h2_conn_new_buffered_ext`,
  `http3_server_set_ext_connect`): its SETTINGS carry
  `ENABLE_CONNECT_PROTOCOL`, a `:method CONNECT` request with `:protocol`
  is let through to the handler with its `:scheme`, `:path` and
  `:authority` checked (`:protocol` anywhere else stays a malformed
  request), `sstream_is_tunnel` says so, and its DATA is no body under
  the body limit. The clients open one: `h2_client_open_protocol` after
  `h2_client_ext_connect`, and `h3_client_open_protocol`,
  `h3_client_stream_send`, `h3_client_stream_recv`,
  `h3_client_stream_close` for a tunnel over HTTP/3.
- `tcp_conn_wait_fd`: the OS descriptor whose readiness is a
  connection's (`waker_wait_fd` beside it), or -1 when it has none.

### Changed

- `h3_conn_new_streams` takes a sixth argument, `ext_connect` (pass `F`
  for what it did before). `H2MuxOpts` has a fifth field, `ext_connect`
  (`h2mux_opts_default` sets it `F`).

### Fixed

- **`waker_wait_fd` lost an fd's readiness when a wake came with it.**
  The wait answered `2` (woken) for both, and the runtime reports a
  readiness edge once, so a fiber that waits on a descriptor it does not
  read itself (a watcher) slept on bytes already there. Now that wait
  answers `1` and the wake is kept: the next wait answers `2` at once.
  Found by 10 000 concurrent WebSocket tunnels through nproxy, a few of
  which never got their echo with more than one worker thread
  (`compiler/tests/waker_ready_and_wake.nu`: one round in a few hundred
  lost its edge before).

### Security

- **HTTP/3 refuses NUL, CR and LF in a request's field values** (RFC 9114
  §4.2), as HTTP/2 already did. A server that carries the request on as
  HTTP/1.1 — nproxy, to its upstreams — passed such a value through, and
  a value with CR LF in it forged a field of the client's choosing in the
  upstream request. An empty `:protocol` is refused too.
