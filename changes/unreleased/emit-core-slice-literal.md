### Fixed

- **`--emit-core` refused a slice literal of owners that `nurlc` compiles** (`[String | s t]` where an element needs a copy its type does not have at that place): the walk makes no ownership refusal there, the engine does. `nurl --certify` stopped at such a program.
