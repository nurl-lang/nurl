### Changed

- **Formal: a call's setting substitutes each `thru` region by its argument** (AGORA-1316, `formal/A2/THRU_PARAM_DESIGN.md` stage 3b, second part).
  - `callS`, the setting in which a call places its callee's body, is now the setting for a callee with `thru` parameters. Each `thru` region stands for its argument (`σ`), and the arguments are the roots the call changes (`T`). A `thru` parameter gets no borrowed-parameter view (`thruPe`).
  - `callST` is `callS`.
  - While no call reaches a `thru` parameter, `CallH.pe_eq`, `CallH.T_eq` and `CallH.σ_param` give the old form. `CallMem.callS_pe` takes `fn.thruOn = []`.
  - `ThruCallOK` is what a call will ask of a callee with `thru` parameters: `thruOK`, no route-U call in its body, and `ThruArgsOK` for each argument.
- Calls are unchanged: `CallT` still asks `fn.thruOn = []`. Nothing changes for any program. The proof is complete, with no axiom added.
