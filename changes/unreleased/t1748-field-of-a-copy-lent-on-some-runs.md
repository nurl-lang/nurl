### Fixed

- **A struct that borrows, given a field of its own, may stand beside a binding
  that a call's result goes back to** (AGORA-1748). `: ~ P b q  = . b c v  = out
  ( joined b out )`, `out` a String, compiled to invalid IR ("invalid
  getelementptr indices").

### Security

- **A field stored into a copy that borrows on some runs only is released
  once** (AGORA-1748). `: ~ P b ( id q )  ? c { = b ( mk ) } {}  = . b a v`:
  where no arm ran, `v` was released by nobody, and what had read `. b a`
  released the value `q` still held. A binding that read the field of a lent
  copy through a call or a `?` did so as well.
- **A payload given away is not handed back by an arm** (AGORA-1748).
  `?? l { T a → { ( eat a )  ^ ? c a y } … }`, of a type with no copy, returned
  a value that `eat` had released.
- **A value with no copy that a call lends on some runs only is not stored in a
  field** (AGORA-1748). `: ~ N b ( id q )  ? c { = b ( mk ) } {}  = . h v b` ran
  the destructor of `q`'s value twice.

### Changed

- **A closure gives no field of a borrowed copy a new value** (AGORA-1748).
  `: ~ P b p  : ( @ v ) set \ → v { = . b a ( mk ) }` leaked the value it
  stored. Nor a field of a binding whose value was moved. Migration: make `b` a
  value of its own, `( mem_dup p )`, or store through the owner.
