### Fixed

- **A closure uses the option or the result an arm took out of a temporary**
  (AGORA-1881). `?? ( make ) { V a → { : ( @ i ) g \ → i { ^ ( len a ) } … } … }`,
  with `a` an `?T` or a `!T E`, gave a module LLVM refused ("use of undefined
  value"), under every other name of `a` too. v0.105.0 compiled it.
