### Added

- **formal D: a call that returns leaves every caller slot below its base, other than the result slot `x`, as it found it, or, one it found owned, still owned** (AGORA-1100, step 2c-iii; `D.Tie.callIn_keeps_owned`). This is `KO`: for a `Vec` changed in place, the slot still owns one. So the call keeps which caller slots own a value (`callIn_owns_iff`), the fact the caller's D frame needs (`frameRel_reown`). The call's `inout` arguments own a value at its start: by-reference ones by their typing (`letcall_inout_owns`), by-name captures by the package's (`callc_inout_owns`). This holds whichever way the callee reached the slot:
  - **An `inout` argument** comes back at its frozen node's end.
  - **A slot a closure captures by name** comes back at the end of the node of the call through the closure.
  - **Every other slot** is kept as it was.
  - The new pieces:
    - **The cover, along the spine** (`D.Tie.Cov`, new formal/D/RunCov.lean). Along the spine of the call's inside, the slot is recorded by a frozen node (then it was owned at the start), or a panic waits, or a `recover` frame started with it kept, or it is still kept.
    - **Steps and runs keep the cover.** A typed step keeps it (`Step.cov`), and so does a typed run with its sweeps and reaps (`steps_cov`, `steps_cov_end`).
    - **A waiting panic** (`D.Tie.Pend`, new formal/D/RunCover.lean). A destructor frame that holds a panic abandons its body's frozen nodes. The run after it has no normal end, and no `exit` drops the waiting panic (`Stmt.noex`, `Step.pend_keep`).
    - **Records** (`Stmt.nmx`, formal/D/OwnCover.lean). These are the names a statement holds outside the frozen nodes that record them. A step keeps an older slot out of them (`Step.nmx_keep`).
    - **No `sink` capture.** A typed call through a package passes no captured slot to a `sink` parameter, since a package captures only `in` or `inout` (`TypedAt.capS`).
    - **Typed binding forms are source code** (`A2.StmtT.binder_src`).
    - **The whole call, on the caller's D frame** (`D.Tie.call_frame`, new formal/D/CallWhole.lean). The `sink` hand-overs, then a fresh block for `x` if it comes to own a value, take the caller's frame to one related to the store after the call. Binding the parameters keeps the `inout` arguments owned (`letcall_inout_start`): it changes only `sink` arguments and fresh slots (`bindParams_keep`), and a typed call passes no `inout` argument as a `sink` argument too (`letcall_inout_not_sink`).
    - **The call inside the caller's run** (formal/D/CallWhole.lean). The caller runs the call's inside `c` as `scope x (seq c k)`. While `c` is a frame, every caller step is a step of `c`, because a `reap` needs source code at its redex (`callStmt_step`). So the caller keeps each slot's cover on `c` itself, from the call's start (`callStart_cov`) step by step (`step_covE`), whatever `k` names. Once `c` is `skip` the cover is `KO`, and the frame follows (`frame_of_ko`).
    - **With the extractor's registers** (`frameRelR_reown`, `frameRelR_new_owner`, `frameR_of_ko`). The extractor hands a `sink` argument over through a register (`tie_reg_sink`), so the caller's simulation runs on `FrameRelR`. A call's end keeps it too: only the store changes, and then `new x` runs on a variable, which commutes with wiping the registers (`scrub_new`).

### Changed

- **formal D: `Step.keepOwnIO` is split.** It becomes `Step.koKeep` (ownership) and `Step.nmioKeep` (names), and `keepOwnIO` is now their pair.
  - `koKeep` asks less than before. It needs only that no `sink` parameter takes the slot (`CapS`), and that the slot is held nowhere outside a record and recorded by no frozen node on the spine (`NoRec`).
  - `Stmt.nmx` moves into formal/D/OwnStep.lean.
  - The proof is 47 lines shorter.
  - No NURL program, nurlc, nurl-cert or runtime code changes.
