### Changed

- **The verified checker decides route U** (AGORA-1316, first part).
  - **Before.** A2's `CallT` lets a call into code that changes elements through a borrow (`ThruFn`) pass views of real memory when the callee changes that memory only inside its elements: route U, `CallThruOK` (AGORA-937). The checker `callB2` decided only the regions-only branch. So it refused every such call A2 types, including `HeldViewThruWitness`'s `( f1 vv )`, and the programs holding one were refused.
  - **Now.** `callThruOKB` (C/A2Call.lean) decides each conjunct of `CallThruOK`, finitely, over the call's arguments, the callee's parameters and the context's domain. It is proved sound (`callThruOKB_sound`), and `callB2` asks it after the regions-only branch.
  - **Witness.** `C/A2CallRouteUWitness.lean`: the checker accepts `( f1 vv )` in `K2`, which its regions-only branch refuses (`decide +kernel`).
  - **Not yet.** jira_manager's refusal is not route U. It is a change through a part of a lent parameter (THRU stage 3, regions for lent parameters); see note `agora-1316-diagnosis`.
