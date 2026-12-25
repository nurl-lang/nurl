### Fixed

- **A payload with a destructor, out of an enum matched on the spot, is moved into a
  returned literal** (AGORA-1806). `?? ( mk ) { One a → { ^ @ E { a 1 } } … }` ran a's
  destructor before the caller read it, and so did `= o a` with `o` an `inout`
  parameter. Where the call lends the enum on some runs, both are refused.
