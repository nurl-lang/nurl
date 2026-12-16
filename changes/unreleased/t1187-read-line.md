### Added

- **`nurl_read_line` is a proved primitive** (AGORA-1187). It answers one fresh block of a line of stdin and a NUL; the text is its bytes up to the first NUL (`B.nurl_read_line_refines`, over `textJunkM` as `nurl_read_file`'s). nurl-cert and C.Elab translate the call.

### Fixed

- **`nurl_read_line` allocates through `nurl_alloc`.** Its line buffer was libc's (`malloc`, `realloc`, and `strdup("")` at the end of input), yet released through `nurl_free`. It now grows through `nurl_realloc`, ends the input with a block holding only its NUL, and aborts through the runtime's out-of-memory path instead of answering an empty line.

### Fixed

- **A password prompt puts the terminal back before an out-of-memory exit** (AGORA-1187). The runtime's single out-of-memory exit (`nurl__oom`, which every allocation that fails reaches) now first runs a restore registered with it. `nurl_read_password` registers its saved terminal (or console) mode while echo is off and clears it after. Before, an allocation that failed while echo was off ended the process with echo still off.
