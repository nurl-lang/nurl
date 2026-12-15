### Changed

- **A field holding a number, written out, is translated** (AGORA-1187). `( nurl_print_int . st chars )` writes out a struct field that holds a number. Until now the `.nu` translator left it untranslated ("operand v0/chars").
  - The field is now read through the struct's pairs into a temporary bound around the write (`__operand` with the call's `fpre`; C.Elab's `numOutP` through `operandP`), as a field handed to a call already was.
  - Examples: accepted programs 36 → 37 (stun); unsupported own functions 202 → 199; conditional 47 → 49; 0 refused.
  - Test program `packages/nurl-cert/tests/number_field_handed_on.nu` gains `report`, which writes a number field out: every function is proved.
