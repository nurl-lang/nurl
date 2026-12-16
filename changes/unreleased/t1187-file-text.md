### Added

- **`nurl_read_file`, `slice_of_str` and `nurl_argv_count` are proved library primitives** (AGORA-1187). Each has a row of `B.summaryTable` with its refinement theorem, and nurl-cert and C.Elab translate the calls.
  - `nurl_read_file`: one fresh block of the file's bytes and a NUL. The text is the bytes up to the first NUL, and the block may hold more after it (`B.textJunkM_ok`). On an open or read error the runtime ends the process.
  - `slice_of_str`: the text's pointer and its `strlen`, every read inside the block. It is a copy of the view it is handed. Owned text is viewed first, as for any parameter that only reads it, and a literal is its static text (`.slit`).
  - `nurl_argv_count`: a number, heap unchanged.
  - `examples/wordcount.nu` is now proved in full: 3 of 3 functions, where before its `main` was unsupported.

### Fixed

- **The runtime's whole-stream reads allocate through `nurl_alloc`** (`nurl__read_all`, behind `nurl_read_file` and `nurl_read_stdin`). Their buffers were libc's, yet released through `nurl_free`, so the allocation counters saw a free with no allocation. Growth goes through `nurl_realloc`.
- **nurl-cert no longer writes a view into a computation.** Where nurlc computes with a slice (the bounds check of `slice_byte`, `eval scalar 1 vS`), the operand is the slice's length, read live (`.slen`, or `.len` for a buffer). Before, the term put the view itself into the arithmetic, and the checker refused a safe program. Any other non-number operand is now left untranslated rather than refused (C.Elab's `varOperand`).
