### Added

- **F's equation for a function whose body binds two or more literals** (AGORA-1296, step 2). Each literal's sweep at its binding's end frees only its own block. New lemmas in `formal/F/Static.lean`:
  - `F.sweepL_view_alloc`: dropping a view of address `d` leaves address `a` allocated when no block holding `d` owns `a`.
  - `F.BlkSplit`, with `.base`, `.upd`, `.sweep` and `.side`: every block owns addresses all below the store's next fresh address, or all at or above it.
  - Helpers: `F.sweepL_blk`, `F.sweepL_blk_some`, `F.upd_eq_some`, `F.ite_none_eq_some`.

  `nurl-cert fmodel` proves the frame of such a body with the new `sweep_frame` tactic. Probe `tools/ncore/certify/two_literals_bound_and_measured_in_a_function.nu`: its equation is proved. A copy of a literal's binding, and another allocation or a call beside a literal, are still refused with their reasons.
