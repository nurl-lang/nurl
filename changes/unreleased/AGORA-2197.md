### Fixed

- An error in the parameters of a generic function stands in the file. It was
  placed in a text named `<gsig>`, or nurlc ended with "cannot open '<gsig>'"
  (AGORA-2197).
- A binding whose value is a select is refused where it stands, and not at a
  line of the text the select is compiled to (AGORA-2197).
- `( Box 1 )` for a generic `Box`: the message no longer proposes
  `@ Box { 1 }`, which is refused as well (AGORA-2195).
