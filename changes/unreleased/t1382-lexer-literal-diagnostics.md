### Fixed

- **A float literal whose exponent has no digit is refused at the literal**
  (AGORA-1382). `1.0e`, `1.0e+` and `-2.5e-` were accepted and reached
  clang as IR it rejects; nurlc now reports `malformed float literal` at the
  literal's first character.
- **An unterminated backtick string is reported at its opening backtick**
  (AGORA-1384), as `unterminated string`, instead of at the end of the file
  as an operator short of an argument.
- **Malformed hex and binary literals are reported at the literal**: `0x`
  and `0b` with no digit pointed at the token before them.
- **nurlfmt leaves a string that runs to the end of the file as it is**
  (AGORA-1384): it added a newline after it on every pass, so formatting
  such a file was never idempotent.
