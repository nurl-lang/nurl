### Added

- **nurl-cert 0.33.39 checks a function that reads lent text through a slice
  without naming the text first** (AGORA-2250): `( slice_of_str
  ( string_data t ) )`, `( string_data ( vec_at [String] v k ) )`. It was the
  most common reason to assume a function in packages/ and examples/.
