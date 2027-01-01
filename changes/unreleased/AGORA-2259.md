### Fixed

- **nurl-cert 0.33.40 no longer refuses a loop that keeps its elements**
  (AGORA-2259): `~ x a { ( vec_push [String] u x ) }` and a struct made of `x`
  there. nurlc copies the element, and the term the checker reads has the copy
  now.
