### Added

- **formal D: the simulation of a straight-line body** (AGORA-1100, step 2c-i; new formal/D/Straight.lean). A2 runs a body made of `skip`, `seq`, the `letv` of a fresh vector, of an expression or of a variable, and the `scope` each `letv` opens. Such a body lowers to one list of D operations (`D.Tie.SL.low`), in the order A2 runs them.
  - Each A2 step consumes a prefix of the list (`D.Tie.step_low`). It starts from a D frame related to the store before the step (`D.Tie.FrameRel`) and ends in one related to the store after. The proof builds on the existing tie lemmas.
  - A whole run that ends therefore runs the whole lowering. This holds without the sweep (`A2.Steps0`, `D.Tie.steps0_low`) and with it (`A2.Steps`, `D.Tie.steps_low`). On a store in order (`A2.HeapOK`), the marking sweep each step ends with keeps the relation. With no dead destructor block, settling changes nothing.
  - A `.var` binding is lowered as a move or as a copy, as its annotation says. The run must take that branch, and no dead destructor block may be waiting (A2's `reap` step). Both are an invariant the caller supplies.
  - For a body with no `.var` binding, run from a store with no block (an `Arc`, a lock or a destructor value's), nothing is left to the caller. This holds without the sweep (`D.Tie.steps0_low_noVar`) and with it (`D.Tie.steps_low_noVar`). Every step keeps the blocks as they are (`D.Tie.step_keep`). On a store with no block, the sweep changes nothing (`D.Tie.sweepD_of_noBlk`).
  - `D.Tie.straight_witness` runs `: 0 vec_new` from the empty store, and `D.Tie.straight_witness_swept` runs it with the sweep. Its lowering `[new 0, drop 0, off 0]` runs, and leaves no block live.
  - No axiom beyond Lean's standard three, and no `sorry`.
  - Not yet covered:
    - control flow and calls (steps 2c-ii and 2c-iii);
    - deriving the run invariant from A2's typing for bodies with `.var` bindings or blocks (the annotation, `HeapOK`, no dead destructor block);
    - the extractor's witness that a bundle's graph is this lowering (2c-iv).

  Bundles are unchanged: Drops.lean does not import the new module. `lake build` gains one module, which Lean checks in 1.9 s at a 440 MB peak.
