### Changed

- **Safe code may give a string global what a call only ever lends**
  (AGORA-2078): a literal chosen by a function, a text of a pool. Every call
  whose result was not known to be lent when it was compiled was refused; now
  the end of the module decides.

### Fixed

- **A raw string field given a call's own temporary leaked it** (AGORA-2082):
  `@ R { ( same ( nurl_str_int n ) ) 1 }`, with `same` handing back its
  argument. It is refused, as a fresh string is.
