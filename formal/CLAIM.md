# The claim

What the Lean development in `formal/` proves about NURL, under which
hypotheses, and what it leaves out. [`README.md`](README.md) says how the
development is organised and how to check it. Every name below with a
library prefix (`A2.memory_safe`) is checked against the proof by
`check.sh`.

## Statement

The guarantee of [`docs/MEMORY.md` §6.2](../docs/MEMORY.md), as a theorem:

> Every program the NURL compiler accepts, outside the bodies of `unsafe`
> functions and its `unsafe` assertions, is memory-safe and leak-free: no
> use after free, no double free, no read through a dangling view, no
> out-of-bounds access, no data race, and everything it allocated is
> released, on the panic path as on the normal one.

"Memory model" here is NURL's ownership model: who owns an allocation,
when it is released, and which programs the rules reject. Concurrency
enters through data-race freedom, proven under sequential consistency and
carried to the C11 / LLVM memory model by the DRF-SC theorem (trusted
base).

What is proven of it:

1. **The rules (A1, A2, A3).** Every program the formal ownership rules
   type is memory-safe and leak-free, and, with threads, race-free. These
   are theorems about a calculus that models NURL, quantified over every
   program the calculus types.
2. **One program at a time (C).** For a program nurlc accepts,
   `nurl --certify` builds its term in the calculus from nurlc's core IR and
   has Lean's kernel decide that a checker proven sound accepts it. The
   theorems of 1 then hold of that term. There is no theorem that every
   program nurlc accepts is typed by the rules; nurlc's verdicts are tied to
   the rules per certified program, and otherwise by tests (the hole corpus,
   `tools/fuzz/holes/`).
3. **The standard library's raw code (B).** The library pieces B names have
   models of their raw code, proven to refine the calculus form a
   certificate reads each call as, one call at a time.
4. **The generated code (D).** For the drop-path graph extracted from a
   function's LLVM IR, a checker proven sound decides that no path frees
   twice, uses a released block, or leaks.
5. **The values (F) and the functions run (N.cap).** Where a certificate's
   claim `F.model` is proved, the run of `main` ends as a Lean model of the
   functions it reaches says. Where its claim N.cap is proved, the program's
   runs enter only the functions of a list the kernel checked.

The panic path: a panic a `recover` frame catches unwinds, releases what
the extent allocated and did not hand out, and the program runs on; at
every point of a run every live address is owned by a binding still in
scope or by a live block's payload (`A2.no_leak_at`). A panic nothing
catches ends the process before anything is released (`docs/MEMORY.md`
§7.2) and the operating system reclaims its memory; the model unwinds to
the top there, and `A2.no_leak_panic` is about that run.

## How the parts connect

```mermaid
flowchart LR
  SRC["program.nu"] --> NURLC["nurlc"]
  NURLC --> CORE["core IR, Program.core"]
  NURLC --> LL["LLVM IR, Program.ll"]
  CORE --> ELAB["term P: C.Elab.elabIR in the kernel, or tolean.nu (trusted)"]
  LIB["standard library raw code"] --> BROWS["B: B.summaryTable rows, B.Refines"]
  BROWS --> ELAB
  ELAB --> CHK["C.certOK2B / C.certOK3B, decide +kernel"]
  CHK --> MCLAIM["M.safe, M.leak, M.race: C.cert_safe, C.cert3_race, ..."]
  RULES["A1, A2, A3: A2.memory_safe, A2.no_leak_end, A3.claim_made_full"] --> MCLAIM
  ELAB --> CAPS["C.capsOKB, decide +kernel"]
  CAPS --> NCAP["N.cap: C.caps_runs, C.caps3_runs"]
  LL --> EXT["extractor llvm_ir.nu, tv.nu (trusted)"]
  EXT --> CFG["D.FnCFG in Drops.lean"]
  CFG --> DCHK["D.checkCFGs, decide +kernel"]
  DCHK --> DSOUND["D.checkCFGs_sound"]
  NURLC --> VALS["values core IR"]
  VALS --> FM["Model.lean: F.run, model_main_eq"]
```

A certificate bundle's format, claims and statuses are in
[`docs/dev/CERTIFICATE.md`](../docs/dev/CERTIFICATE.md).

## Phase A1: the core calculus

| Theorem | File | Says |
|---|---|---|
| `A1.soundness` | `A1/Soundness.lean` | from any configuration that satisfies the invariant (`Inv`) and is typed, no reachable configuration is stuck |
| `A1.memory_safe` | `A1/Soundness.lean` | the same from the empty store |

Hypotheses of `A1.memory_safe`: every function of the program checks
against its summary (`ProgOK`); the entry statement is typed in the empty
context, is source syntax (`s.src = true`), and uses variables below the
first fresh slot `nv`; the run starts from `emptyMem nv`. Stuck means: not
finished, and no step applies. An access to freed or out-of-bounds memory
has no step, so it is stuck; a failed bounds check steps to a panic.

The calculus has owned `Vec` trees (a `String` is a `Vec` of bytes),
moves and drop flags, `sink`, `inout` with a bound on what the callee may
do, borrows and views, reallocation, element drop, reassignment and
release, and calls checked against function summaries. It leaves out
structs, enums, closures, the unwinding of a panic, `recover` and threads,
which A2 and A3 add.

## Phase A2: the single-threaded language

| Theorem | File | Says |
|---|---|---|
| `A2.soundness` | `A2/Soundness.lean` | from a typed configuration that satisfies the invariant (`Inv`, and `MemCodes`, `Closed` and `HZ`), no reachable configuration is stuck |
| `A2.memory_safe` | `A2/Soundness.lean` | from the empty store, no reachable configuration is stuck |
| `A2.no_leak_end` | `A2/Soundness.lean` | a run that ends normally leaves no address allocated and no counted block: `(∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none` |
| `A2.no_leak_panic` | `A2/Soundness.lean` | the same for a run that ends in a panic no frame catches |
| `A2.no_leak_at` | `A2/Soundness.lean` | at every reachable configuration, each allocated address is owned by a binding whose scope the program is still inside, or lies in a live block's payload |
| `A2.dtor_places` | `A2/DtorPlaces.lean` | a destructor frame starts only at a `letd`, a call's owned result, a reaped orphan or a lock check-out, and ends only by running its destructor (unless its binding owns nothing or an empty `Vec`) |
| `A2.Dtor.drain_runs` | `A2/DtorDrain.lean` | a drained `Vec`'s frame runs its elements' destructors in index order, each once; a panic in one is caught by the frame, the drain goes on, and the panic is raised again after it; each element's own run is a premise |

Hypotheses of `A2.memory_safe` and the leak theorems, beside A1's:
every closure package the program's functions build names code of its
interface (`ProgCodes`, and `s.codesOK P` for the entry). "Stuck" is not
finished, not waiting (`A2.Blocked`), and no step applies (`A2.Stuck`). A
counted block (an `Arc`, a lock, an atomic, a channel, a library handle) is
keyed, not addressed, so the leak theorems state both halves.

The calculus adds to A1: structs and enums with field-precise paths;
closures and trait objects as packages with captures by handle and by
name; `inout` of every owning type; a field replaced in place; panics with
unwinding and `recover`; early exits (`break`, `continue`, `^`); the drop
journal; destructors (`% Drop`) on every type, drop glue for structs,
enums and closures that hold destructor values, and the drain of a `Vec`
of destructor values; changes of elements through a borrow; a pop or a
remove through a borrow; a parameter's region of views; the hand-over of
an `inout` handle parameter; run-once closures; a view kept across its
owner's move into a literal, an `Arc`, `box_new`, `rc_new` or a `sink`
call that hands it back whole.

A2 types some programs nurlc refuses, which is sound. The programs nurlc
accepts that A2 does not type are below.

### Outside A2

The claim says nothing about a program that uses one of these forms
(nurlc accepts them; A2 does not type them):

- a closure that gives a capture, or its own `inout` parameter, a view by
  one of the two routes nurlc accepts: the view bound to a local of the
  closure's body first, or a push into a plain `Vec` parameter of the
  closure;
- beside a change of elements through a borrow, what nurlc keeps that the
  calculus ends: two parts of one value, copies of the changing borrow, a
  whole copy beside a field viewer;
- a callee that changes a plain parameter's elements, handed an element, a
  field viewer, a call's result, or an element of an `inout` or borrowed
  parameter rather than an owner's element, or with the `Vec` named in
  another argument of the same call;
- a destructor, drop glue or closure code that changes elements through a
  borrow that is not fresh (one that may reach memory an argument views),
  of a type that holds views, or called with an argument that holds views
  of anything but a region of the caller's signature or memory the callee
  changes only inside its elements (`CallThruOK`);
- a function that changes what its parameter's views point into, called
  with an argument that holds views (`A2/HeldViewThruWitness.lean`);
- an owner given a new value while a binding still reads its old one, where the
  value views one of the bindings the hand-over names, or its type has a
  destructor. Otherwise the hand-over is typed in every context that allows it,
  with any number of readers, once the program is written with the first
  reader's owner cell: of an owner of any type that owns something, whether or
  not it holds views (`A2.HandOver.handOverGive_typed`), and of a field, or a
  field of a field at any depth (`A2.HandOver.partOver_typed`). On some runs
  only, `? c { = o n }`, it is typed in a function with no borrowed parameter,
  no `inout` parameter of a narrower bound and no binding a destructor runs for,
  where neither the values nor the readers hold a closure by name
  (`A2.HandOver.condOver_typed`). Of `= o ( f … o … )`, where the call may give
  the owner its own value back, that is the hand-over alone: that the call's
  result, a borrow of `o` on some runs, becomes the new value `n` on the others
  is not typed;
- a hand-over out of an `inout` parameter of a `Vec` of views or of a
  library handle;
- a run-once closure that gives none of its captures away in its body's
  first statement, one with another capture by name, or one handed to a
  function;
- a value that views its own storage, moved into a struct field, a literal
  or a container with its views read at the new place (a self-viewing
  literal moved further than an `Arc`; a popped element's view of its own
  buffer), or handed to a `sink` parameter that hands it back whole;
- a view into the heap block a container's element owns, kept across the
  element's take by `vec_pop` or `vec_remove`;
- a part of an `inout` argument read for the same call (`( mv m . m xd )`);
- a closure of the dropping class (`dropd`: its environment holds a
  destructor value) that holds views or cell shares, crosses a thread, or
  has a method that changes its environment; an enum with glue that holds
  views.

Where the model's run of a program differs from the binary's: the model's
`pop` and `remove` panic on an empty `Vec`, where nurlc's `vec_pop` and
`vec_remove` answer `none`; an uncaught panic unwinds in the model, where
nurlc's runtime aborts; orphaned blocks that reach each other in a cycle
are freed with no code, where the runtime would leak them (nurlc refuses
the stores that form such a cycle, `docs/MEMORY.md` §7.7); several orphans
one step leaves are reaped in the model's order, and a call's result frame
drops the result after the callee's bindings, where the runtime's journal
drops it first.

### Stricter than nurlc

A2 refuses these programs, which nurlc accepts and runs:

- a binding whose destructor may read a view gains no view after its
  `letd`: it views what its `letd` records, so a root it may ever view is
  protected from the `letd` on; and it is no `inout` argument;
- `= x v` on a binding that may own a destructor value (the model's
  `assign` drops with no code); a function's owned result of such a type is
  set at most once on a path and is a destructor type or a `Vec` of them;
- a field of a `% Drop` value whose destructor takes it lent written in
  place, or the value taken apart (its fields are lent through the type);
- a trait object boxing a `% Drop` value.

## Phase A3: threads

| Theorem | File | Says |
|---|---|---|
| `A3.claim_full` | `A3/ClaimFull.lean` | `A3.ClaimFull`, below |
| `A3.claim_made_full` | `A3/ClaimFull.lean` | the same from the program's global declarations: each global's `make`, run before `main`, is safe, race-free and adequate for cells; from every start the makes can leave, the conclusions of `ClaimFull` hold and no read of a global panics |
| `A3.claim`, `A3.claim_made` | `A3/Claim.lean`, `A3/Make.lean` | the two without `CellAdequate` |
| `A3.reach_progress` | `A3/Reap.lean` | every thread of a reachable configuration is finished, waits, panics with no frame of its own to catch it, or takes a step of the configuration |
| `A3.reach_lock_excl` | `A3/LockExcl.lean` | at most one check-out frame of a lock block is out at a time |
| `A3.Step.adequate`, `A3.Step.writes`, `A3.Step.node_writes`, `A3.Step.rep` | `A3/Adequacy.lean`, `A3/NodeWrite.lean`, `A3/PayRead.lean` | the footprint a race is defined by is the step's: a step reads and writes the store only where its footprint (`A3.Touch`, `A3.BTouch`) says, at fresh addresses, or in a lock block's payload under the runtime's mutex; premise: the thread's borrows hold no address (`BorFree`) |

```lean
def ClaimFull : Prop :=
  ∀ (P : Prog) (spawn : Nat → Bool) (G : Globs) (s : Stmt) (Δ : Ctx) (nv : Nat),
    ProgOK P → ProgCodes P → SpawnOK P spawn → GlobsOK P G →
    StmtT P .none (fun _ => none) [] s Δ → s.src = true → s.codesOK P → (∀ v ∈ s.vars, v < nv) →
    MemorySafe P spawn (Cfg.start G s nv) ∧ RaceFree P spawn (Cfg.start G s nv) ∧
      NoLeak P spawn (Cfg.start G s nv) ∧ CellAdequate P spawn (Cfg.start G s nv)
```

Hypotheses beside A2's: each function the program spawns returns an
integer and takes only `sink` parameters of types that hold no views and
no destructor values (`A3.SpawnOK`); the start's globals have
self-synchronising types, satisfy A2's invariant, reach every block, and
keep lock and cell shares apart (`A3.GlobsOK`). `A3.claim_made_full`
derives `GlobsOK` (`A3.make_ok`) from the declarations (`A3.DeclsOK`: each
`make` takes no parameter and returns an owned value of a
self-synchronising type) and asks that every function and the entry
statement read each global at its declared type.

Conclusions: no thread of a reachable configuration is stuck
(`A3.MemorySafe`); no reachable configuration has a race (`A3.RaceFree`),
where a race (`A3.Race`) is two threads' next steps touching one address,
one of them writing and not both atomic, or two threads changing one
library handle's state (`A3.CellOp`); once every thread has finished,
nothing is allocated but what the globals reach (`A3.NoLeak`); and every
check-out of a cell's block is a step on the cell (`A3.CellAdequate`), so
the race clause sees every race on a library handle.

What the calculus has: threads that move trees (A3.0); `Arc`'s frozen
payloads (A3.1); `Locked` and `Mutex`, with `locked_take` /
`locked_restore` and a value given back on a panic (A3.2); `RwLocked` with
`% Frozen` read guards, which are `% NotSend` (A3.3); `Atomic` words and
channels (A3.4); library handles whose copies are one state, under the
crossing check (`SendCheck`, as `mem_send_check`), and closures and trait
objects that cross threads by class (A3.5); module globals set by their
`make` before `main` (A3.6). The thread that drops the last share of an
`Arc`, `Locked` or channel of destructor values takes the payload over into
a fresh binding of its own (`A3.TStep.last_drop_reaps`), whose destructor
frame runs the destructors. A fiber is a thread of the model; which
thread steps is not modelled.

**Scalar globals and relaxed atomics.** The runtime reads and writes a
scalar module global with relaxed atomics, which DRF-SC as cited does not
cover. The model's atomic operations answer any number (`A3.EvalR.atomic_any`)
and no rule of the calculus reads the number, so memory safety, race
freedom and leak freedom are proven for every value such a load can
return; each access is one atomic instruction, so it is no data race in
C11's sense either. No claim is made about the values computed from such
words.

### Outside A3

- `Cond`, `Semaphore`, `ArcWeak`'s downgrade and
  upgrade, `PFile`, and fibers' `yield` / `fiber_join` have no rule;
  `nurl --certify` answers `unsupported` for a program that uses one;
- deadlock freedom, and that a waiting `chan_recv` is woken;
- an `Arc` of a value that holds views; a channel of values that hold a
  view; `chan_len`, `chan_is_closed`, `select`;
- a lock's, a cell's or a channel's payload of destructor values that hold
  a cell share; a payload that holds a destructor value in a field of a
  type with no destructor of its own; `locked_set` of a `Locked D` or an
  `RwLocked D`;
- a store of a borrowed handle into an owner; a handle changed through a
  borrow that is not a root; `locked_take` through a cell share; `% Sync` /
  `% NotSend` assertions on a program's own types;
- a closure that captures by name and also changes its environment;
  subsumption inside a container's element type; an interface whose result
  borrows from the receiver; a hand-over of an environment through a
  borrowed closure parameter; an upcast to a supertrait's objects;
- a value that views its own heap blocks, sent to another thread;
- that the make phase terminates; a `make` that spawns a thread; owning,
  struct and option globals (`unsafe`-only).

The model's integers are naturals, so its `atomic_sub` saturates where the
runtime's wraps; no memory fact reads the number. The model's cell
check-out gives the state back on a panic, where the library's handles
check out with `rc_take` / `rc_restore` and leave the `Rc` empty; that a
library handle behaves as the model's cell is a premise (phase B).

Not proven, and owed by the runtime (phase D): that the runtime's reference
counts are the model's counts of shares and of a handle's owners (B proves
its counters are those counts wherever its handles are the store's shares:
`B.arcInv_count`, `B.rcInv_count`); that the runtime's lock word is the
model's block state; that its unlock of a read guard is the guard's drop.

### Stricter than nurlc

- A read guard in a lock's, a cell's, a channel's or an `Arc`'s payload,
  or in a global, is refused (`A2.Ty.hasGuard`); nurlc refuses one only
  where it crosses a thread. A closure that captures both a read guard and
  a destructor value has no class.
- A spawned function's parameter of a type that holds a destructor value
  is refused.
- An `Arc` whose payload holds a destructor value in a field of a type of
  no destructor of its own, or whose destructor type holds a closure, is
  refused.

## Phase B: the standard library's raw code

| What | Where |
|---|---|
| models of library pieces and their memory-safety theorems (`Vec`, `String`, `rcbox`, `HashMap`, `Arc`, channels, the cycle collector, sizes, `Rc`, `Box`, `Cell`, `Deque`, `RwLocked` and others) | `B/*.lean`; `python3 tools/formal_b_coverage.py` lists, per library file with raw code, the functions a model names and the ones none does |
| one row per library call a certificate's term uses: `proved` (holds a refinement, `B.Refines`), `model` or `assumed` | `B.summaryTable` in `B/Summaries.lean`; [`B/SUMMARIES.md`](B/SUMMARIES.md) (generated) |
| every intrinsic of `C.Elab` has a row, every row names one | `Check.lean`, `decide +kernel` |
| the reference-count release decisions of `Arc` and `rcbox`, for every interleaving of their atomic instructions | `B.arc_sole`, `B.rc_sole`, `B.arc_step_live` in `B/ArcSteps.lean` |

A `proved` row's refinement says: from related states, the model's run of
the library code does not go wrong, the calculus form the row shows runs
(`A2.Step`), and the results are related. Where a row changes which blocks
are live, the model's heap and A2's allocation map are related by
`B.Sim`, and A2's leak freedom is the model's (`B.Sim.no_leak`).

The leak claims are about the drops a program runs. The binary runs them all
but one kind: when `main` returns, a drop that can do nothing but release
memory leaves the elements of a `Vec` for the process to give back, and the
`Vec`'s buffer and control block with them
([`docs/MEMORY.md`](../docs/MEMORY.md), "Where values are dropped"). `B.exitDrop_ok`,
`B.exitDrop_load` and `B.exitDrop_later` say that such a drop goes through where
the whole one does, that what can be read after the whole one is read the same,
and that every run of releases that goes through after it still does, whichever
of its blocks it leaves (that the rest of `main` is made of these is not proved), and
`B.exitDrop_left` that the blocks left live are those and no other. That the
runtime leaves these blocks is read off its C, not proved.

Leaves out: that the models are the library's code (they follow it by
inspection); that a drop nurlc marks as one `main` ends with only releases
memory (nurlc reads that off the module it wrote); the composition of refinements along a run (each is one call;
between calls the program's own code runs); a `String`'s bytes in A2; the
runtime's C; a SIMD scan's contract (`nurl_v128_ldn`); the library pieces
no model names. An `assumed` or `model` row is a premise of every claim of
a certificate that uses it.

## Phase C: the verified checker and the per-program certificate

| Theorem | File | Hypothesis | Gives |
|---|---|---|---|
| `C.checked_program_safe` | `C/Prog.lean` | the checker accepts an A1 program's certificates; the entry is source syntax over variables below `nv` | `A1.memory_safe` for it |
| `C.checked_program_safe2` | `C/A2Prog.lean` | the checker accepts an A2 program and the code it names; the entry as above | `A2.memory_safe` for it |
| `C.checked_claim_made_full` | `C/A3Prog.lean` | the checker accepts the program, its spawned functions and its globals; the entry as above | `A3.claim_made_full` for it |
| `C.cert_safe`, `C.cert_leak_end`, `C.cert_leak_panic` | `C/Cert.lean` | `C.certOK2B P s nv = true` | `M.safe`, `M.leak`: no run from `emptyMem nv` gets stuck; a run that ends, normally or by an uncaught panic, leaves nothing allocated |
| `C.cert3_safe`, `C.cert3_race`, `C.cert3_leak` | `C/Cert3.lean` | `C.certOK3B P sp s nv = true` (spawned functions listed in `sp`, no module global) | `M.safe`, `M.race`, `M.leak` on every interleaving |
| `C.cert_safe_cond`, `C.cert3_safe_cond` and their leak and race forms | `C/Complete.lean`, `C/Complete3.lean` | `C.certOK2BA` / `C.certOK3BA` on a program with assumed functions | the claims for every completion (`C.Completes`) whose assumed functions are well-typed (`C.AssumedOK`; with threads `C.AssumedOK3`, which also has them read no module global) |
| `C.cert_safe_open`, `C.cert_leak_end_open`, `C.cert_leak_panic_open`; `C.cert3_safe_open` and its leak and race forms; `C.certOKGBA_open` | `C/Complete.lean`, `C/Complete3.lean`, `C/CertG.lean` | the same verdict, on a program that may hold an open stub: a function with no parameters that no function of the program calls, of whose body nothing is said | the same claims for every completion that may hold more functions, past the program's own (`C.CompletesOpen`), whose assumed functions and those are well-typed (`C.openA`), and with threads whichever of those it spawns (each fit to be spawned, `A3.SpawnOK`; none entered by a global's make) |
| `C.certOKGHA_open` | `C/CertG.lean` | `C.certOKGHA`: the same with globals of which nothing is said (holes), which no checked body reads | the claims for every completion and every filling of the holes (`C.Fills`): each declaration there of a type that synchronises itself, its `make` a function of the completion with no parameter that hands back an owned value of that type, and entering no spawned function (`C.HolesOK`) |

The checker decides A2's typing (`checkA2`), function checks and program
checks, each decider proven sound. A certificate bundle states the claims
as theorems about the program's term, discharged by `decide +kernel`. For
a program in `C.Elab`'s subset the bundle also proves that the term is the
one `C.Elab.elabIR` (`C.Elab.elabIR3` with threads, `C.Elab.elabIRCond`
for a conditional certificate) builds from the core IR's words
(`Cert.elab`), so nurl-cert's translator (`packages/nurl-cert/src/tolean.nu`)
is not trusted for it.

Hypotheses and limits:

- The claims are about the runs of a call of `main` from the empty store,
  or, for a program with module globals set at start by a function, about
  the run of each such function in the binary's order (`A3.Made`) and the
  runs of `main` from every start they can leave (`C.ClaimG`).
  Its leak claim leaves what the globals reach (`A3.NoLeak`), which the
  binary never releases either. A function that makes a global runs on one
  thread: the verdict asks it of the term (`C.makesOKB`), and nurl-cert of
  the core IR, for the functions the term only assumes.
  A program whose binary runs other code outside `main` is not certified: a
  handle type of the program's own with a copy, share, trace or crossing hook
  (`C.Elab.dName`). An `unsafe` function of the program's own is a stub,
  and every claim is `assumed` on its rows (`C.Elab.unsafeOk`).
- A number the model does not track is any value (`A2.Expr.any`), so a
  claim covers every run whatever the program's numbers (`C.ite_any_both`).
- That the core IR states nurlc's program, and how its words read as the
  calculus (the encodings, and nurlc's forms read as calculus forms:
  [`RULES.md`](RULES.md), phase C), is trusted; outside `C.Elab`'s subset
  the translator is trusted too. The bundle's ledger names each row.
- The threaded claims take every `thread_spawn_owned` to succeed: a run in
  which creating a thread fails, and the code that handles `ThreadCreate`,
  is outside them.
- A closure takes the class its interface declares where it fits; that
  nurlc's thread checks give each closure and trait object that class is
  part of the trusted translation.

## Phase D: the generated code's drop paths

| Theorem | File | Says |
|---|---|---|
| `D.checkCFG_sound`, `D.checkCFGs_sound` | `D/Path.lean` | for a function's drop-path graph (`D.FnCFG`: its blocks' stores, drop-flag updates, releases, reads, hand-ons and journal registrations, and its edges) that `D.checkCFGs` accepts, every path from the entry to a return runs with no double free, no use after release, no release or hand-on of a borrowed parameter, nothing live at the return, and a panic journal that at every call that may panic releases every live block once |
| `D.checkCFG_prefix_sound`, `D.checkCFGs_prefix_sound` | `D/Path.lean` | no finite run (one that stops at a panic, in an `unreachable` block, or never returns) takes a failing step |
| `D.refutesPre_no_witness`, `D.refutesRet_no_witness` | `D/Path.lean` | a refusal is the kernel's too: from a failing run along a refused graph, no invariants make `D.checkCFG` accept it |
| `D.refutesKeep_sound` | `D/Path.lean` | a refusal by a protection (the LLVM hands on a value the core IR never moves there) gives a run that hands the protected slot's live block on; such a graph may be memory-safe and accepted by `D.checkCFG` |
| `D.Tie.FnEmb.Holds.sim` | `D/EmbSim.lean` | for a function a certificate's `drops_embedded` records, every run of its body that ends normally, from a store related to the arrival's state, matches a path prefix of the extracted graph whose operations run to a related state |
| `D.Tie.FnEmb.ok_reach`, `D.Tie.FnEmb.Holds.sim_reach` | `D/Reach.lean` | the same for a run that need not end: of every state such a run reaches, either the run unwinds a panic there (`D.Tie.Unwinds`: it passed the step at which what was in flight, or a destructor frame of the function's own, was left with a panic to raise, `D.Tie.Lost`; code that is only bound to panic later is not excepted), or a call, a destructor or a channel's making is in flight there, since a step of this run that began it (`D.Tie.InFlight`, `D.Tie.Starts`), or what runs next is the end of a scope (`D.Tie.Ending`), or a path prefix of the extracted graph runs to a state with the live blocks and the borrowed ones of an ideal state the store is related to (`D.Tie.Placed`), whose journal releases every live block once |
| `D.Tie.steps_panic` | `D/Reach.lean` | a run that ends in a panic panics from a state it reached without one, so `D.Tie.FnEmb.ok_reach` speaks of each state on the way to the panic |
| `D.RangeVersion.index_below_length` and the other theorems of `D/RangeVersion.lean` | `D/RangeVersion.lean` | the `idx < len` that nurlc's range-versioned loops assume holds in 64-bit arithmetic whenever the loop's guard holds |

`D/Tie.lean`, `D/TieReg.lean` and `D/Sim.lean` relate the path model's
operations to A2's frame, scope-end and panic semantics one operation at a
time (`D.Tie.tie_dropSlot`, `D.Tie.tie_exit_scopes`,
`D.Tie.tie_panic_accepted`, `D.Tie.tie_frame_end_no_leak`). A certificate
records per function which link holds (`proved-path-model`, `validated`,
`unsupported`; `docs/dev/CERTIFICATE.md`).

Hypotheses of `D.Tie.FnEmb.Holds.sim` and `D.Tie.FnEmb.Holds.sim_reach`: the record's check and the checks of
its graphs and slot maps, which the certificate holds; and, which it does
not, the program's typing (`ProgOK`), an invariant of the run that every
step keeps, and the relation at the call's entry.

Leaves out:

- values: that the LLVM computes what the model says;
- that `D.FnCFG` is the LLVM's: the extractor (`packages/nurl-cert/src/llvm_ir.nu`,
  `tv.nu`) builds it and is trusted. It fails closed: a function it cannot
  read whole is `unsupported` with its reason. It assumes that a callee with
  no summary borrows what it is passed (but a type's destructor or drop glue,
  which takes it if the type owns anything; one nurlc writes is read part by part,
  the owning parts named by the core IR), that a release or a clone does not
  itself panic, that an owning parameter the function neither stores, hands
  on nor releases needs no leak check, that a type's destructor, or a helper the
  code generator writes for one (`__dropif_T`), does what its name says where it is
  called (each is read by itself too, and has its own answer; a closure
  environment's is not), that a callee which tells its caller at run time whether
  the result is the caller's tells the truth, where that callee is `unsupported` (one that is
  `validated` was read with its answer: what it says is its caller's it hands over, and what
  it says is lent is a parameter's that its summary lends, or part of one,
  `packages/nurl-cert/src/tv_says.nu`; the caller is read as
  one path for each answer, `packages/nurl-cert/src/tv_own.nu`), that a call
  given a slot's address stores the slot, and it
  does not track what a container holds (a view of an element, read out of the
  memory the container holds, is a view of the container: that no change of it ends the view is the checker's), raw strings or
  what a closure's environment owns where the environment is made. A closure's
  body it reads with each capture's mark as the capture's drop flag
  (`packages/nurl-cert/src/tv_env.nu`). What it decides with (owning types, summaries,
  definitions) it reads from `Program.core`, which the bundle binds by hash;
- the correspondence between a graph and its function's A2 body, except
  for a function with an embedding record; that composition goes one way
  (each run has a path, not each path a run). Of a run that panics it covers
  the states up to the last one in which the function's own code stands in
  front of a statement, not the callee's part of a call in flight nor the
  unwinding; the journal it drains is the ideal run's, which is the
  extracted graph's where the record compares the journal (`E.J`);
- the facts nurlc's range versioning reads off its own IR (that the
  counter changes only at its step, that the bound and offsets are fixed in
  the loop, which branches lie on the way to an access), trusted as the
  code generator is.

## Phase F: what a program computes

| Name | File | Says |
|---|---|---|
| `F.run_ok_steps`, `F.run_panic_steps` | `F/Eval.lean` | a run the evaluator `F.run` computes from a store of this phase (`F.Good`) to a store or a panic is a run of `A2.Steps` of the erased statement to the same store, or to the panic with that store after A2's last sweep |
| `F.run_no_leak`, `F.run_panic_no_leak` | `F/Safe.lean` | so A2's leak theorems hold of it, for a program A2 types, from the empty store |
| `F.VExpr.eval_sound`, `F.VRhs.eval_sound` | `F/Expr.lean`, `F/Rhs.lean` | every value the evaluator computes is one A2 allows |
| `F.BinOp.run`, `F.UnOp.run` | `F/Ops.lean` | the integer operators of `docs/spec.md` §6.1 over `BitVec`: wrapping `+ - *`; division, remainder and shifts that panic where §6.1 says |

Per program, `nurl-cert certify --model` writes a bundle's `Model.lean`
for a program in F's subset: a Lean function `Model.<f>` for each function
`main` reaches, and `model_main_eq`: the run of `main` ends as `Model.main`
says, its output included, a panic among the outcomes. The claim `F.model`
is `proved` when the kernel checks it; a bundle made without `--model`, or
whose model check fails, leaves it open. The corpus harness
`tools/ncore/fmodel.sh` also attempts, on each model it generates,
`model_<f>_eq` for each other function whose parameters and result are
numbers (a run from a store of its arguments that ends within `2 ^ 63`
units of fuel ends as its model says, `F.EndsAs`) and `main_defined`
(main's one run ends, not in a panic), and reports each result; these are
not in a bundle.

Leaves out: closures, trait objects, destructors, `recover` and threads;
an index read or a view through a borrowed `Vec`; the length of a lent
`Vec` nested in another value or held in a shared block; a checked
operator in an `if` or `while` condition; floats (`not-claimed`); a
function with a `sink` or `inout` parameter in the generated model;
equations for functions whose parameters are texts, structs, options or
`Vec`s, for a loop that holds a call, a loop or a return, and for mutual
recursion; a run out of fuel (it claims nothing). The evaluator is stuck
on what it does not cover and never guesses. A print is taken to write all
of its text.

Trusted for F: that the values core IR (`nurlc --emit-core=values`, the
bundle's `Model.core`) states the program, and nurl-cert's values-mode
translation of it. The kernel proves that its term `VP` erases to `P`, the
plain translation of `Model.core` (`vp_erase`), and that the verified
checker accepts that `P` (`pv_cert`, `C.certOK2B`); nothing proves that this
`P` is the term of the bundle's `Program.lean`. That `F/Ops.lean`'s operator table is
the runtime's arithmetic is tested (`tools/ncore/interp.sh`), not proved.

## N.cap: the functions a run can enter

| Theorem | File | Hypothesis | Says |
|---|---|---|---|
| `C.caps_runs` | `C/Caps.lean` | `C.capsOKB P s L = true` | any program with the same functions at the indices of `L` has exactly the runs of `P` from the entry (`A2.Steps`) |
| `C.caps3_runs` | `C/Caps3.lean` | the same, with threads | the same interleavings (`A3`'s `Reach`) |

`C.capsOKB` decides that `L` is closed under the names the entry and each
function of `L` use: callees, `recover` targets, destructors a binding or a
block's type hands to a frame, result frames and closure literals' code.
`A2/Reach.lean` and `A3/Reach.lean` prove that a step reads the program
only there (`A2.fns_step`, `A2.step_agree`, `A3.TStep.fns`,
`A3.TStep.agree`).

A certificate's claim N.cap is `proved` when the kernel checks
`C.capsOKB`; it stays open when the capability table cannot be read, and in
a conditional certificate it is about the program with its stubs and
`assumed` on each assumed function's row.

Leaves out: what the functions of `L` do outside the program's memory. A
certificate reads that off the core IR's calls, down to the runtime
functions classed by `stdlib/caps.tsv`; that table, that reading and the
binary doing what its model does are trusted rows (`caps-table`,
`caps-attribution`, `caps-binary`).

## Axioms

`formal/check.sh` builds the proof, replays every module through the
kernel (`leanchecker`), and runs the gate (`Check.lean`, `Gate.lean`):
every constant of the libraries A1, A2, A3, B, C, D and F, and everything
it reaches, rests on Lean's three standard axioms only. Its line reads:

```
formal gate: <n> constants of <m> modules of [A1 A2 A3 B C D F], and the <k> they reach, rest on [Classical.choice Quot.sound propext] only
```

No `sorry`, no axiom of the proof's own, no `native_decide`, and no
`unsafe`, `partial` or `opaque` declaration. A certificate bundle's
theorems are discharged by `decide +kernel` and print their axioms. What
the kernel decides there is a second form of the checker, which `formal/K/`
writes for the kernel's evaluator with a theorem that it equals the first;
the library is replayed and walked like the seven, and rests on `propext`
and `Quot.sound`. Under the bundle profile `fast` a verdict computed by
`native_decide` is `validated`, not `proved`.

## Trusted base

Trusted, not proven:

- Lean's kernel;
- `unsafe` functions outside the standard library, `unsafe % Send` /
  `unsafe % Sync` assertions, and the `in`, `sync` and `nocapture` claims of
  foreign declarations (`nurlc --unsafe-report` lists them, `docs/MEMORY.md`
  §6.4);
- the standard library's own marker assertions and foreign claims: each
  `% Send` / `% Sync` it writes, and each `% NotSend`, `% NotSync` and
  `% Frozen` it must not leave out;
- that B's models follow the library's code, and the `assumed` rows of
  `B/SUMMARIES.md`;
- the DRF-SC theorem of the C11 / LLVM memory model (Boehm and Adve, PLDI
  2008; Batty et al., POPL 2011), cited, not mechanized; it applies because
  safe NURL's `Atomic` operations are `seq_cst` (`nurl_atomic_i64_*`), its
  locks are the runtime's, and the shared handles' counts are `seq_cst`;
- that the core IR states nurlc's program and how its words read as the
  calculus, and nurl-cert's translator outside `C.Elab`'s subset;
- for F: that the values core IR states the program, its values-mode
  translation, and that F's operator table is the runtime's arithmetic;
- the LLVM-to-`D.FnCFG` extractor, and nurlc's reading of its own IR for
  range versioning;
- the runtime's C (`stdlib/runtime_*.c`), LLVM's lowering to machine code,
  the linker and the operating system;
- the capability table `stdlib/caps.tsv` and its attribution (N.cap).

## Known exceptions

Each soundness hole known open is a program nurlc accepts that faults and
an exception to the statement; they are listed in
[`docs/LIMITATIONS.md`](../docs/LIMITATIONS.md), one file each in
[`tools/fuzz/holes/open/`](../tools/fuzz/holes/open/).
