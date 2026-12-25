### Fixed

- **A second name of a parameter goes where the parameter does** (AGORA-1473).
  `: String k p  ( vec_push [String] v k )` put the caller's value into the Vec,
  and both released it. The function takes `p` over there, as with
  `( vec_push [String] v p )`: the caller's argument moves into the call, or a
  copy of it does, `( f ( mem_dup s ) )`.
- **What a call lends is not given to an owner** (AGORA-1473). For a value with no
  copy, `= . g f ( same p )`, `same` handing its argument back, and a literal
  that a `sink` takes, `( eat @ G { k 1 } )` with `: H k ( either a c )`, released
  what its owner still held. Both are refused, as `@ G { ( same p ) 1 }` is. And
  `: String k ( same a )  ( eat @ G { k 1 } )` leaked `a`'s value beside the copy.
