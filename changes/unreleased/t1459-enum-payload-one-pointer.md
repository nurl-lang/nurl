### Fixed

- **A struct of one pointer with a `% Drop` of its own is dropped as an enum's
  payload** (AGORA-1459). Its destructor never ran there, and what it released
  leaked. A handle whose `S_drop` the program wrote was dropped there except
  when its pointer was null; now its hook runs then too, as it does anywhere
  else.

### Performance

- **A `HashMap`, a `Set`, a `Deque` or any other value that is one pointer
  inside structs lies in an enum itself** (AGORA-1459), as a `String` and a
  `Vec` do. It was put into a heap block of its own: one allocation, one
  release and one more read each time. A struct with a `% Drop` of its own, a
  handle whose `S_drop` the program wrote with a body that is not empty, and a
  struct that wraps either keep their block; the library's own handles do not.

- **Declaring an enum that holds a library handle no longer compiles the
  handle's copy** (AGORA-1459). The handle's `S_clone` or `S_share`, and
  everything it calls, is compiled where a value is copied and nowhere else.
  A program with `: | Val { Num i Map ( HashMap String Val ) }` that never
  copies a `Val` compiles with 8 to 16 percent fewer instructions.
