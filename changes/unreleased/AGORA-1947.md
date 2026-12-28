### Fixed

- **A closure that gives away the payload that a match took out of an option takes
  it out of the option** (AGORA-1947). `?? o { T a → { : ( @ i ) g \ → i { ^ ( eat a )
  } ( g ) } F → {} }`, then `o` read, was a use after free in v0.106.0, with a result,
  an option in an option, a `sink` parameter and a second name of the payload too.
  Refused now, from where the closure is made, as with a closure that gives away a
  whole binding.
  Migration: hand on a copy, `( eat ( mem_dup a ) )`, or read `o` before the closure is
  made.
