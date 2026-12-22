### Fixed

- **A struct of one pointer with a `% Drop` of its own is dropped as an enum's
  payload** (AGORA-1459). Its destructor never ran there, and what it released
  leaked. A handle whose module defines `S_drop` was dropped there except when
  its pointer was null; now its hook runs then too, as it does anywhere else.

### Performance

- **A `HashMap`, a `Set`, a `Deque` or any other value that is one pointer
  inside structs lies in an enum itself** (AGORA-1459), as a `String` and a
  `Vec` do. It was put into a heap block of its own: one allocation, one
  release and one more read each time.
