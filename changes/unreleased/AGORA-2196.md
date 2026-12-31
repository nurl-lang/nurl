### Changed

- **zstd's levels 13 to 19 (std/zstd) write other bytes than before**, and fewer
  of them as a rule (AGORA-2196): up to 4.5 % less for JSON, source, prose and a
  program. Any decoder reads them, as before.

### Performance

- **`zstd_encode_at` at the levels 13 to 19 is 1.5 to 6 times as fast**
  (AGORA-2196): 27 MB of JSON at level 19 take 42 seconds, not 241, and 111 MB of
  memory; the C library takes 26 seconds for a result that is 1.7 % larger. The
  matches come from a search tree in place of a chain, a block starts with the
  prices that the one before it has come to, the parses after the first look at the
  matches that it found and not at the text again, and they stop when they no longer
  take anything off.
