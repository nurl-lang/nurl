### Changed

- **C.Elab reads a `vec_…` call's name once to tell a construct from a stub** (follow-up to AGORA-1329).
  - **Before.** `intrinsicName` / `intrinsicNameL` asked `vwcOtherB` and then `vgOtherB`, and each decoded the callee's name (`wordOf`) again.
  - **Now.** One `vecOtherB` decodes it once and tests both prefixes. `vecOtherB_eq` proves by `rfl` that it is the same disjunction, so no answer of the elaboration changes.
