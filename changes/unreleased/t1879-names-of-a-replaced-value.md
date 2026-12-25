### Fixed

- **A second name of what a call lent ends with the value it reads**
  (AGORA-1879). `: H v ( id a )  : H z v  = a ( mk )`, H a type with no copy: z
  read what the store had released. v was refused there, and z is now. The same
  for a third name, a name given it by `=`, and `: H z { ( id a ) }`.

### Changed

- **More names go on past a store over their owner** (AGORA-1879).
  `: ~ H v a  : H y ( id a )  = a ( mk )`: v takes the old value on every run, and
  y reads it there. `= v ? c a o  = a ( mk )  ( us v )`: v takes it where the arm
  named a. Both were refused.
