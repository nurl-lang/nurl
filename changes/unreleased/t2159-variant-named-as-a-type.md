### Changed

- **A variant and a type may not have one name** (AGORA-2159). `: | Moves { Place Turn }`
  beside a struct `Place` ran where the struct was declared first, and was a module
  clang refused where it came second: `@ Moves { Place }` was read as a value of the
  struct. Both orders are refused now, at the variant, naming the type's place, as a
  function and a type of one name are. Rename one of the two.
