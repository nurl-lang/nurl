### Added

- **formal D: a call inside the caller's run, step by step** (AGORA-1100, step 2c-iii; new lemmas in formal/D/CallWhole.lean). The caller runs a call's inside `c` as `scope x (seq c k)`.
  - **Every caller step is a step of `c`** while `c` is a frame, because a `reap` needs source code at its redex (`callStmt_step`).
  - **The cover stays on `c`.** The caller keeps each slot's cover on `c` itself, from the call's start (`callStart_cov`) step by step (`step_covE`), whatever `k` names.
  - **The frame follows at the end.** Once `c` is `skip` the cover is `KO`, and the frame follows (`frame_of_ko`; `call_frame` now uses it).
  - **With the extractor's registers.** The extractor hands a `sink` argument over through a register (`tie_reg_sink`), so the caller's simulation runs on `FrameRelR`. A call's end keeps it too (`frameRelR_reown`, `frameRelR_new_owner`, `frameR_of_ko`): only the store changes, and then `new x` runs on a variable, which commutes with wiping the registers (`scrub_new`).
  - **One invariant for every caller slot** (`MidCall`). The caller's simulation carries it from the call's start (`midCall_start`), over each step (`midCall_step`) and the sweep after it (`midCall_sweepD`), to the call's end (`midCall_end`).
  - **The call's first step with registers** (`letcall_frameR`, `bindParams_frameR`, `sinkOpsR`). Each `sink` argument is handed over through its register as the extractor emits it, `read a; copy r a; off a; sink r; off r`, and this takes the caller's `FrameRelR` to the call's start.
  - **A call under the body's frames** (`ECtx`, `ctx_call_step`, `midCall_stepC`). In a body, a call runs under the `seq` and `scope` frames around it, as `C[scope x (seq c k)]`. Each step there is still a step of `c` while `c` is a frame. The cover on `c` needs only `c`'s typing, which comes from the whole state's (`ECtx.typedAt`, `ECtx.catchOK`).
  - **The call's end with a static result op** (`resOps`, `midCall_end_res`). The frame after the call runs `new x` exactly when the callee hands back an owned result (`fn.resOwn`), as the extractor's graph does. This holds given that `x` owns a value after the call iff `fn.resOwn`. That premise is AGORA-1124's `call_res_owns`, and is still to be proved.
  - No NURL program, nurlc, nurl-cert or runtime code changes.
