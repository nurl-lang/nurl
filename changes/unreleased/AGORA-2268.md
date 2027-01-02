### Fixed

- **The result of a call that puts its argument into one struct and a value of its own into another
  is released where it is an argument or a statement** (AGORA-2268):
  `( see ( f l ) )` with `@ f H a → P { ^ @ P { @ B { a } @ B { ( mk 2 ) } } }` released neither.
