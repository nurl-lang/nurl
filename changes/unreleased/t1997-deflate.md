### Performance

- **DEFLATE is read 4 to 5 times faster, and written 3 to 9 times faster into
  17 to 27 % fewer bytes** (AGORA-1997). On one core of a Sapphire Rapids Xeon:
  a 1.7 MB stream of source text back into 6.5 MB 20.5 → 4.6 ms; the same text
  compressed 189 → 53 ms and 2.08 → 1.72 MB, a server log of 16 MB 525 → 146 ms
  and 5.67 → 4.30 MB. gzip, zlib, ZIP, PNG and permessage-deflate go through
  it. A 200-byte message is compressed in 14 µs instead of 115.
- `slice_u32_le`, `slice_u64_le` and their stores are one load or store,
  whatever is done with parts of the word next (they were four or eight byte
  loads that LLVM did not always put together again), and the views' checks for
  words and registers are one comparison instead of two.

### Added

- `deflate_at(src, level)`, and `gzip_compress_at` and `zlib_compress_at` heed
  their level, which they took and ignored: 0 stores, 1 is the fast one (6.5 MB
  of text in 21 ms), 6 the default, 9 the smallest.
