### Changed

- **Safe code may give a string global what a call only ever lends**
  (AGORA-2078): a literal chosen by a function, a text of a pool. Every call
  whose result was not known to be lent when it was compiled was refused; now
  the end of the module decides.

### Fixed

- **A raw string field given a call's own temporary leaked it** (AGORA-2082):
  `@ R { ( same ( nurl_str_int n ) ) 1 }`, with `same` handing back its
  argument. It is refused, as a fresh string is.
- **A `( Slice A )` read twice was taken for moved** (AGORA-2078) where it came
  from an `unsafe` function and an argument after it was computed:
  `( slice_byte v - k 1 )` in a loop. Reading it moves nothing.
