### Fixed

- **A copy of a struct that is given a part of its own, and stored back, hands the
  part over** (AGORA-1925). `: ~ W y x  = . y g ( mk )  = x y`: with `x` an `inout`
  parameter, with the lines in a loop, or with `y` a copy of one of two structs,
  the copy released the part and `x` held it still.
- **What such a copy holds of its own is known to be the copy's** (AGORA-1925).
  Refused, where they were accepted and read freed memory: a name of the whole
  copy read after the part is replaced (`= z y  = . y g ( mk )`), a part of `x`
  read after the copy is stored back (`: ( Vec i ) z . x g  = . y g ( mk )
  = x y`), and `y`'s part read after `x`'s was handed away.
  The same where a join chose the part, `: ( Vec i ) z ? c . y g . x g  = x y`.
- `: ( Vec i ) z . y g  = . y g ( mk )  = x y` leaked the part `x` had.
- `= . y g . y g`, `y` such a copy, is no longer refused.
