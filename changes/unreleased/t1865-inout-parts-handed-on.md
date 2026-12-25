### Fixed

- **An `inout` parameter came back empty without a word** (AGORA-1865): `( set z . w f )`, w `inout` and set a function that stores its `sink` parameter, `( set z ? c a ( mk ) )` and `( set z { a } )`, a `inout`. The caller read an empty text, or an index into an empty `Vec` panicked. They are refused, where the parameter goes back or where the caller reads it; hand on a copy, `( mem_dup . w f )`, or give the field a value again. `( vec_push xs . w f )` and the other containers of the library take a copy, as before.
- Use after free: a field of what a call lent, given to a `sink` through a block, `( eat { . ( lendb w ) f } )`, is given as a copy (AGORA-1865).
