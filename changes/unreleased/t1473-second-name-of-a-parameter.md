### Fixed

- **A second name of a parameter is copied where a callee keeps it**
  (AGORA-1473). `: String k p  ( vec_push [String] v k )`, `p` a parameter the
  function only reads, put the caller's value into the Vec, and both released it.
  The Vec is given a copy, as a literal's field already was; where the function
  takes `p` over, the value itself goes.
- **What a call lends is not given to an owner** (AGORA-1473). For a value with no
  copy, `= . g f ( same p )`, `same` handing its argument back, and a literal
  that a `sink` takes, `( eat @ G { k 1 } )` with `: H k ( either a c )`, released
  what its owner still held. Both are refused, as `@ G { ( same p ) 1 }` is. And
  `: String k ( same a )  ( eat @ G { k 1 } )` leaked `a`'s value beside the copy.
