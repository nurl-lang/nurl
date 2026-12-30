### Fixed

- **nurl-cert 0.33.7 proves programs that hand an element of a `Vec` to a
  function that changes it** (AGORA-2101): `?? ( vec_get v 0 ) { T x → { ( grow
  x 7 ) } … }`.
