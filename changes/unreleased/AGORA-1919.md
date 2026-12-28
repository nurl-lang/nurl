### Fixed

- **An `inout` parameter of a struct with no copy takes back its own value**
  (AGORA-1919). `= c ( id c )` and `= c ( maybe_new c n )`, `c` an `inout`
  parameter of a type with a `% Drop`, were refused; the same lines were accepted
  for a local, and for an enum. The old value is released on the runs where the
  call made a new one. `= d ( id c )`, for another place, is still refused.
