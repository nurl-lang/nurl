### Added

- **nurl-cert 0.33.35 checks a name that is a borrow on one path and a value of
  its own on another where it is handed on** (AGORA-2233): back to the caller,
  to a `sink` parameter, into a Vec or a struct; where it is given a value in a
  loop; and where it is joined out of another such name. The function was
  assumed.

### Fixed

- **nurl-cert 0.33.35 no longer refuses a correct program that changes such a
  name's value** (AGORA-2233), `( string_push_str r … )` after
  ``: String r ?? o { T x → x F → ( string_from `none` ) }``: the function is
  assumed, by name.
- **nurl-cert 0.33.35 says at once that enums of enums are too large to write
  out** (AGORA-2240): ten enums of eight variants in one another kept `certify`
  busy for hours.
