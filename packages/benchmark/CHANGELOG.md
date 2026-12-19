# Changelog

## [0.1.11] — 2026-12-19

Requires NURL 0.73.0.

### Changed

- README.md follows the package documentation skeleton and describes the CSV benchmark as it runs (`sort_by` over packed keys). The description no longer lists a matmul benchmark the suite does not have.
- Comments in `src/suite.nu` describe the key extraction and sort as implemented. No code changed.

## [0.1.10] — 2026-10-21

### Fixed

- **`csv sort 1M×8` did not compile.** The timed closure captured both the work Vec, which
  `sort_by` changes, and a view of it taken outside, two names for what the sort moves, which
  the borrow checker refuses. The view is taken inside the pass; the work is the same.

## [0.1.9] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/benchmark/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.1.8] — 2026-10-14

### Changed

- No function is `unsafe` any more (11 were). The CSV keys are read from
  each cell's checked view, and the packed keys are sorted by the
  standard library's `sort_by` instead of a hand-written pointer
  quicksort: `csv sort 1M×8` takes 58 ms a pass where it took 78.

## [0.1.7] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.1.6 does not compile under 0.72.0. The functions that do are
declared `unsafe`. Text is decoded through a bounds-checked `Slice`
(`utf8_decode_at`), where `utf8_decode_n` took a raw pointer and a
caller-given length. No change in behaviour.

## [0.1.6] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.1.5 does
not compile under 0.71.0.

## [0.1.5] — 2026-10-03

Requires NURL 0.69.0.

Nothing is released by hand any more.

- The CSV table in the `csv sort 1M×8` setup is a `CSVTable` value, not a
  `*CSVTable`: `stdlib/ext/csv.nu` made it a self-releasing handle that its
  last owner drops. The setup that parses it and extracts the sort keys is
  its own function, so the million-row table is dropped when that returns —
  before the timed sort allocates — with no `csv_table_free`. The CBOR
  benchmark's source document is built the same way.
- Every `string_free`, `vec_free`, `vec_free_with`, `json_free`, `rng_free`
  and `bench_result_free` call (36) and the private `__bench_free_args`
  helper are gone. `BenchRow` is a plain value its owner drops;
  `bench_row_free` is an optional early release.
- Same rows, same allocations per operation, leak-free under LSan. With
  every benchmark body run a fixed number of times, the instruction counts
  are unchanged (±0.01 %) except the CSV setup (+0.24 %, untimed): three
  strings per generated row are dropped at the end of the loop body instead
  of released by hand, and the compiler guards that drop with a run-time
  ownership flag (reported upstream).

## 0.1.4

The benchmark body's closure environment is no longer freed by hand; NURL 0.67.0 owns and drops it (#1141).

## 0.1.3

`bench_row_free` now takes a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.1.2 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.
