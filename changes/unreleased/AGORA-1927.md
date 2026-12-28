### Fixed

- **A panic releases a string that a call was given or may hand back**
  (AGORA-1927). `( view ( mk ) n )`, `view` handing its argument back on some
  runs, leaked the string where `view` panicked, and a later panic in the same
  function leaked it where `view` had handed back something else. So did the copy
  made for a `sink s` parameter where a later argument panicked.

### Changed

- The compiler writes no `nurl_free` and no journal call for a string that is
  known to be none: 8,700 calls fewer in its own IR.
