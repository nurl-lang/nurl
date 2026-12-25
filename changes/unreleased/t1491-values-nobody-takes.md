### Fixed

- **A value nobody takes is released wherever it is left** (AGORA-1491,
  AGORA-1536). A raw string a call made leaked as a statement, in an arm, a loop
  or a closure's body, `( nurl_str_cat a b )` included. A value of any other
  type, a `% Drop` one with its destructor, leaked where an arm beside it had
  none (`? c { ( mk ) } { = k 1 }`, `? c {} { ( mk ) }`), in a bare block
  (`{ ( mk ) }`) and as the last call of a `→ v` closure. Of 420 generated
  programs, seventeen kinds of value in twenty-seven places, 184 leaked.
- **The value a body falls off with may come out of a block in an arm**
  (AGORA-1536). `@ f b c → String { ? c { { : String a ( mk ) a } } { ( mk ) } }`
  gave its caller a String it had already released: the inner block counted as a
  statement whose value nothing takes. A slice, a raw string and a type without a
  copy, bound in such a block two joins deep, are refused now where they were
  read after their release.
- **A `??` of slices that calls made is released** as the `?` of them is
  (AGORA-1536), where only a literal in its arm counted as the caller's own.
