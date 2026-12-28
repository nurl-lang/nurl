### Changed

- **Arguments can be named in a call of a function with a `sink` or an `inout`
  parameter** (AGORA-1928), in the order it declares them: `( put x: n y: 3 )`.
  Such a call said "use of undefined identifier 'y'" or "'x' is not a binding in
  scope". Named in another order, the message gives the order. A call of a generic
  or foreign function, a method or a closure says that its arguments cannot be
  named.
