### Added

- **Phase D places a branch on a literal** (AGORA-1196, part 4). For
  `? T { … } {}` the compiled code runs the first arm alone, with no
  branch in the graph, while the core IR said `if c` and A2 had
  `.ite .any`, a branch that may take either arm. nurlc's core IR now
  prints a condition the code branches on alone as `if T` or `if F` (the
  plain IR only; `--emit-core=values` keeps its own operand), and C.Elab,
  nurl-cert's translation and `tools/ncore` read it as `.lit 1` / `.lit 0`.
  `EmbE.iteL` (`k ≠ 0`) and `EmbE.iteL0` (`0`) place only the arm A2
  takes, from where the branch starts (record `EAE.iteL`, decided by
  `embBX`). `LowK.iteT` and `iteF` now carry `Expr.mayT` / `Expr.mayF`:
  the ideal lowering takes no arm a literal rules out. `ite_lowK` gets these
  facts from the evaluation (`Expr.mayT_of_eval`, `Expr.mayF_of_eval`), so
  every lowering found before is still found, and the shadow's simulation
  covers the new cases. There is no new axiom and no weakened statement
  (`lake build`: complete).

### Fixed

- **nurl-cert places moved_on_one_branch_only's main** (AGORA-1196).
  It used to say "no positions: a branch that is not at the end of a block
  with two successors". nurl-cert now reads `.ite (.lit k)` as a branch on
  a literal and places the arm A2 takes (`EAN_ITEL`, checked as
  `EmbE.iteL`).

  In the certify corpus only `moved_on_one_branch_only` changes: 45 → 46
  functions embedded. Certify wall time over the corpus is 165.1 s →
  164.6 s, within noise.

  Cost: `eng_op` now turns the operands that are places, most of them, to
  their own path with one compare, before the literal and value cases. The
  compiler's self-compile (callgrind) takes 26,737.2 M → 26,723.1 M
  instructions, and the IR it emits is identical. Peak RSS is
  182.6 MB against the baseline's 182.0–182.7 MB.
