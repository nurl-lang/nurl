### Changed

- **Break: a connection that was reset is `NetReset`, not `NetClosed`** (AGORA-1737). `NetClosed` is the clean end alone, on the system's sockets, under TLS, on the simulated network and in the unikernel (`sock_err_reset` in net/socket.nu). A body that ends with its connection was taken for whole after a reset; the HTTP client now answers an error for it. Migration: a `??` over every `NetErr` gets a `NetReset` arm; code that treats the peer's end and a lost connection alike matches both.

### Added

- `hp_conn_reusable` and `hp_stream_unanswered` in ext/http_pure.nu, for a pool of HTTP/1.1 connections: whether a kept connection can carry another request, and whether one failed before a byte of its answer (AGORA-1643). `tls_try_read_into` in std/tls.nu reads what has come without waiting.

### Fixed

- **`tcp_conn_shutdown c T` tells the peer** on the simulated network and in the unikernel (AGORA-1704): what was written goes out, then the end, as on a kernel socket. The peer's read waited until the connection was closed.
