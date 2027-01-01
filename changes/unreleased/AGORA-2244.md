### Added

- **nurl-cert 0.33.39 checks a Vec's elements that are not numbers in more
  places** (AGORA-2244): a Vec or a Box of options or results, an element that
  a `match` takes apart where it lies, one that a function hands back, and an
  owning value that `vec_set` or `vec_put` stores over another. The functions
  were assumed.

### Fixed

- **nurl-cert no longer refuses a function that hands on a lookup of numbers**
  (AGORA-2244): `^ ( vec_get [Point] v k )`, Point a struct of numbers. `nurlc
  --emit-core` said that the result is a borrow of `v`; of numbers alone it
  lends nothing.
