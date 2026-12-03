### Changed

- **formal A2: a call's frozen node lends none of its `inout` arguments** (AGORA-1100, step 2c-iii). `A2.StmtT.frozen` gains the premise `∀ v ∈ io, v ∉ F`. This strengthens the model's typing before v1.0.
  - **Where it comes from.** A call's typing already keeps every argument the call moves or changes out of the frame list (`A2.CallT`). `A2.CallA.inout_notF` reads the premise off it where A2 builds the call's frozen node. A closure call's outer node records no `inout` argument. Preservation keeps the premise unchanged.
  - **Migration.** All in-repo uses are migrated: A2, A3 and C. No NURL program, nurlc, nurl-cert or runtime code changes, since `Stmt.frozen` is a run-time form of the proof's model only.

### Added

- **formal D: a `recover` frame records none of its caller's slots** (`D.Tie.catchR_frozen_io`, new formal/D/RecoverFrame.lean). A frame list only grows inward (`D.Tie.frame_redex`). A `recover` frame's body lends every slot older than the frame but its result (`D.Tie.catchR_body`). So a frozen node anywhere inside the frame records no such slot as an `inout` argument (`D.Tie.redex_frozen_io`). A caught panic (`Step.catchP`) therefore abandons no frozen node that holds a slot of the frame's caller, which the run-level composition of a call needs. This settles recover frames by typing alone, with no new store invariant.
