### Added

- **formal A2: `arc_new` keeps the moved owner's views** (AGORA-1177). The new rule `StmtT.letak` types `: ( Arc T ) a ( arc_new [T] w )` when `w` is an owner whose type holds no views, and keeps every live view of `w` as a share of `a` (`arcKeepCtx`, `Dep.arcTo`). The view stays readable while `a` lives.
  - The step preserves the invariant (`MInv.arcKeepStep`): `w`'s block lands whole as the payload of the new block (`ArcMoved`).
  - `A2/ArcKeepWitness.lean`: the probe `view_of_a_vec_moved_into_an_arc_payload_read_after_runs_clean` is typed, safe and leak-free by `memory_safe` and `no_leak_end`.
  - No break: `RhsT.arcNew` is unchanged, and no rule of nurlc changes.
  - Still outside A2: `rc_new` and `box_new` (AGORA-1181), a payload that views its own buffer (AGORA-1179), and a copied view moved deeper into its literal (AGORA-1180).
