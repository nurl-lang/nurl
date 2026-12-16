### Added

- **`nurl_read_line` is a proved primitive** (AGORA-1187). It answers one fresh block of a line of stdin and a NUL; the text is its bytes up to the first NUL (`B.nurl_read_line_refines`, over `textJunkM` as `nurl_read_file`'s). nurl-cert and C.Elab translate the call.

### Fixed

- **`nurl_read_line` allocates through `nurl_alloc`.** Its line buffer was libc's (`malloc`, `realloc`, and `strdup("")` at the end of input), yet released through `nurl_free`. It now grows through `nurl_realloc`, ends the input with a block holding only its NUL, and aborts through the runtime's out-of-memory path instead of answering an empty line.

### Fixed

- **A password prompt puts the terminal back before an out-of-memory exit** (AGORA-1187). The runtime's single out-of-memory exit (`nurl__oom`, which every failed allocation reaches) now puts back the terminal (or console) mode that `nurl_read_password` holds while its echo is off. The slot is claimed and handed over atomically. The prompt holds the slot before its echo goes off (waiting for another prompt's to be emptied), keeps it while it turns echo off, and only then arms it. An exit that finds the slot empty shuts it, so no prompt turns echo off while that exit goes on. One exit wins an armed restore, and every other exit waits until it is done, or until the slot stops being filled, before it ends the process. The prompt takes the restore back before it puts the mode back itself, and exits wait meanwhile, so no exit restores after the prompt has let go of the terminal. Before, an allocation that failed while echo was off ended the process with echo still off.
