### Fixed

- **A parameter's value goes by any name when a function hands it back in an option** (AGORA-1945). `: String w ? c p ( mk )  ^ @ ?String { T w }`, and `: String w p  = r w … ^ @ ?String { T r }` with `r` an owner, released the caller's argument: use after free in safe code. Right were only the parameter's own name and a call that lends it.
- **`? c { ^ @ ?String { T w } } {}  ^ @ ?String { T ( mk ) }`, `w` a second name of a parameter, no longer leaks what `mk` made** (AGORA-1945).
- **A struct that a call lent, handed back in an enum's variant (`: R w ( lent p )  ^ @ E { One w }`), no longer leaks** (AGORA-1945).
