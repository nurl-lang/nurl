### Security

- **A value a closure hands over leaves its binding where the closure is
  made** (AGORA-1524). `: g \ → i { ^ ( eat z ) }` moves the String `z`
  into `g`'s environment, and the checker let `z` be used until `g` ran:
  `( eat z )` after `( run g )`, a read after the block of `g`, and a
  struct given `g` released `z` twice. Using `z` after `g` was made is an
  error now. (A `: ~` binding the body also assigns is captured by
  pointer, and keeps its value until `g` runs.)
  Migration: hand over a copy, `( eat ( mem_dup z ) )`, or give `z` a new
  value first: `g` runs on the value it took, and `z` keeps the new one.
- **An `inout` option, result or slice handed on whole is emptied in the
  caller** (AGORA-1525), as a String is. `( eat z )  = z …` released the
  old value again; a value handed over on one path only leaked on the
  other; `( vec_push v z )` pushed an empty value and lost the real one;
  a slice's callee got an empty slice. A result both of whose arms have a
  `% Drop` and no copy, `!D D`, cannot be emptied: the function that hands
  it on takes it over, as it does a `D`, and the caller gives its binding a
  new value before it reads it. (The caller's `D` was released twice.)
- **A closure that changes a binding reads it where it is made**
  (AGORA-1581). `: String q m  : g \ → v { ( renew m ) }`, `renew` giving
  its `inout` parameter a new value: `m` was moved into `q`, and running `g`
  released what `q` holds. It is an error now. So is an argument that views
  what the closure it is handed to replaces, also in a struct or an option,
  or through a slice (AGORA-1524).
  Migration: hand over a copy where the closure is made, or run it first.
- **A closure hands over a copy of an `inout` parameter** (AGORA-1526) of
  the function that made it: the value is the caller's. It was released
  twice, or never. One that cannot be copied is refused, unless it has a
  `% Drop` and the function takes it over; so is a captured slice handed to
  a `sink`: hand it over outside the closure.

### Changed

- **A caller may go on with a binding an `inout` callee handed on and gave
  a new value** (AGORA-1525), also where its type is an option, a result
  or a slice: it was refused as moved. Where the callee gave it none, the
  message names the callee.
