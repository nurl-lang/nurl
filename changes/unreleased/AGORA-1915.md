### Fixed

- **What a closure captured, or a caller keeps, was given away and released
  twice** (AGORA-1915), for a type that cannot be copied:
  - The payload of a call's result, `?? ( id ? c o ( mk ) ) { T a → ( eat a ) … }`,
    `o` a parameter or a capture, is `o`'s on some runs: `( eat a )` is refused, as it
    was for a local `o`.
  - An element of a captured `Vec` in a literal, `( eat @ L { a 1 } )`, is refused.
  - A second name of an element, `: H j a  ( rd ( id @ L { j 1 } ) )`, lends what `a`
    lends. The call's result was released as the caller's own.
