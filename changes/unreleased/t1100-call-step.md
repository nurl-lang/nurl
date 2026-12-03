### Added

- **formal D: one step of a body with calls** (AGORA-1100, step 2c-iii; formal/D/CallStep.lean).
  - `SK` is a body with branches, loops and calls (`letcall`, with the registers its `sink` arguments go through), plus `mid`, a call in flight. `LowK` is one way through it as journal operations: a call is its `sink` hand-overs, its panic point, the result's `new` if it is owned, then the rest. `LowK.exists`: every body whose calls name functions has a way through it.
  - `RelK` relates the caller's frame to the store. Off a call it is `FrameRelR`. While a call runs, it is `FrameRelR` at the call's start together with `MidCall` at the store.
  - `stepK_low`: a step of the body either leaves it `Dead` (the call unwinds) or runs a prefix of one way through it into a frame related to the body it stepped to. Off a call, it is `stepC_low`'s step under the registers. At a call, the frame runs the hand-overs (`letcall_frameR`, `midCall_start`). While the call runs, the frame runs nothing (`midCall_stepK`). At the call's end, the frame runs the panic point, which is safe by the checker's verdict (`panicPt_of_pre`), then the result's `new` (`midCall_end_res`).
  - `stepsK0_low`: a whole run (`Steps0`) of a body with calls runs one whole way through its lowering between related frames. The checker's verdict is carried along each step's operations (`runJCPre_after`), and a call that unwinds cannot end the run (`Dead.steps0`).
  - The step still takes two premises from the run around it: no orphan waits where a source statement steps, and `call_res_owns` at the call's end (AGORA-1124).
  - No NURL program, nurlc, nurl-cert or runtime code changes.
