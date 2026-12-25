### Fixed

- **An option or a result with no copy out of an enum in a temporary is not
  released twice** (AGORA-1887). `?? ( make ) { V a → ( vec_push [?H] y a ) … }`:
  the Vec and the enum both released it. It is refused, as an H is.
