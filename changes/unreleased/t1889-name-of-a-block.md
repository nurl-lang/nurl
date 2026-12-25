### Fixed

- **`: H z { a }` borrows a's value for a type with no copy too** (AGORA-1889).
  z released it where its scope ended: a read of a after that read freed memory,
  and where a was an `inout` parameter the caller's value was gone. Every other
  type borrowed already.
