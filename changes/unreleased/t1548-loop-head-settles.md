### Fixed

- **A loop that copies what its containers hold compiles** (AGORA-1548). The
  ownership check runs a loop's rounds until nothing changes. Where a value
  held one loan at more than eight places, the check held it at the place above
  them instead, and the next round gave the places back: for some small, valid
  programs the two took turns and the compiler never ended. A loop's head now
  keeps what it holds at a place for every place below it.
