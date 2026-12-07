### Added

- **formal A2-drop.3b: the drain of a `Vec` of destructor values is a theorem over the run** (AGORA-1171; `formal/A2/DtorDrain.lean`). That each element's destructor runs once, in index order, was read off the steps in `formal/CLAIM.md`; the theorems were one step each. Now:
  - `A2.Dtor.scopeD_waits`: while a destructor frame's body is not done, every step of the frame is its body's, or the frame catching a panic out of it.
  - `A2.Dtor.drain_binds_next`: the step after a drain step binds the `Vec`'s first element in a frame of its own, and leaves the rest in their order.
  - `A2.Dtor.drain_runs`: the frame's run is its elements' runs in index order, each element's once. A panic out of one is caught by the frame, the drain goes on with the elements after it, and the panic is raised again after the frame.
  - `A2.Dtor.ends_run` and `A2.Dtor.unwinds_run`: nested destructor frames, such as a struct's fields in its glue, end innermost first, each once. A panic out of the body is caught by each frame that owns its value, innermost first; that frame runs its end once and raises the panic again for the next frame out.
