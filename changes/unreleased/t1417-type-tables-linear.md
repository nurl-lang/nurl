### Performance

- **A program with n types compiles in time linear in n** (AGORA-1417,
  AGORA-1418, AGORA-1361). Five tables of the compiler cost each new type,
  parameter or impl a pass over everything before it:
  - a struct's or enum's source column, kept for a layout diagnostic, was
    found by reading the source again from its first byte for every type;
    the lexer's own column is stored instead;
  - "does this type hold a vector aligned above 16 bytes" walked the type's
    fields again per question, and kept for each type a string of every
    type that names it; a mark is now carried to those types once, when the
    vector field is declared;
  - the type of a call's k-th parameter was cut from a copy of the list's
    tail per step;
  - the supertrait checks still to be made, and a trait's impl list, were
    strings built again for each impl;
  - the coherence check searched the trait's impl list for each new impl.

  Output is byte-identical. CPU time before → now at n = 8 000: structs
  with a `String` field 0.85 → 0.12 s (peak RSS 228 → 23 MB), structs that
  each hold the one before 0.83 → 0.13 s, impls of one trait 3.3 → 0.8 s
  (278 → 60 MB), functions over a struct with a `v256` field 18.8 → 0.58 s,
  a chain of structs down to one 6.9 → 0.09 s, a call with n arguments
  27.9 → 1.6 s.

### Fixed

- **A type declared on the line where a multi-line string ends is accepted**
  (AGORA-1417). The compiler lexed the declaration's line from its first
  byte, met the string's closing backtick as an opening one, and refused the
  program with `unterminated string`.
