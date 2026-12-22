### Changed

- **Formal: the verified checker decides functions with `thru` parameters** (AGORA-1316 stage 5a, `formal/A2/THRU_PARAM_DESIGN.md`).
  - `callB2` decides `ThruCallOK` (`thruCallB`, `thruArgsB`), with soundness proofs.
  - `thruOKRB` decides a change through a `thru` region.
  - `fnOK2B` checks a `thru` function's body in its view `sigCtxT`.
  - `C/ThruWitness.lean`: the kernel accepts the stage-3/4 witnesses' programs and calls, and refuses a part handed over beside a second live view.
  - The kernel's check of a program with no `thru` function costs what it did (`find`'s certificate verdict: −0.009% instructions).
- No program changes yet: the translator puts no parameter in `thru` (stage 5b).
