### Fixed

- **Use after free in safe code: an enum with no copy given to an `inout` parameter** (AGORA-1516). `@ set inout E z sink E x → v { = z x }` stored x and released it as well.
- A value with no copy that this function owns may be given to an `inout` parameter: `= z x`, x a `sink` parameter, a local or a call's result. It was refused, "a borrowed 'H' would have to be copied here" (AGORA-1516).
- A second name of a parameter means the parameter in a returned literal, of a type with no copy too: `: H b a  ^ @ B { b 1 }`. It was refused, where `@ B { a 1 }` was not (AGORA-1720).

### Changed

- **BREAKING: an enum around a parameter with no copy that the caller keeps is refused** (AGORA-1720), `@ f H a → E { ^ @ E { V a } }`, where the payload has storage of its own in the enum (a struct): that storage leaked. Migration: declare the parameter `sink`.
