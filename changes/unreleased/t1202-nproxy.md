### Added

- **nproxy 0.1.0: a post-quantum web server and reverse proxy in pure
  NURL** (`packages/nproxy`). It serves TLS 1.3 with X25519MLKEM768 and an
  ML-DSA certificate beside a classical one. It does reverse proxying with
  keep-alive pools, passive health checks and safe retries, serves static
  files by sendfile, and chooses virtual servers by Host. Its
  HTTP/1.1 parser runs in place and refuses request smuggling. Every core
  runs its connections as fibers.
- **`stdlib/std/net.nu`: `tcp_read_pending`.** T when bytes have arrived
  that no read has returned yet: over TLS, a record that came only partly
  before a read timed out. A server that waits for the next request with
  a short timeout can tell from it that the request has begun to arrive.
- **`stdlib/std/sysinfo.nu`: `sys_fd_limit` and `sys_fd_limit_raise`.**
  The soft open-descriptor limit (RLIMIT_NOFILE), and a call that raises
  it to the hard limit (on macOS, to at most `kern.maxfilesperproc`). A
  server calls it to hold as many connections as the host allows, where
  the soft limit is commonly 1024. It is `None` on Windows, wasm and the
  unikernel, which have no such limit. New runtime function:
  `nurl_host_fd_limit`; nolibc gains `getrlimit` and `setrlimit` for it.
- **`stdlib/std/time.nu`: `monotonic_ms`.** CLOCK_MONOTONIC in
  milliseconds, for deadlines and durations. `now_ms` is the wall clock,
  which a clock adjustment can step forwards or back.
- **`stdlib/std/pfile.nu`: `pfile_stat`.** An open file's metadata read
  from its descriptor. Use it for what was opened even when the path has
  been renamed over since.
- **`stdlib/std/pfile.nu`: `PFILE_READ_NOWAIT`.** A read-only open that
  never waits: a FIFO with no writer, or a device, opens at once
  (O_NONBLOCK). It is for a caller that then checks what it opened with
  `pfile_stat`. Reads of a regular file behave as with `PFILE_READ`.
- **`stdlib/std/net.nu`: `tcp_set_read_deadline`.** An absolute deadline
  (monotonic ms) for reads on a connection, until it is cleared with 0.
  A read waits at most until then and fails with `NetTimeout` after it,
  however the peer spreads its bytes. Over TLS a record that arrives in
  pieces is bounded as a whole, kTLS receive included. `tcp_read_into`,
  `tcp_read_chunk` and `tcp_read_chunk_async` keep it. A socket timeout
  bounds each wait alone; a peer that sends a byte just inside it can
  hold a read open indefinitely, which this deadline prevents. The
  socket's timeout still bounds each wait when it is sooner, and is the
  socket's again once the deadline is cleared.

### Changed

- **`tcp_read_into` (`stdlib/std/net.nu`) keeps no memory for a buffer
  that had none while its read waits.** A read into a Vec with no
  capacity reserves room, finds nothing to read, gives the room back,
  and waits. It reserves again once the socket is readable. A server
  that lets an idle connection's buffers go (nproxy does after 100 ms
  quiet) now holds nothing for that connection's read while it waits,
  where it held the reservation (4 KiB for a 4096-byte read) for as long
  as the connection stayed idle. A buffer that already has capacity
  keeps it, as before. The result of the read is unchanged.
- **One TLS read waits at most the socket's timeout as a whole**
  (`stdlib/std/tls.nu`), as a plain read does. The bound starts at the
  read's first wait and spans every wait after it: for the first byte,
  for the rest of a record that came in pieces, for the next record.
  Before, each socket read restarted the timeout, so a peer that sent a
  record a byte at a time, each inside the timeout, held the read for as
  long as it kept them coming. A read that times out keeps the record's
  bytes, and the next read (a retry) has its own timeout to finish it.
  The clock is read only before a wait. This holds for a TLS connection
  on a socket, in userspace or with kTLS. A kTLS receive never blocks
  now, on a thread either: the kernel takes in an empty record inside
  one blocking receive and waits again with the whole timeout, and a
  control record (a KeyUpdate) is followed by another receive, so a
  peer sending either held a read past its bound. A receive with nothing
  to read waits for what is left of the bound. Test:
  `tls_ktls_read_bound` (a KeyUpdate every 100 ms held a 300 ms read for
  1.5 s, until the peer closed). A connection over a `TlsTransport`
  keeps its transport's timeout for each `tt_read`, which takes no
  timeout to be given what is left. Under an explicit read deadline,
  every path is bounded by the deadline as a whole. A TLS read that stops on
  time reports `NetTimeout` on every path: a timeout, this bound, a
  deadline, kTLS, and a connection over a transport.
- **Breaking: `TlsTransport` has a `tt_timeout_ms` method, and `tt_read`
  returns -2 when its read timeout passed** (`stdlib/std/tls.nu`). The
  first lets a read deadline give a transport its real timeout back
  when cleared, as it does for a socket; the second tells a timeout from
  a broken connection. Migration: an implementation adds
  `@ tt_timeout_ms T self → i` and returns -2 for a timeout
  (`NtTlsStream` in `stdlib/std/net.nu` does both).
- **A TLS server handshake (`tcp_conn_complete_tls`, `tls_accept*`) is
  bounded by the socket's timeout as a whole.** With a timeout set on
  the socket before the handshake, the whole exchange has that long. A
  client that never sends its hello, or sends it a byte at a time, then
  gives up its socket. Before, the handshake had no deadline: with no
  timeout each read waited indefinitely, and with one each read started
  the time again. Without a timeout it is unbounded, as before.
  Afterwards the connection has the socket's timeout again.

### Fixed

- **A closure's capture handed to a function that takes it over without
  keeping it is handed a copy** (`compiler/nurlc.nu`). The env still owns
  the capture and drops it. Since the ownership engine answers codegen
  (AGORA-877), a function can be found to take a parameter over where the
  walk found it borrowed: `serve` below hands what `tcp_conn_complete_tls`
  gives back (on a plain listener, the connection itself) to a function
  that keeps it. A spawned body that captured the accepted connection and
  called `( serve l id c )` handed the capture over as it was, so `serve`
  released the connection and the env released it again (a use after
  free). The copy is made on the runs the module-end answer says the
  callee takes the argument over, as for a binding lent by a bit. Test:
  `closure_capture_taken_over_copied`.

- **`tcp_read_chunk_async` and `tcp_write_all_async` (`stdlib/std/net.nu`)
  on a TLS connection.** They used the connection's raw socket handle,
  which a TLS connection does not have, so a read failed at once and a
  write skipped the record layer. They now go through the record layer,
  as `tcp_read_chunk` and `tcp_write_all` do.
- **A TLS read that timed out is `NetTimeout`, not `NetRead`
  (`tcp_read_into`, `tcp_read_chunk`, `tcp_read_chunk_async`).** The TLS
  path reported every failed read as `NetRead`, so a caller could not
  tell a quiet peer from a broken connection. A server that waits a
  short time and then longer (nproxy's idle wait) closed every idle HTTPS
  connection at the first, short timeout.
- **A TLS handshake deadline bounded the handshake only between
  records** (`stdlib/std/tls.nu` `__fill`). The time left was read once
  per record, and every socket read inside that record got all of it
  again. A peer that sent a record's bytes slowly, each within the time
  left, could hold the handshake well past its deadline. The time left
  is now read before every socket read and every wait, a wait after a
  wake whose bytes another reader took included.
- **`tcp_read_chunk` and `tcp_read_chunk_async` with `max` 0 on a TLS
  connection** return an empty buffer, as on a plain one. They returned
  `NetClosed`.
