### Added

- **formal D: the simulation of a body with branches and loops** (AGORA-1100, step 2c-ii; new formal/D/Control.lean). `D.Tie.SC` adds `ite` and `while` to the straight-line fragment of step 2c-i.
  - **One lowering per path.** A body with branches has one lowering per way through it, not one list. `D.Tie.Low s p` says `p` is such a way: an `ite` takes either arm, and a `while` runs any number of rounds and then exits. This is how `D.PathIn` reads a graph's paths.
  - **One step.** Each A2 step runs a prefix of one path. Every path of the body it steps to, appended after that prefix, is a path of the body it stepped from (`D.Tie.stepC_low`).
  - **A whole run.** A run that ends runs one whole path of its body between related frames, without the sweep (`D.Tie.stepsC0_low`) and with it (`D.Tie.stepsC_low`). Each takes a run invariant from the caller that says no orphan is waiting; for `stepsC_low` it also says each step's sweep keeps `FrameRel`.
  - **No run invariant left to the caller** from a store with no block (`D.Tie.stepsC_low_noBlk`, with `D.Tie.stepC_blk`).
  - **A well-typed body** needs no run invariant beyond A2's own, for a run that reaps nothing (`D.Tie.stepsNRC_low_typed`).
  - **Witness.** `D.Tie.control_witness` runs `? 1 { : 0 vec_new } {}` from the empty store. A path of its lowering runs, and leaves no block live.
  - **Checks.** No axiom beyond Lean's standard three, and no `sorry`.
  - **Limits.** The statement says a path runs; it does not name which arm that path takes. Calls (step 2c-iii) and the extractor's witness (2c-iv) are not covered yet.

  Bundles are unchanged: Drops.lean does not import the new module. `lake build` gains one module, which Lean checks in 2.2 s at a 493 MB peak.
- **formal D: a call's frame** (AGORA-1100, step 2c-iii, first part; new formal/D/CallFrame.lean). A2 runs a call inline, with its body inside `.frozen z io …` (`io`: the call's `inout` arguments).
  - A2's `preserve` proves that a typed step keeps every slot of the list it lends out (`A2.Frz`), but `A2.preservation` drops that fact. It is now kept (`D.Tie.preservation_frz`) and composed over a run: without the sweep (`A2.Steps0`, `D.Tie.steps0_frz`), and with the marking sweep and the reaps that settle each step (`A2.Steps`, `D.Tie.settle_frz`, `D.Tie.steps_frz`).
  - A frozen body `.frozen z io s` is typed with the frame list `F ++ z'`, where `z'` is the part of `z` the derivation lends. For a call, `A2.Call` builds that typing with `z' = zN`. Applied to it, these keep every slot of `z'` over the body's run.
  - **The caller's D frame over the call.** `FrameRel` reads the store only through its slots and the liveness of the addresses they own, which A2's invariant keeps (`HeapOK.alloc`). So a run that keeps the slots of `S ⊆ F` keeps the D frame related, unchanged (`D.Tie.frameRel_frame`, `D.Tie.steps_frameRel`). No lemma about where the callee allocates or frees is needed.
  - **A slot changed in place.** A slot a call changes but leaves owned (an `inout` argument, a root a closure or view changes) keeps its D block, which now stands for the new value's addresses, as long as the slot owns a value exactly when it did (`D.Tie.frameRel_reown`). An owning, live entry gives that (`D.Tie.owns_of_entry`).
  - **What a finished run owns.** A typed run that ends owns a value at every binding its output context holds owning and live (`D.Tie.steps_owns_end`; the typing of `skip` only weakens its context, `D.Tie.skipT_live`). A call body's output context holds every `inout` parameter live (`A2.FnOK`), so this is the store fact an `inout` argument needs.
  - The rest of a call's effect on its caller is what the composition still to come adds: reading those premises off A2's call typing, the `sink` arguments, and the result.
  - No axiom beyond Lean's standard three, and no `sorry`. Lean checks the module in 0.4 s.
