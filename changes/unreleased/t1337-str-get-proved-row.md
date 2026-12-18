### Changed

- **`nurl_str_get` has a proved library row; chaotic-showcase is proved, every function** (AGORA-1337, for AGORA-1187).
  - **Before.** `nurl_str_get` reads bytes through a raw `*u`, so nurl-cert assumed it. A raw library function also keeps every other library function a stub (the body gate, AGORA-1305), so chaotic-showcase rested on 5 assumed functions (`nurl_str_get`, `float_sqrt`, `float_sin`, `float_cos`, `float_to_string`). Its 35 functions were conditional.
  - **Now.** `B.nurl_str_get_refines` proves the library's code against A2's step:
    - the model reads the code read for read: 0 for a negative index, else `strnlen` up to `idx + 1` (`scanCap`, with `scanCap_ok`), then the byte at `idx` before the NUL, else 0;
    - inside a text, every read stays in its block, at or before its NUL, and the call does not go wrong;
    - the A2 form is `slice_byte`'s: the index's operand read first, the text's read checked live, then a number the model does not track.
  - The translator and C.Elab take it as an intrinsic. So chaotic-showcase's library bodies translate: the float wrappers reach libm's rows, and `float_to_string` reaches `nurl_str_float`'s. Nothing is assumed, and all 35 functions are proved (examples: 132 → 167 proved functions).
  - **Test.** `packages/nurl-cert/tests/byte_of_a_text_by_index.nu`: a struct's text field at its number field, every function proved by C.Elab's own term.
