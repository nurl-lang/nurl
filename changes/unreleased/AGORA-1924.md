### Changed

- **A binding whose type owns something, named as an argument, is read when the call
  runs, whatever the callee takes** (AGORA-1924). For `( eat x { = x ( mk 9 ) 4 } )`
  a `sink` parameter, an enum and an option were given the old value and every
  other parameter the new one. All are given the new one now, as the checker had it. *Migration:* where the
  old value is meant, bind it first: `: K old x  ( eat old { … } )`. That moves a
  value with no copy out of `x`: what the later argument reads of `x` is read in
  front of that line. A number is read where it stands, as before.

### Fixed

- **`( eat x ( put x 1 ) )`**, `eat` taking `x` over and `put` giving it a new value,
  handed `eat` a value that `put` had released (AGORA-1924).
