### Performance

- **A library type's drop and clone hooks compile only where the type is
  reached** (AGORA-1435). Every function of an imported module named
  `X_drop`, `X_clone`, `X_share` or `X_trace` was compiled, with everything
  it calls, in every program, and the dead-function pass threw the result
  away. The reference graph now hangs a hook on its type, and a type is
  reached where a reached body, signature, type declaration or global names
  it. nurlc instructions for an empty `main` beside one import fall by 26 %
  (`core/vec`) to 42 % (`ext/json`). The code a program runs is the same; its
  module no longer carries the unused constants of those functions.
