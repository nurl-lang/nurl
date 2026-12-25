### Changed

- **What stands behind a trait's type parameter is an error** (AGORA-1872):
  `% Join [A B]` and `% Join [A : Show]` were read as `% Join [A]`, the rest
  without a word. Migration: one name between the brackets; what a trait needs
  of its type stands behind them, `% Join [A] : Show`.

### Fixed

- **`\` hands on an error of the type its function returns, whatever stands
  behind it** (AGORA-1872). The type was asked of a direct call alone: `\ r` of
  a name, a field or an element, or a call through a closure or of a generic
  function put the error as it was into the function's result, and LLVM
  refused the module. Now the error is at the `\`, and it writes the match
  that makes one type of the other.
- **An error in what nurlc writes for a `\` is shown at the `\`**
  (AGORA-1872), not in a text nobody wrote.
- **An argument of a generic type is a type** (AGORA-1872): `( Wrap 3 )`,
  `( Wrap → )` and `( Wrap )` of the program's own `Wrap [A]` were modules LLVM
  refuses.
- **A bare `T` or `F` on the left of a number is a number of its type**
  (AGORA-1872), as it is on the right: `< F n` was a module LLVM refuses.
