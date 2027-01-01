### Fixed

- **nurl-cert 0.33.41 validates no LLVM in which a caught panic loses a closure's environment** (AGORA-2251), nor one where a value is in two places: a new value released for the old one it was put over, or a field that keeps what a slot took.
