### Fixed

- **A slice literal handed straight to a call is released after it**
  (AGORA-1616). `( sum 0 [i | 1 2 3] )` leaked the literal's buffer, and what a
  literal of Strings held, each time; bound to a name first, or handed to a `sink`
  parameter, it did not.
