### Fixed

- **A name that `=` gave another binding's value hands that value on right**
  (AGORA-1844, AGORA-1857). In safe code, for a value with no copy unless said
  otherwise:
  - `= v ? c a o  ^ @ B { v 1 }`: the struct took the value of a or o, and the
    owner released it as well. Whichever of the two holds it gives it up now, in
    a struct, a nested one and an enum, as in an option;
  - `: ~ ?H v a  = v a  ^ @ ??H { T v }`, a a parameter, leaked, and so did a
    `?String`;
  - `: ~ H v a  = v ( mk )  ( us a )`: the name took the parameter's value over
    and released it while the parameter went on reading it. It borrows it;
  - `= v ? c a o : H z v  ( eat z )`, a and o parameters, released both, one of
    them under the callee;
  - `? c { = v a } {}  ( eat v )  ( us a )`, a a parameter, read a freed value on
    the path of the `=`. Refused: the value was a's there. The same with
    `@ B { v 1 }`, a push and `= . e f v` in place of the `sink`, for a and for
    the caller's argument (AGORA-1804);
  - `~ s v { ? c { = r s } {} }  ^ @ B { r 1 }`, v a parameter: the literal owned
    an element that v keeps. Refused, in an option as well (AGORA-1804);
  - a struct whose only owned field is an enum, or a struct around one, leaked
    where a second name of it was handed back, or was released under the option
    that held it. It has a copy; nothing told its value from another's;
  - a struct that views its own text, `: SV { String t s v }`, was copied by
    `= v a  ^ @ B { v 1 }`, and the copy viewed the text of the original.
- **A closure that gives away what a join picked owns it** (AGORA-1857).
  `: ~ H a o  : H z ? c a ( mk )` with z given away by a closure stopped the
  program: "a closure that gave away a value it captured was run again". One of
  two parameters given away so is refused: no flag says which it was.
- **A parameter in a literal goes only where the literal goes** (AGORA-1844).
  `( rd @ B { a 1 } )`, a a parameter with no copy and `rd` a function that only
  reads: a temporary that the caller passed for a was released by nobody.

### Changed

- **An `inout` value that a join picked for a `sink` is taken from the caller**
  (AGORA-1857). `( eat ? c a ( mk ) )`, a an `inout` option: the caller's binding
  is empty after the call, as after `( eat a )`, and reading it is refused until
  it is given a value again.
- **More programs with a second name of a value with no copy compile**
  (AGORA-1844): a parameter handed back whole under a name of its own,
  `: ~ H v a  = v a  ^ @ ?H { T v }`.
- **A `% Drop` value that holds nothing to tell it by**, `: N { i n }`, is refused
  where a name that holds one of two owners' is handed on (AGORA-1844): one of
  the two destructors never ran. Hand the owner on by its own name in each arm.
