### Performance

- **Long literals compile in proportion to their length** (AGORA-1964). Each
  owned element of a slice literal, and each owned field of a struct literal,
  read the rest of the literal again and copied the list of those before it. A
  slice of 1 000 structs with a `String` each takes 263 M instructions, where it
  took 2 303 M. (With a `^` or a `\` in each element it still takes more than
  that: every way out releases all the elements before it.)
