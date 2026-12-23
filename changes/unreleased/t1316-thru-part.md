### Changed

- **Formal: a part lent out of a root may be handed to a part parameter** (AGORA-1316 stage 4b, `formal/A2/THRU_PARAM_DESIGN.md`, "Stage 4").
  - New `Fn.thruPart ⊆ thruOn`: the `thru` parameters that may take a part-lend (`argKindOf ≠ .self`), as jira's `json_arr_push` takes the result of `json_obj_get`.
  - At a part parameter, the call ends what the change at the argument's root ends. That is the part-lend itself, or a `thru` parameter handed on; an owner handed whole stays live.
  - The frame condition takes the change at a `thru` region at its coarsest (`thruEff`). A part callee calls through-changing code only in all-part functions.
  - A change through a `thru` parameter ends every other dependency on its region (`thruEff`, restored from step 1 of github#3266).
  - `A2/ThruPartWitness.lean` types `put` and `( put arr )`, with `arr` a part of `t`: `arr` is dead after the call, and a second live view of `t`'s elements is refused.
- **Formal: a call's setting substitutes a dependency of any kind for a `thru` region** (`σ q = [⟨root, kind.coarse⟩]`). The lift's lemmas take the caller's effect at the composed kind.
- **Breaking (formal only):**
  - The checker's `fnBeq` also compares `thruPart`.
  - `ThruArgsOK` has two more components. An owner root holds no view and is no integer (`ThruRootDo`).
  - `CallA` carries `thruRb`.
  - Migrated in-repo: every `CallA`/`CallH` construction, every witness, `C/Complete.lean` (`SameSig.thruPart`).
- No program changes: the checker still refuses `thru` functions, and the translator sets no `thruPart`. The proof is complete, with no axiom added.
