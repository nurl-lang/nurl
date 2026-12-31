### Fixed

- **A field read out of a call's result does not outlive what it views** (AGORA-2226). `( nurl_println . ( mk 3 ) v )`, where field `v` views another field of what `mk` made, read freed memory: the rest of the result was released at the read, before the call that was given the field. So did a `Vec` or a slice of such views, a struct with one, and a closure that had captured one, in an argument, a loop, a match and a condition. The result now lives to the end of its scope, and `: s x . ( mk 3 ) v` is accepted.
- **A loop over a field of a call's result releases the result** (AGORA-2225). `~ q . ( mk 3 ) parts { … }` leaked the `Vec` and what it was read out of. They go when the loop ends, also by `break`, `^`, `\` or a panic.
- **A field of a view of a temporary releases the temporary** (AGORA-2213). `( nurl_println . ( view ( mks 7 ) ) t )` leaked what `mks` made, and so did the same field read out of a `?` or a block, matched on or looped over.
- **Named arguments in another order may view a temporary** (AGORA-2213). `( two b: ( mks 7 ) a: 1 )` was refused where the result views `b`, though the same call with its arguments in order was accepted.

### Performance

- **A field read out of a result that a call only lends costs nothing at run time** (AGORA-2226). `( ask . ( arc_get [Table] t ) f k )` copied the closure's environment for the call; it is read in place. An owner made for a temporary that turns out to be another's is taken out of the code again, with its entry in the panic journal.
