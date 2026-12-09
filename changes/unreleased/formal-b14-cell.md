### Added

- **formal: phase-B model of `Cell` (B14, `formal/B/Cell.lean`)**. The model is `stdlib/core/cell.nu`'s raw code on the provenance heap: a count block (`rcbox`) whose `RawBlock` names the bytes, shared by every copy of the handle. The count is the number of handles held, and no two count blocks share a byte block. Proven:
  - `cell_read_u8`, `cell_write_u8` and `cell_zero_fill` through a held handle succeed and touch only that handle's own live block. An offset outside `[0, bytes)` touches nothing (`B.cellRead_ok`, `B.cellWrite_ok`, `B.cellZeroFill_ok`).
  - `Cell_share` names the same bytes (`B.cellShare_ok`).
  - The last handle's `Cell_drop` frees the count block and the bytes, and no remaining handle names either. The heap refuses any later read, write, share or drop through the dropped handle (`B.cellDrop_ok`, `B.cellDrop_then`).
  - `cell_clone`'s copy has blocks of its own holding the same bytes (`B.cellClone_ok`).

  The model takes as given that a `RawBlock` of `n > 0` bytes is a block, never a null pointer with a size, which `raw_block` now guarantees (see Fixed). `B/COVERAGE.md` now lists 13 of `cell.nu`'s 15 functions as named.
