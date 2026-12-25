### Changed

- **A second run of a closure that gives its capture away is an error**
  (AGORA-1650), where the function shows it: `: g \ → i { ^ ( eat z ) }`,
  then `( g )` twice, in a loop, or once more through a function that runs
  it. The program compiled and stopped at the second run. The error names
  the first run. A run the checker cannot see still stops the program.
  Migration: give a copy away, `( eat ( mem_dup z ) )`, or make the closure
  where it runs.
