### Fixed

- **A raw string read as an argument, a field or an element is a view of its
  binding** (AGORA-1926). `( show m { = m ( next m ) 4 } )`, `m` a `: ~ s`, read
  the string that `= m` had released; so did `@ W { m { = m … } }`,
  `[ s | m { = m … } ]`, `( show m ( eat m ) )` with a `sink` parameter in `eat`,
  and a struct or a `?s` that views `m`, given a new value together with `m`. In
  v0.106.0 too. Refused now. A struct of views that a field names is copied there:
  `@ P { w … }` leaves `w` usable.
  A closure is read the same way: `( app f { = f ( mk 2 ) 4 } )`, `f` a `: ~`
  binding, ran `f` in the environment that `= f` had released.
  Migration: give `m` its new value on a line of its own, or hand over a copy,
  `( nurl_str_cat m `` )`.
