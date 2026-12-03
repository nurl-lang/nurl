### Added

- **formal D: the simulation of a body with calls starts on one footing** (AGORA-1100, step 2c-iii; formal/D/CallSim.lean).
  - `stepC_lowR`: every step that `stepC_low` (D8) simulates under `FrameRel` is also simulated under `FrameRelR`, as journal operations, with the registers untouched. The call pieces of D/CallWhole.lean work under `FrameRelR`, so the control-flow steps and the call steps of one body now share a relation.
  - `Low.exists`: every body has a way through it. `Low.slots`: the operations of that way name only the body's own variables, so none names a register.
  - No NURL program, nurlc, nurl-cert or runtime code changes.
