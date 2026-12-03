### Added

- **formal D: the simulation of a body with calls starts on one footing** (AGORA-1100, step 2c-iii; formal/D/CallSim.lean).
  - `stepC_lowR`: every step that `stepC_low` (D8) simulates under `FrameRel` is also simulated under `FrameRelR`, as journal operations, with the registers untouched. The call pieces of D/CallWhole.lean work under `FrameRelR`, so the control-flow steps and the call steps of one body now share a relation.
  - `Low.exists`: every body has a way through it. `Low.slots`: the operations of that way name only the body's own variables, so none names a register.
  - **The call in flight** (`InCall`, `Unw`, `InCall.step`, `midCall_stepK`). While a call runs, its inside is a frame (`scope` or `scopeD`), or such a frame unwinding a panic it caught (`seq F panic`). None of these is source code, so each step is the frame's own rule. A step leaves the inside in flight, closes it to `skip`, or leaves only a panic to raise (`Unw`), which cannot end a run normally. A caller step under the body's frames while the call runs keeps `MidCall` and emits no operation of the caller's. `ECtx.plug_inj`: plugging a context is injective.
  - No NURL program, nurlc, nurl-cert or runtime code changes.
