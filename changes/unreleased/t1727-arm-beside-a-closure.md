### Fixed

- **A binding of an arm ends with the arm beside a closure too** (AGORA-1727).
  Where an arm or a block handed on another value of a type that holds a
  closure, a view or a slice, `? c { : C m ( mk )  ? d a m } { b }`, what it had
  bound itself was never released.
