### Fixed

- **A match right on a tried call, `?? \ ( f ) { … }`, releases what the call handed over** (AGORA-1610). The option's payload, or the enum, had no owner and leaked; bound to a name first it did not.
- **An error handed on by `\` out of a function returning `!?i E` belongs to its caller** (AGORA-1610). `^ @ !?i E { T n }` with `n` a name, or an option of a struct of numbers in its place, made the function's whole result count as borrowed, and its errors leaked.
