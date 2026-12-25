### Fixed

- **A returned literal with a closure or a slice of its own beside a value it was lent is released by its caller** (AGORA-1494). `^ @ R { p \ → i { ^ k } }` and `^ @ R { p [i | 1 2] }`, `p` a parameter, were told as a lend of `p`, and the closure's environment or the slice's buffer leaked. The literal takes `p` over now, as it does beside a `String` of its own; one that captures nothing stays a lend.
- A closure literal written after a lent field in a returned literal made the compiler forget that lend: `^ @ R { p \ → i { ^ 1 } }` leaked a temporary handed in as `p` (AGORA-1494).
- A lent library handle, or a struct with a closure or a raw string in it, inside a literal of its own (`^ @ Cx { @ ?Waker { T w } ( vec_new [u] ) }`) made the literal around it a lend, and the fields it made leaked (AGORA-1221).
