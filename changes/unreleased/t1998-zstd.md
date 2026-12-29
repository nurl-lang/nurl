### Changed

- Zstandard is written 4 to 5 times faster at the default level and read 2.5 to
  3 times faster; messages of up to a kilobyte are written 4 to 15 times faster
  and read 2 to 8 times. The levels go in steps now: 1 to 4 look in two tables
  of hashes, 5 to 12 walk chains of earlier places, longer ones the higher the
  level, and 13 and up keep their parser. On 6.5 MB of source text level 3
  makes 1.78 MB in 30 ms (it was 1.69 MB in 150 ms) and level 5 1.61 MB in 90;
  on 16 MB of log lines level 3 makes 4.52 MB (it was 4.95 MB). An encoder
  takes 8 to 11 MB less memory (AGORA-1998).
- The Zstandard decoder refuses a block that makes more than 128 KiB, a frame
  that declares more bytes than its input could make, and the four streams of
  a block's literals that do not each make their quarter, as the format says.

### Added

- `xxh64_slice(view, seed)` in `std/hash_xxh64.nu`.
- `slice_copy_back` in `core/slice.nu`: a match of an LZ format, which may
  overlap what it is copied from.

### Removed

- `zstd_seq_stats`, which kept counts of the last frame read in globals, and
  `xxh64_ptr`; `xxh64_slice` takes its place.

### Fixed

- A Zstandard block that went out as it is could leave the encoder with offsets
  that the decoder had not seen, and a later block could then refer to them.
- Above 128 MiB of input a match could reach back further than the frame's
  window.
- `zstd_encode_at` made a frame that does not decode where a match went on into the
  next block with the same offset and no literal between, and from level 13 up
  also where a later round of the parse came by a place that the first had jumped
  over: one text in a few hundred of long runs and short patterns.
