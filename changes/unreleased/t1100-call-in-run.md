### Added

- **formal D: a call inside the caller's run, step by step** (AGORA-1100, step 2c-iii; new lemmas in formal/D/CallWhole.lean). The caller runs a call's inside `c` as `scope x (seq c k)`.
  - **Every caller step is a step of `c`** while `c` is a frame, because a `reap` needs source code at its redex (`callStmt_step`).
  - **The cover stays on `c`.** The caller keeps each slot's cover on `c` itself, from the call's start (`callStart_cov`) step by step (`step_covE`), whatever `k` names.
  - **The frame follows at the end.** Once `c` is `skip` the cover is `KO`, and the frame follows (`frame_of_ko`; `call_frame` now uses it).
  - **With the extractor's registers.** The extractor hands a `sink` argument over through a register (`tie_reg_sink`), so the caller's simulation runs on `FrameRelR`. A call's end keeps it too (`frameRelR_reown`, `frameRelR_new_owner`, `frameR_of_ko`): only the store changes, and then `new x` runs on a variable, which commutes with wiping the registers (`scrub_new`).
  - No NURL program, nurlc, nurl-cert or runtime code changes.
