### Added

- **formal A2: a view kept across its owner's move into a literal whose other field is a view** (AGORA-1174; `formal/A2/MoveKeep.lean`). `StmtT.letk` now types `@ W { a t }` when `t` is a slice, as well as when it is an integer.
  - `KeepZ`: the second field depends on nothing rooted at `a`.
  - `KeepH`: what the literal holds of the view reaches no cycle once `a`'s views are re-rooted at the literal.
  - The re-root commutes with a call's lift (`RSetup.KeepZ.ren`, `RSetup.keepE_weaker`).
  - `A2/MoveKeepViewWitness.lean`: the new probe `view_kept_in_a_literal_beside_its_moved_owner_and_a_second_view_runs_clean` is typed, safe and leak-free by `memory_safe` and `no_leak_end`.
