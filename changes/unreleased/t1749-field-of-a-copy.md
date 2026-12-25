### Fixed

- **A field given to a copy that borrows its struct is released whatever its type** (AGORA-1749). `: ~ R c ( vec_at [R] xs 0 )  = . c r ( mk )` leaked the new value where `r` was a struct or an enum with no copy, a closure or a slice; in a closure's body it leaked for every type, a `String` too; and written back through a pointer, the old value leaked.
- A panic releases such a field, which leaked for every type (AGORA-1749), and a value that a binding of a lending call took over after it had been assigned on: `: String b ( id a )  = v b  = a ( mk )` (AGORA-1730).
