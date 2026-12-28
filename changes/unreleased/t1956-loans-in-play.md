### Performance

- **Programs whose functions borrow much compile faster** (AGORA-1956). The
  ownership check asked every change to a value about every loan its function had
  ever made on it, and nearly all of those were held by nothing any more. It asks
  about the ones in use now. `packages/lua` compiles with 32 % fewer instructions,
  and nurl-cert with 10 % fewer, in 30 MB less memory. A function that gives
  one variable a value in many branches, or an interpreter's loop with many arms
  that leave it, takes time in proportion to its size, where it took the square.

### Fixed

- **A view taken again in an inner loop is no longer refused** (AGORA-1956). An
  outer loop that clears a view, gives what it viewed a new value, and takes the
  view again in a loop inside it (`~ < m n { … = . p b ( string_data . p c ) }`)
  is correct. The ownership check took the view of an earlier round for the one
  held now, and said it had ended.
