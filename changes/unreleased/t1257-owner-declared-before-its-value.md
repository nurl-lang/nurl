### Added

- **A2 models an owner declared before its value** (AGORA-1257). nurlc declares the join of a value-producing `?` or `??` of an owned type before its value (`let x none`), and each arm then moves its value in. Both translators refused such a function ("an owner bound before its value").
  - A2: `Rhs.undef t`, typed by `StmtT.letu`. The rule gives a dead owner of an owning type that holds no view and no destructor value. Its step, `Step.letvU`, gives the binding a slot that owns and holds nothing, as a moved-out owner's does. The first `assign` revives it.
  - The soundness, progress and leak proofs carry the new step and rule (`MInv.addUnset` is now in `A2/Steps.lean`, where `letvU`'s case reads it). So do the A3, C and D proofs over the steps. `formal/check.sh` reports every proof complete.
  - Phase C: both checkers (`checkStmt2Tc`, `checkXTc`) check it, with their soundness cases. `C.UndefWitness`: accepted when every arm gives the join its value; refused when an arm leaves it without one, or when it is read before then.
  - Both translators (`C.Elab.rhsNone` and tolean.nu) bind such a join `.undef T`. Parity: they give the same term (`Cert.elab`).
  - New certify program: `owner_declared_before_its_value`. Over the examples' bundles, the 3 functions refused for this reason (distributed_map, math_basic, time_basic) now translate.
