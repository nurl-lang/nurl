### Fixed

- **An arm of a `?` / `??` releases what it bound, whatever it yields**
  (AGORA-1452). An arm that yielded a value it did not own (`{ : String t
  ( mk ) x }`, a field, a join, a cursor) never released its own
  bindings: a leak on every run. They end with the arm, and a value that
  reads one of them is copied first.
