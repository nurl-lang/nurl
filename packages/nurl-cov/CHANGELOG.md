# Changelog

## [0.3.4] — 2026-12-29

### Performance

**Reading a program's coverage takes time in proportion to the program**
(AGORA-2056). In millions of instructions, `nurl-cov report` with every output:

- 2,000 instances of a generic function: 5,881 → 101. All their blocks are on
  the function's lines, and each looked for its neighbours among all of them. A
  line is counted one function at a time now, and the search that drains the
  cycles of a line goes on where a cycle broke.
- a program of 400 source files: 3,232 → 123. For each file all functions were
  walked; each function's data was looked up from the first function on.
- a function of 2,000 branches: 388 → 34. Each block read all rows of its
  function for its last line.
- a source file of 20,000 lines: 677 → 138. The whole text was measured for
  each line.

What it says is the same, byte for byte. `tests/scaling.sh` counts four of these
at n and at 4n.

## [0.3.3] — 2026-12-23

### Performance

- **Folding a test binary in takes time in proportion to the binary**
  (AGORA-1426). Each branch and function searched all those of its file so
  far.

## [0.3.2] — 2026-11-20

### Fixed

- `__g_index_build` no longer frees the six chain vectors by hand before
  they are made again: each `=` releases the old vector once the new one
  exists, so a panic in between leaves no emptied field behind. The
  compiler now refuses that shape (AGORA-929).

## [0.3.1] — 2026-11-09

### Fixed

- The coverage files LLVM 23 writes are read. LLVM 23 raises every GCOV
  version below GCC 11.1 to `B11*`, and the reader took only GCC 4.8's
  `408*`, so with clang 23 every report failed with "unsupported GCOV
  version". It now reads both layouts and what lies between them: GCC 8's
  `has_unexecuted_blocks` header word, the function's `artificial` word,
  columns and end line, and BLOCKS as one count (bounded by the file's
  size); GCC 9's compile directory and the run count in the object
  summary. The gcov-style listing prints `Programs:` only for the layouts
  that have a program summary, as `llvm-cov gcov` does. A data file in
  another layout than its notes is refused, and so is GCC 12's, which
  counts record lengths in bytes. `gcov_version` tells which layout a file
  has.

## [0.3.0] — 2026-10-14

### Changed

- No `unsafe` code is left (103 functions in 0.2.3).
- `gcov_read` builds the object as a plain value and freezes it in an
  `Arc` once it is read and solved: every accessor reads it in place,
  without a lock and without the raw pointer `__GcovObj_ptr` handed out.
  `gcov_new` and `gcov_solve` are gone; `gcov_read` is the constructor.
- The `.gcno`/`.gcda` word readers take a bounds-checked `( Slice u )` of
  the file instead of a raw pointer.
- `LineTab` is built the same way, frozen after `lines_build`. Its columns
  are read with `linetab_exists_at`, `linetab_count_at`, `linetab_br_at`,
  `linetab_fn_at` and the row counts `linetab_lines`, `linetab_br_rows`,
  `linetab_fn_rows`. The old `linetab_exists`/`_count`/`_br`/`_fnrow`
  returned a column as a `Vec`, which out of a shared table is a copy of
  the column per call — and the callers asked once per line.
- `Cov` is a plain value instead of an `Arc` handle: `cov_add_object`,
  `cov_keep_only`, `cov_sort` and `cov_file_idx` take it `inout`.
  `cov_keep_only` filters in place with `vec_retain`.
- `report_display` returns an owned `String` instead of a view into the
  middle of its argument.

Output is byte-identical to 0.2.3: the llvm-cov differential and 201
truncated or corrupted coverage graphs give the same bytes and exit codes
from both. Same speed: 0.88 s against 0.92 s on the largest of them.

## [0.2.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.2.2 does not compile under it.

### Changed

- `Cov`, `GcovObj` and `LineTab` keep their state in an `Arc`
  (stdlib/std/arc.nu) instead of an `rcbox`. The share and drop hooks are
  ordinary safe functions — the Arc does the counting — and so are the
  constructors that build one from a whole value; every copy is still the
  same state, and its last owner releases it.
- 3 fewer functions are `unsafe` than in 0.2.2.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.

## [0.2.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.2.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. Bytes of a string are read through a bounds-checked
`Slice` of it (`slice_of_str`, `slice_byte`), where `nurl_str_at`
trusted the length its caller passed. No change in behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.2.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.2.0 does
not compile under 0.71.0.

## [0.2.0] — 2026-10-03

Requires NURL 0.69.0.

Nothing is released by hand any more.

- `GcovObj`, `LineTab` and `Cov` are handles instead of `*T` pointers:
  every copy is the same object and the last owner releases it.
  `gcov_read` → `!GcovObj GcovErr`, `gcov_new` → `GcovObj`, `lines_build`
  → `LineTab`, `cov_new` → `Cov`; every function that took the pointer
  takes the handle. New lent accessors for code outside the modules:
  `linetab_maxline`, `linetab_exists`, `linetab_count`, `linetab_br`,
  `linetab_fnrow`, `cov_objects`.
- `gcov_free`, `linetab_free`, `cov_free` and `runresult_free` are optional
  early releases; every redundant release in the library, the CLI and the
  tests is gone. `nurl-cov gcov` on a 940 KB notes file runs 9.8 % fewer
  instructions, `nurl-cov report` 16.7 % fewer (same output).

## 0.1.0

First release: a test-coverage mapper for NURL, reading the compiler's
GCOV coverage graphs in pure NURL.

The toolchain has been able to *produce* coverage data since 0.53.0 —
`nurlc --coverage=PREFIX` emits the metadata LLVM's GCOV pass needs — but
reading it meant `llvm-cov`, and nothing turned it into an answer about a
package's test suite. This does both: it reads `.gcno` and `.gcda` itself,
and it drives a package's tests end to end.

**Why the numbers can be trusted.** `nurl-cov gcov` prints the annotated
listing in gcov's own format, and the test suite diffs it byte for byte
against `llvm-cov gcov -b -c -p` over programs from the compiler's own test
corpus — every line count, every branch outcome, every percentage. A
coverage report is a claim nobody can check by hand; two independent
readers of the same two files agreeing is what makes it checkable.

**A line is not the sum of its blocks.** A condition and the two arms it
guards all carry the same source line, and adding them reports a line
running three times as often as its function was entered. The count is the
traffic entering the line's blocks from outside them, plus what goes round
in circles inside them — the second half is what makes a one-line loop
report its iterations rather than its single entry. The first
implementation here added blocks up, and it was wrong on every `?` in the
language.

**Dead-code elimination hides exactly what coverage is for.** A function
nothing calls is removed before it can be counted, so the report omits the
gap instead of reporting it. Builds pass `--no-dce`; on a four-function
sample that one flag moved the score from 88.9% to an honest 72.7%. The
build driver could not forward the flag at all, which is fixed in the
toolchain rather than worked around here — hence the 0.67.0 requirement.

**The solver is gcov's, not an equivalent.** An iterative fixed point over
the same equations agrees with gcov on ordinary functions and disagrees on
anything that forks or exits abnormally, where it shows up as a percentage
quietly a few points wrong. This implements the edge propagation gcov
itself uses, synthetic exit-to-entry arc included.

**The reader is handed files it did not write.** A fuzz sweep over
truncations and byte flips of a real pair found a hang and twelve
segfaults, all the same mistake: a number taken from the file and used
without a bound.

  * A flipped byte named source line 1970155382. The per-line tables are
    indexed BY line number, so the reader sized a table from it. Anything
    past sixteen million is now a malformed file, not an allocation.
  * Another turned a string's word count into 738 million, and the read
    walked that far past the buffer. Every string span is now bounded by
    the record it sits in.
  * Another named a block the function does not have. An arc pointing
    outside the block table leaves the walk that solves the flow unable to
    mark where it has been, and it loops — a hang rather than a wrong
    number, which is the worse of the two. Block numbers are checked at
    parse time, as gcov checks them.
  * And a function's own checksums are now checked against the notes,
    which is what catches a notes file corrupted after its build stamp was
    written.

645 cases per seed over five seeds, no crash and no hang; every case above
is a regression test, and the suite runs a deterministic sweep of its own.

The same sweep turned up two things worth having anyway: the propagation
walk kept a count of the arcs it had consumed and re-walked the chain to
find the next one, which is quadratic in a block's degree, and the edge
index leaked the six empty vectors it replaced.

Output: a summary table, the uncovered line ranges and the functions
nothing called, an LCOV tracefile, one self-contained HTML page, JSON, and
`--fail-under` as a CI gate.
