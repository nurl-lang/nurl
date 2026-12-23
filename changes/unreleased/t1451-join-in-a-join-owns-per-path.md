### Fixed

- **A `?` / `??` that selects a binding hands it over once** (AGORA-1451).
  `= keep ? c x y` of an option or a result, and a binding of a join with
  a field or a call's lend on one arm of a join inside it
  (`: String keep ? c ? d . b f x y`), were taken for owned throughout:
  the selected value was released twice in safe code. The owner an arm
  selects now moves into the binding wherever the join stands: alone, as
  an arm of another join, or at the end of an arm or of a value block.
- **An owner and the binding a `?` / `??` gave its value to release it
  once, whichever is handed on** (AGORA-1451, AGORA-1504). After `: String
  e ? c m ( mk )`, `m` given to a `sink`, stored, passed `inout`, returned
  or captured released its value twice, and any new value for `m` leaked
  the old one or released a Vec's element twice (`= m ( vec_at v 0 )`).
- **A part taken out of a value is not read through a second name of it**
  (AGORA-1504). `: W q ( id m )  ( eat . m a )  ( show q )` compiled and
  read freed memory. Refused now, as `( show m )` there is. Migration:
  read `q` before the take, or give the taker a copy, `( mem_dup . m a )`.
- **A field handed to a `sink` through a second name of a parameter is
  released once** (AGORA-1504). `: ~ W c p  ( string_free . c a )  = . c a v`
  emptied the field in `c` and left it in `p`, whose release freed it again.

### Changed

- **A binding selected by a join at the end of an arm is moved, as by the
  join alone** (AGORA-1451). After `: String keep ? c { : String z ( mk )
  ? d z x } y`, a use of `x` is refused: `keep` holds its value where `d`
  does not hold, and `x` handed on or changed there was a use after free.
  Migration: read `x` before the binding, or give the arm a copy,
  `( mem_dup x )`.
