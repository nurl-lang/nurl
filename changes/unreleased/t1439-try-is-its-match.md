### Fixed

- **`\ q` over a binding, a field, a block or what a `?` picks no longer
  leaves its payload with two owners** (AGORA-1439). `\ e` is compiled as the
  match it stands for, `?? e { T v → v  F x → ^ @ !T E { F x } }`, so whose the
  payload is, and the error, is what it is there. `( eat \ q )`,
  `@ H { \ . w r }`, `( vec_push v \ q )` and, for a value with no copy, even
  `: %Say x \ q` were a use after free in safe code.
- **The payload that a `\` hands to a call is released after it**
  (AGORA-1660): `( size \ ( conf h ) )` leaked it, and so did `\ ( mk )` as a
  statement and as the value of a block or an arm.
- **A match over what a `?` or a `??` picks owns what the arms of the pick
  hand over** (AGORA-1439). `?? ? c { ( mk ) } { ( mk ) } { T v → … }` leaked the
  payload, and `^` of a payload picked out of two names handed back what those
  names release. An enum picked so is released as well.
- **An error of type `s` is handed on out of a match over a call** (AGORA-1439):
  `?? ( parse x ) { T v → … F e → { ^ @ !i s { F e } } }` was refused as a view of
  a value released before it, where the call lent nothing.
- **`?? ? c a b { … }` compiles**: the `{` behind the two values opens the arms
  of the match, and was taken for a branch of the `?` that lacked an operator.

### Changed

- **A payload with no copy, picked by name, is not taken through the pick**
  (AGORA-1439). `?? ? c a b { T v → ( eat v ) F _ → {} }`, with `a` and `b`
  results of a type that has a `% Drop` and no copy, compiled and released the
  payload twice; it is an error now.
  Migration: name what is picked and match the name,
  `: !Res i p ? c a b  ?? p { T v → ( eat v ) F _ → {} }`.
- **An error about a borrowed value that has no copy names who keeps it**:
  "It stays with 'h.o', which still owns it: read it there, …".
