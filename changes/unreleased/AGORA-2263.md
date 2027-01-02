### Fixed

- **A value with a destructor and no copy is released once, and after its last use, whatever it is
  handed back through** (AGORA-2263). Safe code that compiled up to 0.109.2 ran a destructor twice,
  or before the value was read, or never. These are refused now:
  - a function that takes its parameter over and hands it back in two fields of one value, one of
    them through a call, a block or an arm: `^ @ D { @ B { a } ( id [H] a ) }`;
  - a temporary given to a function that hands back one part of it twice, `^ @ C { . c f . c f }`,
    or a part of it through a block and a call;
  - a call whose result takes over a temporary and borrows a named value beside it,
    `( sum ( pair ( mkb ) l ) )` with `@ pair B a B b → P { ^ @ P { a b } }`: the named value was
    released by the result and again by its owner;
  - what a call lends out of a local of a block that an inner block names,
    `^ ( id [H] { : H z ( mk ) { z } } )`, or out of a `sink` parameter through two calls or out of
    the blocks of two arms;
  - a literal given to a call that holds a field of a parameter chosen by a `?`,
    `( read @ B { ? c . a f . b f } )`;
  - a literal handed back whose field is a parameter on one arm and a call's result on
    another, where the call makes a new value on some runs, `^ @ B { ? c a ( pick d a ) }`, or
    where the function takes the parameter over on another path;
  - what a call lends out of a literal around a `sink` parameter, `^ ( first @ B { a } )`;
  - a part that a call lends of a choice of two temporaries, behind another argument that is a
    call: `( second ( id [H] h ) ? c ( two ) ( two ) )`;
  - a literal of a borrowed String or Vec and a parameter with no copy that goes back through a
    call, `^ ( id [R] @ R { b h } )`: the String is copied into it, and was released by no one, or
    `h` twice. `^ @ R { b h }` is as before, and so is the call where `h` is a `sink`.

  A program that is refused hands back the owner itself, makes the second value anew, binds the
  temporary to a name first, or hands back a literal of its own on each arm.
  A temporary that a function hands back by a name that ended in a block goes on with the result;
  its destructor ran before the result was read.
  A generic struct of the program's own, `: Pair [A] { A a H h }`, is read as its fields. It was
  read as a handle of the library's, and a parameter with no copy in one that went through a
  call was released twice.
  A literal given to a call that may hand it back is released where a later argument, or the call
  itself, panics under `recover`.
  A temporary given to a function that hands it back by an arm, `^ @ ?H { T ? c a b }`, is released
  on the runs the function hands back none.
  A literal around a closure given to a `sink` parameter builds: in some functions the compiler
  wrote a module that LLVM refused.
  What an arm of a `?` or `??` bound is released at its end also where the arm's value is a call
  given a literal or another call: `T w → ( id [B] @ B { p } )` left the matched value to no one.
  Refused: one binding named in two literals that a call takes, `( pick @ W { a p } @ W { b p } )`
  with `sink` parameters: each of them ended it. Give one of the two a copy.
