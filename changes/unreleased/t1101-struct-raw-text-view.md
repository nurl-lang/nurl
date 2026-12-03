### Added

- **A struct of the program's own with a raw-text field certifies** (AGORA-1101, certify M2). `nurl-cert` and the certificate's elaboration (`C.Elab.tyR`, `aggS`) translate an `s` (`i8*`) field of such a struct as a view, `(.slice .int)`. This holds because safe code stores no fresh string there (MEMORY.md §2.13, EG_FRESHSTR).
  - In a struct literal, a view goes in as it is, and owned text goes in through a `.view` of it. A string literal written straight into the field is refused with its own reason ("a string literal held in a struct field").
  - A struct the standard library defines keeps its raw pointers (an `Rc`'s `ctl`, a `Cell`'s `ptr`) refused, as "a raw string held in a field of the standard library's type".
  - Before, every raw-text field was refused, the largest family in certify's coverage reasons.
- **Core IR: an eighth `ty` flag, `l`** (AGORA-1101). It marks a named type the standard library defines, or one whose defining file nurlc does not know (fail closed). Readers that test the flags by letter (tools/ncore, nurl-cert, `C.Elab`) are unaffected; `C.Elab.libTyB` and nurl-cert's `__lib_ty` read it.
