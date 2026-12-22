### Changed

- **Formal: a witness that a call may hand an owner to a `thru` parameter** (AGORA-1316, `formal/A2/THRU_PARAM_DESIGN.md` stage 3b, the last part).
  - `A2/ThruAddWitness.lean`: `@ add ( Vec i ) a → i { ( vec_push [i] a 7 ) ^ 0 }`, its parameter `thru`, is well typed (`add_ok`, `prog_ok`). The push through `a` lands at `a`'s region, of `a`'s owning type (`StmtT.editB`, `ThruCanDo`'s `thru` case).
  - `( add v )`, `v` a live owned `Vec`, meets `CallT` (`call_ok`, with `ThruCallOK`: `add_thruOK`, `thruArgs_ok`).
- The design doc records the plan for stage 4, a borrowed argument at a `thru` parameter: a borrow of a whole owner is substituted exactly, and a part-lend gets a precise lift.
- No program changes. The proof is complete, with no axiom added.
