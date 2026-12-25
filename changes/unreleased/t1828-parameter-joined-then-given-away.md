### Fixed

- **A parameter that a `?` or `??` binds to a name stays the function's to read**
  (AGORA-1828). `@ f b c String a → … { : String z ? c a ( mk )  ( eat z )  … a … }`,
  `eat` a `sink`: the name took the parameter's value over, `eat` released it, and `a`
  was read after. The `sink` is handed a copy where `z` is `a`, as it is of any
  borrow; declare the parameter `sink` to give its own value away.
