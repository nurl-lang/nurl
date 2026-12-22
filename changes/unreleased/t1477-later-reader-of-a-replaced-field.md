### Security

- **A reader of a field goes with the binding that took the field's old
  value, whichever that is** (AGORA-1477). After `: ~ String a ? p . h t . o t`,
  `: ~ String b . h t` and `: ~ String c . h t`, a store to `. h t` hands the
  old value to `b` where `a` reads the other field, and `= b ( mk )` freed it
  under `c`. A use of `c` after that is refused.
