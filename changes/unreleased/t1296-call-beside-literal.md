### Changed

- **`F.Frame` states a function's blocks** (AGORA-1296, step 5). Each block a run leaves is one of the store it began with, as it was, or owns only addresses at or above that store's next fresh address (`F.BlkFrom`). This strengthens every `F.FnRel` and makes no theorem weaker. New lemmas in `formal/F/Static.lean`: `F.BlkFrom.refl`, `.upd`, `.sweep`, `.trans`, and `F.BlkSplit.of_from`. `nurl-cert fmodel` proves the new clause for every body with the `blk_frame` tactic.

### Added

- **F's equation for a function that calls another beside a literal.** The literal's sweep after the call frees none of the caller's store: the split of the store's blocks carries across the call through the callee's frame. Probe `tools/ncore/certify/call_beside_a_literal_in_a_function.nu`: its equation is proved. Over the whole `fmodel` corpus, 19 models and 11 equations prove, with 0 refused by the kernel and 19 binaries agreeing.
