### Fixed

- **What a call lends of a parameter stays the parameter's, by every name**
  (AGORA-1843). `: String z ( id a )  ( vec_push [String] l z )`, `a` a parameter and
  `id` a call that hands its argument back, leaked a temporary given for `a`; through a
  second name, `: String y z`, the vector took the caller's own value and both released
  it. The vector is handed a copy, and the caller keeps `a`.
- **An option around what a call lends of a `sink` parameter does not leak**
  (AGORA-1843): `: String b ( id a )  ^ @ ?String { T b }` hands `a`'s value back.
