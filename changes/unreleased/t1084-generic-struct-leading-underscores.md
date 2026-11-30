### Changed

- **A generic struct whose name starts with `__` is refused** (AGORA-1084).
  An instance is spelled `Name__arg`, and the compiler reads the spelling up
  to the first `__`: the instances of `__Guard [A]` were not `__Guard`'s, so
  its `__Guard_drop` (and `_clone`) hooks never ran — not at scope exit, not
  on a panic's unwind — and nothing said so. Now the declaration is refused
  with the reason. Nothing in the repository declared one; a program that
  does renames it to start with a letter (`Guard`). Compiler test
  `diag_generic_struct_name_starts_with_double_underscore`.
