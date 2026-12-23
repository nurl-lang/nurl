### Added

- **`tools/fuzz/ownmatrix.py`**: 850,000 small programs over who owns a value: its type, how it is reached, what it is handed to, what happens to its place afterwards, the block it is in and the way out. CI runs another 3,000 of them for each change of the compiler, and fails when one is right with the base's compiler and wrong with the change (`--base`); the weekly run compares 30,000 with the last release.

### Changed

- **The weekly fuzz run starts at new seeds each week.** It ran the same range, from seed 1, every time.
