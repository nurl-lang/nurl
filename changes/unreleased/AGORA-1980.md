### Fixed

- **Use after free in safe code: a closure that a callee runs changes what
  another argument reaches** (AGORA-1980). `( two \ ( Vec String ) x → i { ( vec_set
  [String] x 0 ( mk 7 ) ) ^ 0 } v v )` compiled, and `two` read the element that
  the closure had released through its other parameter. So did a view beside the
  `Vec`, a view or the `Vec` itself in the closure's own captures, the call of a
  closure value (`( g v v )`), and a callee that runs the closure on two of its
  arguments, of which only the last was followed. All are refused where the
  closure's body changes what it is run on; a closure that only reads, a
  comparison say, is as before. In v0.107.1 and before.
- **Use after free in safe code: a closure parameter that gives what it is handed a
  new value** (AGORA-1981). `: String q v  ( g v )  ( read q )`, with `g` a parameter of
  type `( @ v inout String )`, read the text that the closure had released. So it was
  with what a `Box` holds, the payload of an option, a result or an enum, and a
  field more than three structs down. A view or a second name of these ends where
  the closure runs. In v0.107.1 and before.

### Changed

- A view of what a closure parameter is handed, taken before the closure runs and
  read after it, is refused in more places (AGORA-1981). Take the view after the
  call, or copy first: `: String q ( mem_dup v )`.
