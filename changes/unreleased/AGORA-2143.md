### Fixed

- **`std/zstd` could write a frame that does not decode** (AGORA-2143), at every
  level, since 0.107.0: where a block of more than 2,000 matches had one behind
  130 to 250 literals that was as long and 128 to 256 KiB back, 64 bits waited to
  be written where 63 may. Decoders refuse such a frame (`ZstdCorrupt`), so
  nothing was read wrong, but its text is lost. Check what 0.107.0 or 0.107.1
  compressed while the original is there: `zst t FILE…`.
