### Added

- **formal A2: a view kept across its owner's move into a literal as its second field** (AGORA-1177). `StmtT.letk`, `StmtT.letdk` and `StmtT.assignk` take a swap flag (`Rhs.kpair`, `Ty.kprod`), so they type `@ W { 1 a }` and `^ @ W { 1 v }` as well as `@ W { a 1 }`.
  - `SwapOK`: with the flag, the first field is a copied number or view, and the owner holds nothing and its type holds no views.
  - `A2/MoveKeepSwapWitness.lean`: the new probe `view_of_a_vec_kept_across_its_move_into_a_literal_as_its_second_field_runs_clean` is typed, safe and leak-free by `memory_safe` and `no_leak_end`.
  - `A2/SinkKeepSwapWitness.lean`: the probe `view_of_a_vec_handed_to_a_sink_that_hands_it_back_whole_runs_clean` is typed, safe and leak-free: a `sink` callee hands the owner back as its literal's second field.
  - No break: every existing use is the flag unset (`SwapOK.false`), and no rule of nurlc changes.
