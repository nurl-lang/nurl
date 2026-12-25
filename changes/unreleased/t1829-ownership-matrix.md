### Added

- **`tools/fuzz/ownmatrix.py`: who owns a value, against another compiler**
  (AGORA-1829). Twelve million small safe functions over a value's type, how it is
  reached, what it passes through, what takes it, what happens to its place
  afterwards, the block it is in and the way out. CI runs 19,000 others of them for
  each change of the compiler or the library, and fails when one is right with the
  base commit's compiler and wrong with the change; `ownmatrix.yml` compares 60,000
  with the last release each night.

### Changed

- **The weekly fuzz run starts at new seeds each week** (AGORA-1829). It ran the same
  programs, from seed 1, every time.
