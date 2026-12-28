### Fixed

- **A closure that hands back part of its parameter gives its caller a copy** (AGORA-1955).
  `\ S q → String { : String r . q a ^ r }` handed out the field itself, which the closure's
  caller and the argument's owner both released: a double free in safe code. So did
  `^ . . q in a`, and `^ q`, `^ . q a` and a tail `. q a` of an `inout` parameter. The
  compiler's ownership engine now answers for each `^` of a closure, as it does for a
  function's: what the body only lends is copied, once, and what it owns goes out as it is.
  The same holds in a closure written in `unsafe` code.
  Migration: none.
