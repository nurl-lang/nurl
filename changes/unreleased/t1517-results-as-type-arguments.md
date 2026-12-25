### Added

- **A result is a type argument** (AGORA-1517): `( Vec !String i )`,
  `( HashMap i ?!i String )`, `( vec_new [!i i] )`. Its words were counted as
  so many arguments, and the program was refused. A result whose value has no
  copy (a type with a `% Drop` of its own) is no type argument yet: put it into
  a struct, as the message says.

### Fixed

- **An option of an option is a type argument** (AGORA-1517): `( Vec ??i )`
  was refused for a field the program does not name, and `( Box ??i )` made
  a module that LLVM refused.
