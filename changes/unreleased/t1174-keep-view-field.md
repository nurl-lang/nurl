### Added

- **formal A2: a view kept across its owner's move into a literal whose other field is a view** (AGORA-1174; `formal/A2/MoveKeep.lean`). `StmtT.letk` now types `@ W { a t }` when `t` is a slice, as well as when it is an integer.
  - `KeepZ`: the second field depends on nothing rooted at `a`.
  - `KeepH`: what the literal holds of the view reaches no cycle once `a`'s views are re-rooted at the literal.
  - The re-root commutes with a call's lift (`RSetup.KeepZ.ren`, `RSetup.keepE_weaker`).
  - `A2/MoveKeepViewWitness.lean`: the new probe `view_kept_in_a_literal_beside_its_moved_owner_and_a_second_view_runs_clean` is typed, safe and leak-free by `memory_safe` and `no_leak_end`.
- **formal A2: two owners moved into one literal keep their views** (AGORA-1174). `StmtT.letk` now types `@ W { a b }` when `b` is another owner whose type holds no destructor.
  - `KeepZ.own` and `MoveOK`: the literal moves the list of owners, and each of them is killed.
  - `keepCtx` roots the views of every moved owner at the literal.
  - `A2/MoveKeepTwoWitness.lean`: the probe `two_views_kept_in_a_literal_of_both_their_moved_owners_runs_clean` is typed, safe and leak-free.
- **formal A2: a literal bound with its struct's destructor keeps the moved owner's views** (AGORA-1174). The new rule `StmtT.letdk` types `:drop W w @ W { a 1 }`. It keeps the views the way `letk` does and binds the literal at its destructor type, so the destructor runs where the scope ends.
  - The struct may hold a view, `:drop W w @ W { a t }`. The binding is then armed and its destructor runs viewing what `t` views (`KeepUp`). The probe `view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_and_a_view_runs_clean` is typed, safe and leak-free (`A2/MoveKeepArmedWitness.lean`).
  - `keepE` now takes the literal's full type.
  - `A2/MoveKeepDtorWitness.lean`: the probe `view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_runs_clean` is typed, safe and leak-free.
  - The moved owner's type may hold destructor values (`MoveOKd`). The literal is then bound under its glue: the probe `view_of_a_vec_of_destructor_values_kept_across_its_move_into_a_literal_runs_clean` is typed, safe and leak-free (`A2/MoveKeepGlueWitness.lean`).
- **formal A2: a literal assigned to a dead owner keeps the moved owner's views** (AGORA-1174). The new rule `StmtT.assignk` types `= w @ W { a t }` when `w` is a dead owner of the struct's type that no live binding depends on. It keeps the views the way `letk` does, rooted at `w` (`keepCtx`). A callee sets its result slot this way, `^ @ W { v 1 }`, which is the first step towards a `sink` callee that hands the value back whole.
- **formal A2: an owner moved whole into a dead owner keeps its views** (AGORA-1174). The new rule `StmtT.assignm` types `= w a` when `a` is an owner whose type holds no destructor and `w` is a dead owner of its type that no live binding depends on. The views of `a` are rooted at `w` (`keepCtx`, `MInv.keepStepVar`). A call moves its result slot to the caller's binding this way.
