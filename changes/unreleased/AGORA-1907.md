### Fixed

- **An import cycle that leads back to the main file under an alias, `$ ../main.nu m`, resolves `m::x`** (AGORA-1907): it is the main file's own `x`, under every spelling of the path (`./main.nu`, an absolute path; a link too, except in a compiler built for wasm32-wasi, which has no `realpath`).
- **A name through a module's alias was unresolved in a declaration `nurlc` reads a second time** (`m::T` in a generic's body or signature, a trait's method, a default argument) when the module had been imported before under another spelling.
