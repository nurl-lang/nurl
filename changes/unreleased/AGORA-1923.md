### Fixed

- **A binding given to a call whose later argument leaves the function**
  (AGORA-1923). In `( eat x \ ( may n ) )`, `eat` defined below its caller, the
  way out of the `\` released a value that had not been read yet: a free of
  whatever stood in the register. In v0.106.0 too. The binding owns its value
  until the call runs, and its own drop releases it.
- **A binding given to a call that gives it a new value in a later argument**,
  `( eat x { = x ( mk 9 ) 4 } )` (AGORA-1923), was released by the callee and
  again by its own scope.
