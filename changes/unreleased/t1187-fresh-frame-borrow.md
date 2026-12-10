### Changed

- **The checker decides a borrow of a frame's own binding fresh** (AGORA-1187, AGORA-909). `C.inferRhs2` now marks `.borrow y` fresh when `y` is an owner or an `inout` parameter of the frame (`isFrame`, moved to `C/A2Rhs.lean`). A2's `RhsT.borrow` already allowed this. So `edit false` can change elements through such a borrow, as the translation of a mutating closure's call will need.
  - `inferRhs2_sound` proves it from `isFrame_sound`, with no theorem statement changed and no axiom added.
