### Changed

- **Formal: a call may hand an owner to a `thru` parameter, and preservation holds for it** (AGORA-1316, `formal/A2/THRU_PARAM_DESIGN.md` stage 3b).
  - `CallT` asks `ThruCallOK` in place of `fn.thruOn = []`. For a callee with `thru` parameters it asks `thruOK`, no call into through-changing code, no kept view (`keeps = []`), and `ThruArgsOK` for each argument.
  - `ThruArgsOK` now says what the call ends of the argument: a `.drop` of it ends no live binding, no argument depends on it, and the call's kills of the other arguments and by name end it not. These conditions survive a closure call's cleaning (`ThruArgsOK.clean`) and lift where a call is placed (`callT_ren`).
  - The call's proof: the body is typed in `sigCtxT` where the call places it (`CallH.typedT`). The invariant, `Keep` and `HeldZ` hold there (`CallH.invT`, `CallH.minvT`, `CallH.keepT`, `CallH.heldZT`).
  - The call scopes a `thru` parameter's slot as a plain scope: `callIn` and D's `fnRun` wrap `Fn.wps`, the parameters with a `thru` one's `.rbind` made a `.scope`. The slot holds a borrow, so the run is the same.
  - `thruOK` adds that a result lends no `thru` parameter. `FnOK`'s result and `inout` ends keep no view of a `thru` region (`isOutRegion`); for a function with no `thru` parameter this is `isRegionIdx`, as before. The checker (`C.A2Prog`) checks it.
  - `RSetup.OK.T_ent` states its last clause as "a `.drop` of the root ends no live binding" (`canon_kill_T` reads it through `hits_of_drop`).
  - `A2/CallThru.lean` is merged into `A2/Call.lean`.
- No program changes: the checker's deciders still refuse a `thru` function, and the translator puts no parameter in `thru`. The proof is complete, with no axiom added.
