### Fixed

- **Breaking: a parameter pushed into a container under a second name is taken
  over** (AGORA-1497). `: String z p  ( vec_push [String] v z )`, `p` a by-value
  parameter, gave the caller's value away without telling the caller, which
  released it a second time. Such a function takes its argument over now, as one
  that pushes `p` itself does, and a read of the argument after the call is
  refused. To keep the argument, push a copy: `( mem_dup z )`.
- **A name bound in a loop goes by what its source holds on that run**
  (AGORA-1697). `: String e m`, `m` a `: ~` binding that a later `=` in the body
  gives a value of its own or a borrow, was read as the text before the loop had
  left it: a leak one way round, a double free the other.
- **A `sink` parameter in a literal argument that the callee hands back**
  (AGORA-1715), `: W r ( same @ W { a } )`, `a` the parameter or a second name
  of it, leaked, or was released twice where the literal held a fresh value
  beside it.
