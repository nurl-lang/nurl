### Added

- **`string_new`, `string_with_cap`, `string_eq` and `string_push_int` are proved primitives** (AGORA-1306). Each now has a proved row in `B.summaryTable`, and nurl-cert and C.Elab translate a call of it as an A2 construct. Before, each was a raw library function taken in as a stub, so a program calling one was conditional at best. Together they were among the most common reasons a conditional example function was not proved (note `agora-1187-levers`).
  - `B.string_new_refines`: `string_new` makes a fresh buffer of `growCap 0 1` cells with the NUL in its first cell (`B.strFresh`, `B.str_fresh_run`). In A2 that is `.new .int`, as `string_from`'s is.
  - `B.string_with_cap_refines`: `string_with_cap n` makes the same kind of buffer with room for `n` bytes and the NUL: the first buffer `vec_with_cap [u]` makes of `n + 1`, at least 4 (`B.reserveZ_vecNew`). Or the count or size check panics before anything changes. In A2: `.ite .any (.letv x (.new .int) rest) .panic`, with the count read first.
  - `B.string_eq_refines`: `string_eq` answers 1 exactly when both strings hold the same bytes, NULs among them. It compares the two lengths, then `memcmp`s the buffers; every read is inside them (`B.memcmpM_cells`, a `memcmp` over any bytes). In A2, both strings are read, then a number the model does not track, as `nurl_str_eq`.
  - `B.string_push_int_refines`: `string_push_int` takes `nurl_str_int`'s fresh text, appends it with `string_push_str`'s append (in place, or one reallocation to the block past the text's), and releases the text. In A2 it is `string_push_char`'s push through a borrow. The model's heap ends one block longer, and that block is not live; `B.Sim` asks nothing of it (`B.Sim.congrLe`, `B.srep_congr`).
  - `formal/Check.lean` checks each row's refinement against its operation (`B.stringNewOp`, `B.stringWithCapOp`, `B.stringEqOp`, `B.stringPushIntOp`). The table has 60 proved rows; it had 56.
  - New test `tools/ncore/elab/string_made_compared_and_given_digits.nu`: every function proved, the term the kernel's own (`Cert.elab`), the binary's drop graphs validated.

### Changed

- **`string_push_int` appends through `string_push_str`.** Before, it used the raw append and then the seal, which could grow the buffer twice: once for the digits and once more for the NUL. `string_push_str` reserves room for both at once, and takes the fast path (no view binding) when the room is there. Its proved row is of this code.
- `packages/nurl-cert/tests/static_text_from_a_library_function.nu` and `library_function_calling_another_taken_in.nu` now call `string_push_float` as their raw library function: `string_push_int` is a proved row now.
