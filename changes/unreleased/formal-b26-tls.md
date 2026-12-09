### Added

- **formal: phase-B model of TLS's socket hand-offs (B26, `formal/B/Tls.lean`)**. `stdlib/std/tls.nu` hands the kernel ranges of its record buffers through raw pointers. Against any kernel that answers at most the count asked, as in B19:
  - `_tls_sock_write`, `_tls_ktls_send` and `_tls_sock_write2` (a head and a body in one `sendmsg`) hand the kernel only ranges inside their buffers, and they stop (`B.TLS.sockWrite_ok`, `B.TLS.wr2Step_ok`, `B.TLS.wr2_ok`).
  - `_tls_ktls_read_into`'s receive stays inside the room it reserved. It commits only written cells, and its control-record copy reads only cells the receive wrote (`B.TLS.ktlsRead_ok`).
