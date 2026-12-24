### Security

- **A closure that gives away a struct it holds by pointer takes it from
  the binding** (AGORA-1507). `: ~ P z ( mk )  : g \ → i { ^ ( eat z ) }`,
  `P` a struct of two fields or more: running `g` twice, running it after
  `z` was handed on, or reading `z` in another closure afterwards used
  the released value, and where `z` only borrowed (`vec_at`, a field, a
  parameter) its owner released it as well. Of what the binding only borrows the
  closure hands on a copy now. A second run, and a read of what is gone,
  is an error that names the binding and where it went; where the checker
  cannot see how often the closure runs, the second run stops the
  program.
  A struct, an option or an enum the closure builds over the binding,
  `: W w @ W { z 1 }`, holds a copy: it took the value, and a read of `z`
  after the closure had run used the released one.
  Migration: give the binding a new value after the call (`= z …`), or
  hand over a copy, `( eat ( mem_dup z ) )`.

### Changed

- **"is used after it was moved" no longer advises a copy of a type that
  has none** (AGORA-1507): for a type with a `% Drop` and no clone it says
  so, and names what works.
