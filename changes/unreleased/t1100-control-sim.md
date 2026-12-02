### Added

- **formal D: the simulation of a body with branches and loops** (AGORA-1100, step 2c-ii; new formal/D/Control.lean). `D.Tie.SC` adds `ite` and `while` to the straight-line fragment of step 2c-i.
  - **One lowering per path.** A body with branches has one lowering per way through it, not one list. `D.Tie.Low s p` says `p` is such a way: an `ite` takes either arm, and a `while` runs any number of rounds and then exits. This is how `D.PathIn` reads a graph's paths.
  - **One step.** Each A2 step runs a prefix of one path. Every path of the body it steps to, appended after that prefix, is a path of the body it stepped from (`D.Tie.stepC_low`).
  - **A whole run.** A run that ends runs one whole path of its body between related frames, with or without the sweep (`D.Tie.stepsC0_low`, `D.Tie.stepsC_low`). The only per-step condition is that no orphan is waiting.
  - **No run invariant left to the caller** from a store with no block (`D.Tie.stepsC_low_noBlk`, with `D.Tie.stepC_blk`).
  - **A well-typed body** needs no run invariant beyond A2's own, for a run that reaps nothing (`D.Tie.stepsNRC_low_typed`).
  - **Witness.** `D.Tie.control_witness` runs `? 1 { : 0 vec_new } {}` from the empty store. A path of its lowering runs, and leaves no block live.
  - **Checks.** No axiom beyond Lean's standard three, and no `sorry`.
  - **Limits.** The statement says a path runs; it does not name which arm that path takes. Calls (step 2c-iii) and the extractor's witness (2c-iv) are not covered yet.

  Bundles are unchanged: Drops.lean does not import the new module. `lake build` gains one module, which Lean checks in 2.2 s at a 493 MB peak.
- **formal D: a call's frame** (AGORA-1100, step 2c-iii, first part; new formal/D/CallFrame.lean). A2 runs a call inline, with its body inside `.frozen z …`.
  - A2's `preserve` proves that a typed step keeps every slot of the list it lends out (`A2.Frz`), but `A2.preservation` drops that fact. It is now kept (`D.Tie.preservation_frz`) and composed over a run (`D.Tie.steps0_frz`).
  - Read off a frozen body, it gives: every step and every run of the body inside `.frozen z s` keeps the part `z'` of `z` that the typing lends (`D.Tie.frozen_step_frz`, `D.Tie.frozen_steps0_frz`). For a call, that part is its `zN`.
  - The rest of a call's effect on its caller is what the composition still to come adds: `sink` and `inout` arguments, roots that closures or views may change, and the result.
  - No axiom beyond Lean's standard three, and no `sorry`. Lean checks the module in 0.4 s.
