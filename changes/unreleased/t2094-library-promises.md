### Changed

- **BREAKING: what a `Pool`'s closures share must be Sync, and so must its
  error type** (`stdlib/std/pool.nu`, AGORA-2094). `make`, `check` and `probe`
  run on several threads at once, and the two errors a pool is made with go to
  every caller that waits in vain. A closure that grows a `Vec` it captured, or
  an `E` with a `PNCounter` in it, compiled and raced; both are refused now.

### Fixed

- **What `mapped_bytes` and `mcp_task_args` lend is read-only**
  (`stdlib/std/mmap.nu`, `stdlib/ext/mcp_tasks.nu`, AGORA-2094). Any number of
  threads read a `MappedFile` and an `McpTask`'s arguments with no lock, yet
  `slice_put` and `json_obj_set` were let through on them: a data race, and on
  the pages of a file a segmentation fault. The compiler refuses the change;
  copy what is to be changed (`slice_to_vec`, `json_clone`).
