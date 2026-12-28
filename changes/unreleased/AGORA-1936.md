### Fixed

- **A closure of unknown body may leave a view of one argument in another**
  (AGORA-1936). `( f v o )`, `f` a closure parameter that pushes a raw string of an
  element of `v` into the `Vec s` `o`, then `( vec_set [String] v 0 … )` and `o` read,
  was a use after free in v0.106.0; so was a view left in another field of the same
  argument, and one captured by a closure left there. Refused now: in the function
  that runs the closure where one of the two is its own, and else where a closure
  that leaves such a view is handed to a function that ends it - a function such as
  `with_transaction` takes every other closure as before.
  Migration: store a copy that owns its data (`string_from`). Where the change is a
  later line of your own, not one the call makes, reading the view before it does too.
