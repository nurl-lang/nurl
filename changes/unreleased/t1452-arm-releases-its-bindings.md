### Fixed

- **An arm of a `?` / `??` releases what it bound** (AGORA-1452, AGORA-1479). An arm that yielded a value it did not own (`{ : String t
  ( mk ) x }`, a field, a join, a cursor) never released its own
  bindings: a leak on every run. They end with the arm, and a value that
  reads one of them leaves first: a field of a struct the arm made moves out
  of it, any other lent value is copied. The same where the arm gives the
  part a name first (`{ : P p ( mk ) : String s . p f s }`, AGORA-1495). An arm
  that yields an `s` releases them too where that string is a literal, a
  buffer of its own or a binding's from outside; one that may view what the
  arm bound keeps it to the end of the function.
