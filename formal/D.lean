module

public import D.Drops
public import D.Path
public import D.Tie

@[expose] public section

/-! Phase D: code generation preserves the semantics, by translation validation.

- **D2 (`D/Drops.lean`)**: straight-line drop-flag path model (`D.Op`, `D.stepC`,
  `D.checkA`, `D.validated_safe`). Every accepted straight-line path runs on a
  concrete heap with no double free, no use after free on the modeled ops, and no leak.
- **D3 (`D/Path.lean`)**: full CFG + panic-journal + read/sink/borrowed path model
  (`D.JOp`, `D.stepJC`, `D.drainJ`, `D.checkCFG`, `D.checkCFGs`). `checkCFG` makes one
  pass over the blocks and their edges against witnessed block invariants, without
  enumerating paths, and is decidable in Lean's kernel (`decide +kernel`).
  `D.checkCFG_sound` / `D.checkCFGs_sound`: every path from the entry to a return
  block (`D.PathIn`) runs with no double free, no use after release on reads, sinks
  and drops, no leak at the return, and a panic journal that at every call that may
  panic releases every live block exactly once. `D.checkCFG_prefix_sound` /
  `D.checkCFGs_prefix_sound`: every finite execution (`D.PathPre`), also one that
  stops at a panicking call, ends in an `unreachable` block or never returns,
  performs no failing step.
- **D4 (`D/Tie.lean`)**: simulation tie between D's concrete frame `(D.Fr, live)` and
  A2's per-frame semantics (`D.Tie.FrameRel`), covering fresh allocations (`letv .new`),
  unowned bindings, ownership moves into a fresh slot, explicit frees, sink handovers
  (`D.Op.clr`, and D3's `sink` followed by the `off` that clears its flag), overwrites by a fresh
  allocation (`assign x (.new t)`), early exits (`A2.ExitAt` / `wrapScopes` / `UnwindN`), and panic unwinding
  through the journal (`A2.Step.scopeP` / `UnwindP` ↔ `D.drainJ`: the blocks released
  are the frame's live ones, in any order). -/
