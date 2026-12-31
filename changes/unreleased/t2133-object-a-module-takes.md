### Fixed

- **`--no-dce`: a module that takes a trait object compiles in a program that makes
  none** (AGORA-2133): `@ f %Shape d → i` in an imported file was written before the type
  `%dyn.Shape`, and clang refused it. Nothing changes where functions are compiled on
  demand.
