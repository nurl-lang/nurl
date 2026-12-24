### Fixed

- **A `: ~` name of a value that cannot be copied borrows it** (AGORA-1503,
  AGORA-1579). `: ~ Conn c a  = c ( open )` ran the destructor of `a`'s value
  while `a` was still read, in safe code. It releases nothing of `a` now, as a
  `: ~` name of a String never did. Handed `inout` to a function that gives it
  another value, the name takes the value over at that call, and only there.
- **An enum that cannot be copied may go on under another name out of a `sink`
  parameter** (AGORA-1503). `@ f sink Msg m → i { : Msg k m  ^ ( send k ) }`
  released the enum twice, and a push of `k`, a literal with it and `^ k` were
  refused. All four hand it on, as they do a struct.
