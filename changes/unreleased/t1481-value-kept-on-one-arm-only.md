### Fixed

- **A view ends where its owner may be given another value** (AGORA-1481).
  `= c ? k ( fresh ) c` was read as "c keeps its value", because one arm is `c`
  itself, so a view of the old value, `: s v ( string_data . c s )`, could be
  read after the other arm had released what it points into: a use after free in
  safe code. The same with a `??` or a block for the join, with the payload of a
  result that may be `c`'s value or a fresh one, with a call that may hand back
  another binding's value, and in a caller whose `inout` argument is given such
  a value.

  A field of the old value, `: String v . c s`, read after such a line is refused
  as well, with the message a plain `= c ( fresh )` in one arm of a `?` gives;
  nurlc used to keep the old field alive for its reader. Read the field before
  the line, or bind a copy, `: String v ( mem_dup . c s )`.
