### Fixed

- **Setting the wall clock does not end a `cond_wait_ms`, nor make it last**
  (AGORA-1960). On Linux and macOS the wait was counted on the time of day: a clock
  set forward ended it at once, and one set back by an hour made a 30 ms wait an
  hour long. The waits of `std/pool` and otel's exporter stand on it, and the
  resolver's idle threads had the same fault. They count the time that passes now,
  as they did on Windows.

### Changed

- `std/thread.nu` no longer declares the runtime's `nurl_cond_wait_ms`, which
  nothing called: it waits only on a condition variable that the runtime made
  (AGORA-1960). Migration: `cond_wait_ms`.
