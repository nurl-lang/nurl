### Added

- **`tools/fuzz/ownmatrix.py`**: 850,000 small programs over who owns a value: its type, how it is reached, what it is handed to, what happens to its place afterwards, the block it is in and the way out. CI runs another 3,000 of them for each change of the compiler, and fails when one is right with the base's compiler and wrong with the change (`--base`); the weekly run compares 30,000 with the last release.
- **`tools/stdlib_generics.py`** compiles every generic function of the standard library, used or not, at a plain type, an owning one and one with no copy (AGORA-1549). A generic's body is checked only where a program instantiates it. `tools/stdlib_no_copy.txt` lists the 27 that refuse a type with no copy.

### Changed

- **An `OrdMap` holds values that have a destructor and no copy** (AGORA-1549). Every operation refused them.
- **`tools/stdlib_eager.sh` and the ownership matrix run LLVM's verifier** on what nurlc writes. clang does not, and compiles a module with a phi for a block that is no predecessor.
- **The weekly fuzz run starts at new seeds each week.** It ran the same range, from seed 1, every time.

### Fixed

- **A parameter may have its function's own name** (AGORA-1549). It was read with the function's result type: `@ c u32 c → i32 { ^ ? > c 5 … }` compared signed, `@ g u g → i` was IR that LLVM refuses, and `@ cnt ( Vec i ) cnt → i` was refused.
