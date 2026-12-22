### Fixed

- **nurlapi offers an import fix only when the import line ends the
  message** (AGORA-1378). It took the first ``$ `…` `` line after the cue
  anywhere in a diagnostic, so source text a diagnostic echoes (a quoted
  string the lexer refuses) could pose as a fix. `tools/check_import_fixes.py`
  writes its probe to a file of its own (`mkstemp`) instead of a fixed
  sibling name.
- **A diagnostic raised after its statement was read shows the line and a
  caret** (AGORA-1378). Diagnostics anchored at the statement's start
  printed only `file:line:col` and the message: an initialiser of the wrong
  type, a function body that ends without a value, an operand that returns.
  They now echo the source line and a caret like every other diagnostic.
- **An import path with a line break is refused at the `$`** (AGORA-1378)
  with a message of one line. It went on to "cannot open import" with the
  broken path quoted across lines.
