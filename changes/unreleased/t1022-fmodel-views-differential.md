### Added

- **F.model: a text lent to a function, and each model run against its binary** (AGORA-1022). F gets `F.VRhs.view`, a view of the whole of an owned text or `Vec` (`string_data`, or a text handed to a function as an `in` parameter). It erases to A2's `.view`, and `eval_sound` shows each of its runs is A2's `EvalR.view`. A piece of text read from a view binding reads the bytes of the buffer the view names (`F.dataOf`, A2's `DataAt` as a search of the store). The model of a function that takes a text takes a `List Nat`. `examples/greetings.nu` now hands its texts to a function, `greet`. `tools/ncore/fmodel.sh` now also runs each proved model against the program's binary. Lean evaluates `Model.main`, which gives the bytes it prints and its result. The binary runs with stdin empty. Their stdout and exit status must agree, or the run fails. CI runs it over the certify corpus. `FMODEL_FILES` restricts a run to the given programs. No theorem changed and no axiom was added. `Val.simple` now counts a view as simple, because a view frees nothing.

- **The cost of F.model** (AGORA-1022). These figures were measured on 4 cores against main at 37a85a0, with both compilers built by `build.sh`.
  - nurlc without `--emit-core` emits byte-identical LLVM IR for all 71 examples, so compiled programs run exactly as before.
  - nurlc compile time is within noise. Over the 71 examples, interleaved, best of 6, it is +0.44%. On nurlc's own source and nurl-cert's, best of 10 in three runs, it is +0.20%, −0.48% and +1.18%.
  - nurlc peak memory is lower: −0.47% summed over the examples and −0.14% on the self-compiles.
  - A program's model costs 4–16 ms to generate. The kernel checks `model_main_eq` in 2–17 s, and in 76 s for `int_recursion_early_return`.
  - An equation for every argument takes 14–67 s for loops and calls, and 74–379 s for recursion.
  - The whole harness over the certify corpus and the examples (`FMODEL_CORPUS=all`) takes 73 min on 4 cores: 17 models, 12 equations, 138 mutants and 17 binaries run. CI runs the certify corpus only, with each equation bounded at 120 s.
