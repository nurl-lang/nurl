### Added

- **`stdlib/std/waker.nu`: Waker, for a loop that waits on its socket and on other fibers' work in one wait** (AGORA-1216). `waker_wait_fd w fd events timeout` answers 1 when the fd is ready, 2 when woken by `waker_wake` from any fiber or thread, and 0 at the deadline. A wake that comes while nobody waits is kept. `std/net.nu` builds `tcp_wait_io_wake` on it, which counts TLS bytes already buffered as ready. Underneath is a new runtime park, `nurl_fiber_park_io_with_mutex_ms`: readiness, a wake and the deadline race for one netpoller entry, so the fiber runs exactly once. It is in every backend: epoll / kqueue / Windows, the portable poll(2) reactor, and the unikernel's cooperative runtime.
- **`stdlib/ext/http2_mux.nu`: an HTTP/2 server connection whose streams run on fibers of their own** (`h2mux_serve`, `h2mux_run`). The connection's loop does the protocol, and each request stream gets a fiber that reads its body (`h2ms_read`) and writes its answer as it goes (`h2ms_respond`, `h2ms_write`, `h2ms_end`, `h2ms_trailers`, `h2ms_reset`). A slow handler holds no other stream back. Flow control reaches both ways: a stream's receive window comes back as its handler reads, and a writer waits once its queue is full.
- `ext/http2_conn.nu`: `h2_conn_next_wake` (h2_conn_next_until that a Waker ends, as a control event), `h2_conn_set_app_credit` and `h2_stream_release` (stream windows given back as the application consumes them, padding at once), and `h2_conn_goaway`.
- `std/net.nu`: `tcp_conn_none`, a connection with no socket, closed from the start.

### Changed

- **Breaking (stdlib-internal FFI): `nurl_fiber_park_with_mutex_ms` is now declared as `nurl_fiber_park_io_with_mutex_ms mutex fd events timeout_ms`** (`stdlib/std/async_ffi.nu`). `fd -1` is the old park. Migration: `( nurl_fiber_park_with_mutex_ms m ms )` becomes `( nurl_fiber_park_io_with_mutex_ms m -1 0 ms )`. The two stdlib callers (std/pool.nu, std/net_sim.nu) are migrated. The C function keeps its old name for the runtime's own use.

### Performance

- **`nurl_native_constant` (`posix_const`) keeps each name's answer** after its first scan, in a lock-free table: one hash and one compare instead of a chain of up to a hundred `strcmp`s. Every `pfile_open` asks seven of them, so a static file served by nproxy costs 13 % fewer user-space instructions.
