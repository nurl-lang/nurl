### Fixed

- **A function that hands back a closure taking an `inout` parameter no longer takes one itself** (AGORA-1317).
  - **The bug.** A call of `@ twice i k ( @ i inout P ) step → ( @ i inout P )` was refused: "inout argument to 'twice' must be a mutable ': ~' binding". When the callee's signature has no `inout` positions, nurlc read the positions off the callee's own type, a step meant for a call through a closure value. A declared function's symbol holds its result type, so the returned closure's `inout` parameter was taken for the function's. The same step also marked that parameter changed and reallocated in the function's summary.
  - **The fix.** Only a closure value, a binding or parameter that shadows any function, is read by its type (`compiler/nurlc.nu`, `gen_call_body`).
  - **Test.** `compiler/tests/closure_returned_takes_inout.nu`.

### Changed

- **`examples/chaotic-showcase.nu` is safe NURL: no raw pointers, no `unsafe`** (AGORA-1317).
  - **What changed.** The expression DAG is an arena, a `( Vec Expr )` whose nodes name their children by index. Shared subtrees stay shared, and the arena owns every node. The parser state is a struct each parser takes `inout`, and the arena lives inside it. Its three stress axes stay: dense prefix float math, the recursive `Expr` ADT matched by nested `??`, and parser combinators that return closures capturing closures. Those closures now take the state `inout`, which needed the fix above.
  - **What it removes.** 22 `unsafe` functions, the module-global node list and every `Box`. The output is byte-identical.
  - **Why.** It was the only example with `unsafe` functions, and an unsafe function is vouched for, never proved. All 35 of its functions were unsupported or open in nurl-cert's coverage.
  - **Coverage.** More of its code now translates. The program is still unsupported because of its closures that take the parser state `inout` (AGORA-1319) and its field stores.

- **nurl-cert reads numbers in enum payloads** (AGORA-1317).
  - **Before.** An enum whose variants carry numbers alone (`Add i i`, `Rect f f`) was translated only for payload-free literals and for matches of payload-free variants.
  - **Now.** A literal with payloads is a number too, when each operand is a constant or a variable of a number type read by no path (`__scalar_payload`, `C.Elab.scalarPayloadB`). A match binds its payloads, each a number the model does not track (`__plain_enum`, `C.Elab.plainVars`, `rhsPayload`). The translator and `C.Elab` agree on both, and no theorem changed.
  - **Test.** `packages/nurl-cert/tests/numbers_in_enums.nu`: every function proved, the kernel's own term (before: "match arms").
  - **Not in this change: a number stored into a field in place** (`= . ps pos + . ps pos 1`) stays untranslated ("store to vN/field"). Dropping the store would leave the model reading the field's old value. A later `if` on it, or on a copy of it, would then branch on a value the program no longer holds, and the certificate's runs would miss real executions. The store has to update the field's modelled value: an in-place field update in A2, follow-up work.
