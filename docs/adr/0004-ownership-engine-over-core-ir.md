# ADR 0004 — One ownership engine over a core IR

Status: accepted (2026-11-13, AGORA-441); the engine decides by default
since 0.100.0 (AGORA-877)

## Context

nurlc decided ownership in two places. The borrow walk (`bck_*`) read a
log of rows written in surface terms by the code generators and decided
what to refuse; the drop decisions in `mem_*` decided what to release.
Each read the other's facts. Memory-safety holes were closed one surface
shape at a time, and on 2026-11-13 that path was measured not to
converge:

- `compiler/nurlc.nu` grew from 56,991 lines (2026-10-15) to 99,543
  (2026-11-13), about 3,400 lines a day in the last week, almost all of
  it fixes for one shape each. Hole tickets opened and closed at about
  60 a day each way; 26–32 % of them were the rest of an earlier fix.
- Of the 200 most recently closed soundness tickets, 91 were one
  ownership shape handled in one spelling and missed in another (a join,
  a value block, a try, a defer, a field path against an alias), and 46
  were a caller not knowing what a callee keeps, lends, changes or drops.
  17 of the 25 open precision refusals came from facts kept per binding
  where a field path or an element mattered.
- About half of the compiler was ownership machinery, with no canonical
  form: 807 calls into `bck_*` from 237 functions, 122 `g_bck_*` globals,
  76 per-binding fact families with their own joins and fixpoints, and
  about 30 module-end passes in a fixed order. The walk cost 28 % of a
  self-compile.

The formal model (`formal/A2`) has no surface forms: a statement
language of bindings, calls with every argument named, assignments,
conditionals, loops and scopes, with each call checked against its
callee's summary.

## Decision

Replace the borrow walk's decisions with one ownership engine that runs
over a core IR:

- **The core IR** is A2's statement language, extended where NURL has
  more. The fused walk emits it per function as a by-product of parsing
  and typing. Every producer (a call, a literal, a join, a value block, a
  try) is bound to a temporary before anything consumes it, so each
  construct is lowered once and each consumer sees only an operand.
  [`docs/dev/CORE_IR.md`](../dev/CORE_IR.md) describes it.
- **One analysis.** A forward dataflow over places (a variable and a path
  of fields, elements and payloads), with loans of two kinds (a handle
  copy, a view into a buffer) and three effects (`realloc`, `drop`,
  `replace`). A use of a value whose loan has ended is the one borrow
  error.
- **Summaries** are A2's function records with paths, computed by the
  same analysis over the whole program until none grows, so definition
  order plays no part.
- **The reference checker** `tools/ncore` states the rules as a table
  (`tools/ncore/RULES.md`); the engine in `compiler/nurlc.nu` transcribes
  it and is compared with it on every hole probe
  (`tools/ncore/engcmp.py`).

The stages were S1 (nurlc emits the core IR), S2 (the engine decides),
S3 (drops and drop flags from the engine) and S4 (code generation from
the core IR). The engine decides by default and the walk reads only
functions that may use raw memory, for their summaries; running both
checkers on every function was rejected for its cost on the self-compile
(+14 % instructions, +7 % peak RSS).

Five language questions came with the design:

- **D1** — closure types and trait methods carry an ownership summary
  that a caller who cannot see the callee reads from the type.
- **D2** — `unsafe`, raw and foreign functions declare their summary in
  source, beside the function.
- **D3** — a shared `Rc` payload: settled as one place per handle type,
  so an effect inside one payload ends what was lent out of any handle of
  that type (`tools/ncore/RULES.md`).
- **D4** — shapes nurlc answered differently by spelling get the one
  answer A2 gives: settled (`tools/ncore/RULES.md`, "D4: one answer per
  IR shape").
- **D5** — a plain parameter the callee changes, read as `inout`.

## Alternatives considered

- **Keep closing holes shape by shape.** Rejected by the measurements
  above.
- **Declared signatures on every function.** More burden than needed:
  inference over the IR is exact for known callees.
- **Second-class views** (no views across indirect calls). The smallest
  checker, but it refuses the most programs.
- **Dynamic checks** (run-time borrow flags, generational references).
  Sound by construction, but they cost time and memory on every view.

## Consequences

- An ownership rule is written once, for every spelling. A new expression
  form gets its core IR hook in the change that adds it
  (`compiler/tests/core_ir.sh`, CORE_IR.md §4).
- `--walk-decides` compiles with the walk alone, for comparison.
- The core IR with its summaries is the input of the program
  certificates (`formal/`, `packages/nurl-cert`).
- Whose a function's result is comes from the engine: one answer for each
  `^` (`g_ret_site`, `eng_ret_site`), which the return carries out
  (`mem_ret_settle`), and one for the function, put together from them, which
  every caller reads (`@.__nurl_retown`, `@.__nurl_retdyn`; AGORA-1577).
- Open: the rest of S3 (what a store, a literal, a `sink` and a capture do
  with the value they take) and S4; D1 (AGORA-943); raw functions' summaries still come
  from the walk's tables (`eng_derive`) until D2 (AGORA-944) or the
  engine reading raw bodies itself (`--engine-rawwalk`) replaces them.
  [`ROADMAP.md`](../../ROADMAP.md) tracks them.
