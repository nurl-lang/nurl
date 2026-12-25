### Fixed

- **What an arm names, or a block ends in, goes to whatever takes its value**
  (AGORA-1518, AGORA-1510). A `?` / `??` or a value block given to a literal's
  field, a field store, a push or a `sink` left a value with no copy to its owner
  as well, and both released it. It goes now as the name written there would, on
  the path where its arm ran. In safe code:
  - `@ G { ? c a ( mk ) 1 }`, `= . g f ? c a ( mk )`, `( vec_push [H] v ? c a b )`
    and `@ G { { : H l ( mk ) l } 1 }` were a use after free;
  - an arm that lends — a field, `? c . w f ( mk )`, a parameter the function only
    reads, what a call hands back of its argument — is refused there: its owner
    keeps the value, and there is no copy to give;
  - the payloads of two matched options joined under one name,
    `: H z ? c w x  ( eat z )`, released the wrong one, both, or none. The name
    remembers which arm ran, so a value that no address tells apart, a struct of
    numbers with a `% Drop`, is right as well. Handed back, `^ z` of a `String`
    leaked the payload that was not selected;
  - a literal bound in a block inside an argument's literal,
    `( f @ O { { : ?H l @ ?H { T ( mk ) }  l } 7 } )`, was released by the call
    and by its binding.
- **An enum's payload that is an option or a result of a value with no copy
  stays the enum's** (AGORA-1518). `( eat a )`, a store and a literal released it
  a second time. Refused, as any other payload with no copy is; `^ @ B { a 1 }`
  takes it out of an enum that only the match holds.

### Changed

- **A `sink` takes a join or a block directly** (AGORA-1518).
  `( eat ? c a ( mk ) )`, `( eat { : H l ( mk ) l } )` and `@ G { ? c a b 1 }`
  were refused for a value with no copy; they compile, and the owner an arm names
  is moved on that path. An element of a slice literal, `[H | ? c a b ]`, takes
  them as well.
- **`= z ? c a ( mk )` moves `a`, a `sink` parameter of a type with no copy**
  (AGORA-1518), as `? c { = z a } {}` always did: `a` read after it is refused.
  It was read after its destructor had run once `z` was given another value.
- **An error in what `\` stands for shows the line it is in**, not the text that
  the compiler makes of it.
