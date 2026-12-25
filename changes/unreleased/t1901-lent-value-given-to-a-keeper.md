### Fixed

- **A value that a call lends on some runs, with no copy, is refused by a function
  that releases it** (AGORA-1901). `: K y ( id ? c a ( mk ) )  ( keep y )`, where
  `keep` pushes `y` to a Vec of its own, released `a`'s value twice.
