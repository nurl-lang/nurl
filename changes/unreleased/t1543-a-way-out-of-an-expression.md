### Fixed

- **A way out in the middle of an expression releases what the expression had
  made so far** (AGORA-1543). `( two ( mk ) \ ( g ) )` and
  `@ P { ( mk ) \ ( g ) }` leaked the value of `( mk )` where `g` failed. The
  same held for a `^`, a `break` and a `continue` in the arm of a `??` or a
  `?` that stands there, and for a slice literal.
- **A trait object in a literal that is an argument is released once**
  (AGORA-1816): `( f @ Held { ( dyn Say @ Dog { ( mk ) } ) 2 } )` was a use
  after free. A literal that ends a block given to a call or a field,
  `( f { @ Text { ( mk ) 1 } } )`, was released by nobody.
