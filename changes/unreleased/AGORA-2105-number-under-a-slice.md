### Fixed

- **nurl-cert 0.33.5 proves programs that write a number into a `Vec` while a
  slice over it is in use** (AGORA-2105): it refused them, though the write
  moves no buffer and releases nothing.
