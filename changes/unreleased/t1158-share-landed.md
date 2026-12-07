### Added

- **formal A2: a view through a share lands in a block its root reaches through shares** (AGORA-1158, step S2a of the shares-only sweep; `formal/A2/Invariant.lean`, `formal/A2/Stability.lean`, `formal/A2/Sweep.lean`). `ShReach m r k` says that root `r` reaches block `k` through shares, and `InPayOf m r n` that `n` lies in the payload of such a block. The memory invariant now holds them:
  - `Landed`'s share case is `InPayOf`, in place of "the root reaches memory";
  - `ArcLanded`'s share case asks that every share in the value be reached from the root.

  How each step keeps them:
  - A move empties the slot it moves from, which then reaches nothing (`ViewAt.of_empty`).
  - An armed owner holds no share of itself, since every dropping edit kills share dependencies (`DtorSafe.no_share`).
  - A borrow whose node is changed holds no share of the root it changes (below).

  The model refuses one more shape; nurlc is unchanged. A change through a borrow of elements that hold views (`StmtT.editBV`, `StmtT.takeBV`) now also asks that no memory root of the borrow's path be a root of what the borrow holds in memory (`ThruV` over `D ++ memDeps Ex.held`). The checker in `formal/C/` decides it with the same `thruVB`. The certify corpus is unchanged by it.

- **formal A2: what the memory invariant names is reached through counted shares** (AGORA-1158, store-wide part (B); `formal/A2/ShareKept.lean`). `MInv.rootSK` proves, of every root of the context, that every node it reaches has its shares reached through counted shares (`SReached`). Every node inside such a node lies in an owned tree, in what holders read of an `SReached` block, or in a `static` literal's block (`SLoc`). The proof is by induction back along a borrowed parameter's dependencies, which are earlier bindings. `MInv.borrow_sreached` follows: every share a live borrow holds is `SReached`. This is what the shares-only sweep (S0) needs to keep every block the invariant names.

  `formal/A2/COUNT_DESIGN.md` records the design, and `formal/rules/t1158.md` adds the rules row.
