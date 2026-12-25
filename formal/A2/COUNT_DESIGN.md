# A2: a block leaves when its count reaches zero

The runtime frees a counted block (an `Arc`, a lock, a library handle's
cell) when its reference count reaches zero. A2 keeps no count. It frees a
block by a reachability sweep at the end of every step (`Mem.sweepD`), and
`Mem.count` (`A2/Count.lean`) defines from the store the number the
runtime's count stands for: the shares held in owned slots' trees and in
blocks' payloads. A share in a borrowed slot is not counted.

## What is proven

- `MInv.count_blk`: a count above zero names a block of the store.
- `MInv.sweep_count_iff`: a block is in the store `Mem.sweep` leaves exactly
  when its count is above zero or it is a `static` literal's.
- `MInv.sweepD_count_iff`: the same for the marking sweep, where the block
  may also be `dead` (an orphan waiting for its destructor).
- `A3.reach_counted` and `A3.reach_count_iff` (`A3/ClaimFull.lean`): in every
  configuration a typed start reaches, a block is present exactly when a
  counted share holds it (in a thread's owned slot, a module global or a
  block's payload) or it is `static`.

## The sweep's roots and edges

- **Edges** (`Refers`): a value refers to block `k` when it holds a share of
  `k`, or a view into the payload of a `static` block `k`. A handle, or a
  view into any other block, is no edge, because the runtime counts neither.
- **Roots** (`Mem.vals`; `Cfg.roots` with threads): an owned slot's value,
  and the views inside a borrowed slot's value. The marking sweep adds the
  payloads of `dead` and orphaned blocks.

A `static` block holds no count and may be viewed only through a borrowed
slot, so it is kept while a view of it is held and swept after. That is why
views are roots and why `no_leak_end` can say that no block is left.

The last edge into a kept block is therefore a counted share or a view of a
literal's text (`Reached.held`).

## Why every borrow lands in a kept block

The sweep follows shares only, so every live borrow must land in a block
that counted shares reach:

- A dependency through a share lands in the payload of a block its own root
  reaches through shares (`ShReach`, `InPayOf`). An effect that may drop a
  share ends such a dependency (`Eff.kills`).
- `MInv.rootSK` (`A2/ShareKept.lean`): what a root of the context reaches is
  reached through counted shares from an owned slot (`SReached`), lies in
  an owned tree, or lies in a `static` block (`SLoc`). A borrowed
  parameter's case is an induction back along its dependencies, which are
  earlier bindings. `MInv.borrow_sreached` follows: a live borrow's shares
  are `SReached`.

`SReached` follows what holders read (`Blk.rd`), not the raw payload: a
lock's payload may change while a lock share is held, so no borrow lands
through it.

## No binding depends on itself

A tree that held a view through a share of its own owner would keep that
view valid only while the share stays, and an edit of the tree may drop the
share. `NoSelf` excludes it: no live binding reaches itself through its
memory dependencies and the live borrowed parameters among them
(`Reaches`). It is a field of the memory invariant (`MInv.noSelf`), not of
the typing, because at a borrowed parameter's scope end (`exitRoot`) it
rests on the frozen list, which is the run's.

- `Weaker` keeps it by its fourth part, `NewNoReach`: a dependency the weaker
  context holds beyond the stronger reaches nothing back
  (`NoSelf.of_new`).
- The typing alone keeps the first step, `NoSelfDep` (`A2/SelfDep.lean`): no
  live binding holds a dependency rooted at itself. The renaming of a
  callee's body needs only that.
- The checker decides both, conservatively: `noSelfDepB`
  (`C/A2Panic.lean`) and `newNoReach2B` (`C/A2Weaker.lean`).

nurlc tracks such a view per field and per element and ends it with the
share: `tools/fuzz/holes/struct_view_of_its_own_arc_read_after_the_arc_field_is_replaced_is_refused.nu`.
