### Fixed

- **A `% Drop`'s `drop` is checked against the signature it is called
  with** (AGORA-1442). The compiler calls `drop` with the value that is
  being released and takes no result, but accepted any signature: an
  `inout` receiver read the value as an address (a heap overflow in safe
  code), a receiver of another type got the value's words, a second
  parameter read a register no one set, and a result leaked. Each is
  refused now, and the message gives the signature to write:
  `@ drop T self → v { … }`, by value or `sink`.
