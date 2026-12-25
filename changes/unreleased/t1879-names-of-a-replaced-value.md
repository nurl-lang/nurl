### Fixed

- **A name of a block that ends in a call's lend ends with the value it reads**
  (AGORA-1879). `: H z { ( id a ) }  = a ( mk )`, H a type with no copy: z read
  what the store had released. It is refused, as `: H z ( id a )` is.

### Changed

- **More names go on past a store over their owner** (AGORA-1879).
  `: ~ H v a  : H y ( id a )  = a ( mk )`: v takes the old value on every run, and
  y reads it there. It was refused.
