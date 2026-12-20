### Fixed

- **A certificate's N.cap no longer says "never stops with an error" of a program that can** (AGORA-1397). `stdlib/caps.tsv` rows give a function every class it has, joined by `+`: 35 rows gain `+panic`. They cover the file and stdin readers (they stop when they cannot open or read), the Locked, Mutex and RwLocked operations (a lock the caller already holds), the fiber spawns (no stack), the reactor's waits and everything resolving names through them (async socket I/O on Windows before build 20348), and the canvas calls on a build with no SDL2. `tools/check_caps_stops.py` keeps the table honest: clang compiles the runtime to LLVM IR, and every runtime function whose call graph reaches `exit`, `abort` or `nurl_panic` must have `panic`. CI runs it on Linux and Windows. The machine's resources running out (a failed allocation, or the panic journal's 64-bit sequence) is a stated premise of N.cap's `caps-table` row, not a class. nurl-cert 0.18.0.
  - **Before.** A row had one class, so `nurl_read_file` was `fs.read` alone, and a program reading a file got a claim whose "It never:" list held "stop with an error message".

### Changed

- **`stdlib/caps.tsv` is table version 3** (a row's classes joined by `+`). Migration: nurl-cert 0.18.0 refuses a version-2 table and leaves N.cap open; certify with this standard library. A foreign declaration's row may list several classes (`fs.read+panic`), and `tools/check_caps_table.sh` checks each.
- **The cycle collector's and the release path's failed allocations stop through `nurl__oom`** like every other one: they flush standard output, try the out-of-memory reserve, and report the requested size, where before they printed "out of memory (cycle collector)" and aborted.
