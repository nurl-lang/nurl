### Changed

- **`nurl-cert` accepts a slice of numbers that a function returns, chooses or takes over** (AGORA-1573). `@ up_to i n → [i { ^ [i | 1 2 n] }` gives its caller a buffer; `= r ( up_to 4 )` frees the old one; `^ ? wide a b` hands over one of two; and a `sink [i` parameter owns what it is given. All of these were `unsupported: type %{ i64*, i64 }`, except for a literal that stayed where it was bound. They are now proved to free each buffer exactly once and never to read one after its owner gave it up. A slice that is still only lent, such as a parameter handed back, is `unsupported` as before. Numbers may also be stored through a slice (`= . xs i v`), in the function that owns it or through a parameter that lends it.

### Fixed

- **`nurl-cert` accepts a match on a bool** (AGORA-1573). `?? ready { T → … F → … }` was read as a match on an option, and the checker refused every function with one.
- **`nurl-cert certify` no longer stops with "by-value release of already-released" on a temporary handed to a call that may panic inside a `recover`** (AGORA-1573). `( recover \ → v { : i n ( f ( make ) ) } )` got no certificate at all, though the compiled program was right. The same goes for a struct literal whose later field may panic. A temporary the compiled code registers for a panic and then never releases is now reported; it was missed.
