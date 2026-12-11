### Fixed

- **QUIC: a peer's address move is followed even in the millisecond the
  connection last sent** (AGORA-1237). `quic_conn_recv` commits a NAT
  rebinding only when a packet from the new address authenticates. It
  judged that by whether `last_activity` advanced while the datagram was
  read, but a send also sets `last_activity`: a packet that decrypted in
  the same millisecond as the connection's last send lost its move. The
  connection now counts the packets that decrypt and commits the move on
  that count. Under the unikernel's no-libc build both ends' timers fire
  together, so nearly every move crossing between loops was lost and
  waited 3–5 s for a retransmit; hosted `http3_steer_migrate` drops from
  about 2.8 s to 0.1–0.6 s. New test: `quic_migrate_same_ms`.
- **Unikernel: `udp_bind_opts` with `reuse_port` shares the port**
  (AGORA-1237). The sans-IO socket layer (`stdlib/net/socket.nu`)
  refused a second bind of a port whatever the options. Sockets that all
  ask for SO_REUSEPORT now share it, and the stack spreads their
  datagrams by a hash of the sender's address, so one peer's datagrams
  always reach the same socket, as on Linux. A socket that did not ask
  can neither join such a group nor be joined. Within a group, a member
  connected to the sender takes its datagrams, a member connected
  elsewhere takes no one else's, and a stopped member takes none. New:
  `sock_udp_bind_opts`. `udp_reuseport` passes with no libc.
- **Unikernel: the socket shim compiles into programs that import
  `std/udp.nu`** (AGORA-1237). `nurl_udp_bind_opts` called
  `nurl_udp_bind`, which such a program sees as an FFI name, and a safe
  function may not call one; the wasmc appliance image stopped
  compiling. Both entry points now call one safe `__udp_bind_at`.
