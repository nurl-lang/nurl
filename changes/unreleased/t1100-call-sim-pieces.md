### Added

- **formal D: the pieces of a call in the caller's simulation** (AGORA-1100, step 2c-iii; formal/D/CallWhole.lean).
  - **One invariant for every caller slot** (`MidCall`). The caller's simulation carries it from the call's start (`midCall_start`), over each step (`midCall_step`) and the sweep after it (`midCall_sweepD`), to the call's end (`midCall_end`).
  - **The call's first step with registers** (`letcall_frameR`, `bindParams_frameR`, `sinkOpsR`). Each `sink` argument is handed over through its register as the extractor emits it, `read a; copy r a; off a; sink r; off r`, and this takes the caller's `FrameRelR` to the call's start.
  - **A call under the body's frames** (`ECtx`, `ctx_call_step`, `midCall_stepC`). In a body, a call runs under the `seq` and `scope` frames around it, as `C[scope x (seq c k)]`. Each step there is still a step of `c` while `c` is a frame. The cover on `c` needs only `c`'s typing, which comes from the whole state's (`ECtx.typedAt`, `ECtx.catchOK`).
  - **The call's end with a static result op** (`resOps`, `midCall_end_res`). The frame after the call runs `new x` exactly when the callee hands back an owned result (`fn.resOwn`), as the extractor's graph does. This holds given that `x` owns a value after the call iff `fn.resOwn`. That premise is AGORA-1124's `call_res_owns`, and is still to be proved.
  - No NURL program, nurlc, nurl-cert or runtime code changes.
