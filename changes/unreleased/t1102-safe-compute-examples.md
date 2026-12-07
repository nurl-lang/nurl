### Added

- **`term_enable_vt`** in `stdlib/std/term.nu` (AGORA-1102): turns on ANSI escape processing for standard output on a Windows 10+ console and does nothing elsewhere. It calls the runtime's `nurl_enable_vt` and hands it no memory, so a program can colour its output with no `unsafe` declaration of its own.

### Changed

- **Twelve examples are no longer `unsafe`** (AGORA-1102): `primordial`, `rule30`, `calculator`, `chaotic-aggressor`, `enigma`, `showcase`, `find`, `find_clone`, `ws_client`, `transport`, `jira_manager` and `distributed_map`, 30 `unsafe` fewer in all.
  - Their rows and pools are Vecs read with `vec_at` and written with `vec_put`.
  - Their byte scans go through bounds-checked `Slice u` views (`slice_of_str`, `slice_byte`, `string_bytes`) instead of `# *u` casts.
  - `calculator`'s and `enigma`'s trees are `( Box T )` enums instead of raw pointers.
  - `find` colours through `term_enable_vt`.
  - The eight that run offline print byte-identical output before and after. The four network clients build; they were not run here.
  - `rule30` is certified with every function proved.
