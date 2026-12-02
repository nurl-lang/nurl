### Added

- **formal D: the simulation of a straight-line body** (AGORA-1100, step 2c-i; new formal/D/Straight.lean). A2 runs a body made of `skip`, `seq`, the `letv` of a fresh vector, of an expression or of a variable, and the `scope` each `letv` opens. Such a body lowers to one list of D operations (`D.Tie.SL.low`), in the order A2 runs them.
  - Each A2 step consumes a prefix of the list (`D.Tie.step_low`). It starts from a D frame related to the store before the step (`D.Tie.FrameRel`) and ends in one related to the store after. The proof builds on the existing tie lemmas.
  - A `.var` binding lowers to `copy x y; off y`, whichever branch the run takes. A move hands the block over (`tie_letv_move`). A copy of a value no one owns copies a clear flag (`D.Tie.tie_letv_copy`, new, with `D.Tie.frameRel_setVal`). So no annotation of the binding is needed.
  - A whole run that ends therefore runs the whole lowering:
    - without the sweep (`A2.Steps0`, `D.Tie.steps0_low`);
    - with it (`A2.Steps`, `D.Tie.steps_low`), after which the marking sweep keeps the relation, on a store in order (`A2.HeapOK`, `D.Tie.steps_low_heap`) or on one with no block, where it changes nothing (`D.Tie.sweepD_of_noBlk`).
  - Both ask only that no orphan waits, so that A2's `reap` step, which runs a destructor, cannot fire.
  - **A well-typed body needs no run invariant beyond A2's own** (`D.Tie.stepsNR_low_typed`). A run that reaps nothing (`D.Tie.StepsNR`, a `Steps` run, `StepsNR.steps`) runs its whole lowering, from a configuration A2's invariant holds of (`A2.Inv`, which every run from the empty store keeps). The stores the sweep sees are in order by A2's own preservation (`A2.preservation`, `Inv.heap`). It still takes a store with no orphan at the start and a run that reaps nothing.
  - From a store with no block (no `Arc`, lock or destructor value), no run invariant is left to the caller (`D.Tie.steps0_low_noBlk`, `D.Tie.steps_low_noBlk`). The theorems still take the completed run, that the frame's variables cover the body's, and the initial `FrameRel`. Every step keeps the blocks as they are (`D.Tie.step_blk`).
  - `D.Tie.straight_witness` runs `: 0 vec_new` from the empty store, with and without the sweep. Its lowering `[new 0, drop 0, off 0]` runs and leaves no block live.
  - No axiom beyond Lean's standard three, and no `sorry`.
  - Not yet covered:
    - control flow and calls (steps 2c-ii and 2c-iii);
    - a run whose settling reaps an orphan: the destructor it runs is a call;
    - the extractor's witness that a bundle's graph is this lowering (2c-iv).

  Bundles are unchanged: Drops.lean does not import the new module. `lake build` gains one module, which Lean checks in 2.1 s at a 468 MB peak.
