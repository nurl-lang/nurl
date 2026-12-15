### Changed

- **A field holding a number, handed to a call, is translated** (AGORA-1187). `( weight . it size . it kind )` hands on a struct field that holds a number, or an enum of numbers (its tag). Until now the `.nu` translator left any field passed as an argument untranslated ("a field as an argument").
  - The argument is now the field's projection, bound around the call (`__field_temp`) and read where it is handed on.
  - A field holding a buffer, a struct or anything else handed on whole is left out as before.
  - Examples: unsupported own functions 218 → 214, conditional 39 → 41, 0 refused.
  - New test program `packages/nurl-cert/tests/number_field_handed_on.nu`: every function proved.
