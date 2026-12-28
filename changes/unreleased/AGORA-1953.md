### Fixed

- **A closure made in an arm of a `?` or `??` is handed on where the join's value is taken**
  (AGORA-1953). `@ pick i g → ( @ i ) { ? > g 0 \ → i { ^ + g 40 } \ → i { ^ g } }` released
  the closure in its arm and then returned it, so the caller ran freed memory; so did
  `^ ?? o { T s → ? c \ … \ … F → \ … }`, a join that is an arm of a `??`. Migration: none.
