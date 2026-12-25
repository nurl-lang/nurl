### Fixed

- **A value that cannot be copied is released once, whatever gives it back**
  (AGORA-1487). `= c ( id c )` of a struct that holds a `% Drop` value, or of an
  enum of one, released the value and went on reading it, and an `inout` enum
  leaked its old value. `= . w c ( id e )` and `= . w c ? k ( mk ) . w c` stored
  what they were only lent; those are refused now, as a literal's field was, and
  so is `= c ( kid c )`, a part of c's own value given to c. Of 1 250 generated
  programs, 261 read freed memory or left a value behind, and none does.
- **A `?` or a `??` whose every arm hands over a value of its own can be given to a
  `sink`** (AGORA-1487), when that value cannot be copied: `( eat ? k ( open a ) (
  open b ) )`. It was refused as a borrow.
- **An `inout` enum that cannot be copied takes a `sink` parameter over**
  (AGORA-1860): `@ set inout G z sink G x → v { = z x }`, G an enum whose payload
  has a `% Drop`. Both released it, and nobody released z's old value.
