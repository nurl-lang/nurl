### Fixed

- **A variant whose payload is an option or a result of plain words (`: | E { None Two String ?i }`) links** (AGORA-1968). nurlc accepted the program, and clang refused the module: `expected '(' in function argument list`.
