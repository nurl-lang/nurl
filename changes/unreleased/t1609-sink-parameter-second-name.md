### Fixed

- **A `sink` parameter handed on under a second name is moved** (AGORA-1609).
  `: ~ String a e  ( vec_push [String] d a )`, `e` a `sink` parameter, gave the
  String to the Vec and left `e` usable: a later read of `e` was a use after
  free in safe code. It is refused, as it was for a local.
- A binding given away through another name of it is reported as that, `its value
  was given away through another name of it`, where the message spoke of a match
  the program does not have.
