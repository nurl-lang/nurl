### Fixed

- **nurl-cert 0.33.44 refuses fewer correct programs** (AGORA-2258): a closure
  that puts a captured value into a struct, a slice of one field read after a
  call that stores a number into another, and raw text out of a struct that
  holds a `HashMap`.
