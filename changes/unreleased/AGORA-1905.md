### Fixed

- **Leaks and uses after free that safe code could reach.** Each is accepted
  and right now, unless it says otherwise.
  - A struct literal over a parameter with no copy, returned out of a join,
    `^ ? c @ B { p 1 } @ B { q 1 }`, leaked a temporary argument, and beside an
    arm that lends another parameter released the caller's value. A call that
    would borrow a temporary through such an arm is refused: give the argument
    a name first (AGORA-1861).
  - `^ @ C { ( mk ) . z n }`, a number read out of a local with a `% Drop` into
    a returned literal, leaked the local. A type whose `% Drop` closes the
    handle a number names no longer hands the handle on by being read: move the
    value itself.
  - A function with raw memory in its body that changes what an `Rc` in its
    argument shares ends a view of it that the caller holds; the view was read
    after it was freed. Refused (AGORA-1862).
  - An `inout` value with no copy, handed on by a second name or out of a join
    of two, on some runs only (AGORA-1868).
  - A struct that holds a String and a view of it, handed back by a call that
    was given a temporary (AGORA-1890).
  - A name of what a call lent, after its owner was given another value
    (AGORA-1892), and an option given a parameter by `=`, handed on by a second
    name (AGORA-1896).
  - A block that ends in a struct literal, bound to a name (AGORA-1898).
  - A closure in a struct in a struct, given another value, and one read into a
    literal that a call is given (AGORA-1895).
  - A call's result, an arm's value or a new closure where a destructor beside
    it panics; a closure replaced through an `inout` place had its captures
    dropped twice then (AGORA-1905).
