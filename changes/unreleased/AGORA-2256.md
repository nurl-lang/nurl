### Fixed

- **nurl-cert proves a program that reads one field of a struct while another
  changes** (AGORA-2256). `: s t ( string_data . p a )`, then
  `` ( string_push_str . p b `c` ) ``, then a read of `t` was refused, though it is
  correct; so was the same of a struct in a struct. A name for a field,
  `: String n . p b`, stays proved beside such a change too.
