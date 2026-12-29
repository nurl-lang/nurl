### Added

- **`fs_match_prefix` and `fs_match_suffix`** (std/fs.nu): how much of a text a pattern takes
  from its front or its end, the shortest or the longest: what a shell's `${x#p}`, `${x##p}`,
  `${x%p}` and `${x%%p}` cut off (AGORA-2037).

### Fixed

- **`fs_match`, `fs_match_glob` and `fs_glob` take at most the name's length times the
  pattern's** (AGORA-2037). A mismatch went back to every `*` in turn: with five stars and a
  name of 100 bytes that does not match, 4.7 billion instructions; it is some thousands.
  What matches is the same.
- **nurlbox 0.6.0**: `sh` runs functions from `eval` and `.`, comes back from
  `"$(echo "a b")"`, expands here documents and ends a name where a quote ends;
  `${x##p}`, `cut` with many fields, `sort -n`, variables and functions cost in proportion
  (AGORA-2037).
- **nurldb 0.4.1**: `LIKE` with several `%` (AGORA-2037), and a row updated many times in one
  transaction (AGORA-2045).
- **lua 0.1.2**: tables with fractions or multiples of 2³² as keys, long chains of operations,
  `table.insert` and `table.remove` in the middle (AGORA-2041).
- **nurl-lsp** reads a file of many declarations in time proportional to it, at each keystroke:
  8 000 functions 2 088 M instructions before, 84 M now (AGORA-2037).
- **gguf 0.7.6**: a file of n keys or n tensors opens in time proportional to n (AGORA-2046).
