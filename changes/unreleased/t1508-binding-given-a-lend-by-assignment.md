### Security

- **A binding that `=` gave what another value keeps no longer releases
  it** (AGORA-1508). `: ~ String w ( mk )  ? c { = w . h s } {}  ( eat w )`
  gave the callee the field `h` released again; the same held for an
  element, a payload, a `vec_at` lend and a second name, for a struct and
  an option as for a String, in a loop, and for `vec_push`, a literal's
  field and a field store in the place of the `sink`. The callee now gets
  a copy on the runs the value is another's, by `w`'s drop flag, and `w`'s
  own value on the others. A value that cannot be copied (its type has a
  `% Drop` and no clone, or is an option, a result or a struct that holds
  one) is refused there: give `w` only values of its own, taken out of a
  container with `vec_remove` or `vec_pop`.
  `^ w` after `= w` gave it a field of the function's own struct on one path
  and a field of a parameter on another handed back the struct's, which the
  return released: it is copied now on the runs it is lent.
