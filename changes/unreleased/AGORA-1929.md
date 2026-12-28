### Fixed

- **What a function changes through a slice its parameter holds is said to its
  callers** (AGORA-1929). `@ poke H h → v { : ( Slice String ) q . h s
  ( slice_put [String] q 0 ( mk 2 ) ) }`, `H` a struct with a slice in it,
  replaced a string of the caller's Vec, and a `string_data` view of that string
  taken before `( poke h )` stayed usable and read freed memory. So did a slice
  read through a cursor over an element, out of an `inout` or a `sink`
  parameter, matched out of an option in an element, in a closure body, or
  handed back by a call, `( slice_put [String] ( get h ) 0 … )`. In v0.106.0
  too. Refused now.
  Migration: take the view again after the call.

- **An element lent out of a slice in a parameter ends when it is changed by
  another way** (AGORA-1929): by a callee, through a copy, a cursor, an option or
  a call's result. `( poke h )` between `( string_data ( slice_at [String] . h s 0 ) )`
  and its use read freed memory in v0.106.0 and is refused now.
  Migration: read the view before the change, or take it again after it.

  So is a view of such an element that is stored into another field of the same
  `inout` parameter, `= . k b ( string_data ( slice_at [String] . k a 0 ) )`, once
  the element has a new value.

- **A view that a callee or a closure moves to another field of its `inout`
  parameter is held there by the caller's binding** (AGORA-1929).
  `@ move inout S k → v { = . k b . k a }`, `S` a struct of two raw strings, then
  the string behind `. k a` replaced and `. k b` read, was a use after free in
  v0.106.0; so was the same with slices, or with a closure that moved them. A
  closure whose body is not known may move any view its `inout` argument holds.
  Migration: none for code that was right, except where only the author knows
  what such a closure leaves alone: read the views again after the call.

- **A struct of views bound to a new name, `: H g h`, is a copy that leaves `h`
  usable**, and what is done through `g` is done to what `h` views (AGORA-1929).

- **A write through a slice that may be any one of more than 1024 slices of a
  parameter is refused** (AGORA-1929): the compiler tells up to that many parts
  apart, five steps deep. Four enums of eight variants each, one in the other,
  with a slice in the innermost, have 4096; a struct, an option or a list of
  them comes nowhere near. Reading such a slice is as before.
  Migration: give the function the slice as a parameter of its own, or write
  into a copy (`slice_to_vec`).
