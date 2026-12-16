### Added

- **F's equation for a function that makes an empty `Vec` beside a literal** (AGORA-1296, step 4). Freeing the `Vec` asks that the literal's sweep left the `Vec`'s addresses allocated. New lemmas in `formal/F/Static.lean`:
  - `F.BlkSplit.base_le`, `F.BlkSplit.side_succ`: the store's blocks split just above the `Vec`'s address, the given store's below and the literal's above.
  - `F.sweepL_node_nil`: dropping an empty `Vec` sweeps nothing.

  `nurl-cert fmodel` emits a `view_alloc_step` tactic and a second simplification pass for such a body. Probe `tools/ncore/certify/vec_beside_a_literal_in_a_function.nu`: its equation is proved (8.5 s, 1.9 GB). A push or a fresh text beside a literal is still refused. The same steps prove a push, but Lean then needs 560 s and 28.6 GB.
