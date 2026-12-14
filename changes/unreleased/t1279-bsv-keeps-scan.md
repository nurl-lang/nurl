### Changed

- **Compiling a module with a large by-value type reads its text once** (AGORA-1279). Before the byval rewrite, the compiler looks through the whole module for functions whose aggregates must stay (`__bsv_keeps`). It used to walk every byte twice: once for each line's end, then again for its `@`s. Now it does one walk per line, from one `@` to the next, eight bytes at a time.
  - packages/nurllama: 33.95 G → 33.63 G instructions to compile (−0.94 %), output byte-identical.
  - Modules without such a type never run this pass; that includes the compiler itself.
