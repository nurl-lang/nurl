### Added

- **formal A2-drop.3b: the drain's frame is a theorem for every element type, armed ones included** (AGORA-1188; `formal/A2/DrainFrame.lean`). AGORA-1175 proved that an element's run leaves the draining `Vec`'s slot alone only for element types that hold no view. The armed case now follows from the typing:
  - Once the drain step has moved the element out, its destructor frame names nothing of the `Vec`, so it types with the `Vec`'s name frozen (`A2.CfgF.addSkipD`).
  - Preservation keeps every frozen slot through the run and its reaps (`A2.Steps.frz`, `A2.Settle.frz`).
  - A panic drops only the scopes it leaves (`A2.Step.panic_spine`).
  - `A2.DrainRun'.drainRunT`, `A2.drain_runs_typedT`, `A2.TruncRun'.truncRunT` and `A2.trunc_runs_typedT` take no premise on what the elements hold. They take a context that types its hole; the frames a run sits in do (`A2.CfgOK.seqIn`, `scopeIn`, `scopeDIn`, `frozenIn`, `catchIn`, `wrapPIn`).
  - `A2.CfgOK` no longer asks for `Closed`, which no step needs. The AGORA-1175 theorems therefore take a weaker premise.
