### Changed

- **A type may not be named `r` and digits** (found in review of
  AGORA-1182). `r24` is how nurlc names its own values in the code it
  writes (`%r24`), and a struct or enum of that name was written `%r24`
  too. The passes that rewrite that code by spelling (the late flag fold,
  and now a versioned loop's copy) took the type for the value, and LLVM
  rejected the module (`%r16 = alloca false`). Such a name is now
  refused where it is declared, with the rename to make: `R24` or
  `r24_t`. A module's type is judged by its own name however the module
  is imported, so `r24` behind an import alias is refused too.
  Migration: rename the type; no code in this repository used such a
  name. A versioned loop is also not copied when one of its
  labels is spelled like a type of the program's own. A loop over a generic `Vec` of the program's
  own, whose instance is spelled `%Vec__T` like the library's, is not
  copied either: the guard reads only the library Vec's control block.
