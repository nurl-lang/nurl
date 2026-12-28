### Fixed

- **A closure that gives away a name of a part of another value has a copy of its
  own, and is no longer tied to that value** (AGORA-1614). `: String a . h s
  : ( @ i ) g \ → i { ^ ( eat a ) }  = . h s ( mk )  ( g )` was refused, with an
  element of a `Vec` and an enum's payload too, though the closure held a copy.
  So is a closure handed back out of a function that made it over a name of a part
  of its parameter.
