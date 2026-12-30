### Fixed

- **A global's value was released twice** where unsafe code handed it over
  (`^ g_dev`, a `sink`, a struct's field, a Vec's element, another global; also
  out of an arm of a join, or as a field of the global) and it cannot be copied
  (AGORA-2098). nurlc refuses it now; it said nothing. Read it, lend it to
  a call, or keep the value in an `Rc` or a `Locked` and hand out a share.
