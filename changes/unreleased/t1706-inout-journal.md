### Fixed

- **A panic after a call that changes a field of an `inout` parameter runs
  the caller's destructor** (AGORA-1706). A function that gives a struct
  field of its `inout` parameter a new value ended the caller's registration
  of that binding, so a panic later in the caller, caught by `recover`,
  dropped nothing: the value leaked, and what its `% Drop` gives back (a
  connection, a transaction, a file) stayed taken.
