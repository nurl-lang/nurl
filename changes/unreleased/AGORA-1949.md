### Fixed

- **The payload that a match took out of a local option goes with the option when it
  is stored in a literal** (AGORA-1949). `?? o { T a → { : H k @ H { a 1 } … } F → {} }`,
  then `o` read, was a use after free in v0.106.0: the literal took the text, and the
  compiler thought it had a copy. So it was with a result, and with a `: ~` name given
  `a` on some runs and then pushed, stored or given to a `sink`. Refused now.
  Migration: store a copy, `@ H { ( mem_dup a ) 1 }`, or give `o` a new value before it is
  read again. A payload read by its number, `: String a . o 1`, is copied as before.
