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
    call: `( second ( id [H] h ) ? c ( two ) ( two ) )`.

  A program that is refused hands back the owner itself, makes the second value anew, binds the
  temporary to a name first, or hands back a literal of its own on each arm.
  A temporary that a function hands back by a name that ended in a block goes on with the result;
  its destructor ran before the result was read.
  A literal given to a call, `( id [R] @ R { b h } )`, with a borrowed String or Vec `b` and a
  parameter `h` with no copy, takes `h` over: `b` is copied into it, and it is released whole. The
  copy leaked, or `h` was released twice. A caller that reads `h` after such a function is told
  that it was moved.
