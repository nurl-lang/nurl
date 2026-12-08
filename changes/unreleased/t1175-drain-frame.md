### Added

- **formal A2-drop.3b: the drain's frame is a theorem for a `Vec` whose element type holds no view** (AGORA-1175; `formal/A2/SlotFrame.lean`, `formal/A2/RunFrame.lean`, `formal/A2/DrainFrame.lean`). `A2.Dtor.drain_runs` took as given that each element's run leaves the `Vec`'s slot as the drain step left it. Now:
  - `A2.Step.st_frame`: a step writes a slot only if its statement may kill it, it is fresh, or a borrow handle or a package that a killable slot holds reaches it.
  - `A2.Step.runFrame`, `A2.Settle.runFrame`, `A2.Steps.runFrame`: a run started at a fresh name, whose slots hold nothing of an older owned tree, keeps that through every step and reap of a typed run, so no older slot changes.
  - `A2.Mem.sweepD_twice`: the drain step reaps nothing before the element's `letd`.
  - `A2.DrainRun'.drainRun`, `A2.drain_runs_typed`: in a typed configuration with no reap pending, the elements' runs as the semantics takes them satisfy every slot premise of `DrainRun`.
  - An armed drain (Agora #782: elements that view other bindings) is still taken as given.
