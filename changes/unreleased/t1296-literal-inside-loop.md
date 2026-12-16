### Added

- **F's equation for a function that binds a literal inside a loop's body** (AGORA-1296). Each round's literal is swept at the round's end, which needs the store's block premises: none at or above the next fresh address (`hsb`), and none owning one (`hids`). The loop's relation now states both for a body whose equation takes them. Every round keeps them, because the round's literal block owns addresses below the next round's. New in `formal/F/Static.lean`, no axioms:
  - `F.BlkNone`, with `.sweep`, `.upd` and `.mono`;
  - `F.BlkBelow`, with `.sweep`, `.upd` and `.mono`;
  - `F.sweepL_blk_none`.

  `nurl-cert fmodel` re-establishes the premises each round with the `rnd_hsb` and `rnd_hids` tactics, and at the loop's entry, past a literal bound before it, by cases on the literal's block. `sweep_frame` now proves its bound by `omega`, so it serves a round's store as well as the body's. Probe `tools/ncore/certify/literal_bound_inside_a_loop.nu`: its equation is proved, 25 s and 2.2 GB. Over the whole `fmodel` corpus, 24 models and 17 equations prove, with 0 refused by the kernel and 24 binaries agreeing.
