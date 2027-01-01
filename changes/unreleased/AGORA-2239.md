### Fixed

- **A temporary that a function hands back whole goes on with the result** (AGORA-2239).
  `( use ( f ( mk 5 ) ) )` compiles for a type with no copy where `f` hands its argument on
  through calls, alone or in a literal, an option, a name, a block or an arm:
  `@ f H a → H { ^ ( id a ) }`, `@ f H a → B { ^ ( hand @ B { a } ) }`. So do two temporaries that
  go into two fields of one struct. Only the argument or the
  literal handed back directly did; of the rest the compiler said "the result of 'f' borrows part
  of its argument 1, a temporary". A part of a temporary is refused as before.
- The notes of 0.109.1 on AGORA-2220 told to name the argument first. That does not help where
  the result goes to a `sink` parameter; declaring `f`'s parameter `sink` does.
