### Added

- **An arm over an integer may name a constant, and several values**
  (AGORA-1540): `?? op { PING → … 1 | 2 | PONG → … _ → … }` with
  `: i PING 9` at the top of a file.
- **A constant may be computed from constants above it** (AGORA-1540):
  `: i MB * KB KB`.

### Changed

- **A number that an earlier arm takes is an error in a later one**
  (AGORA-1540): that arm was never taken. Migration: remove it.
- **A constant that has no value in its type is an error** (AGORA-1540).
  `/ 4 0` was 0, `* 99999999999 99999999999` wrapped, `<< 1 64` was whatever
  the machine gives, and `: u C * 100 100` was 16. Migration: write a value
  the type holds, or declare a wider type.
