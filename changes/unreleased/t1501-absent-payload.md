### Changed

- **BREAKING: a payload read by its number panics where it is not there** (AGORA-1501). `. o 1` of an option that is `F`, `. r 1` of a result that holds an error and `. r 2` of one that holds none gave zeros. Of most types those are no value: safe code called a closure at address 0, pushed into a `Vec` with no buffer, or ran a `% Drop` destructor on a value nobody made. The read is checked now, as a slice index is: `a value read out of an option that holds none at f.nu:7:14 (a '??' match handles both sides)`. Numbers, options, slices and structs of those are read as before, unchecked. Migration: match with `??`, or ask the tag (`? . o 0 { … . o 1 … } {}`) before the read.

### Fixed

- A payload with no copy taken out of an option by its number and pushed (`( vec_push [?B] v . o 1 )`) was left in the option as well, and released twice. It leaves the option now, as one handed to a `sink` does (AGORA-1501).
- An option or a result read out of what a call made and handed to a call that only reads it (`( see . ( mk ) 1 )`) leaked (AGORA-1501).
