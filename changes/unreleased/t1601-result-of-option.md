### Fixed

- **A result over an option is dropped as what it is, whatever a struct is called** (AGORA-1601). `!?i E` and `!S E` with a struct named `Li1_i64R` were dropped through one function, made for whichever came first, which read the other by the wrong layout. The internal names now belong to one type each.
