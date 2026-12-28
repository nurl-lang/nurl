### Fixed

- **A result whose error is a closure or a slice releases what it holds** (AGORA-1963). `!String ( @ i )`, `!( @ i ) ( @ i )`, `!String [String` and results of such results leaked their payload or their error, whichever was there.
- **A variant handed back with a parameter beside a payload wider than a word no longer leaks the block it keeps that payload in** (AGORA-1963): `^ @ E { Two p \ → i { ^ 1 } }`, or a struct of plain words, or an empty option, in place of the closure.

### Changed

- **Breaking: a function that hands back such a variant takes the parameter over** (AGORA-1963), as `^ @ P { p ( mk ) }` always did. A caller that reads the argument after the call is refused (`'p' is used after it was moved`); before, the program ran and leaked. To keep the value, pass a copy, or name a part of a struct (`. h s`), which is copied into the variant.
