### Fixed

- **A panic in the closure of `par_map_index` is the caller's to `recover`** (AGORA-2158), whichever thread it was raised on. With more than one thread it ended the process, and with one it did not: a server that calculates on several threads for a request ended for one bad item. The caller gets it when every lane is done; of several, one. Where nobody has a `recover`, the process ends where the panic was raised, as before.

### Added

- `recover_active` in `stdlib/std/panic.nu`: would a panic raised here be caught? For a library that does part of its caller's work on another thread.
