### Fixed

- **nurl-cert 0.33.45 accepts a function whose raw text is its own on some
  calls and a parameter's on others** (AGORA-2267), and its term of a program
  with text out of a parameter is built by Lean's kernel. `nurlc --emit-core`
  says `retdyn=1`, `retost=1` and `lkind` of the first. Compiled code does not
  change.
