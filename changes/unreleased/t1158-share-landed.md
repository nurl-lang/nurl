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

- **formal A2/A3: the model frees a block exactly when the runtime's count of it drops to zero** (AGORA-1158, step S3; `formal/A2/Count.lean`, `formal/A3/ClaimFull.lean`). These theorems need no premise:
  - `MInv.sweep_count_iff` and `MInv.sweepD_count_iff`: a block is in a swept store exactly when its count is above zero, or it is a `static` literal's, or (marking sweep) `dead`, awaiting its destructor;
  - `A3.reach_count_iff`: in every configuration a typed start reaches, a block is in the store exactly when a share in a thread's owned slot, a module global or a block's payload holds it, or it is `static` (`A3.reach_counted`, `A3.CInv.counted_blk`).

  - `B.arcInv_count` and `B.rcInv_count` (`formal/B/ArcCount.lean`): where B's `Arc` / `rcbox` handles are the store's counted shares (`B.memKeys`), the counter word of a block is A2's count. `B.last_release_iff`: the release B's models name as the last is the one at which A2's count goes from one to zero.

  The last edge of a sweep's chain into a kept block is a counted share or a view of a literal's text (`Reached.held`). The `sweepBlkD` chain lemmas (`Refers.of_sweepBlkD`, `Reached.of_sweepBlkD`, `Reached.sweepBlkD`) moved from A3 to `formal/A2/SweepD.lean`.

### Changed

- **formal A2/A3: the model's sweep keeps what the runtime's counts keep** (AGORA-1158, step S0 of the shares-only sweep; `formal/A2/Semantics.lean`, `formal/A2/Sweep.lean`, `formal/A3/Touch.lean`). This breaks the model's collection semantics: it now frees every block the runtime frees. Before, the sweep rooted at every slot's value and followed handles and views into payloads, which the runtime does not count. Now:
  - it roots at owned slots' values, and at the views borrowed slots hold (`Slot.Root`, `Mem.vals`);
  - it follows shares only. A handle, or a view of any block but a `static` literal's, keeps nothing (`Refers`);
  - `SReached` follows what a reached block's holders read (`Blk.rd`), as a `recover` frame keeps it.

  The proof shows the invariant needs nothing more:
  - every block it names is kept (`MInv.sweep`, `MInv.regrow`);
  - a thread reads a payload only through a live binding, whose target the sweep keeps (`A3.href_seen`, `A3.view_seen`, `A3.arc_reached`, `A3.lkFrame_sreached`).

  `StaticUniq` (`static_rd_unique`) replaces `HeapOK` where the sweep's lemmas need a literal's block told apart, because `regrow`'s store is not `HeapOK`.

  Migration, in-repo only (every theorem statement of the safety proof is unchanged):
  - `Val.leaf` no longer counts a handle;
  - `Mem.sweepD_keeps` asks for an owned slot;
  - `A3.RootInv.sweepD` takes the configuration's parts;
  - `A3.rTouch_seen` takes the right-hand side's typing (`A3.RTyped`) in place of `SatLive`.

  nurlc is unchanged.
