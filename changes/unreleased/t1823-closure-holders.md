### Fixed

- **Breaking: a value that owns nothing but a closure is owned like any other**
  (AGORA-1823). `: Ch { ( @ i ) f }`, a struct with a callback, or an option of a
  closure, was taken for a value with nothing to release by the ownership check,
  and released by the code all the same: `: Cx a ( around q )  : Cx b ( around q
  )`, `around` putting its parameter into the struct it returns, freed the
  callback twice. A value given away so is gone now, and a later use refused; to
  keep it, hand on `( mem_dup q )`.
- **A `: ~` closure given a new one in an arm keeps it** (AGORA-1823): `: ~ ( @ i
  ) r c  ? k { = r ( mk ) } {}  ( r )`, `c` a parameter, called a closure the arm
  had released.
- **A struct that a call lent on some runs only, handed to a `sink`, is copied
  there** (AGORA-1823), as a Vec is; what it was lent from was released twice.
- **A call's result that owns something and holds a view**, given at once to a
  call that may hand it back, is released where it is not (AGORA-1695).
- **An option's `F` beside a parameter in a returned literal gives nothing away**
  (AGORA-1823): `^ @ W { t @ ?String { F } }` lends `t`, as the code always did;
  the ownership check took the argument for given away and refused its next use.
