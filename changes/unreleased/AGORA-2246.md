### Added

- **nurl-cert 0.33.39 checks a function that copies a value** (AGORA-2246):
  `( mem_dup x )` of text, a Vec, a struct, an enum, an option, a handle or a
  number. Each such function was assumed, and a certificate that reached one
  was conditional.
