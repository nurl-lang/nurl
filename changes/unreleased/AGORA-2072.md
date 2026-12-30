### Performance

- **No registration in the panic journal for a release that is never made** (AGORA-2072).
  Where a type's destructor may panic, a value handed on at once was still registered and
  taken out again: the compiler took the release beside it, asked for under a condition that
  is a constant no, for one that may run. It asks the constants first now. The servers have
  12 to 14 % fewer registrations, a function that hands on a `Shared` none; copying such
  a handle takes 19 % less time. Compile time is what it was.

### Fixed

- **An enum's payload copied into a block of its own does not leak it where two panics
  meet** (AGORA-2055): the copy of the next payload panics, and then the destructor of the
  one copied already. The block is in the panic journal while that destructor runs.
