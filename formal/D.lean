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
  (`D.JOp`, `D.stepJC`, `D.drainJ`, `D.checkCFG`, `D.checkCFGs`, `D.checkCFG_sound`,
  `D.checkCFGs_sound`). Covers every finite path through arbitrary branches and loops
  in one linear-time witnessed-invariant pass decidable in Lean's kernel (`decide +kernel`),
  verifying no double free, no use-after-free on reads/sinks/drops, no leak on return,
  and leak-free panic-journal unwinding at every call that may panic.
- **D4 (`D/Tie.lean`)**: simulation tie between D's concrete frame `(D.Fr, live)` and
  A2's per-frame semantics (`D.Tie.FrameRel`), covering fresh allocations (`letv .new`),
  unowned bindings, ownership moves, explicit frees, sink handovers, overwrites
  (`assign`), early exits (`A2.ExitAt` / `wrapScopes` / `UnwindN`), and panic unwinding
  through the journal (`A2.Step.scopeP` / `UnwindP` ↔ `D.drainJ`). -/
