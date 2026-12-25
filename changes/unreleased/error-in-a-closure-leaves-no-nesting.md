### Fixed

- **An error in the body of a closure no longer makes a later function's
  `; { … }` one too.** The block was refused as a defer inside a closure. A
  declaration the compiler gives up on now leaves none of the nesting it was in
  behind.
