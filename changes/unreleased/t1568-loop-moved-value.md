### Fixed

- **A loop that moves a value into itself compiles** (AGORA-1568). A value that
  views its own parts, or a `sink` parameter's value, given its own old value
  round after round - wrapped in a new one, or swapped with another
  (`: T t a  = a b  = b t`) - was given a new loan each round by the ownership
  check, and the compiler ran until memory ran out. The loan is now the same one
  each round.
- **A view that an earlier round of a loop ended is refused** (AGORA-1568). A
  binding that kept a view of a String pushed into a Vec, read after the next
  round had cleared the Vec, was accepted: a use after free in safe code. Refused
  as it is outside a loop. Migration: take the view again in each round.
- **A loop that replaces a value viewing its own parts is accepted**
  (AGORA-1568): `~ c { ( use . a view ) … = a next }`, and an option's payload of
  such a type pushed into a Vec, were refused in a loop and accepted outside it.
