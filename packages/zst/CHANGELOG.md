# Changelog

All notable changes to `zst` are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the version
scheme is [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.4] — 2026-12-29

### Changed

- The codec under it is new: level 3 writes 4 to 5 times faster and frames are
  read 2.5 to 3 times faster. The levels from 1 to 12 go in steps, where 2 to 12
  were all the same; the README says what each does. (The codec is the
  standard library's, so this comes with a toolchain newer than 0.106.0; with that
  one the package builds, and writes what 0.2.3 did.)

### Fixed

- Two faults of the encoder made a frame that does not decode, one text in a few
  hundred of long runs and short patterns: at levels 5 to 12 where a match goes
  on into the next block with the same offset, and at 13 and above there and where
  a parse came by a place that its first round had jumped over.

## [0.2.3] — 2026-10-14

Requires NURL 0.73.0 (grammar v2.9 `raw`, `slice_window`, `file_is_open`).

### Changed

- `zst i` (inspect) reads the file through a slice: past the end of a truncated file it reads zeros instead of memory beyond the buffer. No function is `unsafe` any more.
- 4 fewer functions are `unsafe` than in 0.2.2 (0 left).

## [0.2.2] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.2.1 does
not compile under 0.71.0.

## [0.2.1] — 2026-10-03

### Changed

- Nothing is released by hand any more: every `string_free`, `vec_free`,
  `vec_free_with` and `args_free` call (49) and the private
  `__free_strvec` helper are gone — the compiler drops the input and
  output buffers, report strings and the argument parser at the end of
  their scopes. Round trips, interop with the reference CLI and every
  error path behave as before, leak-free under LSan; compress, decompress,
  test and inspect run the same instructions (±0.1 %).

## [0.2.0] — 2026-08-17

### Changed

- Levels 13–19 run an optimal parse: a priced shortest path over each
  block, repriced from its own choices until the cheapest round wins.
  On a 200 kB text corpus level 19 now beats `zstd -19` outright
  (55 837 vs 55 938 bytes); on 100 kB of dictionary text it lands
  0.5 % short (24 903 vs 24 781). Level 19 costs real time — a
  fraction of a megabyte per second, the same trade the reference's
  top levels make.
- Multi-block frames now use the format's repeat modes when they pay:
  a sequence table or Huffman tree from the previous block is reused
  (mode 3 / treeless) whenever re-sending one costs more than it saves.

## [0.1.0] — 2026-08-17

First release.

### Added

- `c` / `d` — compress and decompress files, or stdin to stdout when no
  file is named. Byte-clean: NUL bytes survive the pipe.
- `t` — verify a file: structure, declared sizes, and the XXH64 content
  checksum. A flipped bit, a truncated frame or a reserved block type is
  reported by name, never decoded into plausible data.
- `i` — inspect: the anatomy of every frame and block. Per block: the
  type, how the literals were coded (raw, RLE, Huffman in one or four
  streams, or a tree repeated from the previous block), the sequence
  count, and the mode of each of the three sequence tables (predefined,
  FSE, RLE, repeat). Reads any Zstandard file, whoever wrote it.
- `b` — bench: compression and decompression throughput on this machine,
  best of N.
- `--max BYTES` on decompression, because a small frame can legally
  declare a very large content size.
- Refusal to overwrite an existing output file without `-f`, and never
  deleting an input file at all.

### Notes

- Built on `stdlib/std/zstd.nu` (pure NURL, RFC 8878). No libzstd; this
  binary links libc and nothing else.
- Interoperability with the reference `zstd` CLI is checked in both
  directions by `tools/zstd_gate.sh` in the compiler repository: 1020
  reference frames decode byte-identically, and 1932 frames produced
  here pass `zstd -t` and decode back through `zstd -d`.
- Dictionaries are not supported; a frame that names a dictionary ID is
  refused rather than decoded incorrectly.
