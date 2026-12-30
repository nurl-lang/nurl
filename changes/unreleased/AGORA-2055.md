### Fixed

- **A copy that stops half way leaks nothing** (AGORA-2055). A handle type's own
  `_share` or `_clone` may panic. The copy of a value with such a handle in it, a
  struct, an enum's payloads, an owned slice, a `Vec`, a closure's environment, had
  other parts made by then, and under a `recover` nobody released them. A part whose
  copy may run a program's code is copied first now; with more than one, those made
  are in the panic journal until the last is. A copy that cannot panic is the code it
  was, but for the order of its parts, and costs no more.
