### Fixed

- **macOS: a fiber's nonblocking socket write no longer blocks its worker**
  (AGORA-1236). On Darwin, `send` and `sendmsg` ignore `MSG_DONTWAIT` on
  a blocking TCP socket; this was measured on macOS 15 (xnu 11417). With
  a full send buffer they slept in the kernel, although `recv` honours the
  same flag. `tcp_try_write` and `tcp_try_write_wire` relied on that flag,
  and so does every write a fiber parks behind (`nurl_tcp_write_nowait`).
  Such a write held its worker thread. On one worker nobody polled again,
  so the peer fiber that would have drained the buffer was never woken:
  `net_full_duplex_fibers` hung and `tunnel_tcp` stalled until its idle
  bound, and `macos-tests` was red on main. On Darwin the attempt now sets
  `O_NONBLOCK` for that one call. Linux and the BSDs keep `MSG_DONTWAIT`,
  and a socket already in `O_NONBLOCK` takes neither.
