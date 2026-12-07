### Added

- **`term_enable_vt`** in `stdlib/std/term.nu` (AGORA-1102): turns on ANSI escape processing for standard output on a Windows 10+ console and does nothing elsewhere. It calls the runtime's `nurl_enable_vt` and hands it no memory, so a program can colour its output with no `unsafe` declaration of its own.

### Changed

- **Ten examples are no longer `unsafe`** (AGORA-1102): `calculator`, `chaotic-aggressor`, `enigma`, `showcase`, `find`, `find_clone`, `ws_client`, `transport`, `jira_manager` and `distributed_map`, 22 `unsafe` fewer in all.
  - `chaotic-aggressor`'s VM stack keeps its elements in a `Vec` read with `vec_at`.
  - Their byte scans go through bounds-checked `Slice u` views (`slice_of_str`, `slice_byte`, `string_bytes`) instead of `# *u` casts.
  - The expression trees of `calculator`, `enigma` and `showcase` are `( Box T )` enums instead of raw pointers.
  - `find` colours through `term_enable_vt`.
  - The six that run offline print byte-identical output before and after, and execute within 0.4 % of the instructions they did before (valgrind: -0.9 % to +0.4 %). The four network clients build; they were not run here.
