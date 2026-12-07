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

   Steps 1–3 are done (AGORA-1159, AGORA-1158), and the premise-free
   statements are proven (S3, below): `MInv.sweep_count_iff` and
   `MInv.sweepD_count_iff` of the swept stores, `A3.reach_counted` of every
   configuration a typed start reaches. In the swept store, a block in the swept store is reached through shares from an owned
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

## Where a self-share view comes from, and the invariant that excludes it

No rule gives a binding a memory dependency on itself directly:

* `StmtT.push` asks `x ∉ roots D`;
* `RhsT.pair` asks `z ∉ roots Dy`;
* `StmtT.editBV` asks that the root is no root of what is stored;
* `StmtT.assign` asks `x ∉ roots E.vdeps`;
* `letv` re-roots only what the moved value held rooted at the binding it
  left (`Rhs.bindE`), and that binding held nothing rooted at itself.

So step 3 starts as an invariant, not a new restriction: no live binding
depends in memory on itself. A second attempt added it as a field of
`CtxWF`:

```
noSelf : ∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
  ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ≠ v
```

Several parts were carried through:

* `A2/Typing.lean`: `CtxWF.rootTo`, `bindE` and `pushE` take what the
  moved value held as rooted at nothing of `y`. A lemma on `RhsT` proves
  that from `noSelf` of `y`.
* `A2/Frame.lean`: `NewSlot` gains the fact for the changed binding.
* `A2/Rhs.lean` and `A2/Steps.lean`: `MInv.add`, `push_growN`, the
  assignment and the moves.

It stopped at the end of a borrowed parameter's scope (`StmtT.rbind`,
`exitRoot`). That exit re-roots every dependency on the parameter `p` at
what `p` borrowed (`reroot`). Suppose a binding `v` holds a view through
`p`, and `p` borrowed from `v` itself. After the exit, `v` depends on
itself.

The direct statement is therefore not preserved. What holds is a
transitive one: `v` reaches itself through no chain of borrowed
parameters. The reason is anchoring. `p`'s memory dependencies are rooted
in the frozen list `F` (`AnchoredS`), and no rule adds a dependency to a
frozen binding (`push`, `assign`, `editB` and calls ask `x ∉ F`). The
exceptions are held anchors (`HeldAnch`) at roots whose type holds no
views, which therefore gain no view.

So the invariant to prove is that no live binding reaches itself through
its memory dependencies and the borrowed parameters among them. It lives
in `MInv`, not `CtxWF`, because the frozen-list fact that keeps it at
`exitRoot` is the run's, not the typing's: `StmtT.wf` cannot preserve it.

## The third attempt: `NoSelf` in `MInv`, and what `Weaker` must carry

Proven, in `A2/Typing.lean`, `A2/Steps.lean` and `A2/TypingFacts.lean`:

* `Reaches Γ v r`: `v` reaches `r` through a memory dependency, or through
  a live borrowed parameter that reaches `r`. `NoSelf Γ`: no live binding
  reaches itself. `ReachLe` (fewer dependencies) and `NoReachX` (a
  dependency that reaches nothing back) with their laws.
* `Reaches.first`: a reach takes its first step through the start's own
  dependency; every later step is through borrowed parameters
  (`Reaches.of_rootb`), whose entries a weakening keeps.
* `NoSelf.exitRoot`: the end of a live borrowed parameter's scope keeps
  `NoSelf`. This is the step the second attempt could not take.
* `NoSelf.kill`, `exitScope`, `rootTo`, `bindE`, `bindEM`, `pushE`,
  `noSelf_upd` and `noSelf_add`, for the steps' new contexts.

`MInv.noSelf` is now a field of the memory invariant (AGORA-1159). Every
step proves `NoSelf` of its new context (`A2/Frame.lean`, `A2/Rhs.lean`,
`A2/Steps.lean`, `A2/EditB.lean`, `A2/EditBV.lean`, `A2/Preservation.lean`).
`MInv.weaker` gets it from `Weaker.noSelf`, through `Weaker`'s fourth part:

* `NewNoReach Γ Γ'`: every memory dependency `Γ'` holds beyond `Γ` reaches
  nothing back. Refl, trans, kill, exitScope, unfresh and a join of two
  paths keep it. With the borrowed parameters kept, it gives `NoSelf Γ'`
  from `NoSelf Γ` (`NoSelf.of_new`).
* `NoSelf Γ'` outright and `NoSelf Γ → NoSelf Γ'` both fail. `Weaker.refl`
  is used at typing level where no `NoSelf` is known (`StmtT.weakenOut`,
  `A2/Unfresh.lean`, `A2/Rename.lean`). `Weaker.kill` and
  `Weaker.exitScope`, used by `Exits.under_up`, do not keep the implication.

A weakening site proves `NewNoReach` in one of three ways:

* from `NoSelf` of the weaker context (`NoSelf.newNoReach`). This covers
  `exitRoot`, the call sites of `A2/Closure.lean`, `A2/EnvHand.lean` and
  `A3/SpawnOld.lean`, and the witnesses;
* entry by entry, where the weaker context holds what the stronger held
  (`NewNoReach.of_le`, the frame in `A2/Call.lean`);
* through the call's lift, in `A2/Rename.lean`.

The lift needs a fact of the typing alone. `NoSelfDep Γ`: no live binding
holds a memory dependency rooted at itself, `NoSelf`'s first step. A lifted
borrowed parameter holds the frame's dependencies and its regions, and a
lifted binding holds what the callee's held, renamed. So a lifted context
reaches nothing back where the callee context depends on no binding of its
own (`canon_self_ne`, `canon_newNoReach_of`). The typing carries
`NoSelfDep` as follows:

* `sigCtx_noSelfDep`: the callee's start context has it.
* `CallT.noSelfDep`: a call keeps it. A callee's summary may not store an
  `inout` parameter's view into that parameter itself: `FnOK` asks
  `o.2.1 ≠ o.1` of every `outHolds` entry.
* `StmtT.panic`, `exit` and `loop` premises: a statement that leaves keeps
  it (the checker's `PanicPrem` asks it too).
* `StmtT.scopeD` and `scopeL` premises: the context an unwind's panic is
  typed to has it.
* `S.liftX`: it carries `NoSelfDep` of the callee context it lifts.

The call-entry invariant builds `MInv.noSelf` of the lifted context from
`canon_noSelf` (`A2/CallMem.lean`). The callee frame keeps `NoSelf` through
the call (`callPost_noSelf`, `callPost_noSelf_of`), since no borrowed
parameter holds an argument the call changes.

The checker in `C/` decides the new premises, conservatively:

* `noSelfDepB` and `noSelfDepTree` decide `NoSelfDep`.
* `newNoReach2B` and `newNoReachTree` decide `NewNoReach`: an extra
  dependency must be rooted elsewhere than its binding. Either its root is
  not a live borrowed parameter, or no live borrowed parameter holds a
  dependency rooted at the binding.
* `weaker2B`, the join checks, `exitToB`, `panicToB` and the scope checks
  ask them.

With `MInv.noSelf`, `keep_except`'s self-share case is vacuous for a live
owner. `ViewsOK.keep_noSelf` is `keep_except` without that case. It asks
that no non-name dependency of the owner be rooted at the owner itself
(`MInv.held_ne`), and nothing of the owner's slot. Every change to a live
owner's own tree uses it:

* `editB`;
* a move out (`rhs_move'`);
* a pop (`rhs_pop`), whatever the popped element;
* a permutation (`MInv.perm_gen`);
* a push (`push_growN`).

`keep_except` stays for an armed owner, which may be dead. Its dependencies
may be rooted at itself: its destructor reads them, and `CtxWF`'s `dtor`
part allows a root at the binding. The `vkeep_share` uses in `keepV`
(`A2/EditBV.lean`) and `takeB_viewsOK` (`A2/TakeB.lean`) are other bindings'
views through a share of the owner, not the owner's own tree. The
other half of the gap stays:

* a dead borrow's slot keeps its value until its scope ends;
* `Mem.sweepD` roots at every slot;
* so a block that only a dead borrow names stays in A2's store with a
  count of zero.

Step 1 (the sweep roots at owned slots and follows shares only) is
therefore needed whatever step 3 becomes.

## S2a: where a dependency through a share lands (AGORA-1158)

A shares-only sweep keeps a block only when an owned slot, a pin or a
static literal reaches it through shares. So `Landed`'s and `ArcLanded`'s
share case has to say more than "the root reaches memory" (`RootMem`). It
splits in two:

* **(A) Root-local.** The value lies in the payload of a block that the
  dependency's own root reaches through shares: a share in the root's node
  (its owned tree, or the top of its borrowed value), then through the
  payloads of blocks so reached. The kill discipline keeps this. `Eff.kills`
  ends a `.share` dependency on every effect that may drop a share
  (`drop`, `dropIn`, `dropInAt`, `replace`), and only `realloc` keeps one,
  which moves a share without dropping it. A move re-roots the dependency
  at the new owner, which holds the share (`Entry.rootTo`).
* **(B) Store-wide, as `MInv.rootb_cell`.** A live binding whose borrowed
  slot holds a share of `k` has `k` reached through counted shares from an
  owned slot (`SReached`). The proof is by induction back along its
  dependencies, which `rootbLt` makes well-founded. This is
  `MInv.cell_step`'s pattern, with a share's payload chain in place of a
  cell's owner.

S0's "the sweep keeps it" lemma then needs only `SReached`, and S3's premise
is (B) for every block of the store.

(A) is done. `ShReach m r k` says that root `r` reaches block `k` through
shares; `InPayOf m r n` says that `n` lies in the payload of such a block.
`Landed`'s share case is `InPayOf`, and `ArcLanded`'s share case is every
share in the value being `ShReach`ed from the root. How the open spots
closed:

* **A move** (`ViewsOK.rootTo`). The emptied slot reaches nothing, so no
  view through it remains (`ViewAt.of_empty`). The dependency re-rooted at
  the new owner lands through its shares.
* **The armed owner.** Every dropping edit kills `.share`, so `DtorSafe`
  already keeps an armed owner from holding `⟨o, share⟩`
  (`DtorSafe.no_share`). `keep_except`'s self-share case is then
  vacuous for it.
* **A borrow's node** (`editBV_fin`, `takeB_viewsOK`). A borrow `x` of
  `o`'s tree could hold `⟨o, share⟩`. Its stored views, or the element
  taken out, would then be through a share that `o` no longer reaches
  after the edit. `ThruV` now takes, beside what is stored, what `x`
  holds in memory: `D ++ memDeps Ex.held` in `editBV`, and
  `memDeps Ex.held` in `takeBV`. So no path root is a root of a held
  memory dependency. The checker decides it with the same `thruVB`. It
  needs no new predicate and no new ceremony for the author.

(B) is done too, in `A2/ShareKept.lean`. `SLoc m n` says that `n` lies in an
owned tree, or in what holders read of an `SReached` block, or of a
`static` block, which holds no share. `RootSK m r` says that every node
root `r` reaches has its shares `SReached`, and that every node inside it
is `SLoc`. `MInv.rootSK` proves `RootSK` of every root of the context:

* An owned root's node lies in its own tree.
* A borrowed parameter's top is a handle, a view or a share. It lands
  through the parameter's dependencies, which are earlier bindings
  (`rootbLt`), so they are kept by induction.
* A handle's or a view's node is unique at its address (`nodeAt_unique`,
  `dataAt_unique`), so it is the node the dependency lands.

`ValOK.leaf` gives each leaf's landing inside a borrowed value. From it,
`MInv.borrow_sreached` proves that every share a live borrow holds is
`SReached`, and `RootSK.shReach`, `Landed.sloc`, `ArcLanded.sreached` and
`CellLanded.sreached` place what lands.

## S0: the sweep's roots and edges

A literal's `static` block holds no count and is often viewed only through
a borrowed slot (`: s "abc"` binds a view). It must still be swept once
nothing views it, because `no_leak_end` asks that every block be gone at
the end. So S0 does not root the sweep at every `static` block. Instead:

* **Edges** (`Refers B v k`): `v` holds a share of `k` (`ShareIn`), or a
  view into the payload of a `static` block `k`. Handles, and views into
  any other block, are no edge.
* **Roots** (`Mem.vals`, and A3's `Cfg.vals`): an owned slot's value, and
  every view inside a borrowed slot's value. A borrowed slot's shares are
  no root: (B) shows that a live borrow's are `SReached` anyway. A dead
  borrow's keep nothing, which is the point.

Then a block survives the sweep when it is `SReached`, pinned, or a
`static` block a held view reads. This is the premise of S3.

The keep-lemmas change as follows:

* `Kept` (every block `v` refers to is reached) holds of owned values as
  before. It holds of a live borrow's value by (B) and `SReached → Reached`.
* `KeptAddr` and `NodeAt.sweep` change, since a handle no longer keeps its
  block. A node that lands is `SLoc` (`Landed.sloc`): it is in an owned
  tree, which the sweep does not touch, or in the payload of an `SReached`
  or `static` block, which the sweep keeps.
* `MInv.sweepR` takes `MInv.rootSK` for the dependencies of every slot's
  value, in place of `Kept.of_slot` for every slot.

What the proof needed beyond that:

* `SReached` follows what holders read (`ShareIn k bl.rd`), not the raw
  payload. A lock's payload may change under a held lock share, so no
  borrow lands through it. The reason this matters: a `recover` frame
  keeps only the blocks reached through `rdBlk` (`CatchOK`), and
  `MInv.regrow` sweeps that store. What is `SReached` in a store is
  `SReached` in its `rdBlk` (`SReached.to_rdBlk`, `RootSK.to_rdBlk`).
  `count_pos` reads the payload through `ShareIn.rd_pay`.
* A view's node that lies in a literal's text is that literal's own node
  (`static_rd_unique`, from `BlkOwn`). So `DataAtM.sweep` takes
  `StaticUniq` of the blocks, which `rdBlk` keeps (`StaticUniq.rdBlk`),
  in place of `HeapOK`, which `rdBlk` breaks.
* `OutVals` (a `recover` frame's roots) reads `Slot.Root` as `Mem.vals`
  does. `Res.holds` keeps its form: a leaf a step takes out of a lock's
  payload lands in an owned slot, or is a view (`Slot.Root.of_leaf`).
  `Val.leaf` drops `href`, since a handle refers to no block now.

S3's premise has to say "kept by the sweep". `SReached` cannot carry it
any more, because the sweep also follows a lock's payload (`Blk.keeps`).

## S3: the count, with no premise

S3 needs no new invariant. The sweep's edges are now a share or a view of
a literal's text. Its roots are owned slots' values, borrowed slots' views,
and the payloads of `dead` and orphaned blocks, which the marking sweep
keeps. So the last edge of any chain into a kept block is one of two
things (`Reached.held`):

* a share in an owned tree, or in a payload the swept store still has,
  which the count counts (`MInv.count_pos_of`);
* a view of a `static` block, which is a literal's text.

A borrowed slot's view holds no share (`ShareIn.not_view`). Together:

* `MInv.sweep_count_iff`: a block is in A2's swept store exactly when its
  count is above zero or it is `static`;
* `MInv.sweepD_count_iff`: the same for the marking sweep, or the block is
  `dead`;
* `A3.CInv.counted`: in a configuration, every block is held by a share
  in a thread's owned slot, a module global or a block's payload, or is
  `static`. The configuration invariant already asks that every block be
  reached from the roots (`Cfg.sweepD_reached`). `A3.reach_counted`
  carries this to every configuration a typed start reaches.
* `A3.reach_count_iff`: with `A3.CInv.counted_blk` (every counted share
  names a block: a thread's invariant, a global's fit), a block is in a
  reachable configuration exactly when a counted share holds it, or it is
  `static`.

The other direction, that a counted share names a block, is
`MInv.count_blk`. `MInv.count_iff` stays, for a store not just swept.
