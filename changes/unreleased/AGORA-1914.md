### Fixed

- **`= s s` is no new value for `s`** (AGORA-1914). After
  `: ?H k ? c ( idoh s ) ( mk 5 )  = s s`, `k` was taken for the owner of what
  `s` held: `( eat k )` was accepted, and `k` and `s` both released the value. It
  is refused, as it is without `= s s`. For a `String`, `( eat k )` is given a copy.
- **A block that ends in a lending call lends what the call does** (AGORA-1914):
  `: ?H k { ( idoh s ) }` is `: ?H k ( idoh s )`. A callee that keeps `k`,
  `( vec_push [?H] v k )`, released it twice, and is refused.

### Changed

- **`: ?H k { ( idoh s ) }  = s ( mk 22 )  ( eat k )` is refused**, for a type
  that cannot be copied, as `: ?H k ( idoh s )` already was (AGORA-1914).
  Migration: give `eat` the owner, `( eat s )`, before `s` is given its new value.
