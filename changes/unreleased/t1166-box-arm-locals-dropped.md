### Fixed

- **A value-bearing arm whose value is a Box drops its own Box locals**
  (AGORA-1166). `? c { : ( Box E ) sa ( mk 1 )  ( mk 7 ) } { … }` and the
  same in a `??` arm leaked `sa`: an arm keeps its locals past its exit
  when its value's type may hold an address of one of them, and a Box,
  `{ s ptr }` underneath, was read as a struct with a pointer field. A Box
  now holds an address iff its payload can, as a Vec does, so an owned
  Box value lets the arm's locals go; a lent one is still decided by the
  value's ownership bit.
