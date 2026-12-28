### Fixed

- **Two arms' closures over one local are each asked whether they own it** (AGORA-1954).
  `^ ? c \ → i { ^ ( string_len q ) } { : i k 1 \ → i { ^ + ( string_len q ) k } }`: the first
  closure owns the local `q`, the one in the block only views it, and the program was
  accepted for the first one's sake and read freed memory.
  Migration: write the closure as the arm itself, or capture a copy bound in the function.
- **`^ ?? o { T k → ? c \ … \ … F → … }` may capture a local of the function**, at any depth
  of bare arms, as `^ ? c \ … \ …` could. It was refused.
