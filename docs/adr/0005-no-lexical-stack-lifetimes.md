# ADR 0005 — No lexical stack-lifetime markers

Status: accepted (2026-09-12)

## Context

nurlc emits every `alloca` in the function's entry block ("Entry-block
alloca hoisting" in `compiler/nurlc.nu`). A slot lives for the whole
function, and none is reused across a loop's iterations. nurlc emits no
`llvm.lifetime.start` / `llvm.lifetime.end`, so AddressSanitizer's
use-after-scope detection does not see a slot read after its NURL block
ends ([`docs/BUILDING.md`](../BUILDING.md#sanitizer-coverage)).

Lexical lifetime markers would let LLVM reuse stack slots and let ASan
report a use after scope. They would not fix a memory error:

- inside one frame a slot outlives its block, so reading it after the
  block is not a read of freed memory;
- the escape that is one, a stack reference that outlives its function,
  is rejected by the ownership rules in every spelling: assignment, a
  struct field store, a conditional arm, a closure of a closure, nested
  blocks, a loop body, a call, a block-expression initialiser
  ([`docs/MEMORY.md` §2.3](../MEMORY.md)).

Markers would also have to account for code that reaches a slot after
its lexical block has closed: a `;` defer runs during the return, after
the block that allocated the slot.

## Decision

nurlc does not emit lexical stack-lifetime markers. Entry-block allocas
with function-wide lifetime stay the model.

## Consequences

- ASan's use-after-scope check is not a detection control for NURL code.
  The sanitizer gates rely on heap use-after-free, heap out-of-bounds and
  stack-use-after-return controls.
- Reopen this for stack reuse (deep recursion, large frames) or for
  use-after-scope detection. A change then has to place every lifetime
  end after the last access, including accesses made by deferred
  cleanup.
