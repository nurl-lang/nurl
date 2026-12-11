### Added

- **`udp_bind_opts`** (std/udp.nu, `UdpBindOpts reuse_port`): SO_REUSEPORT
  set before the bind, so several sockets share a port and the kernel
  spreads their peers over them (Linux, the BSDs; on Windows the sockets
  share the port; the wasm host and the unikernel's stack take no
  options). `udp_send_batch`: datagrams to many peers in as few calls as
  the kernel allows (sendmmsg on Linux).
- **QUIC loops per worker** (AGORA-1230). `quic_steer_new`,
  `quic_server_steer` / `http3_server_steer`: one of several loops on one
  address. A steered loop's connection IDs start with its index
  (`quic_conn_set_cid_lead`), and a datagram another loop receives for it
  — the peer's address changed and now hashes to another socket — is
  handed over in the process, not dropped (`quic_steer_forwarded` counts
  them). `quic_client_rebind` / `h3_client_rebind` move a client to a new
  local port, as a NAT rebinding looks to the server.
- `quic_conn_send_into`, `quic_frame_parse_into` / `quic_frame_new`,
  `quic_packet_protect_onto`, `quic_seal_in` / `quic_open_in`,
  `quic_hp_apply_in` / `quic_hp_remove_in`, `aes_block_encrypt_at`,
  `quic_push_stream_slice`: the packet and frame paths where the bytes
  lie, in buffers the caller keeps. `qpack_static_find`,
  `hpack_static_find`, `hpack_static_find_name`: the static tables by
  name, not by walking them.

### Changed

- `quic_rec_on_sent` takes its frames (`sink`), no longer copies them.

### Performance

- **HTTP/3 and HTTP/2 cost less per request.** QUIC opens and seals
  every packet in place (no Vec per nonce, sample, mask, body and
  packet), a connection parses its frames into one frame it keeps, a
  stream's bytes go into the frame straight from its send buffer, a
  listener sends the datagrams of a turn in one batch, and HPACK and QPACK
  find a field in their static tables by its name's length instead of
  walking the table — QPACK did that with a 99-way comparison chain per
  entry, so a response head cost thousands of string compares. nproxy's
  HTTP/3 fixed answer: 42 → 25 µs CPU per request on one worker, and its
  HTTP/2 one 27 → 24 µs.
- **A fiber woken from a worker runs on that worker** (nurl_fiber_unpark
  joins the waker's queue, as Go's `runnext` does; from off a worker it
  still goes to the global queue). The waker and the woken work on the
  same data — a connection's loop and the stream it just fed — which is
  then still in cache.

### Fixed

- **A plain thread's `udp_recv_into_deadline` with a 0 deadline waited a
  millisecond.** SO_RCVTIMEO's 0 means "forever", so 0 became 1 ms, and
  every drain of a socket with nothing left cost one: the HTTP/3 client's
  request took 2 ms on loopback (`bench/h3load.nu` measured the client).
  A 0 now reads without waiting.
- QPACK's static lookup returned the LAST entry with a matching name for a
  name-only reference, though its comment said the first; both are valid
  references, and it now returns the first.
