### Added

- **formal A2: the steps that run a destructor are exactly the listed places, as a theorem** (AGORA-1176; `formal/A2/DtorPlaces.lean`). `formal/CLAIM.md` read this off the rules. Now, at every configuration a run of a `ProgOK` program from source code reaches (`A2.dtor_places`):
  - `A2.Step.frame_starts`: a step makes a destructor frame only from a `letd`, a call's owned result of a destructor type, a reaped orphan, or a lock check-out of a destructor payload.
  - `A2.Step.frame_ends`: a step leaves a destructor frame only by calling its destructor on the binding in its place, unless the binding owns nothing or an empty `Vec`.
  - `A2.Step.panic_frames_moved`: a panic leaves only frames whose binding owns nothing.
  - `A2.Steps.spined`: every run keeps run-time forms where execution is, which the step lemmas need.
