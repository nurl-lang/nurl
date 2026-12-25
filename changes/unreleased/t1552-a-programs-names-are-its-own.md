### Changed

- **A function named like a method or an instance nurlc writes is an error**
  (AGORA-1552), and so is one whose name begins with `drop__`. `% Say B` is
  written as `say__B` and `( same [i] x )` as `same__i64`: a function of the
  program with such a name was called in its place, without a word, and with
  `drop__B` the `B` was never dropped. Migration: rename the function, as the
  message says (`drop_B`).
- **A function named after one of the runtime's or of the C library's that
  every program has must have its signature** (AGORA-1552), as one named
  after a C function the library declares already did: it takes that
  function's place for the library too. `@ access i x → i` was reported as a
  wrong argument inside the standard library. Migration: rename it
  (`my_access`).

### Fixed

- **Globals and parameters have names of their own in the generated code**
  (AGORA-1552). A global `: ~ i environ 5` took the place of the C library's
  `environ`, `: i malloc 4` was no valid module, and a parameter named `arm_2`
  met a block of that name. They are names like any other now, and so are
  `entry` and `r1` for a parameter, which were refused.
- **A function of the program's own is no instance of the library's**
  (AGORA-1552): `@ vec_get__first ( Vec String ) v → String { … }` was taken
  by its name for `vec_get`, and what it made leaked.
- **A binding that holds a closure hides a function of the runtime**
  (AGORA-1552): with `: ( @ i i ) strlen \ i x → i { … }`, `( strlen 3 )` was
  checked against the C function's parameters.
