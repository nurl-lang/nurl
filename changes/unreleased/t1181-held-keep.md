### Added

- **formal: `box_new` and `rc_new` keep the moved `Vec`'s views** (AGORA-1181). Both are raw code that nurlc reads by its declared summary: the result holds the argument whole.
  - B proves that summary of the raw code: the new block holds the value whole, and no other block changes (`B.boxNew_keeps`; `B.srcNew` and `B.srcNew_keeps`, the model of `std/rc.nu`'s `rc_new`).
  - A2 reads the summary as `A2.HeldKeep.heldFn`, a function that hands its `sink` parameter back whole. It is well typed and keeps its parameter, so A2's kept call (`StmtT.letcallk`) accepts it as it is, with no new rule.
  - `A2/HeldKeep.lean` also has the witness: the new probe `view_of_a_vec_moved_into_box_new_read_after_runs_clean` is typed, safe and leak-free by `memory_safe` and `no_leak_end`. The probe `view_of_a_vec_moved_into_rc_new_read_after_runs_clean` is the same program with `rc_new`.
  - No break, and no rule of nurlc changes.
