### Fixed

- **`( or a @ ?H { F } )`, a call that hands back one of two arguments, released what
  `a` keeps** (AGORA-1921), for a type that cannot be copied. A none owns nothing now,
  and the call lends `a`.

### Changed

- **A literal that owns something, and that a call may hand back in part or in place of
  another argument, is refused** where the result cannot be copied, as a call's result
  is there: `( or a @ ?H { T ( mk ) } )`, `( first @ P { ( mk ) ( mk ) } )`. It was
  released twice, or a part of it leaked (AGORA-1921). Migration: give the literal a
  name first, `: ?H d @ ?H { T ( mk ) }  ( or a d )`.
