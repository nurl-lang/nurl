### Fixed

- **A binding can be given a part of its own value** (AGORA-1483). `= c (
  vec_at [C] . c kids 0 )`, one step down a tree, released the tree and went on
  with a child that was gone with it. The part is copied first, whether it is
  read in place, by a call, through a name or by an arm, and into an `inout`
  parameter as well.
