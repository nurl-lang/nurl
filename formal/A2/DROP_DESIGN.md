# A2: destructors as code

How the calculus models `% Drop`: where a destructor's code runs, what the
typing asks, and which module holds the proof. The forms that stay outside,
or are refused where nurlc accepts them, are in
[`CLAIM.md`](../CLAIM.md) ("Outside A2", "Stricter than nurlc").

## The type and its destructor

`Ty.dtor f t` is a struct, an enum or a dropping closure `t` whose
destructor is the program's function `f`. `Ty.holdsDtor` says that a type
holds a destructor value at any depth. `DropFnOK` says what `f` may be:

| Form | Definition | What it does |
|---|---|---|
| a destructor | `DtorOK` | takes the value lent; its tree is then freed with no code |
| a struct's glue | `GlueOK` | takes the struct owned and takes it apart (`unpair`), so each field that holds a destructor value has a frame of its own |
| an impl and its glue | `ImplGlueOK` | runs the value's own destructor, then the glue |
| an enum's glue | `EnumGlueOK` | takes the enum owned and moves the payload out to a frame |
| a closure's glue | `ClosureGlueOK` | calls the closure's drop method, whose code takes the environment owned (`Step.callcD`) |

## Where a destructor runs

An owned value that holds a destructor value is bound by `letd x f r s`, or
handed to one first thing (`Stmt.movedFirst`): a call's result, a field
`unpair` moves out, a `sink` parameter (`DtorParamsOK`). `letv` refuses it.
The scope of a `letd` is a frame, `scopeD x f`:

- at its end it calls `f` on `x`, then ends `x` (`Step.scopeDEnd`); if the
  value moved out it runs nothing (`Step.scopeDMoved`);
- if `x` is a `Vec` of destructor values, it moves element 0 out to a `letd`
  of its own until the `Vec` is empty (`Step.scopeDDrain`, `scopeDEmpty`),
  in index order, as nurlc does. The elements may be such `Vec`s in turn
  (`ScopeDTy`);
- on a panic in its body it stays in place, at its end, with the panic
  raised again after it (`Step.scopeDP`, `scopeDPDrain`). A panic in one
  destructor therefore does not stop the others.

`A2.dtor_places` (`A2/DtorPlaces.lean`) says a frame starts and ends nowhere
else. `A2.Dtor.drain_runs` (`A2/DtorDrain.lean`) is the drain as a run.

`vec_free`, `vec_clear`, `vec_truncate`, `vec_set` and a check-out of an
element (`withElem`) release elements with no code, so their rules refuse a
`Vec` of destructor values. For such a `Vec` they are code the calculus
types: `A2/DropCode.lean`, with their runs in `A2/DropCodeRun.lean`.

## Shared blocks

The payload of an `Arc`, a lock or a channel may be a destructor value or a
drained `Vec` of them (`Ty.ok`; for a lock or a cell `Ty.lkPay`, which
refuses one that holds a cell share; for a channel `Ty.ChanOf`, whose state
is a struct under its glue).

When no slot reaches the block any more, the marking sweep that ends the
step (`Mem.sweepD`) marks it `dead` and keeps its payload. The same thread
reaps it before anything else runs (`Settle`): `Step.reap` moves the payload
to a fresh binding in a `scopeD` frame. An orphan reachable only from
another orphan's payload waits for the outer destructor (`TopOrphan`).
`orphan_reaps` and `settle_total` (`A2/Settle.lean`) say the reaps can
always be taken and end.

- With threads, the configuration's sweep and the stepping thread's reaps do
  the same (`A3/Mark.lean`, `A3/Reap.lean`, `A3.TStep.last_drop_reaps`).
- A lock's check-out gives the value back at its end and on a panic
  (`Step.scopeLSkip`, `Step.scopeLP`).
- A value sent to a closed channel is parked in a block the sender reaps
  (`A3.TStep.closed_send_reaps`).
- An orphan that a panic's unwinding makes is reaped inside the frame that
  caught the panic (`A2/ArcPanicWitness.lean`).
- An uncaught panic ends with `Mem.sweep`, which frees an orphan's payload
  with no code; nurlc's runtime aborts there and runs no drop.

## What the typing asks

A destructor may read the views its value holds, however its binding ends.
Two flags of an entry record that: `dbind`, the binding was made by `letd`
and its type holds views; `dtor`, it may still own a value (it is *armed*).

- **`DtorSafe Γ e hv x`**: effect `e` on `x` ends no view an armed binding
  holds. Every rule that ends dependencies asks it: moves, `pop`, `assign`,
  `push`, `free`, `unpair`, a call's changed arguments (`CallDtorSafe`) and
  every scope's end (`EndOK`).
- **A move disarms the source.** A join of a path that moved with one that
  did not is dead but armed, with the other path's views (`EntryWeaker`).
- **An armed binding gains no view.** A panic's unwinding ends inner scopes
  early, so a destructor must view nothing those scopes bound. `letd` may
  record views of older bindings up front (`HeldUp`), and a `push` into such
  a `Vec` adds only views already recorded. The binding is no `inout`
  argument, since a callee could point it at a local and panic before it
  points it back.
- **`DbindSafe`**: when a scope ends, no `letd` binding, armed or not, views
  the binding that ends, because a later join could arm it again.

## The proof

| Module | What |
|---|---|
| `A2/Dtor.lean` | what the typing gives: every binder of a destructor value is a `letd` or hands it to one, and what the frame's end does |
| `A2/Panic.lean`, `A2/Preservation.lean` | the frame's steps, on the normal and the panic path |
| `A2/SweepD.lean`, `A2/Settle.lean` | the marking sweep keeps the invariant; the reaps |
| `A2/DtorDrain.lean`, `A2/DrainFrame.lean` | the drain's run and its frame |
| `A2/EnvHand.lean` | the environment handed to a closure's drop method |

`A2.memory_safe`, `A2.no_leak_end` and `A2.no_leak_panic` cover all of it.
Witness programs: `A2/DtorWitness.lean`, `A2/ArcDtorWitness.lean`,
`A2/ArcPanicWitness.lean`, `A2/ClosureDropWitness.lean`,
`A3/LockDtorWitness.lean`, `A3/LockArcDtorWitness.lean`,
`A3/ChanDtorWitness.lean`, `A3/RwDtorWitness.lean`.
