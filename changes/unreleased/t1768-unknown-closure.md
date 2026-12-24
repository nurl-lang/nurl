### Fixed

- **Breaking: a view ends where a closure whose body is not known is handed
  what it views** (AGORA-1768). `: ( Slice i ) q ( slice_from_vec [i] z )  ( f
  z )`, `f` a parameter, a field or an element, read freed memory where `f`
  grew `z`. The view, or an element lent out of `z`, is read before the call
  or taken after it. The same holds for a function that runs its closure
  parameter on `z`: where the caller's closure is known, by what its body does.
