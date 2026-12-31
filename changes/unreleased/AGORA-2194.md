### Fixed

- `= z ? c { ^ 1 } { break }`, an assignment whose value leaves in every arm,
  compiles as the last statement of a block, to a variable, a field and an
  element; LLVM refused the module (AGORA-2194).
- `( f ? c { break } { continue } )` is refused, as with arms that return: such
  a `?` gives no value (AGORA-2194).
