### Added

- **`nurl-cert` certifies a program with a module global set at start** (AGORA-1639). `: Mutex g ( mutex_new )` or `: ( Channel i ) g ( make )` alone made a whole program `unsupported`. The certificate covers the functions that make the globals, in the order they run, and `main` after them; two threads that share a global are covered by the race claim. What a global holds is never released, and the leak claim says so.
