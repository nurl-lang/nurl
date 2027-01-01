### Fixed

- **`certify` refused a function that hands on lent text if the one that lends
  it was defined below** (AGORA-2266): `@ g M m → s { ^ ( f m ) }` above `f`.
  `nurlc --emit-core` says `ret_unowned=1` of it in either order now. Compiled
  code does not change.
