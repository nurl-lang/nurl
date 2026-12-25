### Performance

- **nurlc compiles large programs with up to 1.5 % fewer instructions and, compiling
  itself, 2.5 % less heap**: a line's end, its call and its names are found in the
  finished IR by one-byte searches, an argument's type is spelled once, and a value's
  node in the escape graph is two thirds of its size.
