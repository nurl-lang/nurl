### Fixed

- `nurlc --emit-core` says of a closure in an `unsafe` function, too, which of
  its captures it changes (`capmut`), as nurl-cert reads it. Compiled code is
  the same (AGORA-2129).
