### Fixed

- **A part of a temporary that another call hands on is refused, not leaked** (AGORA-2213). `( part ( whole ( mk 7 ) ) )`, where `part` lends a part that cannot be copied, leaked what `mk` made; a literal in its place did too. The message is the one that `( part ( mk 7 ) )` gives: bind the value to a name first.
- **A second name of a parameter, handed back, is that parameter** (AGORA-2213). `@ named H h → H { : H q h ^ q }` counted as lending a part of `h`, so `( named ( mk 7 ) )` and `( part ( named x ) )` were refused for a type with no copy. In an `unsafe` function that takes `h` over on another path, the value handed back was released by nobody.

### Performance

- **`^ q` of a second name of a parameter compares nothing at run time** (AGORA-2213). It compared the two values field by field to tell whose they are, and copied by the answer.
- **The compiler copies less text** (AGORA-2213): the check of what an aggregate literal's fields give away ends at once where they give nothing, and the calls kept for the end of a loop are read in place.
