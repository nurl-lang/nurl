### Fixed

- **A field taken out of a call's result is kept as it is** (AGORA-1446).
  `= . h f . ( mk ) 1` copied the value, though the call had handed it over,
  and nothing released the original: a leak. An option or a result with no
  copy was refused there, and in a literal (`@ H { . ( mk ) 1 }`); it moves
  in now. Where the call only lends its result the program is still refused,
  and the message names the call.
- **A result whose sides both have a `% Drop` and no copy stays in its
  struct** (AGORA-1446). `( eat . h f )` with `f` a `!Conn Fault` and `eat`
  taking a `sink` left zeros behind, and the struct ran the error's
  destructor on an error nobody made. It is refused, as a plain field of
  such a type is. Migration: hand over the whole struct, or lend the field.
