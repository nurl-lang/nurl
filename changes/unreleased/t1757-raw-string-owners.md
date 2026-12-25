### Fixed

- **A raw string that a call may hand over has an owner on every run**
  (AGORA-1757, AGORA-1756). `: ~ s t ( mix x )  : s u t  = t ( mk )  ( look u )`,
  where `mix` hands back its argument on some runs and a new string on others,
  read a freed string; it is an error now, as it was for a `t` that owns its
  string on every run. Held by a field, an option, a slice or a closure, such a
  string leaked, and a closure that handed it back did not build.
- **`^ ( f v )`, `v` a view of a local `String`, is an error** (AGORA-1757). It
  handed back freed memory. `^ ( f l )`, with the `String` itself, gives the
  caller a copy, now also where `f` is defined further down and where it hands
  back a string of its own on some runs.

- **What views a `: ~ s` binding born from a literal, or a `sink s` parameter, ends
  with it** (AGORA-1771). ``: ~ s x `a`  : s y x  = x `b`  ( use y )`` and `@ f
  sink s x → ( Slice u ) { ^ ( slice_of_str x ) }` read freed memory, and are
  errors now. `: s y x  ^ y` hands `x`'s string over.

### Changed

- **A second name of an owned raw string can be returned**: `: s r o  ^ r` hands
  `o`'s string over. It was refused, though `^ ? c r x` was not.
