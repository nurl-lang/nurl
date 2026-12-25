### Fixed

- **A thread's or a fiber's closure takes a `sink` parameter over** (AGORA-1778).
  `@ g sink Cell c → v { … ( thread_spawn \ → v { … c … } ) … }`, the form the
  compiler advises, always panicked: the function was counted as another owner.
- **A capture may be named like a type** (AGORA-1794). After a spawn that captures
  a Cell `s`, `: s last …` counted as a use of it, and so did a field `. p s`; the
  spawn shared the Cell and panicked.
- **In a closure, what a call makes out of a capture is the body's own**
  (AGORA-1542). `: Fiber a ( spawn_joinable \ → v { … n … } )  ( fiber_join a )`,
  `n` captured, was refused as giving away a part of `n`. What a call lends out
  of a capture still is.
