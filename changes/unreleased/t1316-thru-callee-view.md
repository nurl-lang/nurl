### Changed

- **Formal: the callee's view with `thru` parameters, and a `thru` argument in the caller's frame** (AGORA-1316, `formal/A2/THRU_PARAM_DESIGN.md` stage 3b, first part).
  - The callee's view `sigCtxT` is proved well formed (`sigCtxT_wf`, `sigCtxT_names`, `sigCtxT_freshOK`, `sigCtxT_noSelfDep`).
  - It is the callee context that `callST` sets up, with each `thru` region standing for its argument (`CallH.sigT_abs`).
  - A `thru` argument, in the frame the call places the body in, is live, allows `.drop`, and is reached by no live binding (`CallH.thru_ent`).
- Two definitions no call reads yet gain a clause:
  - **`ThruArgsOK`**, what the call rule will ask of a `thru` argument: the argument outlives what the call does to the other arguments and what the closures handed to it change.
  - **`thruOK`**: the callee stores no view of a `thru` parameter into an `inout` one.
- Calls are unchanged: `CallT` still asks `fn.thruOn = []`. Nothing changes for any program. The proof is complete, with no axiom added.
