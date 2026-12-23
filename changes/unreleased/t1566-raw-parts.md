### Fixed

- **Safe code cannot put a slice or a closure together from its parts** (AGORA-1566). `@ [i { . v ptr 1000000 }` was accepted outside `unsafe`, and any index into it read or wrote any memory; `@ ( @ i ) { }` was a closure at address 0. Write `[i | …]`, a closure, or a view of a Vec (`slice_window`).
- **An enum literal names a variant** (AGORA-1566). `@ E { }` was the first variant, holding a value nobody made.
- **An option or a result whose tag is a binding** (AGORA-1566), `@ ?String { c ( mk ) }`: the value is released when c is F (it leaked), and a result's value is on the side c names (it was always the error's). Refused over a value something else owns, and where the two sides of a result differ in type.
- **`( f @ ?String { F ( mk ) } )` releases what it made once** (AGORA-1566); it was released before the call and after it.
