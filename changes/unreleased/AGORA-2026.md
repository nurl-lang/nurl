### Fixed

- **A closure made outside a `recover` and released inside it drops all it captured, though one capture's destructor panics** (AGORA-2026). The captures after that one leaked, and their `% Drop` never ran. The same for a `Vec` of closures and for a closure in a struct's field. nurlc took the closure's destructor for one no `recover` can see, and left out what the unwind needs to go on with the rest: it looked where the closure is made, and not where it is released.
