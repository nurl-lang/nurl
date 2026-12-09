### Added

- **nproxy 0.1.0: a post-quantum web server and reverse proxy in pure
  NURL** (`packages/nproxy`). It serves TLS 1.3 with X25519MLKEM768 and an
  ML-DSA certificate beside a classical one. It does reverse proxying with
  keep-alive pools, passive health checks and safe retries, serves static
  files by sendfile, and chooses virtual servers by Host and SNI. Its
  HTTP/1.1 parser runs in place and refuses request smuggling. Every core
  runs its connections as fibers.
- **`stdlib/std/sysinfo.nu`: `sys_fd_limit` and `sys_fd_limit_raise`.**
  The soft open-descriptor limit (RLIMIT_NOFILE), and a call that raises
  it to the hard limit (on macOS, to at most `kern.maxfilesperproc`). A
  server calls it to hold as many connections as the host allows, where
  the soft limit is commonly 1024. It is `None` on Windows, wasm and the
  unikernel, which have no such limit. New runtime function:
  `nurl_host_fd_limit`.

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

### Fixed

- **`tcp_read_chunk_async` and `tcp_write_all_async` (`stdlib/std/net.nu`)
  on a TLS connection.** They used the connection's raw socket handle,
  which a TLS connection does not have, so a read failed at once and a
  write skipped the record layer. They now go through the record layer,
  as `tcp_read_chunk` and `tcp_write_all` do.
