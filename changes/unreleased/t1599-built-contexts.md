### Changed

- **certify: the kernel's check of a function with many arms grows with the arms** (AGORA-1599). An arm that
  changes something through a borrow, a store to a field of an `inout` struct, and a struct or enum literal each
  handed the next statement a context the kernel had to work out again for every read of it, so a reader with one
  loop and eight arms ended in `(kernel) deterministic timeout` after 288 s. It is certified in 5.3 s.
  `examples/calculator.nu`'s term is checked in 6 s and 1.5 GB, where it took 13 s and 2.7 GB. What is
  accepted is the same: no theorem's statement changes.
