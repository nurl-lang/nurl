### Fixed

- **F's equation for a function whose loop has a constant bound, and for one that binds a literal beside a loop** (AGORA-1296). A loop such as `~ < k 3 { … }` in a function other than `main` did not prove, with or without a literal; it timed out after about 1,150 s. There were two causes, both in the generated proof script:
  - The rounds' simp unfolded `upd`. The constant's own slot nests one more update each round, and the unfolded `if`s grew past any budget. A round now reads its slots through `A2.upd_same` and `A2.upd_ne`, discharged by `omega`.
  - In the wrapper from `main`, `whnf` unfolded the function's term and ran its body concretely: all of a loop whose start and bound are constants. The wrapper now keeps the term opaque (`attribute [local irreducible] vfnN`), and `call_step` relates the body's run by its lemma, as for any other call.

  `nurl-cert fmodel` no longer refuses a loop in a body that binds a literal: the loop's relation carries its blocks (`F.BlkFrom`, #2936). New probes, both proved:
  - `tools/ncore/certify/loop_with_a_constant_bound_in_a_function.nu`: 22.6 s, against a timeout before;
  - `tools/ncore/certify/literal_beside_a_loop_in_a_function.nu`.

  Over the whole `fmodel` corpus, 23 models and 16 equations prove, with 0 refused by the kernel and 23 binaries agreeing. The parameter-bound `sum` takes 22.5 s, against 238 s, and the whole run 1,516 s, against 1,793 s.
