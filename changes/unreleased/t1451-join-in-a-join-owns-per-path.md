### Fixed

- **A `?` / `??` that selects a binding hands it over once** (AGORA-1451).
  `= keep ? c x y` of an option or a result, and a binding of a join with
  a field or a call's lend on one arm of a join inside it
  (`: String keep ? c ? d . b f x y`), were taken for owned throughout:
  the selected value was released twice in safe code. The owner an arm
  selects now moves into the binding wherever the join stands: alone, as
  an arm of another join, or at the end of an arm or of a value block.

### Changed

- **A binding selected by a join at the end of an arm is moved, as by the
  join alone** (AGORA-1451). After `: String keep ? c { : String z ( mk )
  ? d z x } y`, a use of `x` is refused: `keep` holds its value where `d`
  does not hold, and `x` handed on or changed there was a use after free.
  Migration: read `x` before the binding, or give the arm a copy,
  `( mem_dup x )`.
