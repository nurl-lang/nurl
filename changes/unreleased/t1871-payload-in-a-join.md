### Changed

- **A payload with no copy, matched out of a temporary, goes with a join that
  names it** (AGORA-1871). In `?? ( mk ) { V a → ( us ? c a ( mk2 ) ) … }` the
  name `a` may not be read after the call: the join's value took it out of the
  temporary and ended there. A program that did read freed memory. Bind what is
  matched first, `: E e ( mk )  ?? e { V a → … }`, and `a` is only lent.

### Fixed

- **An enum's payload is only lent by a join that names it** (AGORA-1871).
  `?? e { V a → { ( us ? c a ( mk ) ) ( us a ) } … }` was a use after free in safe
  code: the arm took `a` out of `e`, and the call's temporary released it. Where
  `e` was read afterwards, the payload was silently empty. What takes the join's
  value over is handed a copy now, as with a local.
