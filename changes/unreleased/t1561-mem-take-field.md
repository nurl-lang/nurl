### Changed

- **`mem_take` refuses a field it cannot leave empty** (AGORA-1561). In
  `unsafe` code, `: T x . p f  ( mem_take x )` leaves `p f` a value that drops
  as nothing. A type with a `% Drop`, and a `!A B` with one on both sides, has
  no such value: the struct ran the destructor again, on zeros or on the value
  just taken. Take the whole struct out of its container (`vec_pop`,
  `vec_remove`) and use its field, or keep the field as an option. A whole
  element (`: T x . p k`) is taken as before.
