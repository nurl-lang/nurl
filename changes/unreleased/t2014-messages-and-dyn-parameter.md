### Fixed

- A module that takes a `%Trait` parameter and makes no such object itself
  compiles to a module LLVM accepts (AGORA-2012).
- Messages: a call that starts with `(`, `@`, `[` or `\` is told that no
  parentheses group a value (it was told a cure that did not mend it); an
  unclosed `(` in an enum's body is reported on its own line of the file; an
  incomplete declaration's type is shown as NURL writes it; a quoted text ends
  at a carriage return (AGORA-2014).
