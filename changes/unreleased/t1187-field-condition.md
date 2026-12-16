### Added

- **nurl-cert translates a number field read as an `if`'s condition, or handed to `nurl_str_int`, `nurl_str_float` or `nurl_argv_get`** (AGORA-1187).
  - The field is read through the pairs (`.fst`, `.snd`) into a temporary bound around the statement, as a field operand of a computation already is. The read is checked live, so a field of a moved struct is still refused.
  - C.Elab builds the same term (`goIte` and the digits' branch read the operand with `operandP`).
  - Before, such a function was unsupported (`operand v11/ok`). `msgpack_demo`'s and `selfsigned_cert`'s `main` are now translated (conditional on the library functions they call).
