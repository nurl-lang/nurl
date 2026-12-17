### Changed

- **F's evaluators spend fuel only at a loop's round, a `while`'s round and a call** (AGORA-1296). Before, `F.run` and `F.runO` spent one unit of fuel per statement constructor, so a recursive function's equation, proved by induction on the fuel, peeled the fuel one statement at a time and re-simplified the whole goal each time: 32 peels for `r2`. Now `F.step` / `F.stepO` evaluate a statement structurally and hand only the next round of a loop or `while`, and a call's body, to the run with less fuel (`run (k + 1) = step VP (run VP k)`). Everything stays structural recursion, so the kernel still evaluates runs (`decide +kernel` in every `model_main_eq`); a well-founded formulation was tried and rejected for that reason.

  Re-proved, nothing weakened: `F.run_agree` (now through `F.step_agree`), `F.runO_fst` (through `F.stepO_fst`), `F.runO_mono` (through `F.stepO_mono`), `F.runO_loop` (a round's body at the round's own fuel), `F.loop_agree` and `F.runO_loop_ne_ok`. The whole `formal` build passes.

  `nurl-cert fmodel`'s simp sets use `F.runO.eq_1`/`eq_2` and `F.stepO`'s clauses, the loop clause left to `F.loop_agree` as before. `loop_step`, `call_step` and `call_step_s` read a loop or a callee's body met inside a step, `F.stepO VP (F.runO VP k) …`, as the `F.runO VP (k + 1) …` it is by definition.

  Over the whole `fmodel` corpus, 28 models and 20 equations prove, with 0 refused by the kernel and 28 binaries agreeing. The run takes 1,847 s, against 2,342 s, with a peak of 5.4 GB, against 9.5 GB: `fib` 736 s → 407 s, `r2` 574 s → 297 s (8.2 GB → 4.4 GB), `rl` 154 s → 136 s, `sum` 22.5 s → 21.8 s.
