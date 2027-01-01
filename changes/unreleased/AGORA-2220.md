### Fixed

- **Soundness: a value of numbers with a `% Drop` is ended once** (AGORA-2220). With
  `: H { i n }` and a destructor of its own, `( use ( f ( mk 5 ) ) )`, where
  `@ f H a → B { ^ ( hand @ B { a } ) }` puts its argument into a literal and hands that on
  through a call, ran the destructor twice, or before the value was read. Nothing was freed
  twice by it, as such a value owns no memory; what the destructor does was done twice. It is
  refused now, as it was for a type with a String in it. Name the argument first:
  `: H p ( mk 5 )  ( use ( f p ) )`. Refused with it, though it ran right: an `f` that hands
  the literal back directly on one path and through a call on another.
- **A temporary that a function takes over is no borrow of its result** (AGORA-2039).
  `( use ( f ( mk 5 ) ) )` compiles where `f` puts its argument beside a value of its own,
  `^ ( hand @ B2 { a ( mk 9 ) } )`, or into an enum, and hands that on through a call. It was
  refused: "the result of 'f' borrows part of its argument 1, a temporary".
