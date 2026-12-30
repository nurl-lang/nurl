### Fixed

- **Safe code no longer writes through a raw pointer by handing what it points
  at to an `inout` parameter** (AGORA-2068): `( bump . p n )` and `( bump . p k )`
  with `p` a `*T` were accepted outside `unsafe` code, and with the null pointer
  wrote at any address the program named. They are refused, as `= . p n v` is.
