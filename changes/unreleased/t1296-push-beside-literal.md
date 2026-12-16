### Added

- **F's equation for a function that pushes to a `Vec` beside a literal** (AGORA-1296). Lifting the refusal proved it, but at 560 s and 28.6 GB. Lean's diagnostics showed why:
  - `takeVal` and `ownVec` (`vec_push`'s reads) were not in the generated simp set, so a function body's symbolic store left them folded.
  - A drop's element check `es.all Val.flat` was turned into `∀ x ∈ es, …` by `List.all_eq_true`, then re-simplified about 17,000 times without closing.

  The shared simp set now has `F.ownVec`, `F.takeVal`, `List.all_cons` and `List.all_nil`, and drops `List.all_eq_true`. New in `formal/F/Static.lean`: `F.sweepL_node_int_cons` (simp), so a `Vec` of numbers sweeps nothing. Probe `tools/ncore/certify/push_beside_a_literal_in_a_function.nu`: its equation is proved, 9.2 s and 1.9 GB. Over the whole `fmodel` corpus, 25 models and 18 equations prove, with 0 refused by the kernel and 25 binaries agreeing; the run takes 1,403 s, against 1,519 s. A fresh text beside a literal stays refused: the model does not build that value.
