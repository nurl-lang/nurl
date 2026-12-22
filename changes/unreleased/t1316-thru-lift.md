### Changed

- **Formal: the lift of a callee that changes a caller's owner through a `thru` parameter** (AGORA-1316, `formal/A2/THRU_PARAM_DESIGN.md` stage 3a). A call is proved by placing the callee's body where the call is (`RSetup.StmtT.ren`). That placing now covers a body that changes, through the region of a `thru` parameter, the owner the caller handed it. The region stands for that owner (`callST`), and the caller's change of it ends no more than the callee's change through the region (`canon_kill_T`). Three definitions changed:
  - **`Entry.rvec`.** It counts a region as a `Vec` only when it is of `.int`, as every ordinary region is. A `thru` region of a struct or enum type counted as a `Vec`, so a change through its `.inner` counted as a change inside elements and spared views that the change ends. No program reached it: no function has a `thru` parameter yet.
  - **`ThruCanDo`'s `thru` case.** It leaves out a change inside one element that spares the others (`.dropInAt`), which the caller cannot tell apart from a change inside every element.
  - **`RSetup.liftE`.** It takes no fresh-borrow shortcut for a region binding.
- Calls are unchanged: `CallT` still asks `fn.thruOn = []`, and the checker still refuses a `thru` function. Nothing changes for any program.
- The proof is complete, with no axiom added. The crown theorems are unchanged. `RSetup.StmtT.ren` no longer asks that no root be changed. `callT_ren` takes `S.R = [] ∧ S.T = []` for an inner call of a through-changing function, as `ThruOrReady` now gives.
