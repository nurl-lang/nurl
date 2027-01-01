### Added

- **nurl-cert checks a function that gives an owner's field a name**
  (AGORA-2252), `: ( Vec String ) l . b lines`, and then reads it, loops over
  it or grows it. Every such function was assumed, and
  so was one that copies a field of plain numbers, `: Mode m . cfg mode`.

### Fixed

- **nurl-cert no longer refuses a program that appends text to a matched
  payload and reads it after** (AGORA-2167):
  `?? o { T r → { ( string_push_str r `bc` ) = n ( string_len r ) } … }`.
