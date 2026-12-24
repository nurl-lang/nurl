### Fixed

- **A `sink` parameter handed on under a second name is moved** (AGORA-1609).
  `: ~ String a e  ( vec_push [String] d a )`, `e` a `sink` parameter, gave the
  String to the Vec and left `e` usable: a later read of `e` was a use after
  free in safe code. It is refused, as it was for a local. Migration: read `e`
  first, or hand on a copy, `( vec_push [String] d ( mem_dup a ) )`.
- **A literal looks at the name it takes a value through** (AGORA-1609). `: ~ P a e  ( eat . e t )  @ X { a }`: the
  literal took the struct with the field the callee had released, and a read of it was a use after free in safe
  code. The same after `= . e t ( mk )`, and for an option, a variant or a returned literal. It is refused, as a
  read of `a` was.
- A binding given away through another name of it is reported as that, `its value
  was given away through another name of it`, where the message spoke of a match
  the program does not have.
