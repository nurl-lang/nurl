### Fixed

- **What a closure of unknown body hands back may view the elements of what it was
  given** (AGORA-1931). `: ( Slice N ) q ( f v )`, `f` a closure parameter, then
  `( vec_set [N] v 0 … )` and `q` read, was a use after free in v0.106.0 where the
  closure handed back a slice into an element. So was the same with an option, a
  result, a `Vec` or a struct that holds a slice or a raw string, and with a slice
  for `v`. Refused now.
  Migration: read the view before the change, or call the closure again after it.

### Changed

- A raw string that a closure hands back is a copy, so what the closure was given
  may change while it is used: `: s q ( f v ) ( vec_push [String] v … )
  ( nurl_print q )` was refused where `f` is a closure parameter (AGORA-1931).

