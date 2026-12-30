### Added

- **`inline` works on a generic function** (AGORA-2131): `inline @ pick [A] ( Vec A )
  v i k → A { … }` puts `alwaysinline` on every instance. It was an error.

### Performance

- `( vec_at v i )` is always in the caller's own code (AGORA-2131). In a loop
  behind a long chain of tests LLVM took the call for one that hardly runs and
  left it there: parsing a file of floats retires 4 % fewer instructions.
