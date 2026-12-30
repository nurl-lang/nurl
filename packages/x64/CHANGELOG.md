# Changelog

## [0.1.1] — 2026-12-30

### Fixed

- `arena_new` gives no arena when `fault_stub` lies outside it: a fault would
  have gone on at an address that is not the arena's.

### Changed

- Every `unsafe` and `raw` function says why it is sound (`// SAFETY:`).

## [0.1.0] — 2026-12-23

### Added

- The encoder: integer instructions, BMI2 shifts, `rorx` and `mulx`, jumps with
  patching, scalar floating point in the SSE and AVX forms, FMA3, and
  padding for alignment.
- `src/arena.nu`: executable pages that are never writable where they run,
  patched while in use, and faults that come back to the code's owner.
- A test that has LLVM's disassembler read back an instruction of every
  form.
