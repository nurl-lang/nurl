### Fixed

- **A name of a `?` or `??` that only borrows gives nothing away when it is
  stored** (AGORA-1835). `: String e …`, and in a block of its own
  `: String a ? c e f  : W r @ W { a }`: the name `a` took the value of `e`,
  which outlives it, and the literal took it from `a`; `e` read afterwards was
  freed memory. The same with every store of `a`: a field, `vec_push`, an option
  or enum literal, an `inout` parameter, and with a second name of it,
  `: String r a`. `e` keeps its value, and what is stored is a copy. Handing `a`
  itself to a `sink`, back with `^`, or by `=` to a binding that outlives it
  (`= o a`), takes the value, as before.
- **`: ~ String a ? c e ( mk )`, `e` a `sink` parameter, lends `e`** (AGORA-1835),
  as it lends a local; it was taken for good, and `e` used after `a` had ended
  was freed memory.
- **A field handed on out of such a name is released once** (AGORA-1835):
  `: W a ? c e f  ( eat . a s )`.
- **What a second name hands to a field, a literal or `vec_push` is known to be
  a copy where it is one** (AGORA-1842). `= m ( same a )` or `= m b`, `b` a name
  of `a`, and then `= . y f m`: that was counted as a move of `a`. `a` keeps its
  value and can be read. For a struct that views its own text the copy's view
  looks into the text of `a`, so giving `a` another value ends it, and reading it
  is refused; it read freed memory.
- **What a result views of itself is known when the function makes it on some
  calls only** (AGORA-1842). `@ either V x b c → V { ? c { ^ x } {} ^ ( mk 5 ) }`:
  a view read out of the result, and used after the result was given another
  value or, for a temporary, after its statement, is refused; it read freed
  memory.
- **A binding moved on some paths only and then given another value ends what
  viewed it on the others** (AGORA-1842).
