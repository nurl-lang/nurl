### Security

- **A slice over a string made in the argument no longer reads freed
  memory** (AGORA-1498). In `: ( Slice u ) v ( slice_of_str ( mk ) )` the
  string `mk` made was released right after `slice_of_str` returned, and
  the slice still pointed at it; the program compiled in safe code. A raw
  `s` now follows the rule a `String` made in an argument follows: used in
  the same statement, `( sum ( slice_of_str ( mk ) ) )`, it is released
  when `sum` returns, and a slice that is kept is refused.
  Migration: bind the string first, `: s t ( mk )`, then
  `: ( Slice u ) v ( slice_of_str t )`.

### Changed

- **The error for a view of a value made in the argument shows the code
  that mends it** (AGORA-1498): "argument 1 to 'slice_of_str' is made in
  the call and released with it, and the result, which views it, is used
  after that. Bind the argument first: ': s t ( mk )', then pass 't'."
  It points at the argument, not at the start of the statement.

### Fixed

- **A temporary handed to a function that stands below its caller**
  (AGORA-1498) is judged by what that function does with it, also when
  the function calls a generic: `( sum ( string_bytes ( mk ) ) )` with
  `sum` further down and a `( slice_len [u] v )` in it was refused as a
  view that is kept, and compiled when `sum` stood above.
