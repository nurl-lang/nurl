### Fixed

- **A closure's second name may be given another closure** (AGORA-1891).
  `: ~ ( @ i ) z a  = z ( mk )  ( a )` released `a`'s environment at the `=`, and
  `a` was called after it: a use after free, in v0.105.0 too.
