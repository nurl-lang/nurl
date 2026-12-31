### Added

- **`Atomics` in `std/atomic.nu`** (AGORA-2187): many words that threads share, side
  by side in one block of 8 bytes each (`atomics_new`, `_len`, `_load`, `_store`,
  `_add`). An `Atomic` takes a block of its own, some 40 bytes.
