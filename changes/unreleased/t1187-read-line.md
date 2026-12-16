### Added

- **`nurl_read_line` is a proved primitive** (AGORA-1187). It answers one fresh block of a line of stdin and a NUL; the text is its bytes up to the first NUL (`B.nurl_read_line_refines`, over `textJunkM` as `nurl_read_file`'s). nurl-cert and C.Elab translate the call.

### Fixed

- **`nurl_read_line` allocates through `nurl_alloc`.** Its line buffer was libc's (`malloc`, `realloc`, and `strdup("")` at the end of input), yet released through `nurl_free`. It now grows through `nurl_realloc`, ends the input with a block holding only its NUL, and aborts through the runtime's out-of-memory path instead of answering an empty line.
