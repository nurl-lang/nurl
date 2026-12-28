### Fixed

- **A `~` loop's element that is an option of a value with no copy, handed to a function that keeps or releases it, leaves its container** (AGORA-1982). With `v` a `( Vec ?H )`, `~ a v { ( keep a ) }` released each element twice: use after free in safe code.
