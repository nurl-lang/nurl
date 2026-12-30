### Changed

- **nurlc reports every `unsafe` that changes nothing** (AGORA-2125): the
  warning "guards nothing" covers `unsafe &` on a foreign function of a
  program's own, which only `unsafe` code may call anyway. Before a type, a
  constant, a global or an import the word is an error; it was taken without a
  word, and made the next foreign function `unsafe`.
