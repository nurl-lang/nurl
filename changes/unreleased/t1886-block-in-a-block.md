### Fixed

- **`= z { { a } }` moves a's value to z, as `= z { a }` does** (AGORA-1886).
  Code generation moved it and the check did not say so: a read of a after z's
  next value read freed memory. It is refused.
