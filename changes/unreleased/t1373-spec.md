### Removed

- **The grammar snapshots `spec/grammar_v0.1.ebnf` … `spec/grammar_v2.2.ebnf`**
  (AGORA-1373). Nothing read them, and they stopped at v2.2 while the
  grammar is v2.12. `spec/grammar.ebnf` is the grammar; earlier versions
  are in git history.

### Changed

- **`docs/spec.md` and `spec/grammar.ebnf` state the language nurlc
  accepts** (AGORA-1373). Hexadecimal and binary integer literals,
  foreach over a `Vec`, supertrait and associated-type productions, the
  set-at-start global initialiser and `inout` closure parameters are
  specified; history, measurements and restated ownership rules are
  removed (the borrow-checker sections link docs/MEMORY.md).
