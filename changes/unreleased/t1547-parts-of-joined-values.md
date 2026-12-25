### Fixed

- **A part of a value that a join or a block hands on stays its owner's**
  (AGORA-1547, AGORA-1641). In safe code:
  - `: String k ? c . w s . u s  ( eat k )` released a field that its struct
    released again; the `sink` is given a copy;
  - what an arm lends out of an inner block's local, given to a binding outside
    it, was read after that local ended: `= m ? c ( same a ) a`, `: String t ? c .
    w s . u s  = y t`, and `: String t ( same ? c a . w s )  = y t`, where `same`
    hands its argument back. It is copied there, as `= y a` moves it;
  - `= r ( same { : W l ( mkw )  . l s } )` in an inner block compiled, and `r`
    read `l`'s field after `l` ended. It is refused, as `( same . l s )` is;
  - `( string_len { . ( mkw ) s } )`, a block that ends in a field of a call's
    result, leaked the result, and one given to a `sink` could release it twice.
- **A value with no copy that a call lends over a join is given to no owner**
  (AGORA-1547). `( eat ( same ? c . w f ( mk ) ) )` and `: H j ? c ( same a ) a
  ( eat j )` released what `w` and `a` still held. Refused, with what to write
  instead.
