# A3: threads and data-race freedom

How the calculus models NURL's threads ([`docs/MEMORY.md`](../../docs/MEMORY.md)
§6.5): the configuration, what a race is, one section per kind of shared
state, and which rule stands for which library call. What is proven, and
what is outside, is in [`CLAIM.md`](../CLAIM.md), "Phase A3". The module table
is in [`README.md`](../README.md).

## The theorem

`A3.claim_full` proves `ClaimFull` (`A3/Defs.lean`): for a program A2 types,
whose spawned functions satisfy `SpawnOK`, run from a start whose globals
satisfy `GlobsOK`,

- `MemorySafe`: no thread of a reachable configuration is stuck;
- `RaceFree`: no reachable configuration has a race;
- `NoLeak`: when every thread has finished, nothing is left but what the
  module globals reach;
- `CellAdequate`: every check-out of a library handle's state is a step on
  that handle, so `RaceFree` sees every race on one.

`A3.claim_made_full` is the same from the program's global declarations.

**Sequential consistency.** The semantics interleaves threads' steps, so race
freedom is proven under sequential consistency. The DRF-SC theorem of the C11
/ LLVM memory model carries it to the hardware: a program none of whose
sequentially consistent runs has a data race behaves as if it were
sequentially consistent. The theorem is cited, not mechanized (Boehm and
Adve, PLDI 2008; Batty et al., POPL 2011). It asks that the program's atomics
are `seq_cst` and its locks the model's. `stdlib/std/atomic.nu` uses
`nurl_atomic_i64_*` (`stdlib/runtime_core.c`), which are `seq_cst`, and
`Locked`, `Mutex` and `RwLocked` are the runtime's locks. The runtime's own
weaker atomics are C code and in the trusted base. Scalar globals use relaxed
atomics; `CLAIM.md` says why the claim still covers them.

## The configuration

A configuration `Cfg` holds what threads share: the address space (`alloc`),
the next fresh key (`nid`), the shared blocks (`blk`), the module globals
(`gl`), which lock blocks are taken (`taken`), and the list of threads. A
thread has its own bindings and statement. `Cfg.view` is a thread's view of
the whole as an A2 store, so a thread takes A2's own `Step` on it. No A2 rule
is copied. Threads' variables never clash, and neither do addresses: `nid` is
shared and never reused.

A step of the configuration (`TStep`) is one of:

- a thread's A2 step, then the configuration's marking sweep
  (`Cfg.sweepD`, from every thread's slots and the globals) and the same
  thread's reaps of the orphans it marked (`CSettle`);
- a spawn: the arguments' trees move to a new thread, which runs the
  function's body;
- a spawn whose crossing check fails: a panic in the spawner.

A fiber is a thread. Which thread steps next is not modelled.

### Footprints and races

`Touch` gives the addresses a thread's next step touches, and whether it
writes them. It is written beside A2's rules, and three theorems tie it to
them: `A3.Step.adequate` and `A3.Step.writes` for the address map,
`A3.Step.node_writes` for what a node holds, `A3.Step.rep` for what a step
reads of a frozen payload. A rule that reads or changes more than its
footprint says fails there.

A race (`Race`) is two threads whose next steps touch one address, one of
them writing, or two threads whose next steps change one library handle's
state (`CellRace`). The count in a share, the lock word and an `Atomic`'s word
are no addresses of the model: the runtime changes them atomically.

### The invariant

`CInv` (`A3/Config.lean`): the address space is cut into disjoint parts, one
per thread and one for the blocks' payloads; A2's facts hold of each thread on
its part; and every block is reached from a thread's slots or a global. Race
freedom follows: a write is to an address in the thread's own trees, and
nothing else reaches it.

## A3.0: threads that move trees

A spawned function takes only `sink` parameters, of types that hold no views
and no destructor values, and returns an integer (`SpawnOK`). What moves to
the new thread is therefore a tree no binding of the spawner reaches. A
closure run as a thread's body moves its captures the same way.

## A3.1: `Arc`

A shared block (`Blk`) has a kind, a type and a payload, and lives in A2's
store (`Mem.blk`). An `arc` block's payload never changes (`BlkKeep`).

- `Rhs.arcNew` moves a value into a fresh block and answers a share.
- `Rhs.arcClone` makes another share.
- `Rhs.arcGet` lends the payload as a borrow that depends on the share's
  binding (`⟨a, .share⟩`) and ends with it. No change goes through it.
- Dropping a share frees nothing by itself. The count is ghost. The sweep
  that ends every step frees a block no slot reaches
  ([`COUNT_DESIGN.md`](../A2/COUNT_DESIGN.md)).

Two threads may read one payload at once. No thread writes it, so that is no
race.

## A3.2: `Locked` and `Mutex`

A lock block's payload is `none` while a thread has it out. Holders of a share
(`Ty.lk t`) read nothing through the share.

- `Rhs.lockNew` and `Rhs.lockClone` make a lock and another share.
- `Stmt.withLock a x s` is `locked_update` and `locked_with`: the payload is
  checked out to `x`, owned, for `s`, in a frame `scopeL k t x s`. The body
  does not name `a`, `a` is an owner or a borrowed parameter, and `x` holds a
  value again at the end. The runtime runs the closure in place, in the
  lock's memory; the model moves the value out and back, which agrees because
  the body reaches neither the lock nor its share.
- The frame's end gives the payload back (`Release.put`), on a panic too.
- `Rhs.lockTake` and `Rhs.lockRestore` are `locked_take` and
  `locked_restore`. The store records which blocks are taken (`Mem.taken`), as
  the runtime's lock word tells `TAKEN` from `HELD`. A restore into a block
  that is not taken panics.
- A thread that finds the payload out waits (`Blocked`) or panics
  (`Step.waitPanic`), as the runtime does for a thread that already holds the
  lock.

`A3.reach_lock_excl`: at most one check-out frame of a block is out at a time.
`A3.reach_frame_live`: the block outlives its frame.

A `Mutex` is a lock of an integer. It hands its holder an integer and nothing
else (`mutex_hands_int`), so no memory fact comes from holding one. Data
beside a `Mutex` is typed by its own rules, which refuse a race on it whatever
mutex calls surround it.

`locked_get`, `locked_set`, `locked_apply`, `locked_await`, and a lock in a
struct's field or a `Vec`'s element are derived forms of these rules
(`StmtT.lockedGet`, `lockedSet`, `lockedApply`, `lockedAwait`,
`withLockField`, `withLockElem`, in `A3/Defs.lean`).

### Destructor values in a lock

A lock's payload may be a destructor value, or a `Vec` of them, that holds no
library handle (`Ty.lkPay`). The thread whose step drops the last share takes
the payload over in a destructor frame (`A3.TStep.last_drop_reaps`;
[`DROP_DESIGN.md`](../A2/DROP_DESIGN.md)).

If the give-back's crossing check failed on such a value during an unwinding,
`Step.scopeLPD` would run its destructor on the panicking thread and leave the
block checked out. The rule keeps the semantics total. No typed reachable
configuration takes it (`A3.reach_no_scopeLPD`), because the check fails only
where the value reaches a read guard, and no lock's payload type holds one
(`Ty.hasGuard`).

## A3.3: `RwLocked` and read guards

An `RwLocked` is a lock block. `Rhs.rwRead` makes a *view*: a block of kind
`BKind.view` whose payload is a share of the lock block and the lock block's
payload, read in place. A view owns nothing. The read guard is its share, of
type `Ty.rguard t`.

- While a view lives, no step changes the payload (`ViewsAt`), and a writer
  waits. While the payload is out, a reader waits. The reader count is ghost:
  the views still reached.
- `rguard_get` lends the payload through the guard, frozen, and the borrow
  ends with the guard.
- The write side (`rw_write`, `rw_update`, `rw_apply`, `rw_set`) is
  `Stmt.withLock`. `rw_try_read` and `rw_try_write` answer `none` where the
  others would wait.
- A read guard is `% NotSend`: `Ty.hasGuard` keeps it out of a lock's, an
  `Arc`'s and a cell's payload and out of a global, and a spawn that would
  carry one panics (`NoGuard`).

The guard has a type of its own because an `Arc` of a pair of a lock and a
value of its payload's type is a different thing, which may cross.

## A3.4: `Atomic` and channels

An `Atomic` is a lock block of an integer, `Ty.lk .int`. `Rhs.atomic` is one
step: it reads the word, writes the new one and answers. The proof reads no
number from it (`A3.EvalR.atomic_any`).

A channel is a lock block whose payload is the queue and the closed flag
(`Ty.ChanOf`). `Rhs.chanSend`, `Rhs.chanRecv` (which also stands for
`chan_try_recv`) and `Rhs.chanClose` are one step each. A receive on an empty,
open queue waits. A channel of destructor values keeps its state in a struct
under its glue, so the last share's drop drains the queue. A value sent to a
closed channel is parked in a block of its own, which the sweep frees or the
sender reaps (`A3.TStep.closed_send_reaps`).

## A3.5: library handles

A library handle whose copies are one state (a `TcpConn`, a `Cell`) is a lock
block shared by *cell shares* (`Val.cell`, `Ty.cell`). The library changes the
state in place through any copy, with no lock. So a handle may move to
another thread, and may not be reached from two.

- `Rhs.cellNew`, `Rhs.cellClone` and `Stmt.withCell` make a handle, copy it,
  and change its state. A handle a function was lent may be changed and
  copied as well: a lent cell share is the share.
- **The crossing check** (`SendCheck`) is `mem_send_check`: for every cell a
  crossing value holds a share of, no slot left behind holds one. It runs at a
  spawn, at `chan_send`, and at every value that goes into a lock or a cell.
  A failed check panics before anything moves.
- **Confinement** (`CellInv`, `A3/Cell.lean`): a cell's owners are in one
  thread's slots or in one lock block's payload, never split. So no two
  threads change one cell at once.
- Two threads on one cell are a race of their own (`CellOp`, `CellRace`): the
  model serializes check-outs, which the runtime does not.
- No key is named by both a lock share and a cell share (`CKinds`,
  `A3/Kinds.lean`).

A receive checks that the value it takes shares no cell with the rest of the
queue (`RecvCheck`). On the runtime's channels that never fails, since every
value passed the crossing check when it was sent.

### Closures and trait objects

A closure's type says where it may cross (`Ty.fn ms q`, `q : Cross`):

| Class | Its environment |
|---|---|
| `any` | anything; it crosses nowhere |
| `send` | no view, no capture by name, no read guard |
| `sync` | as `send`, and no library handle |
| `bare` | as `sync`, and no share at all |
| `dropd` | may hold destructor values; it crosses nowhere |
| `lent` | owns nothing; it crosses nowhere |

`RhsT.pack` gives a closure any class its environment fits (`Cross.Fits`). A
move or a copy may forget down the order `bare`, `sync`, `send`, `any`
(`RhsT.var_up`). An `Arc` holds a `sync` closure; a spawn, a lock and a channel
take a `send` one. The class is in the type because an `Arc`'s share or a
channel's queue carries nothing else.

A trait object is a package too: the methods' code, and the box as its
environment. A trait's bound is its objects' class (`TraitAt`,
`TraitBound.cross`), and the crossing check walks the box.

A method that changes the environment takes it `inout`. `Stmt.callcE` moves the
environment out of the package for the call and back after it
(`A2/EnvHand.lean`). The package must be an owner or an `inout .replace`
parameter, and everything that depends on it ends at the call.

The markers: no rule raises a class, so a `% Send` or `% Sync` assertion is
trusted. `% NotSend` and `% NotSync` only lower one.

## A3.6: module globals

A global set at start, `: ( Locked T ) g ( make )`, is in the configuration
(`Cfg.gl`). `Rhs.glob g t` reads it as a new share of its block. No step writes
a global.

- Its type synchronises itself (`Ty.sync`): a lock share, or an `Arc` of no
  library handle.
- `Made` (`A3/MakeDefs.lean`) is the make phase: each `make` runs before
  `main`, in order, on one thread, from the store the earlier ones left. A
  `make` that spawns a thread never completes the phase in the model.
- `ProgGlobs` ties every read to the declared type, so no read panics.

A scalar global is an `Atomic`. A read of its number is any number.
Owning, struct and option globals are used only in `unsafe` functions.
