### Fixed

- **nurl-cert no longer refuses a function that hands on a lookup of numbers**
  (AGORA-2244): `^ ( vec_get [Point] v k )`, Point a struct of numbers. `nurlc
  --emit-core` said that the result is a borrow of `v`; of numbers alone it
  lends nothing.
