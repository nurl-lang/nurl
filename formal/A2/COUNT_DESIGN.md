# A2: a block leaves when its count reaches zero (AGORA-1077, item 1)

## The goal

The runtime frees a counted block (an `Arc`, a lock, a library handle's
cell) when its count reaches zero. A2 frees a block by a reachability sweep
at the end of every step (`Mem.sweepD`). The count is a ghost, defined from
the store by `Mem.count`.

`MInv.count_blk` proves one half: a count above zero names a block of the
store. The other half is still open: a block in the swept store has a count
above zero, or is `dead` awaiting its reap, or is a `static` literal's.

## Why the second half is false today

Item 1 of the task says the sweep roots at every slot's value, borrowed
ones included. That is one cause. The sweep also follows every reference
(`Refers`), and those are of two kinds:

* shares (`arc`, `lk`, `cell`), which the runtime counts;
* handles and views (`href`, `view`) into a block's payload, which the
  runtime does not count.

A view or handle that an owned tree holds keeps the block in A2's store
even when no share of it is left.

The A2 typing reaches such a state. `ViewsOK.keep_except` keeps a view
stored in `o`'s own tree valid "through a share of `o`" (`⟨o, .share⟩`)
after an edit of `o`'s tree. Its callers are the in-place rewrite in
`A2/EditB.lean`, the element take, and the permutation in `A2/Rhs.lean`. In
each of them the edit may remove the very share the view's block was
reached through. After that:

* the block stays in A2's store, kept by the view itself;
* its count is zero, and the runtime would have freed it.

nurlc tracks such a view per field and per element, and ends it with the
share. Two probes check this, and both are refused:

* `tools/fuzz/holes/struct_view_of_its_own_arc_read_after_the_arc_field_is_replaced_is_refused.nu`;
* `tools/fuzz/holes/struct_view_of_its_own_vec_of_arcs_read_after_the_vec_is_cleared_is_refused.nu`.

So the compiler is sound here. A2 is coarser: it tracks liveness per
binding, so it cannot end one stored view of a tree that stays live.

## What a fix needs

1. **The sweep follows shares only, from owned roots.** Its roots become:
   * the owned slots;
   * A3's module globals;
   * the `dead` and top-orphan pins;
   * the `static` blocks, which hold no count.

   Its edges become shares (`ShareIn`) only, through what holders read.
2. **Every handle and view A2 holds valid lands in a block reached that
   way.** This covers:
   * a live borrow's leaves (`HrefAt`, `ViewAt`, `ArcLanded`,
     `CellLanded`);
   * the views stored in an owned tree (`ViewsOK`).

   A dependency through a share then has to say which block it reaches
   through the root's shares. Today it says only that the root reaches
   memory (`Landed`'s and `ArcLanded`'s second case). `MInv.cell_step` and
   `MInv.rootb_cell` are the pattern for the induction back along a live
   borrow's dependencies.
3. **The A2 typing ends a stored self-share view with its share.** The
   choices are:
   * (a) refuse an edit that may drop a share while the tree holds a view
     through a share of its own owner. This is stricter than nurlc, so
     check what the certified corpus (`packages/nurl-cert`) loses;
   * (b) liveness per stored view, so a dead one cannot be read. This
     matches nurlc, but means a new dimension in `Ctx`;
   * (c) keep the edit, and drop from the entry's `held` every dependency
     through a share of the owner the edit may have dropped. This needs
     `ViewsOK` to tolerate views with no valid dependency, which no read
     may then reach.

   Weakening the theorem to "count above zero, or some view refers to it"
   is not an option: it would not state that the runtime frees the block.
4. **The iff.** Its last step is proven in `A2/Count.lean`:
   * `MInv.count_pos`: a block reached through counted shares (`SReached`)
     has a count above zero;
   * `MInv.count_iff`: given that every block is so reached, `dead` or
     `static`, a block is in the store exactly when its count is above zero
     or it is one of those.

   What remains is that premise of the swept store, steps 1–3. Once they
   hold, a block in the swept store is reached through shares from an owned
   root or a pin. So it has a counted share in an owned tree or in a kept
   payload, which makes the count positive; or it is pinned, `dead`, or
   `static`. The other direction is `MInv.count_blk`. No premise on cycles
   is needed: the model's sweep frees an unreached cycle, so it is not in
   the swept store.

## A first attempt, and why it stopped

A first attempt made the dependency through a share name its block: the
payload must be one the root reaches (`RootReach`, from `RootNode`).
`A2/Stability.lean`, `A2/Sweep.lean` and `A2/Values.lean` were carried
through. It stopped at `ViewsOK.keep_except` (`A2/Frame.lean`), for the
reason above.

That `RootReach` also let a node's own views and handles count as reach,
which is circular for the iff. The reach has to be through shares (step 1).
