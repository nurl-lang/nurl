### Changed

- **Formal: a `thru` parameter may take a borrow of the whole of an owner** (AGORA-1316 stage 4a, `formal/A2/THRU_PARAM_DESIGN.md`, "Stage 4").
  - `ThruArgsOK` speaks of each argument's root (`argRootOf`): the argument itself, or the owner a borrow reaches by `.self`.
  - The call substitutes the root for the parameter's region. The callee's slot holds the borrow, valid through the root.
  - Two conditions are added: a `thru` parameter's type holds no closure (`thruOK`), and a `thru` callee changes something through a borrow (`ThruCallOK`).
  - `A2/ThruAddWitness.lean`'s `call_ok2` types `( add b )`, `b` a borrow of `v`.
- **Formal: a `thru` callee may pass its `thru` parameter on to a `thru` function** (AGORA-1316 stage 4a).
  - Inside the callee, the argument's root is the parameter's region. The lift places it at the caller's owner (`callT_ren`, `T_held`).
  - A `thru` callee calls through-changing code only in `thru` functions, and a `thru` call passes no views (`ThruCallOK`, `ThruOrReady`).
  - `A2/ThruFwdWitness.lean`: `fwd` hands its `thru` parameter on to `add` (`fwd_ok`, `prog_ok`, `call_fwd`).
- No program changes: the checker still refuses `thru` functions. The proof is complete, with no axiom added.
