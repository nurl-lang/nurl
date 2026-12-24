### Security

- **A reader of a field goes with the binding that took the field's old
  value, whichever that is** (AGORA-1477). After `: ~ String a ? p . h t . o t`,
  `: ~ String b . h t` and `: ~ String c . h t`, a store to `. h t` hands the
  old value to `b` where `a` reads the other field, and `= b ( mk )` freed it
  under `c`. A use of `c` after that is refused. Migration: give `c` a copy,
  `( mem_dup . h t )`. And a reader that may name
  another binding (`: ~ String c ? p . h t y`) goes on naming it after the
  store: a push through `c` that moved `y`'s buffer under a live view of `y`
  was accepted.
