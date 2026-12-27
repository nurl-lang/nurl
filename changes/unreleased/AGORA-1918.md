### Fixed

- **Programs that read a value after it was released, or released it twice,
  are refused.** Most were a second spelling of one that was refused already
  (AGORA-1918):
  - A block that ends in a name is that name: `= z { a }` of a `sink` option
    moves `a`; what `: String z { a }` names is given away with `z`, so `a` is
    not read after `( vec_push v z )`; `{ a }` of a slice's element, or of a
    payload a call lent on some runs, is given to nobody that keeps it.
  - `= vv a`, `vv` made as `: ~ ?String vv a` of a `sink` parameter, moves `a`.
  - A parameter with no copy, read after a join that named it,
    `: H z ? c a ( mk )`, was given away.
  - The owner behind two `: ~` names, read after the second was given away.
  - The payload that a match keeps, stored in a field by a second name:
    `: ?H w a  = . y f w`.
  - A struct that views its own text, which a call lent inside an option, handed
    back after what lent it was released.
- **A block's own local, kept by what the block is given to,
  `@ ?S { T { : S a ( mk )  a } }`, is moved there and no longer copied.** The
  copy of a struct with a view of itself went on showing the local's text, which
  was released.
- **An `inout` enum with no copy, given away and given a new value, released the
  old one again.**
- **Leaks, and a double release in a loop.** A closure that gives away
  a second name of an `inout` parameter; a closure taken from a field by a
  returned literal; a closure that is the payload of a call's enum and one arm of
  a join; a text that a match arm drops and a call may have made; the temporary
  behind `? c { ( f . ( mk ) x ) } {}` in a loop, which was released on every
  turn after the first as well.
- **`nurlc` stopped with "has no key for its borrower"** where a struct was lent
  an `Rc` whose lender was then given a new value.
