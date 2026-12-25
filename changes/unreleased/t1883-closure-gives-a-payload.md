### Fixed

- **A closure that gives away a payload with no copy is refused also where the
  enum is a temporary** (AGORA-1883). `?? ( make ) { V a → { : ( @ i ) g \ → i {
  ^ ( eat a ) } … }`, H a type with no copy: the enum releases a, so the program
  read freed memory, or stopped on the closure's first run. The same for another
  name of a, for a block that ends in it, for a `: ~` name the closure holds by
  pointer, and for `: ~ H z a  ( bump z )`, where `bump` gives its `inout`
  parameter a new value. Where the enum had a name of its own all of them were
  refused already.
