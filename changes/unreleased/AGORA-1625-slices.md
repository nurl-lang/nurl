### Added

- **nurl-cert 0.27.0: slices of numbers that are lent, handed on, or held in a
  struct are proved** (AGORA-1625). A function such as `@ id [i a → [i { ^ a }`,
  and every program that calls one, had no term before; a function that read a
  slice out of a struct was assumed.
