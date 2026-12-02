### Added

- **formal D: the simulation of a straight-line body** (AGORA-1100, step 2c-i; new formal/D/Straight.lean). A2 runs a body made of `skip`, `seq`, the `letv` of a fresh vector, of an expression or of a variable, and the `scope` each `letv` opens. Such a body lowers to one list of D operations (`D.Tie.SL.low`), in the order A2 runs them.
  - Each A2 step consumes a prefix of the list (`D.Tie.step_low`). It starts from a D frame related to the store before the step (`D.Tie.FrameRel`) and ends in one related to the store after. The proof builds on the existing tie lemmas.
  - A whole run that ends (`A2.Steps0`) therefore runs the whole lowering (`D.Tie.steps0_low`).
  - A `.var` binding is lowered as a move or as a copy, as its annotation says. The run must take that branch, and no dead destructor block may be waiting (A2's `reap` step). Both are an invariant the caller supplies.
  - For a body with no `.var` binding, `D.Tie.steps0_low_noVar` discharges both (`D.Tie.step_keep`).
  - `D.Tie.straight_witness` runs `: 0 vec_new` from the empty store. Its lowering `[new 0, drop 0, off 0]` runs, and leaves no block live.
  - No axiom beyond Lean's standard three, and no `sorry`.
  - Not yet covered:
    - the sweep each step of `A2.Steps` ends with, and control flow and calls (steps 2c-ii and 2c-iii);
    - tying the annotation to A2's typing;
    - the extractor's witness that a bundle's graph is this lowering (2c-iv).

  Bundles are unchanged: Drops.lean does not import the new module. `lake build` gains one module, which Lean checks in 1.9 s at a 440 MB peak.
