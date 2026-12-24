### Fixed

- **A write-back through a pointer stores before it drops** (AGORA-1393). In
  `unsafe` code, `: ~ T c . p i  = . c f x  = . p i c` (and `vec_put_back`)
  dropped the value `. c f` had replaced before the new one was stored. A
  panic in its destructor left the slot holding the released value, and the
  slot's owner released it again. A drop that runs no code of the program's
  own stays where it was.
  Where one store drops several old values, a panic in one's destructor
  leaves the rest to the unwind; they leaked.
