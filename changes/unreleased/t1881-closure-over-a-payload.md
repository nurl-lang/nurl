### Fixed

- **A closure uses the option or the result an arm took out of a temporary**
  (AGORA-1881). `?? ( make ) { V a → { : ( @ i ) g \ → i { ^ ( len a ) } … } … }`,
  with `a` an `?T` or a `!T E`, gave a module LLVM refused ("use of undefined
  value"), under every other name of `a` too. v0.105.0 compiled it.
- **What takes a call's lend is given a copy, and its owner keeps the value**
  (AGORA-1881). `: String v ( id a )  ( set z v )`, where `set` stores its `sink`
  parameter, and `: ~ String v a  = v ( pick c a )  ( eat v )`, `a` a parameter, gave
  `a`'s own value away; a read of `a` after it was a use after free, in v0.105.0 too. A name that was left
  the old value, `: String k ( id s )  ? c { = s ( mk ) } {}  ( eat k )`, hands on that
  value where it has it and a copy where it has not, to a closure as well.
