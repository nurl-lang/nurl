### Added

- **formal: a view of a `Vec` follows it through nested literals into an `Arc`** (AGORA-1180). The shape is `gpu_host_alloc`'s: `@ Host { p 1 @ ?Res { T @ Res { ( arc_new [Impl] @ Impl { 3 buf } ) } } }`, where `p` is a slice of `buf`, then `slice_at . h p 0`.
  - A literal's view of its own tree (`Kind.own`) now lands as a share does: in the node it names, or in a block payload the tree reaches through its shares (`Landed`, `Kind.viaPay`). An edit through a borrowed path refuses it as it refuses a share (`ThruOK`, `ThruOKR`, C's `thruOKRB`).
  - A fresh borrow may depend on a share of a frame binding (`FreshE`, C's `freshEB`), so `arc_new` keeps the freshness of the views it re-roots. `SelfView` accepts a view that reaches the moved owner by shares only.
  - The new rule `StmtT.letki` types an enum literal of a moved owner (`T x`) keeping the owner's views, as `letk` does for a struct literal.
  - The probe `view_of_a_vec_moved_through_nested_literals_into_an_arc_runs_clean` is typed, safe and leak-free (`A2.NestedArcWitness`).
  - Migration, for proofs only: a proof that builds `RhsT.arcNewS` or `ArcPay`'s self-viewing case also shows that the payload type holds no `Arc` (`t.hasArc = false`). An induction over `StmtT` gains a `letki` case. No rule of nurlc changes, and no in-repo program changes behaviour.
