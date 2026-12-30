### Changed

- **BREAKING: what a `Pool`'s closures share must be Sync, and so must its
  error type** (`stdlib/std/pool.nu`, AGORA-2094). `make`, `check` and `probe`
  run on several threads at once, and the two errors a pool is made with go to
  every caller that waits in vain. A closure that grows a `Vec` it captured, or
  an `E` with a `PNCounter` in it, compiled and raced; both are refused now.
