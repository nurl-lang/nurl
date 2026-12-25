### Fixed

- **What `;` defers keep is released the last bound first** (AGORA-1775), as
  docs/spec.md §5.3 says, however many defers there are, in a defer's own body,
  in a nested one and in a loop, and whatever the kind of the value. The values
  a later defer kept went after an earlier one's, and raw strings before
  everything: a `% Drop` that reads a view read freed memory.
- **A result is not lost when the way out panics** (AGORA-1776). Set before a
  `;` defer or a local's destructor panicked, a String, a Vec, a slice, a
  closure or a value with a `% Drop` was released by nobody; also one a body
  falls off its end with, and the error a failing `\` hands on. A slice bound to
  a call that answers per run whether it lends is released by a panic too.
  `vec_with_cap` and `vec_zeroed` check their size before they allocate.
- **A value a defer kept and a `^` handed back is not destroyed again by a later
  panic** (AGORA-1799) under the same `recover`: its registration outlived the
  function, and named a slot of a frame that was gone. So did a defer loop's,
  made again in every round.
- **A closure literal below a `;` in an arm** no longer makes the function's end
  release a value of that arm that was handed to a `sink` (AGORA-1800).
