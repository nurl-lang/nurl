# The claim

> **Status: A1, A2 and A3 are proven** (`A1.memory_safe`, `A2.memory_safe`,
> `A2.no_leak_end`, `A2.no_leak_panic`, `A3.claim_full`, `A3.claim_made_full`;
> [`README.md`](README.md)). Each phase's section below names what its
> calculus leaves out. Phases B–D are the statement the proof is working
> towards, not one it has reached for every program nurlc accepts. B's
> models of the library pieces it names are proven (B1–B9, B11–B27), C's verified
> checker decides A1–A3 and certifies one program at a time (C13, C14, and C15 conditionally, for a
> program with assumed functions: `nurl --certify`, `docs/dev/CERTIFICATE.md`, with nurlc's core IR and
> how it is read as the calculus a trusted step: the kernel builds the
> term from it, `Cert.elab`, for every program in its subset, and
> nurl-cert's translator is trusted only outside it), and D is proven for the drop paths of the
> LLVM IR (D2–D4, below; values are not yet in it); the
> README's phase table says what each covers. A certificate also states
> which functions a run can enter (C16, `N.cap`, below).

## Statement

**Every program the NURL compiler accepts, outside the bodies of `unsafe`
functions and its `unsafe` assertions, is memory-safe and leak-free** —
*proven (A1, A2) for the ownership rules of the single-threaded language
as the calculus models them, and (A3.0–A3.6) for programs whose threads
share: threads that move values (A3.0), `Arc`'s frozen payloads (A3.1),
`Locked` and `Mutex` values (A3.2), `RwLocked` values with their `% Frozen`
read guards, which are `% NotSend` (A3.3), `Atomic` words and channels
(A3.4), library handles whose copies are one state, under the crossing
check, and closures and trait objects that cross threads (A3.5, A3.5b,
A3.5c), and module globals set by their `make` before `main` (A3.6). What
each milestone's calculus leaves out is listed in its section below
(the phase-D obligations on the runtime among it; deadlock freedom is not
claimed). The link from the rules to nurlc and its code is B–D*
(below): no use after free, no double free, no read through a dangling
view, no out-of-bounds access, no data race, and everything it allocated
is released — on the panic path as much as the normal one. (The panic
path is a panic a `recover` frame catches: its unwinding releases what the
extent allocated and did not hand out, and the program runs on,
`A2.no_leak_at`. A panic nothing catches ends the process before anything
is released, `docs/MEMORY.md` §7.2, and the operating system reclaims its
memory; the model unwinds to the top there, which `A2.no_leak_panic` is
about. AGORA-1071.)

This is the guarantee of [`docs/MEMORY.md` §6.2](../docs/MEMORY.md),
stated as a theorem. "Memory model" here means NURL's ownership model:
who owns an allocation, when it is released and which programs the rules
reject. Concurrency enters through data-race freedom (A3), proven against
the LLVM / C11 memory model rather than redefining it.

## What each phase proves

- **A1** *(proven)* — the theorem for the core calculus: a well-typed core
  program never gets stuck on a freed or out-of-bounds access, and typing
  is preserved by every step. In Lean: `A1.soundness` (from any
  configuration satisfying the invariant) and `A1.memory_safe` (from the
  empty store), resting on `propext`, `Classical.choice` and `Quot.sound`
  only. The calculus has owned `Vec` trees, moves and drop flags, `sink`,
  `inout` with a bound on what the callee may do, borrows and views,
  reallocation, element drop, reassignment and release, and calls checked
  against function summaries; a `String` is a `Vec` of bytes. Structs,
  closures, enums and the rest of the language are A2.
- **A2** *(proven)* — the theorem for the single-threaded language as the
  calculus models it, including panics, and leak freedom: when a program
  ends, normally or by panic, nothing it allocated is still live, and no
  counted block is left (AGORA-1071: an `Arc`, a lock, an atomic, a channel
  or a library handle's block takes a key in the model, not an address, so
  "no address is allocated" alone says nothing of an atomic, an `Arc` of a
  number or an empty channel; `A2.no_leak_end` and `A2.no_leak_panic` state
  both, `(∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none`, and `A3.NoLeak`
  that every block left is one a module global reaches). Leak freedom
  also holds at every point of a run, not only at its end
  (`A2.no_leak_at`, and for threads `A3.reach_owned`): every live address
  is owned by a binding whose scope the program is still inside, or by a
  live block's payload. That is the statement for a recovered panic, after
  which the program runs on, and for a threaded run in which some thread
  ended in a panic, of which `A3.NoLeak` says nothing. In Lean:
  `A2.soundness`, `A2.memory_safe` and `A2.no_leak_end`, on the standard
  axioms only. The calculus adds to A1 structs and enums with field-precise
  paths, closures and trait objects as packages with captures by handle
  and by name, `inout` of every owning type and a field replaced in place,
  panics with unwinding and `recover`, and the drop journal.
  A capture by name holds no views. nurlc refuses a closure that gives a
  capture, or its own `inout` parameter, a view (Agora #312, #331), except
  by two routes: the view bound to a local of the closure's body first, and
  a push into a plain Vec parameter of the closure. Programs that take one
  are outside the claim until Agora #332 lands.
  `Rc` cycles are the standard library's (B: the collector's criterion
  `B/Cycle.lean`, its release with the garbage's destructors running
  `B/CycleRelease.lean`, AGORA-1064, and, on an abstract machine of the
  mutator and the root buffer, that with no release in progress every
  garbage block is reached from a filed root, so a collection of the whole
  buffer, as at context end, leaves none, `B/CycleRoots.lean`, with `Rc` and `Weak` over buffered blocks
  `B/StdRcBuf.lean`, AGORA-1080; that the runtime's C takes the model's
  steps is phase D's); see `README.md` for the
  refinements of the calculus still planned.
  Elements change through their owner, an `inout` binding, or any borrow
  of them (Agora #295). A push, a truncation or an element set through a
  borrow — an element of a Vec of Vecs, a field viewer, a join of
  borrows, a call's lent result — is typed as the strongest change on
  every owner the borrow's path may reach (`StmtT.editB`): every borrow
  of those owners' elements ends, and on a push only copies of a
  same-typed owner's whole handle survive. Two of nurlc's forms read as
  forms the calculus has (`RULES.md`, phase C): a function that changes a
  Vec or String it takes as a plain parameter reads as an `inout`
  parameter, and a change through a copy of one owner's whole handle
  (`( id vs )`, a cursor) as that owner's own change. A pop and a
  remove through a borrow (AGORA-888) read as those steps:
  `( vec_pop b )` whose element is dropped is the truncation to the last
  index (`Expr.dec`), whatever the element type the truncation allows; a
  pop of a number is that element read (`vec_at`, a number is a copy)
  and the truncation; a remove of a number is each later element set one
  place down, then the truncation. On an empty Vec the truncation leaves
  it as it is, where nurlc's `vec_pop` answers `none`
  (`A2/PopWitness.lean`: typed and run safe and leak-free; its remove is
  the three-element case unrolled). A remove of a number at a general
  index is that loop (`while`, each round `t := b[j+1]`, `b[j] := t`,
  `j := j + 1`, then the truncation): `A2/RemoveLoopWitness.lean` types
  it through a `vec_at` borrow, for every index `i`, and runs it safe and
  leak-free (AGORA-889). Both are witness programs, not a rule: the
  loop's body is shown to keep its context where nothing but the borrow
  depends on the owner (`LoopCtx`). Out of range the witness leaves the
  Vec as it is, where nurlc's `vec_remove` panics.
  A pop or a remove through a borrow whose element is kept, whatever it
  owns, is a rule of the calculus (AGORA-889): `Stmt.takeB x i y s`,
  `: y ( vec_remove x i )` through the borrow `x` (a pop is its last
  index). `Step.takeB` moves element `i` out of the node `x` names, in
  place in its owner's tree (`NodeOf`, `Repl`: `editSet`'s reverse), to
  the new owner `y`, and the body runs in `y`'s scope; out of range it
  panics, as `vec_remove` does. `StmtT.takeB` types it as `editB`'s
  truncation on every owner `x`'s path may reach (`ThruOK`, `killThru`),
  for an element type that holds no views and no destructor value, and
  binds `y` as the owner of what moved out (`compE`: it captures nothing
  by name). The soundness and leak theorems cover it
  (`takeB_pres`, `HeapOK.editTake`, `MInv.editB_take`, `A2/TakeB.lean`).
  `A2/TakeBWitness.lean` is a witness program: two Strings moved out
  through `vec_at vv 0`, one popped and one removed, kept and read,
  typed and run safe and leak-free.
  The same move-out of an element whose type holds views (a `[s`, a
  struct with a view field, a closure that holds views: AGORA-898) is
  `StmtT.takeBV` (AGORA-897), on
  the same step. It is typed as `editBV`'s truncation (`ThruV` with
  nothing stored, `killThruV`: the views among the owners' elements end
  too), and binds `y` holding what `x` holds. The element's views stay
  valid through that, since no tree views itself (`takeB_viewsOK`,
  `takeBV_out`, `takeBV_pres`, `MInv.editBV_take`).
  `A2/TakeBVWitness.lean` is a witness program: two views of a String's
  buffer moved out through `vec_at vv 0`, one popped and one removed,
  kept and read, typed and run safe and leak-free, and a closure whose
  environment is such a view, moved out the same way (`main2_*`): what it
  captures, the new binding holds as the borrow did (`HrefAt`'s
  `NamesIn`; a move-out keeps only old elements, `node_names_sub`).
  An element that holds a destructor value moves out the same way
  (AGORA-900), when its new binding hands it to its `letd` first thing
  and is assigned nothing, as a call's owned result does (A2-drop.3a; the
  typing's guarantee `A2.Dtor.takeB_typed`). `A2/TakeBDWitness.lean` pops a
  destructor value through `vec_at vv 0` of a `letd` Vec of Vecs of them
  into its `letd`, typed and run safe and leak-free.
  A store through a borrow (a push or an element set) of an element whose
  type holds both views and a closure is `StmtT.editBV` (AGORA-901), when
  what the stored value captures by name the borrow, and every owner of a
  view-holding type it may land in, holds already. Its proof rests on
  `MInv.pkgFree`: no closure's environment holds what a clean borrow
  reaches, so the node the store rewrites lies in no package.
  `A2/EditBVFnWitness.lean` pushes a view beside a closure whose
  environment is that view through `vec_at vv 0`, typed and run safe and
  leak-free. nurlc stores such closures, capturing by value
  (`compiler/tests/closure_beside_view_stored_through_borrow.nu`). The rule
  admits more than nurlc does, which is sound: it also admits a by-name
  capture that the owners already hold, while nurlc's escape rule refuses
  every by-name capture of a stack binding before it can reach a Vec
  (`compiler/tests/diag_closure_by_name_stored_through_borrow.nu`).
  A closure whose code changes elements through a borrow (Agora #295) is
  in the claim too (AGORA-395), under three conditions:
  - its interface is such code too, so a call through the package passes
    no argument holding views (`CallT`);
  - its environment holds no views;
  - it takes its environment lent (`Implements`).

  `Stmt.callc` names the interface it calls, so `ThruFn` propagates
  through a call through a package as it does through a direct call, and
  the callers of a function that makes such a call pass no views either
  (`Rename`). Every borrow the code changes through is rooted in its own
  frame or in what the call passed. What it captures by name holds
  nothing (`CapsOK`), and the environment holds what the receiver holds
  (`open_pkg_callR`). `A2/ThruClosureWitness.lean` types such a closure,
  which pushes through `vec_at` of its own local and is called through its
  package. nurlc accepts it (a closure over an `i` argument).
  A destructor whose code does so is in the claim when the type it takes
  holds no views (`DtorOK`: `ThruFn P f → t.holdsView = false`, the call
  the frame's end makes passing none, as `CallT` asks). A `letd` of such a
  type is unarmed (`dbind = false`: `Entry.arm` arms only a type that
  holds views, `CtxWF.view`), and an unarmed entry is revived at its
  frame's end holding nothing (`Entry.revive`), whatever its `letd`
  recorded (`HeldUp`). `A2/ThruDtorWitness.lean` types a
  struct of two integers whose `% Drop` pushes through `vec_at` of its own
  local, run by its `letd`'s frame end, safe and leak-free. nurlc accepts
  it. So is drop glue that does so, directly or through the struct's own
  `% Drop` it runs, when the type it takes apart holds no views
  (`GlueOK`, `ImplGlueOK`, `EnumGlueOK`, `ClosureGlueOK`: the same
  premise; `glueCall_typed`). `A2/ThruGlueWitness.lean` types a struct
  holding a destructor field and a number whose own `% Drop` pushes
  through `vec_at` of its own local, run by its glue, safe and
  leak-free. nurlc accepts it.
  That nurlc's
  `vec_pop` / `vec_remove` lower to these steps is phase C. Outside the
  claim still:
  - what nurlc keeps beside such a change that the calculus ends: two
    parts of one value, copies of the changing borrow, a whole copy beside
    a field viewer (Agora #118, github#1426);
  - a callee that changes a plain parameter's elements when its caller
    hands it an element, a field viewer or a call's result rather than an
    owner;
  - a destructor that changes elements through a borrow that is not
    fresh (one that may reach memory an argument views),
    directly or through a callee, or drop glue that does so, of a type that holds
    views, and a call into a function that does so which passes an
    argument holding views (`ThruFn`) of anything but a region of the
    caller's own signature (AGORA-937: a view-holding `sink` or `inout`
    parameter may be handed to such a function, `A2/RegionThruWitness.lean`)
    or of real memory the call changes only inside its elements (AGORA-937
    B4, route U: `CallThruOK`, `A2/HeldViewThruWitness.lean`'s `call_ok`);
  - a closure whose code does so, through a borrow that is not fresh,
    when the call through its package passes an argument holding views, or
    its environment holds views, or it takes the environment handed over
    (`StmtT.callcE`). A closure's code is `ThruFn` by the same
    `Stmt.hasThru` as a function's, so code whose changes are all through
    fresh borrows is in by the arguments below, whatever the call passes.
    `A2/FreshClosureWitness.lean` types a closure whose environment is a
    slice and whose code pushes through `vec_at` of its own local, called
    through its package, safe and leak-free. `A2/ClosureParamViewWitness.lean`
    types AGORA-909's own program (github#2041), whose code stores the view
    the call passed (its environment, a slice of the caller's `Vec`) through
    `vec_at` of its own `Vec (Vec [i)`: an `edit false` through a fresh borrow
    that is not held-fresh (Agora #3932), so the code is not through-changing
    (`code_not_thru`), and `Implements` and `CallT` ask nothing of the
    environment or the argument; safe and leak-free (`main_safe`,
    `main_no_leak`). nurlc accepts both, and they run clean.
    `A2/InoutViewArgWitness.lean` types the issue's direct-call form: a
    function that pushes through `vec_at` of its `inout` parameter, called
    with a view of another value that is read after the call. The borrow is
    rooted at the `inout` parameter, a binding of the frame's own, so it is
    fresh and the push an `edit false`. The function is not through-changing
    (`g_not_thru`), and the call asks nothing of the view. What keeps the
    view from reaching the changed argument is `CallT`'s exclusivity of a
    moved or changed argument (no other argument reaches it in memory), not
    `callR`. Every reachable state is safe (`main_safe`), and a run that
    ends normally leaks nothing (`main_no_leak`); `main` fills `vv` and
    `src` before they are read, so every read is in bounds. No trace of a
    normal run is proven. nurlc accepts
    it (`inout_push_through_its_element_called_with_a_view_read_after`) and
    it runs clean. With `s` a view of `vv`'s element instead (AGORA-923,
    github#2072, fixed in nurlc by github#2076), no typing of the call exists (`call_refused`).
    A callee that changes a `Vec` it reaches through a slice its parameter
    holds, `( vec_reserve ( slice_at ( vec_at vv 0 ) 0 ) … )` with `vv : Vec
    (Slice (Vec i))`, changes through a borrow that is not fresh (an
    element of a slice never is), landing in memory `vv`'s slices view: a
    call of it that also passes a view inside that memory, or while one is
    live, has no typing
    (`A2/HeldViewThruWitness.lean`: `call_refused`, `call_alone_refused`;
    AGORA-933, which nurlc accepted and fixes in github#2100). With that
    view ended first, `( f1 vv )` types by route U (`call_ok`, AGORA-937 B4).
    A copy of a slice of views (a literal's owned `[s` field given a slice
    parameter, a `mem_dup` of one) is typed as A2 types a copy: a call whose
    summary hands back an owner and lends nothing (`CallT`, `callRes`). Its
    entry holds every kind of dependency on what its argument held, and
    nothing rooted at the argument itself (`copy_typed`, `copy_holds_a`,
    `copy_free_of_temp`). So releasing the temporary it was copied from
    leaves it live, while a value depending on the temporary itself is ended
    by that release, and replacing what the views point into ends the copy,
    after which no read of it types (`A2/SliceCopyViewWitness.lean`:
    `copy_survives_temp_release`, `dep_on_temp_dies`,
    `copy_dead_after_replace`, `read_copy_refused`; AGORA-935, where nurlc
    answered the copy as a view of the argument and kept the temporary, a
    leak). The literal the copy is the field of, `@ SBag { t 2 }`, is A2's
    `pair`: it holds what the copy holds and nothing of the temporary
    (`lit_held`, `lit_free_of_temp`). A2's typing and nurlc's answer since
    AGORA-935 agree.
    `A2/FreshProjWitness.lean` types the same call through a field:
    `add inout Bag b` pushes through `. b items`, called with a view of
    another value that is read after the call. A field or payload read
    (`RhsT.fst`, `snd`, `getl`, `getr`) may be fresh, as an element borrow
    may, and held-fresh, as a view may, when its source is a binding of the
    frame's own (an owner or an `inout` parameter) or a fresh, held-fresh
    borrow, of a type that holds no views, holding nothing, and the field
    is not a slice: a field that is not an integer is then lent with the
    source's own path (`[⟨b, .inner⟩]` for a frame binding; an integer
    field is copied, `intE`, and holds nothing), and a call lifts such a
    source to one that still holds nothing. For a held-fresh borrow that
    rests on the lift adding no name to a type that holds no closure:
    `heldA` of a held-fresh borrow of a closure-free type that is not an
    integer is `[]` (`heldA_P`, whose premise `HeldP` asks a held-fresh
    borrow of a type other than `int`), for every such borrow, not only a
    projection; the `Bag` read meets it (`RSetup.heldA`; a value of such a type holds no name,
    `WFv.names_nil_fn`, and a type that holds no views holds no closure,
    `hasFn_holdsView`). So the renamed read is exact
    (`RSetup.projE_fresh_lift`). So the push is an `edit false`, `add` is
    not through-changing (`g_not_thru`), and the call is typed. Every
    reachable state is safe (`main_safe`), and a run that ends normally
    leaks nothing (`main_no_leak`); `main` fills `src` before it views it,
    so the read after the call is in bounds. No trace of a normal run is
    proven. A nested projection is fresh
    exactly where every step is (`proj_of_proj_fresh`):
    `A2/FreshNestWitness.lean` types `( vec_push . . o bag items x )` in
    the same call shape, safe and leak-free. nurlc accepts both
    (`inout_push_through_its_field_called_with_a_view_read_after`,
    `inout_push_through_a_field_of_its_field_called_with_a_view_read_after`)
    and they run clean. A read of a borrowed parameter, of a borrow that is
    not fresh and held-fresh, or of a type that holds views is never fresh
    (`proj_fresh_src`, `fst_rootb_not_fresh`, `proj_stale_not_fresh`,
    `nested_view_not_fresh`), and a change through it stays `edit true`. A
    fresh payload borrow ends when its enum is given a new value, by a kill
    that does not read the bit (`payload_fresh_killed`,
    `hits_fresh_irrel`). With the bit off each read is `projE` as before
    (`RhsT.fst_unfresh` and the others).
    `A2/FreshSatWitness.lean` types the same call through a slice:
    `g` views its `inout` `vv` (a fresh view) and pushes through
    `( slice_at sl 0 )`. An element read through a slice (`RhsT.sat`) may
    be fresh as one read through a `Vec` (`RhsT.at`) may, from the same
    sources (`FreshSrc`: a binding of the frame's own, or a fresh borrow),
    and not a slice element: its path is the view's, `[⟨vv, .inner⟩]`. So
    the push is an `edit false`, `g` is not through-changing, and the call
    is typed. Every reachable state is safe (`main_safe`), and a run that
    ends normally leaks nothing (`main_no_leak`); `main` fills `vv` and
    `src` first, as the nurlc test does, so every read is in bounds. No
    trace of a normal run is proven. nurlc accepts it
    (`inout_push_through_an_element_of_its_view_called_with_a_view_read_after`)
    and it runs clean. Through a borrowed slice parameter, a view that is
    not fresh (a view of a borrowed parameter among them), or for an
    element that is itself a slice, the read is never fresh
    (`sat_rootb_not_fresh`, `sat_stale_not_fresh`,
    `sat_of_view_of_rootb_not_fresh`, `sat_slice_elem_not_fresh`).

  Agora #909 takes in what changes elements that hold no views only
  through a fresh borrow.
  An entry carries a `fresh` bit (`Entry.fresh`): the borrow reaches only
  blocks of the frame's own bindings (an owner's, or an `inout`
  parameter's), never memory an argument views. `RhsT.borrow` and `RhsT.at` may set it when they
  borrow from a frame's own binding (an owner or an `inout` parameter) or
  from a fresh borrow (`FreshSrc`), never from a borrowed parameter or a
  borrow that is not fresh: a callee cannot see what those view
  (`at_rootb_not_fresh`, `at_bor_not_fresh`). `FreshOK` says each live
  fresh borrow's path is structural and rooted at the frame's own
  bindings; it is part of the runtime invariant (`MInv.fresh`), every rule
  keeps it (`StmtT.freshOK`), and a call's lift adds nothing the
  arguments hold to a fresh borrow's path (`RSetup.liftE`), since what
  they hold cannot alias a block the callee owns. An edit of elements
  that hold no views, through a fresh borrow, can be typed `edit false`
  (`StmtT.editB` with `Ex.fresh`, when its other premises hold), and an
  `edit false` has no other typing (`edit_false_fresh`). Such an edit
  does not make its function `ThruFn`. It may change an `inout` parameter's block, which the
  call already treats as changed, but no memory an argument views. So a
  destructor of a type that holds views may push through `vec_at` of its
  own local, when the changed elements hold no views.
  `A2/FreshWitness.lean` types one, a struct holding a slice and a number,
  run by its armed `letd`'s frame end, safe and leak-free (`main_safe`,
  `main_no_leak`). nurlc accepts it, and it runs clean. The modelling
  claim (phase C): the walk emits `edit false` for an edit of elements
  that hold no views through a borrow of the frame's own memory, and
  `edit true` for every other.

  Agora #916 takes in a change of elements that hold views too, through
  a fresh borrow, when what it stores is the frame's own in path and in
  what it holds. A view (`RhsT.view`) may be fresh when it views an owner
  or an `inout` parameter: its path, of kind `.view`, reaches only that
  binding's buffer (`derive_freshE` over `.self`, `.inner` and `.view`).
  A view of a borrowed parameter or of a borrow never is
  (`view_rootb_not_fresh`, `view_bor_not_fresh`). It may be held-fresh
  (`Entry.heldFresh`) when its source is an owner or an `inout`
  parameter of a type that holds no views, or a held-fresh borrow
  (`HeldSrc`), never a borrowed parameter (`view_rootb_not_heldFresh`).
  The bit is a typing artefact the rename consumes: neither the semantics
  nor the runtime invariant reads it. A call lifts a held-fresh borrow's
  `held` with only the names its arguments hold (`RSetup.heldA`), and the
  rename's weakening obligations carry the bit (`heldA_mono`,
  `heldSrc_lift`, `heldSrc_held_lift`); a kill reads neither bit
  (`hits_fresh_irrel`). `StmtT.editBV` then types the store `edit false`
  (`hbf`, `hbs`), and the rename needs `S.R = []` only for `edit true`
  (`pushArg_ren_held`). `A2/StoreViewWitness.lean` types a destructor of
  a type that holds views that pushes `( slice_from_vec w )` of its own
  local into `( vec_at loc 0 )` of its own `Vec (Vec [i)`: not
  through-changing, run by an armed `letd` that hands it a value holding
  views, safe and leak-free (`main_safe`, `main_no_leak`). nurlc accepts
  it, and it runs clean.

  Agora #3932 takes in Agora #909's own example: a
  store of a view of a borrowed parameter through a fresh borrow that is
  not held-fresh. What such a view holds is its caller's memory, so it is
  never held-fresh, but the borrow it is stored through is not either: a
  call lifts that borrow, and every owner of a type that holds views (the
  only holders a store through it reaches, `heldA_own`), with all the
  arguments hold (`RSetup.heldA`). Where the call places it, the store's
  dependencies are what they were, renamed, and what the arguments hold
  (`pushArg_ren_sub`; a borrowed parameter's path is the caller's
  argument, renamed, `derive_lift_rootb`, and what it holds is the
  argument's, inside `S.A`). So `StmtT.editBV`'s `hbs` asks for the frame's
  own value only of a held-fresh borrow (`Ex.heldFresh = false ∨ …`), and
  the rename needs the precise bound (`pushArg_ren_held`) only there. No
  `edit false` storing a value that is not the frame's own in path and in
  what it holds (`¬ (FreshSrc ∧ HeldSrc)`) leaves its borrow held-fresh
  (`edit_false_unown_unheld`; its `¬ FreshSrc` half
  `edit_false_unfresh_unheld`, with `param_store_unheld` and
  `stale_store_unheld`): a weakening may clear the bit first, never set
  it. `A2/ParamViewWitness.lean` types #909's own destructor, which pushes
  `. d s` of its parameter into `( vec_at loc 0 )` of its own
  `Vec (Vec [i)`: `edit false`, not through-changing, run by an armed
  `letd` that hands it a value holding views, safe and leak-free
  (`main_safe`, `main_no_leak`). nurlc accepts it, and it runs clean.

  The modelling claim of phase C does not change: the walk
  emits `edit true` for every edit of elements that hold views, which
  the calculus takes conservatively. Each new premise holds with the bit
  off (`A2/UnheldFresh.lean`: `RhsT.view_unheld`,
  `EntryWeaker.heldFresh_of_not`, `weaker_unheldC`; `StmtT.unheld` on
  the result side).
  Ten compiler tests pin nurlc's side in both directions. It accepts a
  push through an element of a local the destructor or closure made
  (`drop_of_a_view_type_pushes_through_its_own_element`,
  `closure_over_a_slice_pushes_through_its_own_element`), and a store of
  a view of its own local through one
  (`drop_of_a_view_type_stores_a_view_of_its_own_local_through_its_own_element`);
  it refuses a read of that store after the view's source ended
  (`diag_view_stored_through_an_element_borrow_read_after_its_source_ended`).
  It accepts #909's own destructor, storing a view of its parameter
  (`drop_of_a_view_type_stores_a_view_of_its_parameter_through_its_own_element`),
  and a function that stores its borrowed parameter through an element of
  its own local and returns that local, read while the caller's source
  lives (`parameter_view_stored_through_an_element_borrow_read_while_the_callers_source_lives`);
  it refuses the same read after that source ended
  (`diag_parameter_view_stored_through_an_element_borrow_read_after_the_callers_source_ended`).
  It accepts AGORA-909's closure handed a view argument that stores it
  through an element of its own local
  (`closure_stores_its_view_argument_through_its_own_element`).
  It ends a view
  of an element pushed through a parameter or a by-name capture
  (`borrow_push_through_a_parameters_element_ends_the_callers_view`,
  `borrow_closure_push_through_a_captures_element_ends_a_view`), which is
  what `edit true` does there.

  Each new premise holds with the bit off (`A2/Unfresh.lean`):
  - `RhsT.borrow_unfresh` and `RhsT.at_unfresh`: the rules with the bit
    off ask nothing of the source;
  - `EntryWeaker.fresh_of_not`: the weakening premise holds when the
    weaker entry is not fresh;
  - `freshOK_of_noFresh`, for `panic`, `exit`, `loop` and a scope's end: a
    context with no fresh borrow is `FreshOK`;
  - an `edit true` asks nothing of the bit.

  Clearing every fresh bit (`unfreshC`) is a weakening (`weaker_unfreshC`)
  that keeps every binding, mode, type and fixed entry
  (`unfreshC_panic`). `StmtT.unfresh` is the result side: a typing still
  holds with its result's fresh bits cleared. The claim that every program
  typed before design (e) is typed now rests on these lemmas: an old
  derivation is a new one with every bit off. It is not a proven
  translation, because the old relation is no longer in the tree.

  AGORA-937 gives a parameter a region. In a function's own typing
  (`sigCtx`), a `sink` or `inout` parameter `p` of a type that holds views
  holds views of `π p` (`regioned`, `regionP`, `regionE`): what its
  caller's views point into, which the callee sees as a binding with no
  memory. The function's result, and an `inout` parameter at its end, may
  hold views of a parameter's region (`FnOK`'s end checks,
  `isRegionIdx`). The call substitutes for `π p` what argument `p` holds
  views of, which the caller's result and `inout` argument hold already
  (`heldOfArgs`, `CallH.σ_held`). A call into through-changing code
  (`ThruFn`) may pass arguments that hold views of regions and of nothing
  else (`CallT`), or, by route U (AGORA-937 B4), views of real memory it
  changes only inside its elements (`CallThruOK`). None of this is a new nurlc rule. It is A2's reading of
  answers nurlc already makes (phase C):
  - The region is nurlc's pseudo source of a view-holding parameter.
    `__own_sink_str_params` marks the parameter `%name`, and the walk
    seeds it (`bck_analyze`, `__bck_seed_held`): the parameter's `vds_`
    starts with `%name`, whose `ph_` is the parameter's index `k`, and it
    stands for what argument `k`'s views point into. nurlc seeds a
    borrowed parameter too. A2 gives a region only to a `sink` or `inout`
    parameter, and types a borrowed one through `rholds` (`lendable`).
  - A result that holds views of a `sink` parameter's region is nurlc's
    `%k` answer in `g_fn_rviews`, with `k` that parameter. `__rv_note`
    answers `%k` for a returned value whose source is the pseudo `%p`.
    It is not a `^k` answer: for a parameter the function owns (`po_`),
    `__rv_note` records neither `k` nor `^k`. A view of that parameter's
    own storage handed back is refused (`bck_ret_view_check`, by
    `bck_local_source`), as A2 refuses it (`vw_not_ok`,
    `sink_dep_refused`). At the call, `bck_sx_ev` reads a `%k` answer
    (`__rv_ask` 3) as what the argument holds, not its storage, which is
    A2's substitution for `π p`. nurlc answers
    `A2/RegionResWitness.lean`'s `idv sink (Vec [s) vv → Vec [s`
    (`( Vec ( Slice i ) )` in NURL) with `:%0` (`NURL_SUMMARY=idv`).
    It refuses a read of the caller's result after what the argument
    viewed is given a new value, since in A2 that result holds the
    argument's views (`call_ok`, `callRes_holds`).
  - github#2113's `^k` (AGORA-935) is the same reading for a borrowed
    `[s` parameter. `__nurl_slice_copy` answers `:^0`, and `wraps [s t
    → SBag` answers `:^0 %0`. `__rv_views_arg` (`__rv_elem_owns_nothing`)
    reads `^k` of an owned slice whose elements own no storage as
    viewing nothing of the argument: the caller's result depends on
    what the elements view (`__src_as_ind`). A2 types that copy without
    a region, as a call that hands back an owner
    (`A2/SliceCopyViewWitness.lean`). With the parameter `sink`
    (`wraps sink [s t`), nurlc answers `:%0`, as for `idv`.
  - An `inout` parameter left holding views of a parameter's region
    corresponds to nurlc's `h>%k` answer in `g_fn_vkeeps`
    (`__vk_note_held`), from the same pseudo source. No A2 witness
    program has that clause, and the two sides are not compared on one.
  - `CallT`'s premise: nurlc accepts a function that hands its own
    view-holding parameter to code that changes elements through a
    borrow, and records the change on that parameter in its summary
    (`g_fn_ireallocs`, `resolve_irealloc_summaries`). `g sink ( Vec (
    Slice ( Vec i ) ) ) vv` calling AGORA-933's grower `f vv` is answered
    `ireallocs=0`. A2 types that call (`A2/RegionThruWitness.lean`:
    `call_region_ok`, `callR_region`). It still refuses handing such
    code a view of a local (`call_root_refused`). A2 types fewer of
    `g`'s callers than nurlc accepts. A caller where no binding is a
    region (every context the memory invariant is stated of,
    `MInv.noRegion`) still passes such code no views
    (`callR_nil_of_regions`). So a `main` that hands `g` a `Vec` viewing
    its own `w` is not typed. nurlc accepts it. Where the parameter is a
    plain one, so the argument is lent, nurlc ends what points into the
    elements of what the argument views (`bck_borrow_sweep0`'s `vds_`
    sweep, agora #933). Where it is `sink`, as in `g`, nurlc ends the same
    views (AGORA-949: the `sink` argument's `pendsink` row reaches that
    sweep), so a view of `w`'s element read after the call is refused.
    Either way nurlc accepts `main` only where it reads no such view
    after the call, and A2 still refuses `main`'s call; A2 types fewer
    of these callers than nurlc accepts, which is no hole.

  A borrowed result that views a region is typed too (turn-on 4, agora
  #4219): `( vec_at vv 0 )` of a `sink` `vv : Vec [s`, returned as `[s`
  (`A2/RegionResWitness.lean`, `vat_ok`). Its path is what `vv` holds, the
  region, and `FnOK`'s path check admits a region as its held check does.
  A borrow of the `sink` parameter's own buffer is still refused
  (`vw_not_ok`). nurlc refuses `vat`: to `bck_ret_view_check` it is a view
  of `vv`'s storage, released on the way out. So A2 types a function here
  that nurlc does not accept, which is no hole; nurlc accepts less.

  Not typed yet:
  - AGORA-937's stage 3: a change through the region's memory itself, a
    function changing what its parameter's views point into (AGORA-933's
    grower `f`, called with an argument that holds views:
    `A2/HeldViewThruWitness.lean`, `call_refused`).

  One more form nurlc accepts that A2 does not type directly: an owner
  given a new value while something still reads its old one, where nurlc
  hands the old value over instead of dropping it. A2's `assign` gives an
  owner only an owned value, and never one that depends on the binding
  itself (`x ∉ roots E.vdeps`).
  - The hand-over of a whole `String` or `Vec` owner to a binding that
    reads it by name (`= o other`, then `= other …`; MEMORY.md §7.6) has
    an encoding in A2's own rules (AGORA-885, `A2/HANDOVER_DESIGN.md`):
    the reader is an owner cell and a borrow, and the hand-over is a
    `take` of the old value into the cell. `A2/HandOver.lean` types the
    encoding of two programs and applies `memory_safe` and `no_leak_end`
    to them: `main`, straight-line, and `mainJ c`, where the hand-over is
    decided at run time, for every value `c` of the condition. The
    theorems are about these two programs only. There is no general
    translation of nurlc's hand-over into the encoding, and no theorem
    that one preserves typing. Such a translation, and the proof that
    nurlc's drop flags and buffer test behave as the cell does, are
    phase C / D. Until then a hand-over in another program is inside the
    claim only as far as it has the shape of these two.
  - Outside the claim still: a field's reader when the field is replaced
    (Agora #265, #354), and an owner kept where a call may give it its
    own value back (`= o ( f … o … )`, #342, #375). DynCell's encoding
    (`A2/DYN_DESIGN.md`) covers a per-call result bound to a fresh
    binding, and an owner given a lend that cannot come out of its old
    value (`rules/t375.md`). It does not cover these two. Those programs
    are outside the claim until an A2 rule (or phase C/D) covers them. A
    reader a call lent the old value to (`= o ( id other )`) is handed
    nothing by nurlc, and nurlc refuses a later read of it (AGORA-881).

  A hand-over out of an `inout` parameter is inside the claim (Agora
  #826): a function that hands its `inout` parameter of a handle type to a
  taker leaves the caller's binding the type's empty value (Agora #776),
  and the caller may read it after the call. A2 has the step: a take out of
  a place that may be replaced (`RhsT.take`, `EvalR.take`) — an owner or an
  `inout .replace` parameter, of a `Vec` whose elements hold no views (a
  String is a `Vec` of bytes) — moves the `Vec` out to an owned binding,
  kills the place as a replace does, and leaves a fresh empty `Vec` there,
  live and holding nothing. nurlc summarises the callee as replacing the
  parameter, so every borrow the caller holds of it ends at the call, as
  `callPostAux`'s kill of an `inout .replace` argument does
  (`A2/TakeWitness.lean`, `A2/TAKE_DESIGN.md`). That nurlc's lowering
  empties the slot on exactly the runs the callee takes it is phase C / D.
  A `Vec` of views handed on this way, and a library handle (a cell share,
  not a `Vec`), stay outside the claim.

  A run-once closure is inside the claim (AGORA-1054): a closure whose body
  gives its capture to a `sink` owns it in its environment and marks it
  taken there where it gives it away; a later run that uses it panics
  (agora #463). A2 has the step: the environment is an option of the
  capture, the closure's code takes it `inout .replace`, and a take out of
  an option's place (`RhsT.takeS`, `EvalR.takeS`) moves the payload out,
  leaves `none`, and panics on `none` (`C/TakeSWitness.lean`,
  `A2/TAKE_DESIGN.md`). The translation gives this form to a closure of
  one capture read once, in its body's first statement; any other run-once
  closure is translated as before and refused by the checker.
- **A3** *(proven)* — the theorem with threads: a well-typed program has no data
  race. Proven under sequential consistency, where a race is two threads'
  next steps touching one address, one of them writing, not both atomic.
  Carried to C11 / LLVM by the DRF-SC theorem (below). The statements are
  `A3.claim_full : A3.ClaimFull` and `A3.claim_made_full` (`A3/ClaimFull.lean`):
  `A3.claim` (`A3/Claim.lean`) and `A3.claim_made` (`A3/Make.lean`) — memory
  safety, race freedom and no leak — together with the adequacy of that race
  freedom for cells (`A3.CellAdequate`, A3.5 below: every check-out of a
  cell's block is a step on the cell, so every cell race is a `Race`), on the
  same premises. The addresses a step touches are `A3.Touch`, written
  beside A2's rules, and tied to them (AGORA-1071, `A3/Adequacy.lean`):
  `A3.Step.adequate` (in plain terms `A3.Step.adequate_mem`) says a step
  reads the address map only at its footprint, at fresh addresses and in
  the lock blocks' payloads (change it anywhere else and the step is still
  a step, to the same outcome and the store with the same change), and
  `A3.Step.writes` that it changes it only in its write footprint or at
  fresh addresses. The tie is for the address map, and for what a node
  holds (AGORA-1077, `A3/NodeWrite.lean`): `A3.Step.node_writes` says a
  step that leaves a node whose cells (its length, its buffer's address,
  what the buffer holds) no node at its control block had before has that
  control block in its write footprint and its buffer too, or allocated
  it, or the control block is fresh. So the write flag of an entry where no
  bit of the map changes (a node rewritten in its owner's tree, `takeB`) is
  checked: marked a read, the proof fails. And what a step reads of a
  frozen payload (an `arc` block's or a string literal's) is tied to the
  step too (`A3/PayRead.lean`): `A3.Step.rep` says that if the step's
  block footprint `A3.BTouch` does not hold a block, changing that block's
  payload to one that owns the same addresses (`KeepsIds`), and every
  share's copy of it, leaves the step a step, to the same outcome. `BTouch` holds `arc_get`'s block, a `Vec` or a view's
  element read through a borrow into a payload, a global's read, the
  crossing checks' reach and a lock scope's give-back. No step writes a
  frozen payload while its block lives (`A2.Step.blk`), so those reads race
  with nothing. The theorem found five kinds of access the footprint lacked (an
  element taken through a borrow, `Stmt.takeB`; a decrement; a `Vec`'s
  buffer where a rule asks that it be live; an `Atomic` operation's
  operands; what an assignment drops, read after its right-hand side), each
  now a constructor: `Race` covers strictly more steps than before, and
  race freedom is proved for all of them. A lock block's payload (a
  channel's queue, a lock's or a cell's state) is not in a footprint: it is
  read and changed under the runtime's mutex, and its addresses are freed
  only by the sweep, which is a write of the thread whose step it ends
  (`A3.CTouch.sweep`). `A3/DESIGN.md` gives the semantics and the milestones.
  In Lean:

  ```lean
  def ClaimFull : Prop :=
    ∀ (P : Prog) (spawn : Nat → Bool) (G : Globs) (s : Stmt) (Δ : Ctx) (nv : Nat),
      ProgOK P → ProgCodes P → SpawnOK P spawn → GlobsOK P G →
      StmtT P .none (fun _ => none) [] s Δ → s.src = true → s.codesOK P → (∀ v ∈ s.vars, v < nv) →
      MemorySafe P spawn (Cfg.start G s nv) ∧ RaceFree P spawn (Cfg.start G s nv) ∧
        NoLeak P spawn (Cfg.start G s nv) ∧ CellAdequate P spawn (Cfg.start G s nv)

  def CellAdequate (P : Prog) (spawn : Nat → Bool) (C0 : Cfg) : Prop :=
    ∀ C, Reach P spawn C0 C → ∀ (i : Nat) (t : Thread) (K : Stmt → Stmt) (k : Nat) (u : Ty) (x : Var) (b : Stmt),
      C.ths[i]? = some t → Redex t.s K (.scopeL k u x b) → C.Holds (.cell k) → CellOp t k
  ```
  - **Progress over the configuration's own steps** *(proven, AGORA-1071)*.
    `A3.MemorySafe` says no thread is stuck in A2's sense: it is finished,
    it waits, or A2 has a step for it. At a spawn A2's step is the ordinary
    call, which a configuration never takes (it takes `A3.TStep.spawn`, or
    `spawnFail` when the crossing check refuses the arguments), so "not
    stuck" alone said nothing of the step a configuration has there.
    `A3.CInv.spawn_progress` says a spawn redex always has its move of the
    arguments, and `A3.reach_progress` that every thread of a reachable
    configuration is finished, or waits, or its next step is a panic no
    frame of its own catches (the runtime ends the process there), or it
    takes a step of the configuration (`A3.ThreadSteps`).
  - **Outside A3** (no rule in the calculus; `nurl --certify` answers
    `unsupported` for a program that uses one, checked on a program of
    each): `Cond` and `Semaphore` (only their module globals are in A3.6),
    `ArcWeak` with `arc_downgrade` / `arc_weak_upgrade`, `PFile`, and
    fibers' `yield` / `fiber_join` (a fiber is a thread in the model;
    scheduling is not in it). nurlc's own rules for them are in
    `docs/MEMORY.md` §6.5 and are tested by the hole probes, not proven.
  - **A3.0** *(proven)* — threads that only move. A function the program
    marks is called on a new thread; its parameters are `sink` and of
    types that hold no views and no destructor value (`SpawnOK`), so what crosses is trees the
    spawner gives up. Every thread runs A2's own step on the shared
    address space. In Lean: `A3.claim : A3.Claim` — no thread of a
    reachable configuration is stuck, no two threads race, and when every
    thread has finished nothing is allocated but what the module globals
    reach (A3.6; nothing at all for a program without globals,
    `NoLeak.empty`) — on the standard axioms only. The proof gives each thread its own part of the address space,
    on which A2's invariant holds: a step on the shared space is a step on
    the part and leaves the other parts as they were, and a spawn cuts the
    spawner's part in two.
  - **A3.1** *(proven)* — `Arc`: a frozen payload shared by threads.
    - **The calculus.** `arc_new` moves a value into a shared block,
      `arc_clone` makes a new share, and `arc_get` lends the payload as a
      borrow that depends on its share (`Kind.share`) and ends with it.
      The payload may allocate (`Arc ( Vec … )`). It holds no view and no
      closure.
    - **What a block owns.** A block owns its payload tree (`BlkOwn`),
      and no step writes a payload while its block lives (`BlkLe`). A
      change through a borrow never reaches one (`ThruOK.noShare`).
    - **Freeing.** A block lives while some thread's slot, or a live
      payload, holds a share of it or a handle into it. A sweep at the end
      of every step frees the rest, over all threads (Agora #610 / #755:
      but an orphan whose payload awaits its destructor, which it marks
      for the stepping thread to reap, *Destructors* below).
    - **Threads.** The address space is each thread's part plus a
      shared, read-only payload part. Two threads meet on a payload only
      by reading it. The sweep's frees are writes to a block no thread
      reaches; a reaped payload moves to the reaping thread's part.
    - **Slices of shares.** A slice's elements may hold shares (`Ty.ok (slice t)` asks no view): a slice holds a view, so it never crosses a thread (`slice_not_send`).
    - **In Lean.** `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`
      and `A3.claim` hold with all of this, on the standard axioms only.
    - **The count** (AGORA-1077, AGORA-1158). The sweep roots at owned
      slots, the views borrowed slots hold and the module globals, and it
      follows shares only. So a block is in the swept store exactly when
      the store's count of its shares is above zero, or it is `dead` or a
      literal's `static` text (`A2.MInv.sweep_count_iff`,
      `A2.MInv.sweepD_count_iff`). In every configuration a run reaches,
      a block is in the store exactly when a share in a thread's owned
      slot, a global or a payload holds it, or it is `static`
      (`A3.reach_count_iff`). The sweep still keeps every block
      a live binding names (`A2.MInv.sweep`): a live borrow of a payload
      lands in a block its owner's shares reach (`A2.MInv.rootSK`).
    - **Not proven here (phase D):** that the runtime's reference count
      is the model's count of shares. B's `Arc` and `rcbox` counters are
      that count wherever their handles are the store's counted shares
      (`B.arcInv_count`, `B.rcInv_count`, `B.last_release_iff`,
      `B.sweepD_arc_counter`). What stays is that the runtime's handles
      are those shares. An `Arc` of a value that holds views is not
      typed. An `Arc`
      of a closure is A3.5b's (a `sync` one, below), and the typing refuses
      an `Arc` of a library handle (`RhsT.arcNew` asks `t.hasCell = false`:
      a cell share is not Sync, A3.5).
  - **A3.2** *(proven)* — `Locked`: a value one thread at a
    time changes. (Mutual exclusion as a theorem, `A3.reach_lock_excl`,
    Agora #808, for every payload type: at most one check-out frame of a
    lock block is out at a time. Agora #810: a lock block whose payload is
    out is either *checked out* by a `withLock` or *taken* by
    `locked_take` (`Mem.taken`, the runtime's lock word `HELD` or
    `TAKEN`), and `locked_restore` fills only a taken block; on a
    checked-out one it panics, as nurlc's does — "the value was not
    taken".)
    - **The calculus.** A lock is a second kind of block. `locked_new`
      moves a value into a lock block, and `Locked_share` makes a new
      share. `locked_update l f` (and `locked_with`) checks the payload
      out to a binding of the body, owned, and gives it back at the
      body's end (`withLock`, `scopeL`). A thread whose lock is checked
      out waits (`Blocked`), which is not stuck. Deadlock freedom is not
      claimed.
    - **Faithful to the in-place runtime.** The runtime's lock is a
      check-out too (`stdlib/runtime_locked.c`): a lock word that is free,
      held in place by one holder, or taken out, and no OS mutex is held
      while `f` runs. It runs `f` on the value where it lies, where the
      model moves it out and back. The
      two agree because the typing keeps the lock alive through the body
      (the body does not name the share, which is an owner or a
      parameter of the function the body is in) and has the binding hold
      a value again at the end.
    - **Panics.** A panic through a lock scope gives the value back
      (`Step.scopeLP`), as `RwLocked`'s guard drop does on the drop
      journal. So does the runtime since AGORA-1085: the lock a `locked_*`
      operation or `mutex_with` holds is a journaled record whose drop lets
      it go on the unwind, the value left as the code that panicked left
      it. Where the payload can hold a handle whose copies are one state, a
      panic before the operation's crossing check keeps the lock held, so
      those runs are among the model's: other threads wait. A thread that would wait may
      also panic (`Step.waitPanic`), which covers a runtime that detects
      a self-deadlock and panics: `RwLocked` does, and so do `Locked` (a
      holder asking for the lock it holds in place) and `Mutex` (an
      error-checking one: a relock, or an unlock by a thread that does not
      hold it), since Agora #455.
    - **Threads.** A checked-out payload is in its holder's part, and a
      payload in its block is read by no one. Taking and giving back a
      lock touch only the lock word, which the runtime changes with one
      atomic compare-and-swap (trusted base, beside DRF-SC).
    - **In Lean.** `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`
      and `A3.claim` hold with all of this, on the standard axioms only.
    - **Second cut: shares in payloads, `locked_take` / `locked_restore`.**
      A lock's payload and a channel's element may hold `Arc`, lock,
      `RwLocked`, `Atomic` and channel shares (`Ty.ok (lk t)` asks no view
      and no library handle), so a `Locked ( Arc T )`, a
      `Channel ( Arc T )` and a channel of `Atomic`s are typed, and a
      `sync` closure fits in a lock or a channel. The sweep reaches
      through a lock's payload (`Blk.keeps`). `locked_take` moves the
      payload out to the caller and `locked_restore` moves a value back
      (`Rhs.lockTake`, `Rhs.lockRestore`; restoring into a block whose
      value is in, or is checked out by a `withLock`, panics, as the
      runtime does: Agora #810, `A3.lockRestore_present`,
      `A3.lockRestore_checked_out`). The take leaves the block empty and
      marks it taken (`Mem.taken`), so a restore drops nothing (h267). The runtime's `mem_take` moves the
      value out too, so the model's move is exact.
    - **Cycles.** The sweep frees a cycle of shares, where the runtime's
      counts never reach zero. A cycle through a block's payload can form
      only through a closure's environment (a closure kept in an `Arc` or
      a lock that captures a share of it): types are finite otherwise.
      nurlc refuses such stores (docs/MEMORY.md §7.7) and the model does
      not, so `no_leak` agrees with the runtime for the programs nurlc
      accepts: a phase C obligation, stated. Outside cycles the sweep and
      the counts agree exactly: a block stays exactly while a counted
      share holds it (`A2.MInv.sweepD_count_iff`, `A3.reach_count_iff`).
    - **The rest of the operations, as derived forms.** Each is a
      statement of A2's rules, typed whole by a lemma of its own, so the
      theorems cover it with no new case:
      - `locked_get` is a lock scope that copies the value out with
        `mem_dup` (`StmtT.lockedGet`; a library handle is refused, as the
        runtime's `locked_get` panics on one).
      - `locked_set` checks the new value before the lock is touched
        (`StmtT.lockedSet`, `lockedSet_check`), as `mem_send_check` runs
        before `mutex_lock`.
      - `locked_apply`'s and `wguard_apply`'s result holds no lend of the
        payload (`ApplyFn`, `StmtT.lockedApply`, `StmtT.wguardApply`).
      - `locked_await` is rounds of check-outs until one hands back a
        result (`StmtT.lockedAwait`; a waiting round is `Blocked`, and the
        rounds with nothing changed are the runtime's spurious wake-ups).
      - `Mutex` is a lock of an integer taken and restored
        (`StmtT.mutexLock` / `mutexUnlock` / `mutexWith`). It guards no
        memory (`mutex_owns_nothing`), so memory safety never rests on
        one: a race on the data beside it is refused by the data's own
        type (h319).
      - A lock reached through an element or a field is handed over
        first (`StmtT.withLockElem`, `StmtT.withLockField`), and one the
        function does not own is passed in as `locked_update` takes it
        (`LockFn`).
    - **Not typed yet:** that `locked_set`'s
      give-back check never fails in a reachable configuration (argued
      from `CellInv.one`); the closure the operations run called through
      a package (here a statement in place or a function of the
      program).
    - **Not proven here (phase D):** that the runtime's lock word is the
      model's block state. (Relocking a lock its holder has, a nested
      update, was undefined while the runtime held a default pthread mutex
      across `f`; another fiber on that thread stopped its worker. Since
      Agora #455 the first panics, as `Step.waitPanic` allows, and the
      second parks.)
  - **A3.4, `Atomic` and channels** *(proven)* — an integer every thread
    reads and changes, and a queue values move through.
    - **The calculus.** An `Atomic` is a lock block of an integer that is
      never checked out: `atomic_new`, `Atomic_share` and its drop are
      A3.2's `locked_new`, `Locked_share` and a share's drop.
      `atomic_load`, `store`, `add`, `sub`, `swap`, `max` and `cas` are one
      step each on the block's word (`Rhs.atomic`), with the answers
      `stdlib/std/atomic.nu` gives.
    - **Threads.** The word is no address of the calculus, as a lock's
      word and an `Arc`'s count are not, so it races with nothing. That
      each operation is one step is the runtime's: every `nurl_atomic_i64_*`
      is one `__ATOMIC_SEQ_CST` operation, and DRF-SC (trusted base,
      below) makes such a program behave as its interleavings.
    - **In Lean.** `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`
      and `A3.claim` hold with it, on the standard axioms only. The
      model's integers are naturals, so `atomic_sub` saturates where the
      runtime's wraps; no memory fact reads the number.
    - **Channels.** A channel is a lock block whose payload is its queue
      and its closed flag, as the runtime's `ChImpl` holds a `Vec` and a
      flag behind its mutex. `chan_new` and `Channel_share` are a lock's.
      `chan_send` moves the value to the back of the queue, out of the
      sender's part, or drops it when the channel is closed (answer 0):
      since Agora #755 it moves it into a fresh lock block of the element
      type that no share names (`EvalR.chanSendClosed`;
      `A3.ChanDtorWitness.closed_send_parks` proves the value lands
      there). The marking sweep that ends the step is then to free it (a
      value that owns no destructor value) or mark it `dead` for the
      sending thread to reap (a destructor value: its destructor runs on
      the sender, as nurlc's `chan_send` drops its unqueued
      inferred-`sink` parameter before it returns). Since Agora #805 that
      is proved for a destructor element: every share in a configuration
      a typed start reaches names a key below `nid` (`A3.reach_keys`,
      kept by every step: `A3.Step.keys`, `A3.TStep.keys`), so nothing
      refers to the fresh block, and the step's marking sweep marks it and
      the sending thread's reaps bind the value in a fresh slot of its own,
      in that configuration step, whether a `letv` or an `assign` binds the
      answer (`A3.TStep.closed_send_reaps`, `closed_send_reaps_assign`,
      `A3.reach_closed_send_reaps`, `reach_closed_send_reaps_assign`). A typed witness closes a channel, then
      sends a destructor value (`A3.ChanDtorWitness.mainC`,
      `A3.chanClosed_claim`, `A3.chanClosed_reaps`).
      `chan_recv` moves the front out to the receiver, owned (an option:
      none when closed and empty), and waits while the queue is empty and
      open (`RBlocked`). `chan_try_recv` answers none at once, and
      `chan_close` sets the flag. Each is one step: the queue's ends are
      the runtime mutex's (trusted base). Values in a queue are the
      block's tree, in no thread's part, so they race with nothing, and
      the sweep frees what is left in a queue with its block (`no_leak`),
      or (Agora #755, a channel of destructor values) the thread that drops
      the last share reaps the block and drains the queue (*Destructors*).
    - **Not typed yet:** a channel of values that hold a view (shares,
      library handles under the crossing check, and `send` closures are
      typed since A3.2's and A3.5's second cuts); a channel of destructor
      values that hold a share, or of values holding one in a field of a
      type of no destructor of its own (a channel of destructor values, or
      of drained `Vec`s of them, is typed since Agora #755: its state is
      under its glue, see *Destructors*); `chan_len`,
      `chan_is_closed` and `select`. Deadlock freedom, and that
      a waiting `chan_recv` is woken, are not claimed.
  - **A3.3** *(proven)* — `RwLocked`: a value many threads
    read at once, through frozen read guards, and one changes.
    - **The calculus.** An `RwLocked` is A3.2's lock block. `rw_new`,
      `RwLocked_share` and the write side (`rw_write` / `wguard_update` /
      `rw_update` / `rw_set`) are `locked_new`, `Locked_share` and
      `withLock`, with A3.2's faithfulness premises. A read (`rw_read`)
      makes a view of the lock block: a block that owns nothing and holds
      a share of the lock and its payload, frozen while it lives. The
      read guard is a share of the view, and `rguard_get` lends the
      payload as A3.1's `arc_get` does: its one dependency is the guard
      (`Kind.share`), so no write goes through it (`ThruOK.noShare`,
      `canDo`, an `inout` copy included), and the guard's end ends it.
      A writer waits while a view of the block lives. The reader count
      is ghost: the views still reached.
    - **Panics.** A panic releases a write guard by giving the value back
      (`Step.scopeLP`) and a read guard by dropping it, as the runtime's
      drop journal does. Blocks may change while a panic unwinds. A
      thread that asks for a lock it holds, which the runtime answers
      with a panic, may panic in the model too (`Step.waitPanic`).
    - **Threads.** Readers read the lock block's payload at once, and
      only read it. A writer has it in its own part only while no view
      lives. The reader count and the writer bit are the runtime's
      rwlock (trusted base).
    - **In Lean.** `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`
      and `A3.claim` hold with all of this, on the standard axioms only.
    - **Second cut.** `rw_try_read` / `rw_try_write` answer none where
      they would wait (`Rhs.rwTryRead`, `Rhs.rwTryWrite`; a try-read's
      `some` is `rw_read`'s guard). A try-write is the answer followed by
      the write check-out, two steps: another thread may take the lock
      between them, which only adds runs. `wguard_get` is a borrow of the
      write scope's binding (`wguard_get_path`, `StmtT.wguardGet`), and
      `rw_get` a read scope whose body copies the value out with
      `mem_dup` (`Stmt.rwGet`, `dup_call`, `copy_outlives`).
    - `rw_get` is typed as one statement with every scope's end
      (`StmtT.rwGet`), and `wguard_apply`'s result as `locked_apply`'s.
      `mem_dup` is typed by its summary (`DupFn`); that nurlc's intrinsic
      meets it is phase D's. A read guard refuses a
      payload that holds a library handle (`RhsT.rwRead`'s `hasCell`,
      h357): readers read it at once, so it faces Sync. An `RwLocked` of
      one is still made and written.
      A read guard is `% NotSend`: the crossing check refuses a value that
      holds a guard at any depth (`NoGuard`, part of `SendCheck`), so a
      spawn, a value going into a lock and a lock scope's give-back never
      carry one to another thread, and the runtime's unlock runs on the
      locking thread (`spawn_guard`, `lockNew_guard`, `chanSend_guard`).
      That no guard leaves its thread is argued over reachable
      configurations, not a lemma.
    - **Agora #837: a read guard's own type, kept out of every shared
      payload.** The guard is of type `Ty.rguard u` (its value still a
      share of a view, `WFv.rguard`; only a guard's share names a view,
      `ArcBlk`). Until #837 it was `arc (prod (lk u) u)`, which a genuine
      `Arc` of a pair of a lock and a value of its payload's type shares
      (nurlc's `Arc<(Locked U, U)>`), so the types could not refuse the
      guard without refusing that `Arc`. `Ty.hasGuard` holds exactly where
      an `rguard` occurs (a closure's type answers its class's `views`, true
      for `any` and `lent`; only an `any` closure may hold one, since
      `Cross.Fits` asks a `lent` environment `Ty.lentEnv`, which holds
      no guard), and `Ty.ok` refuses one in a
      lock's, a cell's (so a channel's) and an `Arc`'s payload, at any
      depth, so also in a global (whose type `GlobsOK` asks `Ty.ok` of;
      `Ty.sync` alone admits `arc (prod (rguard int) int)`), and
      `Cross.Fits` in the environment of a closure of every class but `any`
      (so of a `: Send` trait object): a closure that holds one is `any`,
      which crosses nowhere (`A3.RwDtorWitness.guard_refused`). A local
      binding, a struct and a `Vec` may hold one; the genuine `Arc` of a
      pair is admitted as before (`arc_pair_ok`), and so are a lock, an
      `Arc` and a cell of a closure of the dropping class
      (`dropd_closure_ok`). `arc_clone` takes no guard (nurlc has no
      `RGuard` clone); `rguard_get` is `arc_get` through the guard
      (`Ty.Lends`). No block's type holds a guard (`MInv.blocks`), so a
      value of a type that holds none reaches no view
      (`A3.LockDtorWitness.noGuard_of_free`): a lock's payload meets the
      crossing check's guard half statically. **That is stricter than
      nurlc**, which asks `% NotSend` only where a value crosses
      (`thread_spawn`, `spawn`, `chan_send`): nurlc compiles and runs a
      guard kept on its own thread inside a `Locked`, an `Arc` or a cell
      (`locked_new [(RGuard i)] g`, `arc_new` and `arc_clone` of an
      `Arc<RGuard>`, a `% Drop` struct holding a guard put into
      `locked_new` and updated with `locked_update`), which the model
      refuses (the list of stricter rules, below). Before #837 the model
      typed those programs, but its give-back check (`NoGuard`) panicked
      where nurlc's `mem_send_check`, which counts only handle blocks, does
      not, so the model was unfaithful to them either way; refusing them is
      the sound choice, and keeps `GiveCheck` unfailable on a destructor
      payload. A guard is `% NotSend` in the types except as a spawn's
      parameter: `SpawnOK` lets a spawned function take an `rguard`, which
      only the run-time check refuses (`spawn_guard`, `TStep.spawnFail`),
      looser than nurlc there and sound. The headline statements
      (`A2.memory_safe`, `soundness`, `no_leak_end`, `no_leak_panic`,
      `A3.claim`, `claim_full`, `claim_made`, `claim_made_full`) are
      unchanged in text, but their premise class changed with `Ty.ok`,
      `Cross.Fits` and `MInv.blocks` / `BlockOK`: a guard's type no longer
      collides with an `Arc`'s (an `arc (prod (lk u) u)` is a genuine
      `Arc` of a pair, never a guard), and fewer programs are typed where a
      guard sits in a shared payload or a closure holds a guard and a
      destructor value (the stricter rules, below).
    - **Agora #804: `RwLocked D`.** A read guard of a payload that is a
      destructor value (or holds one) is typed (`RhsT.rwRead` /
      `rwTryRead` ask only `hasCell = false`;
      `A3.RwDtorWitness.rwRead_dtor_typed`), as nurlc lends the payload in
      place under the shared lock. The view owns nothing (`Blk.tree_view`)
      and its payload is its lock block's (`ViewsAt`): no sweep frees and
      no reap drops anything of a view, which is never an orphan to be nor
      marked `dead` (`A2.Dtor.blocks_dtor_free`,
      `A3.RwDtorWitness.view_no_dtor`). While a guard lives, its view keeps
      the lock block reached (`view_keeps_lock`), so the lock block is not
      an orphan to be (`view_lock_not_cand`). When the lock's last share
      goes after every guard, and every guard's view is gone with it (the
      sweep that ends a guard's drop removes an unreached view), so that no
      slot's value and no block's payload refers to the lock block, the
      sweep marks the lock block `dead` and the dropping thread's next step
      is the reap, whose frame runs the destructor
      (`A3.LockDtorWitness.last_drop_reaps`, for a lock block of `DT`).
      Agora #831: in the other order, a guard dropped after the lock's last
      share, the sweep that ends the guard's drop finds the lock block
      referred to only by that guard's view, unreached itself and no
      orphan to be: the two are cut off from the roots together
      (`A2.CutOff`), so the sweep marks the lock block `dead` and the
      thread that dropped the guard reaps it, a fresh slot of that thread
      owning the payload in a destructor frame
      (`A3.RwDtorWitness.guard_drop_reaps`, over `A3.TStep.last_drop_reaps`,
      generalised from "no block's payload refers to the lock block" to a
      cut-off set; on A2's `Steps`, `guard_drop_reaps_settle`, over the
      likewise generalised `A3.LockDtorWitness.last_dropV_reaps`; the
      frame drains the `Vec`, `reapV_drains`). The
      guard's type `rguard D` (Agora #837; before, `arc (prod (lk D) D)`)
      is admitted by `Ty.ok` when `D` is a lock's payload holding no cell
      share, and its view's type `prod (lk D) D` by `Ty.rview` and
      `Blk.DtorOK`; no `arc` block is of a destructor type of that shape
      (`A2.Dtor.arc_blocks_dtor`).
      Witness: `A3.RwDtorWitness.main` (Agora #831: an `RwLocked` of a
      `Vec` of destructor values, which owns heap, made, read through a
      guard, its only share moved to a binding whose scope ends while the
      guard is still bound, then the guard dropped: `main_typed`,
      `main_safe`, `main_no_leak`, `main_no_leak_panic`;
      `A3.rwDtor_claim`: `A3.claim` over it; `guard_drop_reaps`: the
      guard's drop reaps the `Vec` on the dropping thread).
    - **The guard's end** (AGORA-1158). A view of the guard's block
      keeps nothing; only a counted share does. So the guard's block
      leaves the store exactly when the guard, its counted share, is
      dropped (`A3.reach_count_iff`). A writer waits only while that
      block lives, as the runtime unlocks at the guard's drop. A live
      view of the payload still lands in a block that counted shares
      reach (`A2.MInv.rootSK`). What stays for phase D is that the
      runtime's unlock is that drop.
  - **A3.5** *(proven)* — a library handle whose copies are
    one state (`PNCounter`, a `TcpConn`, a `Cell`): Send, not Sync.
    - **The calculus.** A handle is a cell share (`Val.cell k`, type
      `Ty.cell t`) of an ordinary lock block. `Rhs.cellNew` makes one,
      `Rhs.cellClone` copies an owner's handle, and the library's in-place
      change is A3.2's check-out (`withCell` is `withLock`, with its
      faithfulness premises). A lent handle is no share (`lendOf`), so the
      slots that hold a cell share are its owners, which is what the
      runtime counts. An `Arc` payload holds no handle (`RhsT.arcNew`'s
      `hasCell`, h338). A lock, `RwLocked` or channel holds one under the
      crossing check (the second cut, below; a lock is Sync whatever it
      holds, h358).
    - **The crossing check.** A spawn's run-time precondition
      (`SendCheck`) is that no slot left in the spawner reaches a cell the
      moved values reach. When it fails, the spawn panics in the spawner
      and no thread is made (`TStep.spawnFail`), as `mem_send_check` does.
    - **Threads.** A race now also counts two threads changing one cell's
      state at once (`Race := AddrRace ∨ CellRace`; `CellOp` is a cell
      check-out, or being inside one while holding a share). The model
      serializes check-outs as a lock's, but the runtime's handles have no
      mutex, so the guarantee is confinement: no two threads hold a share
      of one cell (`CellInv`, A3/Cell.lean), kept by every step and by a
      spawn through `SendCheck`.
    - **In Lean.** `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`
      and `A3.claim` hold with all of this, on the standard axioms only.
    - **Closures that cross (A3.5b).** A closure's type says
      where it may go: `Ty.fn ms q`, with `q` one of `any`, `send` (an
      owned environment that holds no view; a library handle in it is
      covered by the spawn's crossing check), `sync` (`send` and no
      library handle) and `bare` (no share at all). `Rhs.pack` gives the
      class from the captures. An `Arc` keeps a `sync` closure (h342: a
      handler that changes a by-name capture is `any`, h339: one that
      captures a library handle is not `sync`), a lock, `RwLocked` or
      channel a `send` one under the crossing check (h340: a kept handle
      fails it and the send panics), and a spawn takes a `send` one. A call
      through a closure an `Arc` lends is typed (`StmtT.arcCall`): its
      code gets its environment read-only (`Implements`), so threads
      calling it at once only read the payload, A3.1's argument. A
      global `Arc` may keep a handler, so `GlobsOK` asks that every
      closure a block holds names the program's code (`BlkCodes`).
    - **Second cut: handles in locks and channels.** A lock's payload, a
      channel's element and a cell's state may hold library handles, and
      a `send` closure or a `: Send` trait object fits there. The
      crossing check runs at every entry, as `mem_send_check` does:
      `locked_new`, a cell's constructor, `locked_restore` and `chan_send`
      ask `SendCheck` of the value against the thread's other slots and
      panic when it fails (`lockNewFail`, `cellNewFail`,
      `lockRestoreFail`, `chanSendFail`); the give-back at a lock scope's
      end asks it too (`GiveCheck`), and a failed one panics with the lock
      held (`Step.scopeLFail`), as `locked_with` does (Agora #803: a
      destructor payload that fails it would go to a destructor frame on
      the unwinding, `Step.scopeLPD`, not the code-less drop; since Agora
      #837, which keeps a read guard out of every lock's payload, no typed
      reachable configuration takes that rule,
      `A3.reach_no_scopeLPD`: a lock's payload holds no read guard, and a
      destructor payload no cell share). A lock is Sync
      whatever it holds (`Ty.hasCell (lk _) = false`, h358).
      Confinement (`CellInv`) now places every cell's owners in one
      thread's slots or in one block's payload, never split
      (`Step.cellKeep`); a check-out, a take and a receive move them with
      the value. The model's receive also checks that the head shares no
      cell with an element left in the queue (`RecvCheck`): a channel is
      a lock block in the model, so a lock check-out could fill a queue
      the runtime's checked sends never do. `GlobsOK` asks the globals'
      blocks to keep each cell's shares in one block.
    - **Third cut: a handle used through a borrow.** A lent handle is the
      share itself (`lendOf`), so a library's `in` handle is changed in
      place (`withCell` through a borrowed root, `StmtT.withCellIn`) and
      copied from (`cellClone` of a borrow, as `PNCounter_share`). A lent
      share lands in an owner's tree (`CellLanded`): a live binding holding
      a cell share has an owner of it in the same store
      (`MInv.cell_owned`). So the crossing check counts owners only, as
      the runtime's count does (`sendCheck_owner_left`), and a dead borrow
      left in scope does not fail it (`sendCheck_dead_borrow_ok`).
      Confinement is over owners and live borrows (`CellInv`,
      `cellAt_of_live`), and a race on a cell is two threads with an
      owner's share at a check-out (`CellOp`). A thread inside a check-out
      of a cell's block does hold one, and the claim says so
      (`A3.CellAdequate`, a conjunct of `A3.ClaimFull`; Agora #808 / #815 /
      #818, `A3.reach_frame_cell_owner`, `A3.reach_frame_cellOp`): the
      check-out's root share stays in its slot for the whole body, and a
      borrowed root is a borrowed parameter, live, whose caller's owner is
      in the store, `MInv.cell_owned`; and the root is a cell share, since
      no block is named by both lock and cell shares (Agora #815,
      `A3.reach_shareKind`: cells and locks are both lock blocks, but a
      kind per key agrees with every share of the configuration,
      `A3.CKinds`, in every slot, payload and global, kept by every step:
      `cellNew` and `lockNew` take a fresh key above every share,
      `A3.CKeys`, and every other share is a copy of one of the same
      kind). That holds from a start whose globals keep the kinds apart,
      which `GlobsOK` asks (`GlobsOK.kinds`, A3.6 below) and the make
      phase leaves (`make_ok`, `A3.reach_shareKind_made`).
    - **Not typed yet:** a store of a borrowed handle into an owner (the
      runtime's implicit copy); a handle changed through a borrow that is
      no root; `% Sync` / `% NotSend` assertions on a program's own types;
      `locked_take` through a cell share; a failed give-back
      frees the value where the runtime keeps it in the held lock (no one
      reaches it either way; Agora #803: a destructor value's would go to
      a destructor frame, `Step.scopeLPD`, which no typed reachable
      configuration takes since Agora #837, `A3.reach_no_scopeLPD`);
      a closure that captures by name and also changes its environment;
      subsumption inside a container's element type (a `Vec` of `sync`
      closures is no `Vec` of `any` ones). Classes are ordered bare ≤
      sync ≤ send ≤ any, and a closure moved or copied up the order is
      typed (`RhsT.moveUp`, `RhsT.copyUp`, `Cross.Fits.mono`), as is a
      call through an interface declared at a higher class
      (`StmtT.callcUp`, `StmtT.arcCallUp`). Phase C must give each closure
      the class nurlc's follow-the-value check proved, and `any` where it
      cannot follow the closure's origin.
    - **The environment handed over (`callcE`).** A call through an owned
      closure or trait object may change its environment: the environment
      moves out of the package into a fresh owner, the code takes it
      `inout` (`Implements` with an `inout` receiver), and the package is
      rebuilt after (`StmtT.callcE`, A2/EnvHand.lean). A panic drops the
      environment, as the drop journal does with the closure's binding.
      Such a package is at most `send`, or of the dropping class, which
      crosses nowhere (Agora #609) (`callcE_not_sync`,
      `callcE_not_arc`), so threads sharing a closure never change its
      environment, and a borrow never hands it over (`callcE_not_bor`:
      what an `Arc` or a read guard lends is never an `inout` argument,
      h364). An accumulator is typed whole and `memory_safe` / `no_leak`
      apply to it (`accMain_safe`, `accMain_no_leak`), and h365's and
      h366's rules are named (`hand_ends`, `canDo_inout_replace`). The
      interface may take parameters beside the receiver (AGORA-927), which
      the code is passed as they are: none of them may be the package, view
      it or its environment, or be moved or changed while the package views
      it (`callcE_arg_is_pkg`, `callcE_arg_views_pkg`,
      `callcE_pkg_views_arg`), and every dependency of each is a binding's
      (a premise of `StmtT.callcE`; a well-formed context gives it every
      argument but a plain integer). Not typed yet: an interface whose
      result borrows from the receiver; a hand-over through a borrowed
      closure parameter.
    - **Trait objects (A3.5c).** A trait object is a package as a closure
      is (`Rhs.pack`), so A3.5b's class covers it: its class is the
      trait's bound (`TraitBound`: none, `: Send`, `: Send Sync` give
      `any`, `send`, `sync`; `TraitAt`, `StmtT.callc_bound`), every
      method's code reads the box lent (`CodeOK.env_lent`), the box faces
      the bound at every pack (`ImplOK`), and the spawn's crossing check
      walks the box (`Sub.pkg`; `sendCheck_box_kept`: a library handle
      boxed and kept fails it, the runtime's vtable walk). h344: an
      unbounded object crosses nothing (and, as every package, boxes no
      `% Drop` value: *Destructors*, A2-drop.3c), a `: Send Sync` one boxes no
      library handle (`dyn_cell_notSync`), and an `Arc` or a global's
      `Arc` takes only `: Send Sync` objects, and a lock or a channel a
      `: Send` one under the crossing check (A3.5's second cut). Not
      typed: an upcast to a supertrait's objects; an
      impl is checked where it is boxed, not where it is declared. A bound
      is answered by the class (`TraitBound.Holds`, `holds_fn`; a
      supertrait's bound is kept, `Holds.mono`), and A2 has no generics: a
      `[T: Send]` bound is checked on each monomorphised instance. Phase C must lower each
      `%Trait` to `fn ms` at its bound's class. A library that re-enters its own state waits
      or panics in the model, where the runtime goes on: that is the
      library's code (phase B).
    - **Not proven here:** phase D must show the runtime's reference
      count of a handle's block equals the model's owners. (That a thread
      inside a check-out of a cell's block holds an owner's share of the
      cell is proved, Agora #808 / #815: `A3.reach_frame_cell_owner`.)
  - **A3.6** *(proven)* — module globals reached by several
    threads.
    - **The calculus.** A global set at start (`: ( Locked T ) g ( make )`)
      is a field of the configuration (`Cfg.gl`, `Mem.gl`) that every
      thread reads and no step writes (`Step.gl`). Its type synchronises
      itself (`Ty.sync`: a lock, `RwLocked`, `Atomic` or channel share, or
      an `Arc` of no library handle), so a `( Vec T )` global is refused
      (h263). A read (`Rhs.glob`) gives an owned clone of the global's
      share, so `withLock`, a read guard, a channel or an atomic operation
      on it are A3.2–A3.4's rules unchanged. A scalar global is an
      `Atomic` set at start: its read and write are `atomic_load` /
      `atomic_store` (h273, h202: nothing hands it anything to own).
    - **The start.** `A3.claim` takes the start's globals as a premise
      (`GlobsOK`: each fits a synchronising type, A2's invariant holds of
      them, and every block is reached from one). With no global it is
      the earlier statement. Since Agora #815 the premise also asks that
      the start keep lock and cell shares apart (`GlobsOK.kinds`,
      `GlobsKinds`: a kind per key that every share in a block's payload
      or a global agrees with, so no key is named by both a lock share and
      a cell share). The typing cannot see it, since both shares name a
      lock block of their payload type, and without it the premise admitted
      a start that names block 0 by a global `Locked int` and by a cell
      share in another global lock's payload (`A3.mixG`: it satisfies
      `GlobsTyped`, every condition `GlobsOK` asked before, but not
      `ShareKind`, `A3.mix_globsTyped`, `A3.mix_not_shareKind`; `GlobsOK`
      refuses it, `A3.mix_not_globsOK`). There a check-out through the lock
      share changes the cell's state as no `CellOp`, so a race with a
      `withCell`, which the runtime runs with no lock, was not a `Race`.
      `A3.claim`'s text is unchanged; only `GlobsOK` asks more. The claim
      includes the cell adequacy (Agora #818): `A3.ClaimFull`, which
      `A3.claim_full` proves on the same premises, concludes, beside
      `MemorySafe`, `RaceFree` and `NoLeak`, `A3.CellAdequate` — in every
      reached configuration every check-out of a cell's block on a thread
      is a `CellOp` of that thread, so the `RaceFree` it concludes sees
      every race on a cell (from `A3.reach_frame_cellOp`, with
      `A3.reach_shareKind`). ("A cell's block" is a definition: a block
      some value of the configuration names by a cell share,
      `Cfg.Holds (.cell k)`; blocks carry no mark of their own.)
      The sweep keeps what the globals reach, and
      `NoLeak` says only that is left once every thread has finished, as
      the runtime keeps globals until the process exits.
    - **In Lean.** `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`
      and `A3.claim` hold with all of this, on the standard axioms only.
    - **Scalar globals and relaxed atomics** *(proven, AGORA-1071)*. The
      runtime reads and writes a scalar global with relaxed atomics
      (`docs/MEMORY.md`, module globals), where DRF-SC is cited for
      `seq_cst`. On a weakly ordered machine such a load may return a value
      no interleaving of the threads' steps would (two threads each storing
      to one global and loading the other can both see the old value). The
      model does not need those accesses ordered: an atomic operation
      answers **any** number (`A2.EvalR.atomic`, `A3.EvalR.atomic_any`),
      so its runs include every value a load can return, and the claim
      (memory safety, race freedom, leak freedom: no rule of the calculus
      reads the number) is proved for all of them. The word itself is no
      address: an atomic operation touches only what its operands read
      (`A3.RTouch.atomic_inv`), and each access is one atomic instruction of
      the runtime's (trusted base), so it is no data race in C11's sense
      either. A source `Atomic` is the same rule, with a `seq_cst`
      instruction: the model's any answer over-approximates it. What the
      model does not give is the *value* a program computes from such
      words, which no claim here is about.
    - **Second cut: the make phase.** `A3.claim_made` states the claim
      from the program's global declarations (`Decl`: a `make` of no
      parameters returning an owned value of a `Ty.sync` type, `DeclsOK`).
      Each `make` runs before `main`, single-threaded, from the empty
      store (`makeStmt`, `Made`), and is itself memory-safe and race-free
      (`made_safe`). What the makes leave satisfies `GlobsOK` (`make_ok`,
      `made_ok`), the kinds field too (each make's run keeps a kind per
      key, `A3.reach_kinds`, and its result is one of its values), so the
      premise is derived, not assumed, and `A3.claim_made`'s statement is
      unchanged by Agora #815. `A3.claim_made_full` (Agora #818) adds the
      cell adequacy (`A3.CellAdequate`) on every make's run
      (`A3.made_safe_full`) and on the program's; a make that
      panics ends the program before `main` (`MakePanics`). A typed
      program reads each global at its declared type (`ProgGlobs`,
      `Stmt.globsAt`), so no read panics (`Reach.glob_typed`).
    - **Not typed yet:** that the make phase terminates (a make that loops
      or deadlocks never reaches `main`); a make that spawns a thread;
      `Cond` / `Semaphore` globals. Owning, struct and option globals are `unsafe`-only, the
      trusted base (h202 h272 h273).
- **B** — the `unsafe` base of the standard library is semantically
  well-typed, so safe code built on it inherits the theorem.
- **C** — every program nurlc accepts is well-typed in the formal rules.
- **D** — the code nurlc generates behaves as the formal semantics says.
  *(Proven for drop paths, D2–D4, AGORA-1017.)* What is proven: for a
  function's LLVM drop-path graph (`D.FnCFG`: its blocks' stores, flag
  updates, `__dropif` calls, reads, hand-ons and journal registrations,
  and its edges) that `D.checkCFG` accepts, every path from the entry to a
  return runs with no double free, no use after release, no release or
  hand-on of a borrowed parameter (a borrowed parameter returned where the
  function's summary says its result lends it is a read of it, not a
  hand-on: AGORA-1104), nothing live at the return, and a panic
  journal that at every call that may panic releases every live block
  exactly once (`D.checkCFG_sound`); and no finite run, also one that
  stops at a panic, in an `unreachable` block or never returns, takes a
  failing step (`D.checkCFG_prefix_sound`). `D/Tie.lean` has
  correspondence lemmas, one operation at a time: from a frame related to
  an A2 store (`D.Tie.FrameRel`), what A2 releases at a scope's end, an
  early exit, a panic's unwinding, a `free`, a fresh overwrite and a move
  into a fresh slot or out to a `sink` is what one fixed sequence of the
  path's operations releases (`tie_dropSlot`, `tie_exit_scopes`,
  `tie_panic_accepted`, `tie_sink_jop` for a hand-on whose flag is then
  cleared, `tie_frame_end_no_leak`). On their own they are not composed
  with an accepted graph (AGORA-1072; `D/EmbSim.lean` below composes
  them): `FrameRel` is established for the empty
  frame and two hand-built witnesses only, and it does not hold after the
  extractor's register copies (which copy a slot's value and flag).
  `D/TieReg.lean` (AGORA-1079, step 1) relates the frame with its
  registers wiped (`D.Tie.FrameRelR`) instead: the lemmas above that are
  stated over a run of `D.Op`s lift to it (`tie_lift`; not `tie_sink_jop`,
  whose `sink` is a `D.JOp`, nor the journal's drain), and the shapes
  the extractor emits keep it, a load, a `sink` hand-on and a release
  through a register (`tie_reg_read`,
  `tie_reg_read_lent`, `tie_reg_sink`, `tie_reg_drop`; the last for the
  state with the dropped slot's flag cleared, which the sequence leaves
  set, so its own end state is not chained on until the dead slot leaves
  the relation), a borrowed
  parameter's lent block (`tie_lent`) and the panic journal (`tie_jpush`,
  `tie_jforget`, `tie_panicPt`); one hand-built witness chains three
  steps only, a `new`, a read through a register and a `sink` handover
  through one, along a path an extracted graph has
  (`tie_witness_registers`). These too are per step and not composed with
  `D.checkCFG`. `D/Sim.lean` (AGORA-1079, step 2a) adds that a relation a
  step's operations leave survives the sweep and settling that end the
  step in `A2.Steps` (on a store with `A2.HeapOK`, when the sweep leaves
  no orphan), and that past a scope's end the released slot is dead
  (`FrameRelD`): every tie chains on past it (`tie_dead_lift`) and the
  release leaves it dead in the state it returns (`tie_dead_drop`). It
  composes nothing either. `D/EmbSim.lean` (AGORA-1100) composes them for
  a function a certificate's `drops_embedded` records:
  `D.Tie.FnEmb.Holds.sim` takes the record with the graphs' check
  (`D.checkCFGs`) and the maps' (`D.Lowers`), and gives, for every run of
  the function's body that ends normally (`.ok m' .skip`) from a store
  related (`FrameRelR`, `JReg`, `OwnAgree`) to an ideal start that agrees
  with the arrival's state (`Ag E.J [] a0 st0`), a path of the extracted
  graph from the entry (a path prefix, `D.PathPre`, not said to reach a
  return) whose operations, read through the map, run to a state `b'`.
  The end store is related to `b'` with the registers off and some set
  `Dd` of slots wiped (`regsOff E.R (wipeSt Dd b')`; the theorem says only
  that no slot of `Dd` is a register), so a dead slot on the emitted side
  may keep its flag. It goes one way: each such run has a
  matching path, not each path a run. A run that panics is not covered by
  it. Its hypotheses are the program's typing (`ProgOK`), an invariant of
  the run (`D/EmbRun.lean` gives A2's own), and the store a call enters
  with. So, for such a function and under those hypotheses, an accepted
  graph has a path for each normally ending run of its body under A2's
  frame semantics. For a function with
  no record, that is still the extractor's to get right, and trusted.
  What is also not proven: that `D.FnCFG` is the LLVM's. nurl-cert's extractor
  (`packages/nurl-cert/src/llvm_ir.nu`, `tv.nu`) builds it and is trusted
  (`llvm-path-extractor`); it fails closed, so a function it cannot read
  whole is `unsupported` with its reason rather than read in part: a
  drop flag whose address leaves the function, a release of memory that
  is not one of the function's slots (an `inout` slot of another frame, a
  destructor helper), a raw free or copy of memory a tracked value owns,
  a journal registration of a slot it does not track (a closure frame, a
  raw string), a block whose terminator it does not read, a release under
  a flag whose value it does not know. What it decides with is read from
  `Program.core`, which the certificate binds by hash, not from the LLVM it
  checks (AGORA-1067): which types own memory (the core IR's `ty` lines,
  so a type whose every release a codegen bug left out is still owning
  and its slot needs a drop flag), each callee's summary, and which
  definitions an own function has (itself and the `.base`, `.x86v3`,
  `.x86v4` tiers of a `simd` one, every one checked and the worst result
  the function's; another definition named after it, or a tier whose
  parameters are not its dispatcher's, makes it `unsupported`). Every
  function is walked: none is certified as an empty graph because its LLVM
  shows no ownership operation. An owning value at a hand-on (a `sink`
  argument, the return of an owned result, a store into memory the frame
  does not own) that is no slot, aggregate or fresh call result the walk
  tracks (a part of a tracked value read out by `extractvalue` or a field
  load, a value of untraced memory) makes the function `unsupported`, and
  so does an owed value (its drop flag cleared) passed to a callee whose
  argument modes are not known (an indirect call, a callee with no
  summary): such a clear was its own justification. What it assumes, and
  so what the `llvm-path-extractor` row covers: a callee with no summary
  (a runtime function of the C runtime) borrows the values passed to it,
  so a value it is passed stays the frame's to release; a release
  (`__dropif`) or a clone does not itself panic; an owning parameter the
  function neither stores, hands on nor releases is not checked for a
  leak; memory the model does not track (raw strings, closure
  environments) is outside its claim; and a Vec or String handle a
  program function's body takes as its control block is the handle
  itself (AGORA-1165: a program function `@__nurl_fn.F` with a loop that
  borrows one is written as `@__nurl_fn.F.ctl`, its body, which maps the
  zero block `@.nurl.peek.zero` back to null at entry and rebuilds the
  handle, and `@__nurl_fn.F`, inlined, which maps a null block to the
  zero block and calls the body), so the extractor reads the body's
  parameter as the handle and the call's argument as the handle it was
  made from, dropping those lines and, where a loop of the body is
  entered, the line stating its blocks 24 dereferenceable bytes (an
  `llvm.assume`, what each parameter's `dereferenceable(24)` states
  already, said where LLVM 21 on can use it; its contents are checked,
  not its place, as it holds at every point of the body, whose blocks
  are borrowed for the whole call), and reads the body as a
  definition of `@__nurl_fn.F`, with its summary and every protection
  the core IR records for `@__nurl_fn.F`, as it does a `simd` tier.
  The reading is strict: only the exact crossing lines nurlc writes,
  each parameter's and each argument's in nurlc's order within it (each
  is read on its own: the order across parameters is not checked, and
  several may interleave), and only for a type whose layout is
  the one-pointer handle; a function left with a block parameter it never
  rebuilt, a half-written argument, a line that names a block before or
  past its rebuild, a global named as nurlc never writes one (quoted,
  `@"..."`, which LLVM reads as the bare name, or a callee parted from its
  arguments by blanks: every check by name would read it as another
  symbol), or a call of the body that is not its wrapper's, handing on each of the wrapper's
  parameters exactly as its header writes it (attributes, such as a
  large struct's `byval`, included), is `unsupported`,
  never read as it stands (`tools/ncore/tv/selftest.sh` part 0b checks
  the refusal of selected corruptions of each kind, and that the module
  gives the same verdicts as its handle form). The two maps are each other's
  inverse because no handle's block is that constant. Values (that the LLVM computes what
  the model says) are not in D yet.
  A refusal is the kernel's too (AGORA-1056): for a function the extractor
  refuses, `nurl-cert tv --refute-lean` writes the graph it read and a run
  along it, and the kernel checks the run. A failing step, or a block left
  live at a return, gives `D.refutesPre_no_witness` /
  `D.refutesRet_no_witness`: no invariants make `D.checkCFG` accept that
  graph, so a faulty checker could not have certified it. A D0b/D0d refusal
  (the LLVM hands on a value the core IR never moves, on paths that may be
  memory-safe) gives `D.refutesKeep_sound`: a run that hands the protected
  slot's live block on where its protection forbids it. The protections
  themselves are read from the core IR by the extractor (trusted).
  **A loop versioned by its range checks** (AGORA-1182) is read as any
  other code: nurlc gives an innermost `~ <` loop whose Vec accesses index
  the counter plus an offset fixed for the loop a guard
  (`loop_check_N.rvg`) and a copy (`loop_check_N.rv`), and copies no
  loop with a drop, a flag helper, or a call that returns more than a
  number, so the copy adds paths but no release, and no call whose result
  a D0d protection finds by its ordinal. In a copy whose only calls are
  its accesses (so no length changes in it), the copy reads or writes a
  scalar element of such an access in place, its address the data
  pointer (`nurl_vctl_data`) plus the index, with no call and no check
  (AGORA-1276); ahead of any other access it states
  `llvm.assume(icmp ult idx, len)`, and the access keeps its own check
  against the length it reads. Either claims `idx < len`, `len` the
  length the guard read. `D.RangeVersion.index_below_length` proves the
  claim true in
  LLVM's 64-bit arithmetic whenever the guard holds (`lo`, `B`, the offset
  in `[-2^62, 2^62)`, `lo + c >= 0`, `B + c <= len`) and the counter is in
  `[lo, B)`, and `D.RangeVersion.step_keeps_start` that its `+1` step keeps
  it at or above `lo`. An access whose index is the counter times a stride,
  `m * (iv + c0) + c1` (AGORA-1198: a row-major column), has a guard of its
  own (`lo`, `B`, `c0` and `m` in `[-2^30, 2^30)`, `m >= 0`, the outer
  offset `c1` in `[-2^62, 2^62)`, the column's first index `>= 0` and its
  last `< len`), and
  `D.RangeVersion.stride_index_below_length` proves its statement true the
  same way. A loop nest is copied whole under one guard (AGORA-1267), its
  indices tested by a range the guard computes, `lo ≤ idx ≤ hi`, from
  numbers, fixed values and counters' ranges by sums, differences and
  products by a fixed `m >= 0`: `D.RangeVersion.iv_counter` and
  `iv_counter_le` give a counter's range in its loop's body,
  `iv_add`, `iv_sub` and `iv_mul` a sum's, difference's and product's
  (each end a sum reads in `[-2^62, 2^62)`, each factor and end of a
  product in `[-2^30, 2^30)`, so no end and no value wraps), and
  `iv_index_below_length` the statement from `lo >= 0` and `hi < len`.
  What the branches on the way to an access say narrows the range
  (`fact_slt`, `fact_sgt`, carried back through sums and differences with a
  fixed value by `fact_add`, `fact_sub`, `fact_rsub`, met by `iv_meet`), a
  remainder by a number `k > 0` lies in `[-(k - 1), k - 1]` (`iv_srem`), and
  a slot the loop steps and wraps keeps a range each round (`iv_hull` where
  ways meet, `iv_inductive`), the guard testing its value where the loop
  starts.
  A phi is the value of the way control came in by: each way's incoming
  value has its range under the facts on the way into its block, a way
  whose range is empty cannot be the one taken and is left out
  (`D.RangeVersion.iv_way`), and the ways meet in their hull (`iv_hull`);
  a wrapped index, `? < x 0 + x W ? >= x W - x W x`, so has a range
  (AGORA-1276). A leaf — a function of the program's whose only calls are
  its Vec accesses and assumptions — called in a loop is inlined there
  before the guard is written: its scalar parameters become the call's
  arguments, its borrowed Vec the caller's slot it was read from, its
  locals the caller's (renamed), and its `ret` a branch to the call's
  continuation. That is the program the leaf's call runs, written in
  place, so the guard's ranges over it are ranges of the program's own
  values.
  That the counter changes only at that step, and
  that the bound and the offsets are fixed in the loop (nurlc's
  `__rv_loop`: slots that never escape, stored nowhere else in the loop),
  and that an inner loop's counter is stored only by its first value and
  its step (`__rv_inner`), and which branches lie on the way to an access
  and which stores a round makes of a slot (`__rv_facts`, `__rv_ind`), is
  nurlc's reading of its own IR, trusted like the rest of the code
  generator. The access keeps its own check against the length it reads.
  **`M.safe`'s premise chain, the binary link.** A certificate's
  `coverage.functions[].binary` says, per own function, which link holds:
  `proved-path-model` (its `D.FnCFG` is in `Drops.lean` and Lean proved
  `Cert.drops_safe` for it in the kernel), `validated` (its paths were
  extracted and accepted, but the proof is not the kernel's: the `fast`
  profile's `native_decide`, or no Lean run for a program that is not
  accepted), or `unsupported`
  (`binary_reason` says why). A claim's `binary_status` is the weakest of
  its functions', and its `effective_status` the claim's model status
  joined with it (`docs/dev/CERTIFICATE.md`).

Until B, C and D are done, the theorem is about the rules; the standard
library, the compiler and the code generator are part of the trusted base.

## The known exceptions: the open holes

Each soundness hole known open (`tools/fuzz/holes/open/t<N>.md`, listed
in `docs/LIMITATIONS.md` at each release) is a program nurlc accepts that
faults. Every one is an exception to the statement above. Nearly all are
one of two kinds:

- **Inside A2.** The calculus expresses the program and refuses it, so
  the hole is a nurlc bug: nurlc must be brought into line with A2. The
  proof is unaffected, and phase C would catch the disagreement.
- **Outside A2.** The calculus does not type the program's form yet, so
  the claim says nothing about it until the form is added (or nurlc
  refuses it).

Classified by claude-formal after v0.85.0 and github#1549 (2026-11-03).
The A2 rule that refuses each shape is named. The lists below are that
classification as of that date. Every hole opened since then (#464 and
later) has been closed except those `docs/LIMITATIONS.md` lists as open
(one file each in `tools/fuzz/holes/open/`; agora #1220 at v0.102.0). The default build is the ownership engine (AGORA-877). The old
borrow walk, still selectable with `--walk-decides`, accepts the two
sibling-view probes of AGORA-1156, a use after free (AGORA-1157).

Inside A2 (nurlc bugs):
- A change in place that ends a borrow, missed: #349, #350, #360,
  #396, #424, #428, #434, #460 and #461 (`Eff.kills`, `StmtT.editB`,
  `callPostAux`'s `kill`). A keyword argument is the same call, and a
  callee's summary carries a drop through an element of its parameter
  however the element was reached.
- A view a value comes to hold, not recorded where it goes: #348, #367,
  #381, #383, #390 and #393. A2 records it in `Ty.holdsView`,
  `PushArg`, `pair`'s `Dy ++ Dz`, `callRes`'s `rholds` and `heldOfArgs`,
  `callPostAux`'s `outHeld` and `heldOfArgs`, and a package's interface
  summary; past a join, `ite` and `while` keep what either path holds.
- A move or take nurlc does not see: #280, #357 and #462 (`unpair`,
  `takel`, a `sink` takes an owner only, `lendable`).
- A borrow ended by a binding's end, replacement or capture, missed:
  #242, #364, #382, #384, #406, #407, #408 and #445 (`exitScope`,
  `assign`'s `kill .replace`, `CapsOK`, `NamesFree`, `FnOK` at the body's
  one end, where a `^` (an `exit` of the body's block that ends every
  scope it leaves, `Exits.under`; Agora #871), a `\` exit and the defers
  lead, `catchR`, `DtorSafe`).
- A `break` or `continue` in a closure literal written inside a loop:
  #871 (an exit never crosses a call frame: a `recover`, a borrow's or
  a freeze's frame and a lock's check-out are typed with `Exits.none`).
  It failed in clang, not at run time; nurlc now refuses it with a
  diagnostic.
- A struct built from an owner and a view of it: #294 (`pair`: the owned
  field is no root of the other's dependencies).
- A value that views its own storage handed to a call that moves or
  changes it: #606 (an argument whose field views another, the callee
  clearing or growing the viewed one) and #563 (such a value moved into a
  literal argument, or an owner and a view of it written as one). `CallT`
  refuses it: the argument is a root of its own memory dependencies
  (`CallT.not_self_view`, `CallT.not_self_dep_sink`, A2/SelfViewCall.lean).
  (Accepting such a value moved into a struct's field, or into a container
  and back out, is outside A2: below.)
- A changed parameter handed an element of the caller's owner: #391
  (`( f 1 ( vec_at vv 0 ) src )`, and a local bound from the element).
  The call reads as handing the element over (`Stmt.withElem`: the
  element moves out into an owner the callee takes `inout`, and back at
  its index, so `vv` holds what the callee stored into it; borrows of
  `vv` end at the hand-over; A2/EditB.lean's note). A loop that changes
  its element hands each one over so, and a `break`, a `continue` or an
  early `^` out of the round gives the element back first, as nurlc's
  element never leaves its slot (AGORA-1058: `Stmt.give`, `ExitAt.give`,
  `Exits.give`; `A2.GiveWitness.exit_gives_back`).

Outside A2:
- The hand-over of an old value to its borrower (above): #366, #373, #378
  and #387, plus #427 (a call that may hand back the owner's value
  where nurlc has no lend fact for it at the `=`: a wrapper, a generic
  or later-defined callee, a value block) and #450 (shapes the hand-over
  gate does not reach: a struct given a part of itself through a callee
  whose summary is not final, a struct cursor copy).
  Since AGORA-885 the by-name hand-over of a whole owner is read
  through an encoding (`A2/HANDOVER_DESIGN.md`). Each entry here stays
  listed until its shape is checked against that encoding.
- An `Rc`'s shared state, which is the standard library's (B): #345 and
  #392.
- #391's other forms: a changed parameter handed an element of an
  `inout` or borrowed parameter, or a borrow that is not an element (a
  cursor of a whole `Vec`, a field viewer), or a call that also names the
  `Vec` in another argument. Inside a call, what a borrowed parameter
  reaches is frozen, so A2 has no change rooted at one, and
  `Stmt.withElem` takes an owner's element only.
- A view of an owner kept across the owner's move into a struct field or
  literal, where nurlc hands the view to the field path (Agora #799).
  Since AGORA-1173 A2 types the literal of an owner whose type holds no
  destructor and an integer, `@ W { a 1 }`: `StmtT.letk` roots the
  owner's views at the literal's binding instead of ending them
  (`keepCtx`), and the probe
  `view_of_a_vec_kept_across_its_move_into_a_literal_runs_clean` is typed,
  safe and leak-free (`A2.MoveKeepWitness.main_safe`,
  `A2.MoveKeepWitness.main_no_leak`). Since AGORA-1174 the second field
  may also be a view of something other than the owner, `@ W { a t }`
  (`KeepZ`, `KeepH`). The probe
  `view_kept_in_a_literal_beside_its_moved_owner_and_a_second_view_runs_clean`
  is typed, safe and leak-free (`A2.MoveKeepViewWitness.main_safe`,
  `A2.MoveKeepViewWitness.main_no_leak`). The second field may also be
  another moved owner, `@ W { a b }`: `letk` moves the list of owners
  `a :: zs` (`MoveOK`) and roots the views of each at the literal. The
  probe `two_views_kept_in_a_literal_of_both_their_moved_owners_runs_clean`
  is typed, safe and leak-free (`A2.MoveKeepTwoWitness.main_safe`,
  `A2.MoveKeepTwoWitness.main_no_leak`). The literal may also be bound
  with its struct's destructor, `:drop W w @ W { a 1 }` (`letd`):
  `StmtT.letdk` keeps the views as `letk` does and binds the literal at
  `Ty.dtor f`, so its destructor runs where its scope ends. The probe
  `view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_runs_clean`
  is typed, safe and leak-free (`A2.MoveKeepDtorWitness.main_safe`,
  `A2.MoveKeepDtorWitness.main_no_leak`). The moved owner's type may
  hold destructor values (`MoveOKd`): the literal is then bound under its
  glue, which drops them where its scope ends. The probe
  `view_of_a_vec_of_destructor_values_kept_across_its_move_into_a_literal_runs_clean`
  is typed, safe and leak-free (`A2.MoveKeepGlueWitness.main_safe`,
  `A2.MoveKeepGlueWitness.main_no_leak`). The struct may also hold a
  view, `:drop W w @ W { a t }`: the binding is then armed, and its
  destructor runs viewing what `t` views (`KeepUp`). The probe
  `view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_and_a_view_runs_clean`
  is typed, safe and leak-free (`A2.MoveKeepArmedWitness.main_safe`,
  `A2.MoveKeepArmedWitness.main_no_leak`). The owner may also be handed
  to a `sink` parameter of a program's function that hands it back whole
  (AGORA-869's `SM_RMOVES` with no release at the exit), as its owned
  result or the first field of a literal it returns: the function declares
  the parameter kept (`Fn.keeps`), and `FnOK` checks the body against
  that (`KeepOK`: typed beside a ghost view of the parameter, `sigCtxK`,
  the body ends with the ghost rooted at the result slot, `StmtT.assignk`
  and `StmtT.assignm`). `StmtT.letcallk` keeps the caller's view of the
  whole argument across the call, a view of the result's binding
  (`KeptCall`), and the kept call's step preserves the invariant
  (`A2.keptCase`). The probe
  `view_of_a_vec_kept_across_its_move_into_a_sink_call_that_hands_it_back_whole_runs_clean`
  is typed, safe and leak-free (`A2.SinkKeepWitness.main_safe`,
  `A2.SinkKeepWitness.main_no_leak`). The owner may be the literal's
  second field, behind a copied number or view (AGORA-1177: `letk`,
  `letdk` and `assignk` take a swap flag, `Rhs.kpair`, `Ty.kprod`), if it
  holds nothing and its type holds no views (`SwapOK`): the probes
  `view_of_a_vec_kept_across_its_move_into_a_literal_as_its_second_field_runs_clean`
  (`: W w @ W { 1 a }`) and
  `view_of_a_vec_handed_to_a_sink_that_hands_it_back_whole_runs_clean`
  (`^ @ W { 1 v }`) are typed, safe and leak-free
  (`A2.MoveKeepSwapWitness.main_safe`, `A2.MoveKeepSwapWitness.main_no_leak`,
  `A2.SinkKeepSwapWitness.main_safe`, `A2.SinkKeepSwapWitness.main_no_leak`).
  The owner, whole, may be moved by `arc_new` into the new block
  (AGORA-1177: `StmtT.letak`), if its type holds no views, closures,
  cells or guards (as `RhsT.arcNew` asks): its views become shares of the new `Arc` (`arcKeepCtx`,
  `Dep.arcTo`), read while that share lives. The probe
  `view_of_a_vec_moved_into_an_arc_payload_read_after_runs_clean` is
  typed, safe and leak-free (`A2.ArcKeepWitness.main_safe`,
  `A2.ArcKeepWitness.main_no_leak`). The owner, a `Vec`, may be moved
  into `box_new` or `rc_new` (AGORA-1181), raw code that nurlc reads by
  its declared summary (`* 0 - held`, consuming the argument). B proves
  the summary of the raw code: the new block holds the value whole, and
  no other block changes (`B.boxNew_keeps`, `B.srcNew_keeps`). A2 reads
  the summary as a function of the program that hands its `sink`
  parameter back whole (`A2.HeldKeep.heldFn`, typed and keeping its
  parameter: `A2.HeldKeep.held_ok`, `A2.HeldKeep.held_keeps`), so the
  call is a kept call (`StmtT.letcallk`) with no rule of its own. The
  probe `view_of_a_vec_moved_into_box_new_read_after_runs_clean` is
  typed, safe and leak-free (`A2.HeldKeep.main_safe`,
  `A2.HeldKeep.main_no_leak`). The `Box`'s or `Rc`'s block itself is
  B's: in A2 the value made is the `Vec` it holds, as it is at the
  call. Only a view alive at the move follows; one
  that had ended before (the buffer grown, the owner given a new value)
  stays ended. A callee that may release the owner on some path keeps
  nothing (`KeepOK` fails), and the views end at the call as A2's move
  ends them.
- A literal of an owner and a fresh view of the owner's own buffer
  (`: t @ Two { a s }`, `s` a `slice_from_vec` of `a`), inside A2 since
  AGORA-1179 (`A2.StmtT.letks`, rules/t1179-self-view.md). The literal
  owns the buffer and a view of it, and its entry records that view as
  one of its own tree (`Kind.own`, `A2.SelfView`). Every rule that could
  free, move or edit the tree asks that its root hold no such view
  (`OwnFree`), so the view never outlives what it views. A field read of
  it (`. t s`) is a view of the literal: the program is typed, safe and
  leak-free (`A2.SelfKeepWitness.main_safe`,
  `A2.SelfKeepWitness.main_no_leak`). Such a literal may be moved whole
  by `arc_new` into a new block (`A2.StmtT.letak` through
  `A2.RhsT.arcNewS`, rules/t1179-arc-self.md), if what it holds in memory
  is only its own tree (`A2.ArcSelf`: the literal is held-fresh, made by
  `letks` from an owner whose type holds no view, `A2.selfCtx`) and its
  type holds no closure, destructor value, cell or guard (`A2.ArcPay`).
  The block's payload then views only itself or a static literal's text
  (`A2.PaySelf`, `A2.rhs_arcNewS`), and the view kept beside the literal
  is read as a share of the new `Arc`: the probe
  `view_kept_beside_its_vec_in_a_literal_moved_into_an_arc_runs_clean`
  is typed, safe and leak-free (`A2.ArcSelfWitness.main_safe`,
  `A2.ArcSelfWitness.main_no_leak`). A view of a `Vec` that follows it
  through nested literals into an `Arc` (`StmtT.letk`, `StmtT.letak`, and
  `StmtT.letki` for an enum literal such as `T x`) is fresh still, a share
  of the frame's own binding (`A2.FreshE`), and may be copied into the
  outer literal beside the tree that reaches the payload (`A2.SelfView`,
  by shares of the moved owner only), since AGORA-1180
  (rules/t1180-nested-arc.md). The literal's view of its own tree then
  lands in that payload (`A2.Landed`, `Kind.viaPay`), and an edit through
  a borrowed path refuses it as it refuses a share (`ThruOK`). The probe
  `view_of_a_vec_moved_through_nested_literals_into_an_arc_runs_clean`
  is typed, safe and leak-free (`A2.NestedArcWitness.main_safe`,
  `A2.NestedArcWitness.main_no_leak`). Still outside: such a literal
  moved further, into a field or a container.
- The same for a value that views its own storage (`= . o v (
  slice_from_vec . o buf )`, Agora #563), as nurlc accepts it since
  github#2074. Moved into a struct field, a literal or a container, it
  takes its views with it and they are read at the new place. A view
  copied out of it before the move (`: s . h s`, a getter's result) is
  not taken along: the move ends it, as A2's move ends every view of the
  moved owner (the ownership engine, since AGORA-869:
  rules/t869-move-own-loans.md). Held in a field of a local (or of a
  match payload) and handed back out of it, by `^ . o f` or named in a
  literal handed back, it takes its live views of its own heap blocks
  with it, and the caller's result holds them (the ownership engine and
  tools/ncore since AGORA-869, rules/t869-self-view-part-handed-back.md).
  Moved out of such a field whole into a binding the local is released
  before (`= gg . o meta`), it takes them with it the same way; read into
  a literal instead, it is a copy, and its views end with the local
  (rules/t869-self-view-part-moved-to-a-binding.md), except for views
  into the payload of a shared handle (an Arc's, an Rc's) the copy
  shares: those are the copy's, and a change through any handle of the
  payload's type still ends them (rules/t869-copy-keeps-shared-payload-views.md).
  Taken back
  out of a container (popped, removed, matched), it views its own fields
  again (`__bck_sv_carry`, `svr_`, `__bck_sv_inherit`). A2's move ends
  the views, and A2's element dependencies are paths (`vs.*.buf`). Such a
  path does not tell an element's view of its own buffer from a view of a
  sibling's, and a pop leaves the second dangling. So A2 does not type a
  read of the popped element's view: `RhsT.pop` kills what depends on the
  container's elements (`kill .drop t.holdsView`), and nothing re-roots
  the element's own dependencies at the taken value. The extension: a per-element
  self bit on a `Vec` entry, so a pop re-roots the element's own
  dependencies at the taken value. What nurlc refuses of #563, a call
  that changes what such a value views, is inside A2 (rules/t563.md).
- Such a value moved whole into a store another thread may receive (a
  channel by `chan_send`, a `Vec` of `Arc` handles by `vec_push`): its
  views into its own heap blocks go with it (the ownership engine and
  tools/ncore since AGORA-869, rules/t869-self-view-sent.md). A view of
  another binding's storage, or of the value's own inline storage, is
  still refused (§6.5), and a view copied out before the move ends at
  it. A3.0's `SpawnOK` takes only types that hold no views, so A3 does
  not type it, and `nurl --certify` answers `unsupported` for it. The
  extension: the per-value self bit above, and `SpawnOK` admitting a
  value whose every dependency is rooted at its own heap blocks.
- A view into the heap block an element of a container owns (a slice of
  an inner `Vec`, `( slice_from_vec ( vec_at vv i ) )`), kept across the
  element's take by `vec_pop` or `vec_remove` and read while the taken
  value lives (the ownership engine and tools/ncore since AGORA-869,
  rules/t869-view-across-take.md). The take moves the element's handle
  into the result, not its block. `RhsT.pop` kills what depends on the
  container's elements (`kill .drop t.holdsView`). So A2 ends the view,
  and refuses the read. nurlc keeps it as two dependencies, one on the
  container's elements and one on the result's payload, each ending it.
  Only where releasing the element runs no destructor of the program's
  own. The extension: a dependency set where a view may hang on several
  paths, ended by a kill of any of them, and a pop that, instead of
  killing a dependency on the taken element's heap block, adds one at
  the result's payload path.
- The same across a call: such a value handed to a `sink` parameter of a
  callee that hands it back whole and untouched, its views of its own
  parts read at the place in the result where the callee put it (the
  ownership engine and tools/ncore since AGORA-869,
  rules/t869-sink-self-view.md). The callee may be a core library
  function whose declared summary keeps the argument whole
  (`arc_new`, `rc_new`), or a function of the program whose summary's
  `SM_RMOVES` says so. On the returns that hand the value back it is
  whole at one place in the result; on the others it is still untouched
  in its parameter until the exit and nothing of it is in the result.
  `CallT.not_self_dep_sink` refuses the argument, and A2's move ends its
  views. The extension: a per-parameter "handed back whole at path p"
  post-condition, checked by `FnOK` against the body (no change rooted at
  the parameter, the parameter moved only into the result at `p` or
  released at the exit), and `callPost` re-rooting the argument's own
  dependencies at `p` of the result. Every view of the value that another
  binding holds still ends at the call, as A2's move ends it.
- A part of an `inout` argument read for the same call
  (`( mv m . m xd )`, docs/MEMORY.md §2.4), where the callee's summary
  gives that part, and every value it is a part of, no new value and moves
  or releases nothing there. The walk has accepted it all along. The
  ownership engine accepts it too since AGORA-877
  (rules/t877-tree-parity.md), from the callee's effects by path. In A2 the read is
  a binding whose dependencies are rooted at `m`, and `CallT` asks that an
  argument the callee may change be the root of no other argument's
  memory dependencies, whatever path the change is at: an `inout` bound
  (`PMode.inout b`) says what kind of change the callee may make, not
  where. The extension: an `inout` bound scoped to the paths the callee's
  body changes (checked by `FnOK`), and `CallT`'s premise asked only of
  the dependencies whose paths meet them, with `callPostAux`'s kill
  already by path. A callee that may change the part, or `m` whole, is
  refused, as A2 refuses it.

## Destructors, and a panic while a panic unwinds

A destructor written by the program (`% Drop T { @ drop … }`,
docs/MEMORY.md §7.6) is inside the calculus for every type, views included
(A2-drop.1 and A2-drop.2, `A2/DROP_DESIGN.md`).
- A binding with a destructor (`StmtT.letd`) is scoped by `scopeD`.
- At its end, while it still owns its value, the destructor runs as a call
  of the program's function on the binding (`Step.scopeDEnd`): lent to a
  destructor that takes it lent, after which the scope frees the tree; or
  moved into a struct's glue, which takes it apart (Agora #616, below).
- A panic that unwinds to the frame stops there. The frame is left at its
  end, followed by the panic raised again (`Step.scopeDP`); its end runs
  the destructor and frees the binding (`Step.scopeDEnd`). The frame is
  gone once its end is taken, so a panic inside the destructor does not
  run it again, and `scope x` still frees the fields. (Agora #790: what
  the unwinding orphaned is reaped at that end, inside the frame, first;
  `A2/DROP_DESIGN.md`, 3d.)
- A destructor of a type that holds views reads them, so what they point
  into outlives the binding while it may own its value (#224's rule,
  `DtorSafe`). No rule ends such a view on any path, the panic path
  included. A binding `letd` made gains no view: it is assigned nothing,
  pushed no view it does not record already (Agora #782: its `letd` may
  record views of older bindings up front, `HeldUp`, so a drained `Vec`
  of such values may take elements that view them), and is no `inout`
  argument.
- `memory_safe`, `no_leak_end` and `no_leak_panic` cover all of this, on
  the standard axioms. That includes a *double panic*: a destructor that
  panics while a panic unwinds.
- The destructor is on the type (`Ty.dtor f t`, of a struct or an enum,
  since A2-drop.3a). What is a **theorem** (`A2/Dtor.lean`, its witness `A2/DtorWitness.lean`, axioms
  printed by `check.sh`), for a type that holds a destructor value
  (`Ty.holdsDtor`: a destructor type, or a struct or an enum one field or
  payload of which holds one, at any depth since A2-drop.3b):
  - a typed `letv` binds no owned value of such a type
    (`A2.Dtor.letv_owned_no_dtor`): its owned value's type is free of
    destructor values at any depth (`A2.Dtor.letv_owned_dtor_free`);
  - a typed call's owned result of such a type, and an `unpair` field of
    one, is handed on first thing (`Stmt.movedFirst`: into a `letd`, by
    `assign y (.var w)` into another binding of the same type, whose own
    binder answers for it, or taken apart by `unpair`, whose fields are
    handed on in turn) and assigned nothing
    (`A2.Dtor.letcall_hands_over`, `A2.Dtor.unpair_hands_over`);
  - a typed function's `sink` parameter of such a type is handed on first
    thing in its body and assigned nothing, an `inout` one is assigned
    nothing, and an owned result of such a type is set at most once on any
    path, and is of a destructor type itself (no views, no closure), its
    function a `DtorOK` destructor (`A2.Dtor.fnOK_dtor_params`);
  - a call's owned result of a destructor type, or that is a `Vec` of
    destructor values, has a destructor frame from the start: the call's
    inside is `scopeD r g …` on the result slot, `g` the result type's
    destructor (`A2.Dtor.result_frame_is_scopeD`: the shape of the call's
    inside, no more). `memory_safe` and the leak theorems cover the frame
    (its typing is `CallH.typedIn_of`'s);
  - a typed `letd` binds a value of a destructor type `Ty.dtor f t`, or
    (A2-drop.3b) a `Vec` of such values, whose elements may hold views
    (Agora #782; the binding is then armed with them) (`A2.Dtor.letd_binds`); `f` is the destructor of `Ty.dtor f t`
    (`DropFnOK`: one that takes it lent, or a struct's glue, Agora #616),
    and the binding is assigned nothing in its scope (`A2.Dtor.letd_dtor`);
  - at the end of a typed `scopeD x f` frame whose `x` still owns its
    value, a struct or an enum, in a store with no orphan (every store a run
    reaches between its steps, `A2.no_orphan`; with one, `Step.reap` is a
    step too), the frame's only step calls `f` on `x` (lent,
    the tree freed after; or moved into a struct's glue) (`A2.Dtor.scopeD_end_runs_dtor`); a panic out
    of its body with `x` owning runs it too: the frame is left at its end,
    the panic after it, and from the store the marking sweep leaves after
    that step, with no orphan, the only step is that end's call
    (`A2.Dtor.scopeD_panic_runs_dtor`);
  - A2-drop.3b, the drain, step by step. In a state the invariant holds
    of, what a typed frame's `x` owns says which step its end takes: a
    value that is no node is of the destructor type, and a node is a `Vec`
    of such values, each element a struct or an enum of that type
    (`A2.Dtor.scopeD_frame_value`, over `A2.Dtor.scopeD_typed`). At the end
    of a `scopeD x f` frame whose `x` owns a `Vec` with an element, the
    frame's only step hands element 0 to a fresh destructor binding under
    the same frame (`A2.Dtor.scopeD_end_drains`); the step after it leaves
    that binding's own frame, the element in it and the `Vec` one element
    shorter (`A2.Dtor.scopeD_drain_binds`); with no element left the
    frame's only step frees the empty `Vec` (`A2.Dtor.scopeD_end_empty`). A
    panic out of the frame's body with `x` owning a `Vec` stops at the
    frame and leaves it at its end again, followed by the panic
    (`A2.Dtor.scopeD_panic_drains`). Over a whole run (`A2/DtorDrain.lean`):
    while the frame's body is not done, every step of the frame is one of
    its body or the frame catching a panic out of it
    (`A2.Dtor.scopeD_waits`). The step after a drain step binds the
    `Vec`'s first element and nothing else (`A2.Dtor.drain_binds_next`).
    The frame's run is its elements' runs in index order, each element's
    once; a panic out of one is caught by the frame, the drain goes on
    with the elements after it, and the panic is raised again after the
    frame (`A2.Dtor.drain_runs`, over `A2.Dtor.DrainRun`: the real runs,
    with the marking sweep and the reaps between steps). What it takes as
    given is each element's own run: that the destructor's code ends is
    that code's, not the drain's. Where the run leaves the `Vec`'s slot is
    a theorem (AGORA-1175; `A2/SlotFrame.lean`, `A2/RunFrame.lean`,
    `A2/DrainFrame.lean`) for a `Vec` whose element type holds no view: in
    a typed configuration with no reap pending, the elements' runs as the
    semantics takes them (`A2.DrainRun'`, no slot premise) are
    `DrainRun`'s, every slot premise it takes holding
    (`A2.DrainRun'.drainRun`, `A2.drain_runs_typed`), and so for
    `vec_truncate`'s loop (`A2.TruncRun'.truncRun`,
    `A2.trunc_runs_typed`). A step writes a slot only if its statement may
    kill it, it is fresh, or a handle or a package a killable slot holds
    reaches it (`A2.Step.st_frame`); an element's run, whose own names are
    the slot its element is moved to and the fresh ones, starts with
    nothing of another slot's tree, no handle, view or capturing package
    in its slots, and keeps that through every step and reap
    (`A2.Step.runFrame`, `A2.Steps.runFrame`), so no slot but its own
    changes; the drain step reaps nothing before the element's `letd`
    (`A2.Mem.sweepD_twice`). For an armed drain (Agora #782: elements
    that view other bindings) it is a theorem too (AGORA-1188), from the
    typing rather than the store: once the drain step has moved the
    element out, the destructor frame left in the `Vec`'s body names
    nothing of the `Vec`, so it types with the `Vec`'s name added to its
    frozen list (`A2.CfgF.addSkipD`), and preservation keeps every
    frozen slot through the element's whole run, its destructor's call
    and the reaps after each step (`A2.Steps.frz`, `A2.Settle.frz`, from
    `preserve`'s `Frz`); a panic out of the run drops only the scopes it
    leaves (`A2.Step.panic_spine`), none of them a frozen name
    (`A2.StmtT.spine_F`). So the elements' runs are `DrainRun`'s for
    every element type (`A2.DrainRun'.drainRunT`,
    `A2.drain_runs_typedT`), and `vec_truncate`'s rounds `TruncRun`'s
    (`A2.TruncRun'.truncRunT`, `A2.trunc_runs_typedT`), in a context that
    types its hole where it is (`hKin`: no context, and the frames a run
    sits in, `A2.CfgOK.seqIn`, `scopeIn`, `scopeDIn`, `frozenIn`,
    `catchIn`, `wrapPIn`). The typed configuration these take
    (`A2.CfgOK`) is preservation's invariant without `Closed`, which no
    step needs;
  - what drops a `Vec`'s elements with no code takes no `Vec` of
    destructor values: in the context it is typed in, the `Vec` of a typed
    `vec_free` (`A2.Dtor.free_dtor_free`), of a typed change that drops
    elements, `vec_truncate`, `vec_clear` and `vec_set`
    (`A2.Dtor.edit_drops_dtor_free`), and of a typed `withElem`
    (`A2.Dtor.withElem_dtor_free`) has an element type that owns no
    destructor value;
  - the premises are satisfiable: a typed program with a destructor type,
    its destructor, a function returning an owned value of it, a `letd` of
    a struct literal and of a call's result, with `memory_safe` applied
    (`A2.DtorWitness.main_safe`, `main2_safe`); an option of a destructor
    value: the value moved into `Some`, the option bound by `letd` at its
    own destructor type, its glue (`A2.DtorWitness.main3_safe`; a further
    witness, not a new capability: A2-drop.3a's rules typed it too); and
    what the deep `Ty.holdsDtor` adds (A2-drop.3b), an enum of type
    `sum (prod DT int) int`, whose destructor value is two levels down
    under a struct of no destructor type: `letv` refuses it
    (`A2.DtorWitness.main4_letv_refused`; A2-drop.3a's one-level rule did
    not see it), and `letd` binds it at its own destructor type with its
    glue (`A2.DtorWitness.main4_safe`); and a `Vec` of destructor values, a
    destructor value pushed into it, bound by `letd` at `vec DT`
    (`A2.DtorWitness.main5_safe`: the binder's premises are satisfiable and
    the program is memory safe; the theorem does not trace its run), which
    `letv` refuses (`A2.DtorWitness.main5_letv_refused`).

  What follows from **reading the rules**, not from a theorem: that these
  binders are all the places an owned destructor value comes to rest in a
  binding (a check-out binding holds none, A2-drop.3d below). That its
  destructor then runs where the binding ends, as nurlc runs it, and
  nowhere else, is a theorem (AGORA-1176, `A2.dtor_places`,
  `A2/DtorPlaces.lean`). At every configuration a run of a `ProgOK`
  program from source code reaches:
  - a step makes a destructor frame `scopeD x f` only from a `letd x f`,
    a call's owned result of a type whose destructor is `f`, a reaped
    orphan of such a type, or a lock check-out of such a payload
    (`A2.Step.frame_starts`);
  - it leaves one only by calling `f` on `x` in its place where `x` owns
    a value, or where `x` owns an empty `Vec` or nothing
    (`A2.Step.frame_ends`);
  - a panic leaves only frames whose binding owns nothing
    (`A2.Step.panic_frames_moved`).
  The step lemmas need only that run-time forms are where execution is
  (`A2.Stmt.spined`), which every run keeps (`A2.Steps.spined`), the
  orphans' reaps included (`A2.Settle.spined`). And what a call's
  result frame does: a panic in the callee after it has set its result
  (in nurlc, where `^ v` returns at once, the destructor of one of the
  callee's own bindings) stops at the frame with the slot owning, and the
  frame, left at its end by its panic step, runs the result's destructor
  and frees it, or drains
  a `Vec` result, before the panic goes on (`scopeD_panic_runs_dtor`,
  `scopeD_panic_drains`); on the normal path the result has moved to the
  caller's binding by the frame's end, which runs nothing
  (`Step.scopeDMoved`). The runtime does this since Agora #612 (below,
  with the one difference, the order). The drain is no longer among
  them (AGORA-1171): the run the steps above compose to is a theorem.
  Each element's frame runs its destructor at its end (`scopeD_end_runs_dtor`, of a value that is no node) before the
  `Vec`'s frame is at its end again, so the elements go in index order,
  each destructor once; a panic in an element's destructor frees that
  element (its frame is a plain `scope` by then) and comes back to the
  `Vec`'s frame through `scopeD_panic_drains`, so the elements after it
  still run theirs, and then the panic goes on. `memory_safe` and the
  leak theorems cover every such run; that it is this run is
  `A2.Dtor.drain_runs` (the frame's run is its elements' runs in index
  order, each once, a panic in one pending after the frame), with
  `scopeD_waits` and `drain_binds_next` (above).
- A struct holding a destructor value is itself of a destructor type, and
  its destructor is its drop glue (Agora #616): a function of the program
  that takes the struct OWNED (`sink`) and takes it apart first thing, so
  each field is a binding of its own (`GlueOK`). A destructor that takes
  such a struct lent is refused for it (`A2.Dtor.struct_dtor_is_glue`):
  it could only free the fields with no code. In a typed program the
  glue's body is an `unpair` of its parameter whose every field of a type
  that holds a destructor value is handed to a `letd` first thing and
  assigned nothing (`A2.Dtor.glue_takes_apart`, from `unpair_typed`); its
  first step, from a store with no orphan, is that `unpair` and nothing
  else (`A2.Dtor.struct_glue_unpairs`, `unpair_forced`), and the run
  from the struct's frame's end through the glue's call to its fields
  bound is one theorem (`A2.Dtor.struct_end_unpairs`); the
  hand-overs come before anything that can panic, so each such field is
  in a destructor frame of its own, whose end runs its destructor and
  whose unwind runs it too (`scopeD_end_runs_dtor`,
  `scopeD_panic_runs_dtor`): a field's destructor that panics does not
  skip another field's. At the struct's frame's end the frame's step calls
  the glue, and the call moves the struct into it (the same step as for a
  lent destructor: the callee's parameter mode decides);
  `A2.DtorWitness.main7_safe` is a typed program with such a struct, its
  glue a function of the program checked by `FnOK`. That the fields'
  destructors run, each once, follows from these steps and the
  run theorems over nested frames (AGORA-1171): with the glue's body
  done, the fields' frames end innermost first, each running its
  destructor (`A2.Dtor.ends_run`). On a panic out of the body, each frame
  that still owns its field catches it in turn, innermost first, runs
  its end once, and raises it again (`A2.Dtor.unwinds_run`, over
  `A2.Dtor.nestD` and `A2.Dtor.scopeD_catches`). Each frame's own end, and the glue's
  code between the frames, are the program's. Taking such a struct apart anywhere else
  (`unpair`) is typed too, and is what its drop does: the fields go to
  their `letd`s. Such a struct may hold views (Agora #633): its `letd`
  arms it with what it views, of older bindings. At its frame's end it
  moves into the glue as any `sink` argument does, holding them (the two
  steps from the frame's end into the glue's body:
  `A2.Dtor.glue_kinds_end_calls`); the
  call's rule asks that it reach nothing of itself, which holds because
  a `letd` binding views nothing of its own (`DSelf`: its scope's end asks
  it, its frame keeps it, `StmtT.scopeD`; `A2.glueCall_typed`). The glue
  sees its parameter as viewing nothing, as any callee sees a parameter.
  `A2.DtorWitness.main10_safe` is a typed program with a struct of a
  destructor field and a view field of an older binding (nurlc's
  `: P { Conn c s name }`), its glue checked by `FnOK`. A struct with an
  impl beside its glue may hold views too (`ImplGlueOK`); no witness
  program is mechanized for that case.
  A struct with a `% Drop` OF ITS OWN beside a field that holds a
  destructor value has two functions: its impl `i`, which takes it lent,
  and its glue, which takes it owned, rebinds it first thing under the
  fields' glue `h` (a `letd` at `Ty.dtor h t`), runs `i` on it lent, and
  sets its result (`ImplGlueOK`, `A2.Dtor.impl_glue_body`). Nothing can
  panic before the rebinding, and from there the struct is in `h`'s
  frame: the impl runs, then the frame's end takes the struct apart, a
  frame per destructor field; a panic in the impl unwinds to that frame,
  which does the same. That is nurlc's order, the impl and then the
  fields, and the journal's on a panic. A value changes its destructor
  type nowhere else: a `letd` that binds a value of another destructor
  type is of that shape, its scope starting with the impl's call
  (`A2.Dtor.letd_retype`, from `letd_binds`; that no other rule changes a
  whole value's destructor type is read off the rules). Code that writes
  it by hand runs the impl first, the value then in the fields' frame.
  What is NOT shown is "the impl exactly once": the impl is a function of
  the program, which code may call on a value of the fields' type as
  often as it likes, and a struct taken apart and built again is a new
  value of whichever destructor type it is bound at. `A2.DtorWitness.main8_safe` is a typed
  program with such a struct, its impl and its glue functions of the
  program checked by `FnOK`.
  An ENUM holding a destructor value (an option of a `% Drop` value) is a
  destructor type too, and its destructor is its glue (Agora #632,
  `EnumGlueOK`, or after an impl of its own `ImplGlueOK`, below; a
  destructor that takes it lent is refused for it,
  `A2.Dtor.enum_dtor_is_glue`): a function that takes the enum owned and
  matches on its tag; in the arm of a variant whose payload type holds a
  destructor value the payload moves out to a `letd` first thing
  (`takel` / `taker`), whose frame runs its destructor at its end and on
  a panic, and the arms do nothing else (`A2.Dtor.enum_glue_body`). The
  other variant's payload holds no destructor value; its arm takes
  nothing and the enum is freed where the glue's parameter ends. The
  witnesses' options (`main3_safe`, `main4_safe`) are dropped by such
  glue, functions of the program checked by `FnOK`. As for a struct, that
  the payload's destructor runs once, at its frame's end or when a panic
  out of the arm stops there, is the run over that one frame
  (`A2.Dtor.ends_run`, `A2.Dtor.unwinds_run`).
  Which arm runs is the tag's test at run time: the typing does not tie
  the arm to the variant (an `ite` on `isl`), and the step does: under
  any renaming a call applies, the glue body's first step is to the arm of
  the variant the parameter holds, and nothing else
  (`A2.Dtor.enum_glue_arm`, over `A2.Dtor.isl_arm` / `isr_arm`; AGORA-1172).
  An enum with a `% Drop` of its own beside such a payload has the
  struct's two functions (`ImplGlueOK` is over a struct or an enum): its
  glue rebinds it under the payload's glue and runs the impl on it lent;
  no witness program is mechanized for the enum case. In this cut an enum
  with glue holds no views.
  nurlc writes that glue since Agora #641: `drop__<E>` is the impl and
  `drop_glue__<E>` the payloads of the variant that is there, run after
  it, wherever the enum lives. Before, a binding of such an enum ran the
  impl and never dropped the payloads, and a `Vec` element, a struct
  field or a temporary a `??` matched never ran the impl.
- A field of a destructor value, or a payload of a destructor enum, is
  lent through the type, the destructor staying with the whole value.
  Taking one out is refused: `unpair` of a destructor value whose
  destructor takes it lent, or is the glue of a struct with a `% Drop` of
  its own (one whose destructor only takes it apart is taken apart,
  above), and `takel` /
  `taker` of a payload that holds no destructor value out of a destructor
  enum (`A2.DtorWitness.enum_take_refused`), since the destructor would
  not run. A payload that holds one is taken out only where the enum's
  destructor is its glue: the statements that can bind it, `letd` and
  `assign` (`letv` refuses an owned value that holds a destructor value),
  ask it of the enum in the context they are typed in
  (`A2.Dtor.take_is_glue`, `assign_take_is_glue`). That is then what the
  enum's drop does.
  nurlc (Agora #641): a `??` arm takes a payload out of an enum the
  function owns only where the enum's destructor is its glue
  (`mem_enum_take`: a binding that owns on every path, a `sink`
  parameter, the match's temporary). An enum with a `% Drop` of its own,
  any enum held in a field of a local struct, and an enum bound from a
  call that answers per call keep their payloads: the arm is lent them,
  and one handed back out of the function that drops the enum is a copy
  the caller owns where its type can be copied, and refused where it
  cannot (`__payload_lent_of_frame`).
- A2-drop.3b: a `Vec` of destructor values is drained. `Ty.ok` admits
  `vec (dtor f u)` (`Ty.vecD`) as a binding's own type, and (Agora #607)
  as a struct's field or an enum's payload: the struct's or the enum's
  glue hands the field to a `letd` at the `Vec`'s own type, whose frame
  drains it (`A2.DtorWitness.main9_safe`: a `Vec` of destructor values
  moved into a struct, the struct's glue a function of the program
  checked by `FnOK`), and (Agora #607) as another such `Vec`'s element, at
  any depth (`Ty.nest`, `Ty.dnest`; witness `A2.DtorWitness.main11_safe`),
  and a view's element (a view owns nothing), and (Agora #755) an `Arc`'s
  payload, which the reap of the orphaned block binds at its own type in a
  destructor frame that drains it (3d below), and (Agora #755's last cut)
  a lock's or a cell's payload (`Ty.lkPay`: one that holds no cell share,
  Agora #803; before, no share at all; the check-out binds it at its own type and gives it back, and the reap of the
  orphaned block drains it, `Locked (Vec D)` below); every `Vec` in a binding's type
  has elements that own no destructor value or are of a destructor type or
  such `Vec`s in turn (`A2.Dtor.vecs_dtor_free`). Its binder
  is `letd x f r s`,
  with `f` the elements' destructor (`LetdTy`; Agora #782: `u` may hold
  views, of bindings older than the `Vec`'s, which its `letd` records up
  front, `HeldUp`: the binding is armed, `Ty.dtorViews`, a push into it
  adds no view it does not record, `StmtT.push`, and the drain revives it
  still armed, `Entry.reviveD`, each element moved out to a `letd` armed
  with those views; witness `A2.DtorWitness.main14_safe` /
  `main14_no_leak`;
  `letv` refuses the type, it holds a destructor value), so a call's
  result and a `sink` parameter of that type are handed on first thing as
  a destructor value is (`movedFirst`: into a `letd`, by `assign y
  (.var w)` into another binding of the same type, whose own binder
  answers for it, or by `unpair`), and an `inout` parameter of it is assigned nothing. (A
  struct's field of that type, which `unpair` yields in the struct's glue,
  is handed to a `letd` in the same way.) Its frame is `scopeD x f`, the same
  run-time form: what `x` owns at the frame's end says which frame it is,
  a struct or an enum (the destructor runs on it) or a `Vec`'s node (the
  drain, above). Elements go in by `vec_push` and out by `vec_pop` /
  `vec_remove x 0`, each popped one an owned destructor value (or, Agora
  #607, an owned `Vec` of them in a `Vec (Vec D)`), handed to a
  `letd` of its own. `memory_safe`, `no_leak_end` and `no_leak_panic` cover
  the drain's steps. Every `Vec` in a binding's type has elements that
  own no destructor value or are of a destructor type or drained `Vec`s
  in turn (`Ty.dnest`; `A2.Dtor.vecs_dtor_free`, `vec_elems_dtor_free`, `new_dtor_free`), and
  the rules that release elements with no code ask the first of their
  own `Vec` (`free`, a truncation, an element set and `withElem` ask
  `dtorFree`), so they release or check out no destructor value; a
  lock's or a cell's payload owns none or (Agora #755) is a destructor
  value given back by its check-out and reaped with its block, and an
  `Arc`'s destructor value, or (Agora #755) its drained `Vec` of them, is
  handed to a frame of its own (3d, below).
  (On an empty `Vec`, `vec_pop` and `vec_remove` return `None` in nurlc; the
  calculus's `pop` / `remove` panic there instead, an unwrap: a program
  that matches the option is the same program with the `None` arm taken
  before the call. The drain pops only a `Vec` that has an element.)
- A2-drop.3c: the environment of a closure or a trait object of a class
  that does not drop (every class but `dropd`, next item) holds no
  destructor value. A typed literal's environment type holds none
  (`Cross.Fits`, of every class that crosses or views;
  `A2.Dtor.pack_env_dtor_free`), and in a running configuration no
  package does, however deep it lies in a tree whose type has no closure
  of the dropping class in it (`Ty.noDropd`): in an owner's tree (a field, an element, another
  package's environment: `A2.Dtor.pkgs_env_dtor_free`) or in a block's
  payload (`A2.Dtor.blk_pkgs_env_dtor_free`), both over
  `A2.WFv.pkg_env_dtor_free`. A share an environment holds is of a block
  whose payload owns none either (3d).
- Agora #609: a closure whose environment holds destructor values is of
  the class `dropd`, and is a destructor value itself (`Ty.holdsDtor`): no
  rule that releases with no code takes it, `letv` binds none, and `letd`
  binds it at `Ty.dtor f (fn ms dropd)` where `f` is its glue
  (`ClosureGlueOK`; a destructor that takes it lent is refused,
  `A2.Dtor.closure_dtor_is_glue`). The glue takes the closure owned and
  calls its drop method first thing, a method whose interface takes the
  receiver owned (`StmtT.callcE`'s second case). That call hands the
  environment to the method's code for good (`Step.callcD`; which of the
  two hand-overs a call takes is the code's first parameter's mode, so a
  typed configuration takes the one its rule typed: `handCaseD`). The
  code takes the environment as its own `sink` parameter, and where the
  environment holds a destructor value it hands it on first thing (to a
  `letd`, or taken apart) or is itself the glue of the environment's
  type (`A2.Dtor.drop_method_code`, from `FnOK`'s `DtorParamsOK`). As
  for a struct's and an enum's glue this is a shape the typing forces;
  the frames it hands the values to end, or unwind, each once
  (`A2.Dtor.ends_run`, `A2.Dtor.unwinds_run`). The hand-over is
  the call's only step (`A2.Dtor.hand_drop_forced`: the plain call's
  rule is refuted by its own head premise, a reap by the frame having
  no orphan), and the run from it goes on into the code's body with
  the environment bound as the code's `sink` parameter
  (`A2.Dtor.hand_drop_calls`, through `sink_call_binds`). No step
  there can panic: a call's entry has no panic rule. A whole program with such a closure, made and bound, is typed
  and safe (`A2.ClosureDropWitness.main_safe`; there the drop method's
  interface is the glue's own signature); `letv` of the literal is
  refused (`main_letv_refused`). The rule's second case is not the
  glue's alone: any owner of a live closure of this class that holds
  nothing may call such a method, a consuming call, after which the
  binding is moved out and its frame runs nothing. Limits of this cut:
  the class holds no views and no cell shares and crosses nowhere (no
  subsumption reaches it, `Cross.Le` asks the same `tag`, so `dropd`, like
  `lent`, relates only to itself; what crosses
  asks a type that owns no destructor value); no trait's object is of it
  (`TraitAt` asks receivers that are not `sink`, at a bound's class).
  Such a closure is CALLED by the lending rule (Agora #651), through its
  `letd` binding or any borrow of the destructor type: `StmtT.callc`
  reads the closure type through the receiver's destructor type
  (`Ec.ty.undtor = .fn ms q`; well-formed, that is one destructor type
  over a closure of this class, `A2.ok_undtor_fn`), and the
  method's interface takes the receiver at the binding's type; the code
  is lent the environment as any closure's is, and the binding's frame
  drops it after. A program that makes, calls and drops one is typed
  and safe (`A2.ClosureDropWitness.main2_typed`, `main2_safe`; its
  method reads nothing, and there is no run theorem). No trait's method
  is called through such a receiver (`StmtT.callc_bound`). A method that CHANGES the environment (an `inout` receiver,
  the hand-over and back) is not typed for this class yet: the package
  rebuilt after the call would be assigned over a destructor binding.
- `Ty.holdsDtor` is deep (A2-drop.3b): a struct or an enum one field or
  payload of which holds a destructor value holds one
  (`A2.Dtor.holdsDtor_deep`, the definition unfolded). So a typed `letv`
  binds no owned value whose type holds one at any depth
  (`A2.Dtor.letv_owned_dtor_free`), and a struct or an enum holding one
  two levels down is bound by `letd` with its glue
  (`A2.DtorWitness.main4_safe`).
- A2-drop.3d: a view owns nothing; its payload is its lock block's (Agora
  #804: read in place, of a read guard's view type `prod (lk u) u`,
  `Ty.rview`, or owning no destructor value; a view is never an orphan to
  be nor marked `dead`, so no destructor runs from it); a lock block's
  owns none or (Agora #755, `Locked D`) is one at its top, or (`Locked
  (Vec D)`) a drained `Vec` of them, that holds no cell share (`Ty.lkPay`;
  Agora #803: it may hold `arc` and lock shares); an `Arc`'s may be one at its top (Agora #610), or (Agora #755) a
  drained `Vec` of them at any depth (`Ty.nest n (.dtor f u)`, `Ty.dnest`),
  and is then of such a type over a destructor type that holds no closure. The invariant carries it for every
  block in memory, whatever holds its shares (a binding, a closure's
  environment, another block's payload): `A2.Dtor.blocks_dtor_free`
  (`MInv.blocks`, `Blk.DtorOK`; a start built by hand must satisfy it too,
  `GlobsOK`, whose blocks of destructor values, of any kind, name
  destructors the program checked, `GlobsOK.dtors`). What keeps it: `Ty.ok` asks a lock's
  and a cell's payload type to own none or (Agora #755) be a destructor
  type, or a drained `Vec` of them, holding no cell share (`Ty.ok_lk_pay`; a
  channel's queue of destructor values is a field of a struct under its
  glue, a destructor type), and an `Arc`'s to own none or be a destructor
  type or a drained `Vec` of them, or (Agora #804, a read guard's) a view's
  type (`Ty.ok_arc_dtor`; of the blocks, an `arc` block is of the first
  kinds, never of a view's, `A2.Dtor.arc_blocks_dtor`); `arc_new`, a lock's
  and a library handle's constructor ask the same of what moves in
  (`A2.Dtor.share_new_dtor_free`), and each of them of a destructor value or
  of such a `Vec` names a destructor the program checked (`Rhs.codeOK`,
  `DeadCodes`). Of types: the payload type of every share in a binding's
  type owns none or is a destructor type or such a `Vec` (or, a read
  guard's, a view's type, Agora #804), a lock's and a
  cell's owns none or is a destructor type or such a `Vec` holding no cell share
  (`A2.Dtor.shares_dtor_free`, over `A2.Dtor.ok_payloads_free` and
  `ok_lockPayloads_free`), so a check-out binding (`withLock`,
  `withCell`), whose type is the lock's payload's, holds none, or is that
  destructor value, which the body gives no other value
  (`StmtT.withLock`'s `hna`: an `assign` to it would drop the old value
  with no code).
- Agora #755: **`Locked D`.** A lock's or a cell's payload may be a
  destructor value (`Ty.dtor f u`: a `% Drop` struct or enum, or one with
  glue) whose type holds no cell share (`Ty.lkPay`; Agora #803: before, no
  share at all; now `arc` and lock shares, as nurlc's `Locked Conn` whose
  `% Drop Conn` holds an `Arc Pool`). `locked_new` (and a
  cell's constructor) takes one (`RhsT.lockNew`, naming a destructor the
  program checked, `Rhs.codeOK`). `locked_update l f` checks it out to
  `x` (`withLock`) as before; the body gives `x` no other value (`hna`)
  and leaves it holding a `D` at its end (as before), and the scope's end
  gives it back, and nothing else: the give-back's crossing check cannot
  fail on a typed payload that holds no cell share (every destructor
  payload, `arc` and lock shares included; Agora #837,
  `A3.LockDtorWitness.giveCheck_typed`: no cell share, and no read guard,
  which no lock payload's type holds), so `Step.scopeLFail` and the
  code-less `Release.drop` are not taken
  (`A3.LockDtorWitness.scopeL_end_gives_back`, over `release_puts`; for a
  typed frame `scopeL_typed_end_gives_back`; that `x` holds a `t` is proved
  for a typed frame, Agora #805, and that the block is there and checked
  out on every reached configuration, Agora #808 below:
  `A3.reach_scopeL_end_gives_back`). A panic in the body gives it back too
  (`scopeL_panic_gives_back`: `Step.scopeLP`'s release is the give-back
  whenever `x` still owns a `D`; for a typed frame `scopeL_typed_panic`,
  `A3.reach_scopeL_panic`), where nurlc's `locked_update`, which runs
  `f` in place in the lock's memory, leaves the value there and lets the
  lock go on the unwind (AGORA-1085; before the crossing check, a payload
  that can hold a handle whose copies are one state keeps it held: A3.2,
  above). A
  body that moves the value out (to a `letd`, a call's `sink` parameter)
  hands it to an owner that runs its destructor, by the rules above.
  Agora #805 proves the binding's half for a typed frame: the run-time
  check-out frame's typing (`StmtT.scopeL`) asks that `x` is an owner (or,
  since Agora #825, for an `int` payload a plain integer binding) and
  live where the body ends (as `withLock` already asked), so at the
  frame's end `x` holds a value of the payload's type
  (`A3.LockDtorWitness.scopeL_end_owns`, `scopeL_typed_end_gives_back`),
  and at every panic point `x` holds a `t` (owned, or an `int` payload's
  integer), given back when the block is checked out, or nothing (an
  owner whose value moved to an owner that runs its destructor, or an
  integer binding holding no integer), and the release frees nothing
  (`scopeL_typed_panic`, over `Step.panic_st`, `scopeL_entry`; an integer
  the binding holds is never dropped by the release when the block is
  checked out: `release_cases`). Agora #805 asked this for a payload
  that holds a destructor value only; since Agora #825 `StmtT.scopeL`
  carries `x`'s liveness for every payload type and binds `x` as
  `withLock` does (an owner, or, for an `int` payload, a plain integer
  binding: `frame_slot`, `release_cases`), so these lemmas, and the
  give-back over a reached configuration below, hold for every payload
  type that holds no cell share (since Agora #837; before, no share), with
  no `holdsDtor` premise. Agora
  #808 proves the block's half on every configuration a run reaches: an invariant (`A3.LockInv`, `A3.reach_lockInv`,
  kept by every `TStep`: a thread's step, its marking sweep and reaps, a
  spawn, a failed spawn) says each `scopeL k t x s` frame's block is a lock
  block of type `t` checked out (`⟨t, .lock, none⟩`, and since Agora #810
  not taken, `A2.CheckedOut`), or gone, at a key below `nid`, and the
  frame is its only one on any thread, once (A3.2's mutual exclusion,
  `A3.reach_lock_excl`, `A3.Redex.frame_unique`: every operation on the
  block waits on `none`, `locked_restore` fills only a taken block,
  `A3.Step.stay`, and only a take or a check-out of a block whose payload
  is in marks one, `A3.Step.taken_stay`), whatever the payload's type. And the block is never
  removed while its frame is out: the check-out's root share outlives the
  body (`A3.reach_frame_root`, `A3.reach_frame_live`, over a second
  invariant, `A3.RootInv`, `A3.reach_rootInv`, kept by every `TStep`):
  `withLock` asks its root `a` a root binding its body does not name, and
  a step leaves the slot of a binding its statement does not name that
  holds a share (`A3.Step.keepSlot`): what a step changes is a binding it
  names, a fresh one, or the owner of a `Vec` (a change through a borrow);
  a call's inside is named apart but for its `inout` arguments, which the
  call names (the `frozen` list it lends out is no name); a call through a
  package passes its by-name captures unnamed, but only `inp` ones or
  `Vec`s (`CapsOK`, kept in memory since Agora #808 by `PkgsOK`; `A3.CapShr`,
  `A3.TypedAt.capShr`). The sweep's roots are every thread's slots, so the
  block stays. So the give-back lemmas hold of every frame of a reached
  configuration with no hypothesis on the block
  (`A3.reach_scopeL_end_gives_back`, `A3.reach_scopeL_panic`). The same
  fact gives a cell check-out's "the thread holds an owner's share", for
  every check-out of a cell's block, which no lock share names (A3.5 below,
  `A3.reach_frame_cell_owner`, `A3.reach_shareKind`, Agora #815). When the lock's last share is
  gone the marking sweep marks the lock block `dead`, its payload in it
  (`Cand` admits a lock block whose payload is in it), and the same thread
  reaps it as an `Arc`'s (`A3.LockDtorWitness.last_drop_reaps`, over
  `A2.Mem.sweepD_marks_cut`), as nurlc's last `Locked_drop` drops the value.
  The check-out keeps the lock's share alive through the body (`withLock`
  asks a root the body does not name), so the payload is in the block
  whenever its last share goes, unless `locked_take` moved it out to a
  binding of its own (a `letd`'s: `letv` takes no destructor value). That
  is the model's semantics, and the intended one: a taken block holds
  nothing (`⟨t, .lock, none⟩`), the sweep frees it with no code, and the
  destructor runs once, on the taker's binding. nurlc matches the model
  (Agora #795, fixed by github#1832): `locked_take` still leaves zero
  bytes in the slot, but the last `Locked_drop` asks the lock whether its
  value is out (`nurl_lk_taken`) and then releases only the latch, so the
  destructor runs once, on the taker's binding; `rc_take` / `rc_restore`,
  which share the design, are fixed alike (`Rc_drop` and the runtime's
  release paths skip a value whose `RC_TAKEN` bit is set). Before the fix
  the last `Locked_drop` ran the destructor a second time, on the zeros,
  and the claim did not cover a `Locked D` (or a `Locked (Vec D)` or a
  channel of `D`, whose `locked_take` the model treats the same way) taken
  and never restored before its last share goes; it now does. Witness: `A3.LockDtorWitness.main` (a
  `Locked` of a destructor value, updated through `locked_apply` with a
  closure that takes it `inout`, its share dropped: typed, `main_safe`,
  `main_no_leak`, `main_no_leak_panic`; `A3.lockDtor_claim`: `A3.claim`
  over it). As for the `Arc` witnesses, no theorem traces the run; on
  A3's threads, as on A2's, the thread that drops the last share reaps the
  lock block's payload and runs its destructor (Agora #755 item 1,
  `A3.lockDtor_reaps`, below). A cell's state of a destructor value is admitted by
  the same rules (`Ty.ok (cell t)` asks `lkPay`; a cell's block is a lock
  block, marked and reaped alike), with no witness program, and what it
  covers rests on an assumption about the library, not a result: the
  model's `withCell` gives the state back on a panic as `withLock` does
  (and, since Agora #803, hands a destructor state that fails the
  give-back's check to a destructor frame, the block left checked out, so
  a later `withCell` waits), but the real handles check their state out
  with `rc_take` / `rc_restore` (`stdlib/std/rc.nu`,
  `compiler/tests/handle_checkout.nu`), which run no crossing check and
  hold no lock: their give-back never fails, and on a panic the taken
  value is dropped by the local frame that holds it and the `Rc` stays
  empty for good, so later handle operations panic where the model's
  `withCell` has the state back or waits. The last handle's drop skips a
  taken state since Agora #795 (github#1832). That a library's handle with
  such a state behaves as the model's cell is part of the trusted base
  (phase B). `RwLocked D`'s read guard is
  typed since Agora #804 (A3.3 above, `A3.RwDtorWitness`: the view lends
  the payload in place). Still refused:
  `locked_set`
  of one is not typed (its body assigns the checked-out binding, `hna`);
  a `% Drop` value's fields cannot be written in place by the update
  (as anywhere: a field of a destructor value is lent through the type).
  `locked_restore` of a destructor value is typed since Agora #810
  (`lockRestore_dtor_typed`; refused before, while the model's restore
  could also fill a block a `withLock` had checked out, whose give-back
  would then have dropped its value with no code): it fills only a taken
  block (`Mem.taken`).
- Agora #803: **`Locked D` where `D` holds a share.** nurlc accepts
  `Locked Conn` where `% Drop Conn` holds an `Arc Pool`; the model now does
  too (`Ty.lkPay` asks a destructor payload to hold no cell share, where it
  asked no share; witness `A3.LockArcDtorWitness.main`, a `Locked` of a
  destructor value holding an `arc` share, made, updated through
  `locked_apply`, its last share dropped: `main_typed`, `main_safe`,
  `main_no_leak`, `main_no_leak_panic`, `last_drop_reaps`,
  `A3.lockArcDtor_claim`). Such a value holds no cell share, so the cell
  half of `SendCheck` holds of it (`A2.WFv.noCell_hasCell`), and its
  give-back's check (`GiveCheck`) can fail only through `NoGuard`: when
  the value reaches a read guard. nurlc refuses a guard only where it
  crosses (`% NotSend RGuard`, `stdlib/std/rwlock.nu`: a spawn, a
  channel's send), and its `mem_send_check` (`stdlib/runtime_core.c`)
  counts only handle blocks, so nurlc's `locked_with` / `locked_update` /
  `locked_apply` / `locked_await` (`stdlib/std/thread.nu`) never panic in
  `mem_send_check` on such a payload, a guard in it or not. Since Agora #837 the
  model refuses a guard in every lock's payload, crossing or not (stricter
  than nurlc for one kept on its thread, below): a read guard is a type of
  its own (`Ty.rguard`), which no lock's payload type holds (`Ty.ok`,
  `Ty.hasGuard`), so a typed check-out's value passes
  its crossing check (`A3.LockDtorWitness.giveCheck_typed`, of every
  payload type holding no cell share: every destructor payload, `arc` and
  lock shares included) and `Step.scopeLPD` never fires from a typed
  reachable configuration (`A3.reach_no_scopeLPD`, over
  `LockDtorWitness.scopeL_typed_no_scopeLPD`; at the end,
  `A3.reach_scopeL_giveCheck`). The rule stays, a total and defensive case
  of the semantics of an untyped store: at the check-out's normal end a
  failing check panics with the lock held
  (`Step.scopeLFail`), and that panic, like one in the body, turns the
  check-out's frame into the value's destructor frame at its end, the
  panic after it (`Step.scopeLPD`, as the reap's frame of a `dead`
  block), never the code-less drop (`Release.drop` refuses a destructor
  payload that fails the check while its block is checked out:
  `A3.LockArcDtorWitness.release_none`); the frame's end runs the
  destructor on the panicking thread (`fail_end_runs_dtor`: from the end,
  three steps, each the only one, the third calling the destructor). The
  block is left checked out, mirroring the runtime's held lock word; that
  it stays so is A3.2's lock invariant, not a lemma of this path (no
  `scopeL k` frame remains, `A3.Step.stay`, and `withLock`, `lockTake`
  and `rwRead` all need the payload in). These local lemmas (`release_none`,
  `fail_end_runs_dtor`) take `¬ GiveCheck` as a hypothesis, which no typed
  reachable configuration meets (above), so they describe the defensive
  rule only; no headline theorem reads them. The passing case is a lemma
  for every such payload (Agora #837): the give-back lemmas of
  `A3.LockDtorWitness` (`giveable_of`, `scopeL_typed_end_gives_back`,
  `release_cases`, `scopeL_typed_panic`) no longer assume `hasArc = false`,
  only that the payload type holds no cell share, so a typed check-out of a
  share-holding destructor payload ends in `Release.put` at its end and on
  a panic (`A3.reach_scopeL_end_gives_back`, `A3.reach_scopeL_panic`). A
  payload that owns no destructor value and holds a cell share may still
  fail the check, as nurlc's `locked_with` panics when a handle's other
  owner is kept (h340); its value, which owns no destructor value, is then
  dropped with no code. The same frame serves a `Locked
  (Vec D)` (it drains the `Vec`) and a cell's check-out (`withCell`); for
  a cell it has no runtime counterpart: real handles check their state
  out with `rc_take` / `rc_restore` (`stdlib/std/rc.nu`), which run no
  crossing check and hold no lock, so their give-back never fails; and on
  a panic the runtime's taken value is dropped by its local frame and the
  `Rc` stays empty, so later handle operations panic, where the model's
  `withCell` waits on the block left checked out (trusted base, above). A
  channel's send and a lock's or a cell's constructor that fail the check
  panic with the value in the sender's binding, whose own frame runs its
  destructor, so no failing check drops a destructor value with no code.
- Agora #755: **`Locked (Vec D)`.** `Ty.lkPay t` is `t.dtorFree || (t.dnest
  && !t.hasCell)` (Agora #803; before, `!t.hasArc`): a drained `Vec` of destructor values, at any depth,
  holding no cell share, which contains the destructor type itself (`Ty.ok`'s
  lock and cell cases no longer ask `!vecD`). The check-out binds the `Vec`
  at its own type; the body may push to it and pop from it (a popped
  element is an owned destructor value, which only a `letd` binds), and
  drops no element in place (the model's in-place drops, `free`, the
  edits `trunc` and `set` (`vec_truncate`, `vec_set`) and `withElem`, ask
  elements that own no destructor value, as for any `Vec`; `vec_clear` has
  no form of its own: it is a truncation to 0, or for a `Vec D` code the
  calculus types, `A2/DropCode.lean`); `hna` still refuses an `assign` to the binding; the
  give-back's crossing check cannot fail (Agora #837,
  `A3.LockDtorWitness.giveCheck_typed`, of every typed payload holding no
  cell share, `arc` and lock shares included; `Step.scopeLPD`, which would
  hand a failing `Vec` to a destructor frame that drains it, is never
  taken, `A3.reach_no_scopeLPD`); `locked_restore` of the `Vec` is typed (Agora
  #810: it fills only a taken block). So the `Locked D` cut's three closed
  paths cover it unchanged. When the last share
  goes the marking sweep marks the lock block (`Cand` already reads a lock
  block's type as a nest) and the reap binds the `Vec` at its own type in
  a destructor frame that drains it, element 0 first, as nurlc's last
  `Locked_drop` drops the `Vec`'s elements in index order. Witness:
  `A3.LockDtorWitness.mainV` (an empty `Vec` of `DT` locked, a value made
  and pushed through the check-out, the share dropped: `mainV_typed`,
  `mainV_safe`, `mainV_no_leak`, `mainV_no_leak_panic`, `last_dropV_reaps`,
  `reapV_drains`; `A3.lockVecDtor_claim`, `A3.lockVecDtor_reaps`). The
  run is not traced; that the body leaves the binding holding a `Vec` at
  its end and where it panics is proved for a typed frame as for `Locked
  D` (Agora #805, `scopeL_end_owns`, `scopeL_typed_panic`), and that the
  block is then there and checked out is proved on every reached
  configuration, as for `Locked D` (Agora #808: `A3.reach_frame_checked_out`).
- Agora #755: **a channel of destructor values.** nurlc's `Channel A` is a
  counted `ChImpl A`, a struct holding the queue (`Vec A`), whose drop glue
  drops the queue's elements in index order when the last `Channel_drop`
  goes, on the thread that runs it (`stdlib/std/channel.nu`; `chan_close`
  only sets the flag: receivers drain the queue). The model's channel is
  a lock block of the queue and the flag; for an element type that holds
  a destructor value that payload is the struct under its glue,
  `Ty.dtor g (prod (vec s) int)`, `g` a `GlueOK` function that takes it
  apart and hands the queue to a `letd` at its own type (`Ty.ChanOf`:
  `chan_send` / `chan_recv` / `chan_close` take either form; the plain
  `prod (vec D) int` is refused as a lock's payload, being no destructor
  type and no `Vec`). So a channel of `D` is a `Locked` of a destructor
  type holding no cell share (`Ty.lkPay`), and its last share's drop is
  `Locked D`'s: the marking sweep marks the block, the same thread reaps
  the payload into a frame of `g`, whose end calls `g`, which drains the
  queue, each element's destructor in index order (FIFO). `chan_new` is
  `locked_new` of that struct (built from an empty `Vec` and a 0, bound by
  `letd` under `g`), naming `g`'s check and the elements' destructor's
  (`Rhs.codeOK`, `chanNew_codeOK`; `DeadCodes` is over `Ty.Reaps`: a
  block's own destructor and a channel's elements'). A `chan_recv` hands
  the head out as an owned `Option s`, which only a `letd` under the
  option's glue binds (`letv` refuses a type that holds a destructor
  value), so the receiver's binding runs its destructor. A `chan_send` to
  a closed channel parks the value in a fresh lock block of the element
  type (`EvalR.chanSendClosed`, `closed_send_parks`), which the marking
  sweep marks and the sender reaps (Agora #805, `A3.TStep.closed_send_reaps`,
  above). Witnesses:
  `A3.ChanDtorWitness.main` (a channel of `DT`, one value sent and never
  received, the only share dropped: `main_typed`, `main_safe`,
  `main_no_leak`, `main_no_leak_panic`, `last_drop_reaps`,
  `reap_runs_glue`, `closed_send_parks`; `A3.chanDtor_claim`,
  `A3.chanDtor_reaps`) and (Agora #805) `A3.ChanDtorWitness.mainC` (the
  channel closed, then a destructor value sent: `mainC_typed`,
  `mainC_safe`, `mainC_no_leak`, `mainC_no_leak_panic`;
  `A3.chanClosed_claim`, `A3.chanClosed_reaps`). Agora #805: a channel's
  glue starts the queue's drain (`A3.chanGlue_drains`, any `GlueOK` glue
  of `prod (vec s) int` with `s` holding a destructor value, and
  `A3.ChanDtorWitness.glueV_drains`): its body takes the struct apart and,
  through the typing, hands the queue to a `letd w f` at `vec s` (an
  `assign` or `unpair` of it is refused), `f` the elements' destructor
  (`s = Ty.nest n (.dtor f u)`; `dfn` at the witness), whose frame's end,
  under any renaming the call applies and the queue non-empty, is one drain
  step and nothing else, element 0 to a frame of `f` of its own. Index
  order is that step taken again on the shorter queue, which
  `A2.Dtor.drain_runs` iterates for any such frame. The run from the reap's
  frame's end into the glue's body is a theorem too (AGORA-1172,
  `A2.Dtor.glue_kinds_end_calls`, any glue: `A2.Dtor.glue_end_calls` and
  `A2.Dtor.sink_call_binds`, the call's step forced): the frame's end calls
  the glue, and the call binds the payload to its one `sink` parameter
  (`BindParams`), the frame's binding left moved, where no orphan waits at
  either step. Agora #805: a receive
  of a destructor value has a witness, `A3.ChanDtorWitness.mainR` (sent,
  then received and bound by `letd` under the option's glue `ofnR`, an
  `EnumGlueOK` glue of `sum int DT`: `mainR_typed`, `mainR_safe`,
  `mainR_no_leak`, `mainR_no_leak_panic`, `A3.chanRecv_claim`;
  `recv_runs_glue`: the head handed out, owned, in a frame whose end calls
  the glue; `ofnR_takes_payload`: the glue moves it to a `letd` frame of
  its destructor). Since Agora #803 a channel of destructor values that
  hold `arc` or lock shares is typed too (`Ty.lkPay` asks no cell share): a
  send that fails its crossing check panics with the value still in the
  sender's binding (`EvalR.chanSend`'s panic leaves the store), whose frame
  runs its destructor, and a receive's check is of cells only. Not typed: a
  channel of destructor values that hold a cell share (`Ty.lkPay`'s
  `!hasCell`, stricter than nurlc), or of values holding one in a field of
  a type with no destructor of its own.
- Agora #610: **the last share's drop runs an `Arc`'s destructor, on the
  thread that dropped it.** A2's step ends with the marking sweep
  (`Mem.sweepD`): an unreached `arc` block whose payload is a destructor
  value (Agora #755: or a drained `Vec` of them, at any depth), and that
  no other such block's payload reaches (a top orphan),
  is marked `dead`, its payload in it, and its payload, and a `dead`
  block's, are roots, so what they reach is kept; every other unreached
  block is removed and its payload freed, as before. The same thread then
  reaps every orphan before anything else runs (`Settle`, part of
  `Steps.step`): `Step.reap` moves the payload to a fresh binding in a
  destructor frame at the thread's redex, whose end runs the destructor
  as a `letd`'s does (Agora #755: a `Vec` is bound at its own type, and
  the frame's end drains it, each element's destructor in index order,
  `Step.scopeDDrain`, as nurlc's drop of an `Arc<Vec<D>>`'s last share
  drops the `Vec`'s elements). While a slot's value refers to the block (another
  share, a borrow of the payload) it is kept as it was
  (`A2.Mem.sweepD_keeps`); when nothing refers to it it is marked
  (`A2.Mem.sweepD_marks`). An inner `Arc` the payload holds is orphaned
  when the outer destructor drops its share: outer first, as the
  runtime's counts. The invariant holds through the marking sweep
  (`A2.Inv.sweepD`, `A2.MemCodes.sweepD`) and the reaps
  (`A2.settle_ok`, over `A2.pres_reap`). The reaps can always be taken
  and end (`A2.orphan_reaps`: from every typed statement, at its redex;
  `A2.settle_total`: each empties an orphan and the sweep after it makes
  no new block of a destructor value; `A2.steps_step`: every step of a
  typed configuration is one of a run), so the eager `Steps` drops no
  run `Step` has. No store a run reaches between its steps has an orphan
  (`A2.no_orphan`), so a reached configuration that is not finished
  steps by a step that is no reap (`A2.progress_no_reap`), and a finished
  run has none left (`A2.no_leak_end`, over `A2.Mem.sweepD_empty`).
  Witness: `A2.ArcDtorWitness` (an `Arc` of a destructor value, cloned,
  both shares dropped: typed, `main_safe`, `main_no_leak`;
  `last_drop_reaps`: in a store where nothing refers to the block any
  more, the marking sweep marks it and the thread's next step is a reap;
  the theorems do not trace the witness's run; `A3.arcDtor_claim`: `A3.claim` over it).
  Agora #755's witness: `A2.ArcDtorWitness.mainV` (an `Arc` of a `Vec`
  holding one destructor value, cloned, both shares dropped: typed,
  `mainV_safe`, `mainV_no_leak`; `last_dropV_reaps`: in a store where
  nothing refers to the block any more, the marking sweep marks it `dead`
  at `vec DT` and the thread's next step is a reap; `reapV_drains`: the
  reap binds the `Vec` in the frame `scopeD _ dfn skip`, whose end, while
  the slot still holds a non-empty `Vec` and no orphan awaits, is the
  drain step and nothing else; `A3.arcVecDtor_claim`: `A3.claim` over it).
  As for `main`, no theorem traces this program's run: that the drain
  runs `dfn` once per element, in index order, is `A2.Dtor.drain_runs`
  of any such frame (with `scopeD_waits`, `drain_binds_next`,
  `scopeD_end_drains`, `scopeD_end_runs_dtor`), as for a binding's
  drained `Vec`. Left, each
  named in the stricter-than-nurlc list below or here: a panic no frame
  catches ends with the sweep that frees an orphaned payload with no code
  (`Steps.panic`: no frame is left to run it); orphans that reach each
  other in a cycle (no top one; arc payloads never do, a cycle needs a
  lock between them; since Agora #803 two `Locked D` payloads can form
  one directly, each holding a share of the other's lock, in a closure's
  environment, types being finite otherwise; nurlc refuses such a store,
  docs/MEMORY.md §7.7, so no program it accepts forms one), and the blocks reached only
  from their payloads, are freed with no code, where the runtime leaks
  them, running no destructor either; several orphans one step leaves
  are reaped in the order `Step.reap` picks, not nurlc's drop order. (A
  handle a dead borrow's slot still holds keeps nothing since AGORA-1158,
  so the destructor runs when the runtime's count drops to zero.)
- Agora #755 item 1: **on A3's threads too, the thread that drops the last
  share runs the destructor.** A thread's step (`A3.TStep.thread`) ends
  with the configuration's marking sweep (`A3.Cfg.sweepD`: A2's
  `Mem.sweepD` from every thread's slots and the module globals, so a
  global's block, a global `Locked D`'s too, is never marked,
  `A3.glob_not_marked`) and that thread's reaps of the orphans it marked,
  each a `Step.reap` of that thread ended by the marking sweep, all inside
  that one configuration step, before any other thread runs (`A3.CSettle`,
  A2's `Settle` on the configuration).
  When a thread's step leaves an `Arc<D>`'s, an `Arc<Vec<D>>`'s or a
  `Locked D`'s block that no thread's slot and no global refers to, and
  no payload but one of a block cut off with it (`A2.CutOff`: one no root
  refers to, no orphan to be and not `dead`, whose referrers are cut off
  too), the sweep marks it, and in the result of that configuration
  step a fresh slot of that thread owns the payload (a reap of the thread
  bound it, in a destructor frame) and the block is emptied or gone
  (`A3.TStep.last_drop_reaps`; at the three witnesses `A3.arcDtor_reaps`,
  `A3.arcVecDtor_reaps`, `A3.lockDtor_reaps`, where no payload refers to
  the block; Agora #831: a lock block whose only referrer is the view a
  read guard dropped after the lock's last share left, unreached and not
  yet swept, is covered, `A3.RwDtorWitness.guard_drop_reaps`). The reaped payload's
  addresses leave the shared part for that thread's part, the other
  threads' facts surviving it as a lock's check-out (`A3.CInv.thread_of`),
  so the destructor's reads and writes, its later steps', are of its own
  part, and race freedom is re-proven with every sweep of the step charged
  to the stepping thread (`A3.CInv.raceFree`). The reaps can always be
  taken and end (`A3.CSettle.total`, `A3.reach_thread_total`: every A2
  step of a thread a typed start reaches to an `.ok` result, at no spawn
  redex, starts one of the configuration's; a top-level step to `.panic`
  is none, as before; a spawn redex always steps too, `TStep.spawn` or
  `spawnFail` as the crossing check decides, `A3.CInv.spawn_progress`,
  `A3.ThreadSteps.tstep`, and no thread of a reached configuration is
  stuck, `A3.reach_progress`),
  and no configuration a run reaches has an orphan (`A3.Reach.noOrphan`).
  `A3.claim` and `A3.claim_made` are unchanged in statement, over the new
  step. As on A2, the theorems are of configurations and steps; none
  traces a witness's run. Exactness: a dead borrow's slot that still
  holds a handle into the payload keeps the block reached (as on A2,
  above); on A3 that slot may be another thread's, and then the
  destructor runs on the thread whose later step leaves the block
  unreached, or never if that thread never ends the slot, which nurlc's
  count would not wait for.
- So a binding's end, a drained `Vec`'s, a call's result frame and
  (Agora #610) an `Arc`'s last share's drop, through the reaped payload's
  frame (Agora #755: and a `Locked D`'s, its check-out giving the value
  back), run the value's own, outermost destructor (a drained `Vec`'s
  elements' destructors, Agora #607 / #755), and everywhere else
  that could hold a destructor value is refused (the list below), but for
  the `Arc` and lock payloads 3d names (an uncaught panic's end, a cycle of
  orphans), freed with no code. An `Arc` orphaned by a
  panic's UNWINDING (Agora #790) is reaped inside the frame that caught
  the unwinding: a destructor frame's catch (`Step.scopeDP`,
  `scopeDPDrain`) leaves the frame at its end, `seq (scopeD x f skip)
  panic`, and a `recover`'s (`Step.catchP`) leaves `catchR x m0 skip`, so
  the reap's only redex is that end's `skip`, inside the frame
  (`A2.ArcPanicWitness.frame_reap_inside`, `recover_reap_inside`). A
  panic in the reaped destructor (or in an element's, for an
  `Arc<Vec<D>>`) comes back to that frame: `x`'s frame then still runs
  `x`'s destructor (`reaped_panic_runs_dtor`), and the `recover` still
  catches (`recover_catches_reaped`; no step of a `recover` frame is a
  panic, `catchR_no_panic`), as nurlc's journal drain runs the drops
  after one that panics, inside the same frame (`stdlib/runtime_core.c`,
  `nurl_panic`). nurlc's `recover` then reports the first panic's
  message; the model's panics carry no identity, so that correspondence
  holds only trivially (the two panics cannot be told apart) and is not
  modelled. The order is nurlc's too: the share's binding is inside `x`'s
  scope, so its drop goes before `x`'s destructor in the drain, as the
  reap goes before `x`'s frame's end. The step lemmas are of any store and
  statement of their shape: the run's next step is taken from the store
  the marking sweep leaves (`m.sweepD`), and that `x` still owns its value
  when the reaped destructor's panic comes back is a premise. Witnesses
  (`A2/ArcPanicWitness.lean`, all typed, safe and leak-free on
  `no_leak_end` and `no_leak_panic`; `A3.arcPanic_claim` over all three):
  `main3`, the case nurlc runs: a `recover` of a function in which a
  destructor binding `x` scopes a panic while an `Arc` of a value whose
  destructor panics holds its last share (`main3_unwind`: `x`'s
  destructor still runs, the `recover` catches); `main2`, a `recover`
  whose function makes such an `Arc` and panics with no destructor frame
  between (`main2_unwind`); and `main1`, `main3`'s frame with no
  `recover` (`main1_unwind`), which shows the model's behaviour on an
  uncaught panic, not nurlc's: with no `recover` frame nurlc aborts before
  any drain (below), where the model runs the unwinding's frames (an
  over-approximation older than #790). The runs are not traced. That these are all
  the places is a theorem (AGORA-1176, `A2.dtor_places`, above): every
  destructor frame comes from one of them, and leaves only by running its
  destructor, unless its binding owns nothing or an empty `Vec`. The
  destructors INSIDE a value are shown for a struct's fields (Agora #616),
  an enum's payload (Agora #632) and a closure's environment (Agora
  #609), above, as shapes of the glue the typing forces plus the frames'
  steps. The runs into them are theorems (`A2.Dtor.struct_end_unpairs`
  from a struct's frame's end to its fields bound, `enum_glue_arm`,
  `hand_drop_calls`), and the fields' frames' runs are `ends_run` /
  `unwinds_run`; each hand-over in a glue's tail is a forced step
  (`A2.Dtor.letd_var_forced`, `letd_takel_forced`, `letd_taker_forced`,
  `unpair_forced`), and a glue's tail is one run: its hand-overs, its
  last statement, then its frames' ends innermost first, each once
  (`A2.Dtor.glue_tail_runs`); for a struct the whole destructor is one
  run from its frame's end to its glue's body done
  (`A2.Dtor.struct_dtor_runs`). The run of each inner frame's end is a
  premise there (a value's own destructor, `glue_end_calls`, or a
  drain, `drain_runs`), not one induction over the depth of the value.
  See Agora #542–#544, #609, #611, #616, #632.

The rules are stricter than nurlc's in these places:
- Agora #837, read guards: nurlc asks `% NotSend RGuard` only where a value
  crosses (`thread_spawn`, `spawn`, `chan_send`); the model refuses a
  guard in every lock's, cell's, channel's and `Arc`'s payload and in a
  global (`Ty.ok`, `Ty.hasGuard`), so a guard kept on its own thread inside
  one is refused here and accepted by nurlc: `locked_new [(RGuard i)] g`;
  `arc_new` of a guard and `arc_clone` of that `Arc<RGuard>`; a `% Drop`
  struct holding a guard, put into `locked_new` and updated by
  `locked_update`. (Before #837 the model typed them, but its give-back's
  `NoGuard` panicked where nurlc's `mem_send_check`, counting handle blocks
  only, does not: unfaithful either way.) And a local closure that captures
  both a read guard and a destructor value has no class (`any` holds no
  destructor value, `dropd` no guard, `Cross.Fits`), so it is refused,
  where nurlc accepts it;
- for a binding of a type whose destructor may read a view:
  - nurlc lets it gain views of older bindings; here it views, from its
    `letd` on, what the `letd` records (the value's views, and up front
    views of older bindings, `HeldUp`), and a push into a drained `Vec`
    adds only what that records (Agora #782). The cost of "up front":
    every root the binding may ever view is protected (`DtorSafe`) from
    the `letd` on, not from the push, so changing or ending such a root
    between the `letd` and the first push is refused here, where nurlc
    accepts it;
  - nurlc lets it be an `inout` argument, whose callee may give it views
    only of what the caller passed in: a view of the callee's own local is
    refused where it is given, even for a moment (#284). One shape is
    still open there: a callee that keeps a view parameter in a holder
    other than its first argument ties it to the first one (#370);
- for any binding that may own a value holding a destructor (A2-drop.3a),
  `= x v` is refused (`Stmt.assigns`), because the calculus's `assign`
  drops the old value without running code. A program moves the old value
  to a `letd`, whose scope runs the destructor at once, and binds the new
  one with `letd`. A function's owned result of such a type is set at
  most once on any path, and is of a destructor type itself that holds no
  views and no closure (its frame runs the destructor on a panic in the
  callee), or a `Vec` of such values, or of such `Vec`s at any depth
  (Agora #607, `ResDTy`): nurlc also returns a plain struct,
  enum or option that holds a `% Drop` value, and a `% Drop` value that
  holds views; here a struct or an enum holding one is its own destructor
  type, with its glue.
- for a struct whose drop takes it apart (Agora #616): its glue does
  nothing but hand its fields on (`Stmt.pureGlue`); and a struct of three
  or more fields is nested pairs here,
  each inner pair that holds a destructor value with glue of its own. A
  struct with a `% Drop` of its own beside a destructor field is not
  taken apart by hand (`unpair`): that would skip its impl.
- for a `Vec` of destructor values (A2-drop.3b), which is typed as a
  binding's own type, drained at the binding's end, or as a struct's field
  or an enum's payload, drained by the `letd` the glue hands it to (above),
  or (Agora #607) as another such `Vec`'s element, at any depth (`Vec (Vec
  D)`, `Ty.nest`): the drain moves each inner `Vec` out to a `letd` of the
  same destructor, whose frame drains it in turn (`A2.Dtor.drain_runs`,
  of each frame; the witness `A2.DtorWitness.main11_safe` / `main11_no_leak` types such a
  program and applies `memory_safe` and `no_leak_end`, it does not trace
  the run). nurlc types the
  rest too, and drops a `Vec`'s elements wherever the `Vec` is dropped, in
  index order, each running its destructor. Refused here:
  - the `Vec` as a lock's or a cell's payload when its elements hold a
    cell share (`Ty.lkPay`'s `!hasCell`; Agora #803: `arc` and lock shares
    are typed), and a channel's queue of `D` with no
    glue over the channel's state. (`Locked (Vec D)`, a cell of a `Vec D`
    and a channel of `D` under its glue are typed since Agora #755, above;
    `Arc (Vec D)` too: its orphaned payload is reaped and drained.)
  Not refused: the in-place drops (the first lemmas below are stated for
    elements that hold no views; for a `Vec` of view-holding destructor
    values, Agora #782, the `…DN_typed` lemmas hold too (AGORA-1172): each
    element moved out is bound armed with what the `Vec` views, of older
    bindings, `A2.Dtor.endOK_bind_views`).
    (`vec_free`, `vec_clear`,
    `vec_truncate` and `vec_set` of such a `Vec` — the lemmas below are
    stated for a `Vec` of destructor values, `.vec (.dtor f t)`, and (AGORA-1172)
    for a `Vec` of such `Vec`s at any depth, `.vec (Ty.nest n (.dtor f t))`,
    `letd` binding each moved-out inner `Vec` at its own type
    (`A2.Dtor.vecFreeDN_typed`, `removeDN_typed`, `vecTruncDN_typed`,
    `vecClearDN_typed`, `vecSetDN_typed`, which ask no element type free of
    views; the first lemmas are their `n = 0`) —
    and handing an element to
    a callee that changes it (`withElem`), are code the calculus types,
    each element's destructor running:
    `x` moved into a destructor binding that ends at once, whose frame
    drains it (`A2.Dtor.vecFreeD_typed`, leaving the context `vec_free`'s
    rule leaves); a loop moving element 0 out to a destructor binding
    (`vecClearD_typed`); a loop moving element `n` out while the `Vec` is
    longer than `n` (`vecTruncD_typed`), both in index order as nurlc's;
    element `i` moved out to a destructor binding that ends at once, then
    the new value inserted at `i` (`vecSetD_typed`, typed where `vec_push`
    of the new value is, and leaving the context the push leaves): the old
    element's destructor runs before the new one is stored, as nurlc's
    `vec_set` drops it. `vec_remove y i` is the calculus's `Rhs.remove`,
    bounds-checked; out of range it panics, where nurlc's `vec_set`
    answers `F`, and the new value is dropped, its destructor running,
    either way. The loops are typed in a context with no live borrow of
    the `Vec`'s elements, which is what a truncation leaves;
    `A2.DtorWitness.main6_typed` types a program with the three loops and
    `mainSet_typed` one with a `vec_set`. An element handed over is moved
    out to a destructor binding for the body and inserted back after it
    (`withElemD_typed`, witness `mainElem_typed`): a panic in the body
    reaches that binding's frame, which runs the element's destructor,
    where nurlc's element stays in the `Vec` in place and is dropped with
    it; each destructor runs once in both. The body names neither the
    `Vec` nor what the index reads, as `StmtT.withElem` asks, so the
    element goes back where nurlc's never left. That each element's destructor
    runs is a theorem about these forms, as the drain's is
    (`A2.Dtor.drain_runs`; AGORA-1172, `A2/DropCodeRun.lean`):
    `A2.Dtor.trunc_runs` (`vec_clear` is the truncation to 0,
    `vecClearD_eq`) is the loop's run as its elements' frames' runs,
    element `k` of the `Vec` as it is each time, each frame run to its
    end or to a panic that ends the loop with the elements not reached
    still in the `Vec`; `A2.Dtor.remove_binds_next`, the binding step
    moves that element and nothing else where the index has one value;
    `A2.Dtor.set_runs`, `vec_set`'s old element's frame runs to its end
    before the insert. They are stated where no orphan waits at the
    loop's own steps, which change no slot; reaps inside an element's
    frame are part of its run. Two differences from nurlc's run: nurlc
    cuts the length before it drops, so a destructor that reached the
    `Vec` would see it short (none does here: the `Vec` is not lent while
    it drops); and a panic in an element's destructor leaves the loop with
    the elements not yet dropped still in the `Vec`, which its binding's
    end drains, where nurlc, the length already cut, goes on with them
    through the journal before the panic goes on (Agora #608, #619;
    below): each destructor runs once in both, the `Vec` already short
    in nurlc's run.)
- for a closure or a trait object whose environment holds a destructor
  value (A2-drop.3c, Agora #609): a closure that captures a `% Drop` value
  by value (or a struct, an enum, an option or a `Vec` holding one) is
  typed only at the class `dropd`, bound by `letd` with its glue, whose
  drop method takes the captures to their frames (nurlc's environment
  drop glue). It crosses to no thread and into no share, holds no views,
  and its methods read the environment (a method that changes it is
  refused for this class); a trait
  object boxing a value of a `% Drop` type is refused as a trait object
  (no bound's class drops). A program whose closure changes what it
  captured keeps the `% Drop` value in a binding of its own and lets the
  closure borrow it (a capture by name: the closure is then of class
  `any`).
- for a share whose payload would own a destructor value (A2-drop.3d,
  Agora #610): an `Arc` of a destructor type (`Arc<D>`, `D` a `% Drop`
  struct or enum, or one with glue) is typed, and the thread that drops
  the last share runs `D`'s destructor (3d, above); so (Agora #755) is an
  `Arc` of a `Vec` of them, or of such `Vec`s at any depth
  (`Arc<Vec<D>>`), whose last share's drop drains the `Vec`. Still refused
  (`Ty.ok`): a `Locked` or a library handle of a `% Drop` type (or of a
  `Vec` of them) whose type holds a cell share (a library handle: the
  reap of the orphaned block asks its payload hold none), or of a type
  holding one in a field of a type of no destructor of its own (a `Locked
  D` or a `Locked (Vec D)` whose `D` holds no share is typed since Agora
  #755, 3d above: the check-out gives the value back, and the last share's
  drop reaps it; since Agora #803 one whose `D` holds `arc` or lock shares,
  above); a channel of one that holds a cell share (a channel of `D` is
  typed since Agora #755, its state under its glue, above; since Agora
  #803 of a `D` holding `arc` or lock shares); a `Mutex` guarding one (a `Mutex` guards no
  value in the model). Refused by a rule while `Ty.ok` admits the type:
  `locked_set` of a `Locked D` or an `RwLocked D` (its body assigns the checked-out binding,
  `StmtT.withLock`'s `hna`; `locked_restore` of one is typed since Agora
  #810, `RhsT.lockRestore`); an `Arc` whose
  payload holds a destructor value in a field of a type of no destructor
  of its own (a struct or an option with a `% Drop` field, or a `Vec` of
  such structs: `Step.reap` hands over a value of a destructor type or of
  a drained `Vec` of them only, `ScopeDTy`'s shapes); and an `Arc<D>` (or
  `Arc<Vec<D>>`) whose `D` holds a closure (a destructor frame's binding
  holds none). nurlc types them, and the thread that drops the last share
  runs the payload's destructor, as the model does for the typed ones, on
  A2's and (Agora #755 item 1) A3's threads (3d, above). A program that shares a
  locked resource keeps the `% Drop` value in one thread's binding and
  shares what the others need of it.
- for a spawned function's parameter of a type that holds a destructor
  value (`SpawnOK`, since A2-drop.3a): refused. nurlc moves a `% Drop`
  value to a new thread, which runs its destructor there.
- for a destructor value whose destructor takes it lent (A2-drop.3a),
  taking it apart is refused: a
  field written in place (`= . x f v`, which the calculus has as `unpair`
  and `assign`), `unpair`, and taking a payload out of a destructor enum.
  So an `inout` parameter of a destructor type is neither assigned nor
  taken apart in its callee (its fields and payloads are lent). A struct whose destructor is its glue is taken
  apart (Agora #616: `unpair`, its destructor fields going to their
  `letd`s), as Rust lets a program move out of a struct that has no
  `Drop` impl of its own; one with a destructor that takes it lent, or
  with an impl beside its glue, is not (nor is a payload taken out of an
  enum with an impl beside its glue). An enum with glue holds
  no views; and a payload that holds no destructor value is not taken
  out of an enum of a destructor type by value (it is lent).

How the runtime carries this out (`stdlib/runtime_core.c`, `nurl_panic`)
is stated here so the claim does not hide it:

- the second panic is caught by the same `recover` frame as the first;
  the drain it starts releases what the journal still holds (each entry
  leaves the journal before its drop runs, so nothing is dropped twice),
  and the `recover` reports the first panic's message — the cause;
- the drain the second panic interrupted is ended by the frame that
  catches it (`nurl__drain_unwind`): the context's drain state is reset,
  so later frees are ordinary;
- a drain is the running context's, as its journal is: the thread's
  outside fibers, the fiber's inside one (Agora #623). A destructor the
  drain runs may yield; the fiber's drain depth and its record of what the
  drain freed are exchanged with its journal around every switch
  (`nurl__rctx_swap`), so it goes on, on whichever worker it resumes on,
  with its own drain, and the fibers that ran meanwhile saw none. The
  drain loop reads no thread-local across a destructor's call
  (`nurl__drain_next`), and the jump goes to the frame read before it;
- with no `recover` frame, any panic ends the process (`abort`) before a
  drain starts, so nothing is released twice and the process's memory goes
  with it;
- a `Vec` element's destructor that panics (`Step.scopeDPDrain`, Agora
  #608): inside a `recover` extent the release of a `Vec` whose elements
  may run a destructor is itself in the journal, as a record of the
  elements still to go (`nurl_vec_drop_dtor`). The record's cursor moves
  past an element before its destructor runs, so that element is the
  destructor's (its fields are freed by the entry the destructor's
  receiver has, as a binding's are), and the drain the panic starts finds
  the record and goes on from the cursor: the elements after it in index
  order, each destructor once, then the buffer and the `Vec`, and then
  the jump (`nurl__vec_drain_resume`; a later element's panic is caught
  there, by a frame of its own, and the release goes on with the element
  after it, so the stack is no deeper for it). `vec_truncate`,
  `vec_clear` and `vec_retain` (Agora #624: once it has judged every
  element and shortened the `Vec` to the kept ones) drop
  their elements through the same record (`nurl_vec_drop_range_dtor`),
  and where the element type's drop runs code of the program's own they
  move them out of the `Vec`'s storage first, into a buffer of the
  release's own (`nurl_vec_move_drop_dtor`, Agora #709; `deque_clear` the
  same): the runtime frame's stack where they fit, otherwise the heap,
  which the record owns and frees at its end (Agora #748). A destructor
  that pushes into the `Vec` shares no slot with the release.
  Which element types may run one is nurlc's answer (`__drop_runs_code`:
  a `% Drop` anywhere inside, a library handle, a closure, a trait
  object); the others are released by a loop no panic can start in;
- a function's result, when one of the function's own bindings'
  destructors panics at its exit (the call's result frame, Agora #612):
  the result is in the journal while the bindings are dropped — a
  binding handed back keeps its registration until the others are
  dropped, and a result that is no binding (a literal, a call's value, a
  join) has a slot of its own for that window, with the ownership that
  return answers (`mem_ret_guard_push`) — so the panic's drain runs the
  result's destructor, once, and frees it. Registered only where a
  binding the exit drops may run a destructor (`__drop_runs_code`). One
  difference from the calculus, in order and not in what runs: the drain
  goes newest first, so the result is dropped before the callee's
  bindings still to go; the calculus's result frame is the outermost and
  drops it after them.

Tests: `compiler/tests/panic_in_drop_while_unwinding.nu`,
`compiler/tests/panic_in_drop_of_vec_element.nu` and
`compiler/tests/panic_in_drop_at_function_exit.nu` (clean under
AddressSanitizer and LeakSanitizer). That the journal's drain does what
`Step.scopeDP` and `Step.scopeDPDrain` do is phase C / D.

Places where the runtime does not yet do what the calculus says, each
filed: a result when a `;` defer body panics after it is set, or of raw
`s` or closure type (Agora #620).

The later fields of a struct and payloads of an enum, when an earlier
one's destructor panics, are dropped by the runtime (Agora #617): the
drop glue nurlc writes registers the parts still to go before it drops a
part that may run a destructor, so the panic's drain runs their
destructors, in order and once each. That is the run Agora #616 gives the
calculus for a struct (above: its glue takes it apart, each destructor
field in a frame of its own) and Agora #632 for an enum (its glue takes
the payload out to a frame of its own).
Test: `compiler/tests/panic_in_drop_of_struct_field.nu`.

A closure's environment is released the same way (Agora #645): its drop
method registers the captures still to go, and the environment's block,
before it releases a capture that may run a destructor, and a trait
object's drop registers its box while the boxed value's destructor runs;
the journal's elision takes the release of an environment for a call
that may panic exactly when one of the module's drop methods may (Agora
#650). That is the run Agora #609 gives the calculus: the closure's
glue calls its drop method, each destructor capture in a frame of its
own. Test: `compiler/tests/panic_in_drop_of_closure_capture.nu`.

## What a certified program can run (N.cap)

A certificate's `N.cap` (C16, AGORA-1013) is a statement about runs, not
about memory: **of the program's functions, only those of a list `L`
ever run.** The theorem (`C.caps_runs`, `C.caps3_runs`) says it the way a
reviewer can rely on: any program with the same functions at the indices
of `L`, whatever its functions elsewhere, has exactly the same runs from
the entry (A2's `Steps`), and the same interleavings of its threads (A3's
`Reach`). The kernel decides that `L` is closed under the program's names
(`C.capsOKB`): every call's callee, every `recover`'s, every destructor a
binding or a block's type hands to a frame, every call's result frame's
and every closure literal's code, in the entry and in each function of `L`.
`A2/Reach.lean` and `A3/Reach.lean` prove that such a list holds every
function any configuration of a run names, in what is left to run and in
what memory holds, and that a step reads the program only there
(`A2.fns_step`, `A2.step_agree`, `A3.TStep.fns`, `A3.TStep.agree`). They
are layers over A2 and A3: no rule changes, and no theorem's statement.

What the functions of `L` do outside the program's memory is not a step
of the model: the library's calls are A2's constructs. A certificate reads
it off the core IR's calls, through the library's bodies, down to the
runtime functions, each classed by `stdlib/caps.tsv`. That table, that
reading, and the binary doing what its model does (`M.safe`, phase D) are
the claim's trusted rows (`caps-table`, `caps-attribution`, `caps-binary`),
and every `unsafe` place of the program is one more. The claim's sentence
says what the program can do and what it never does; the theorem says
that nothing outside `L` runs.

**The entry is `main`.** A certificate's claims are about the runs of a
call of `main` from the empty store (`A2.emptyMem`). Code the binary runs
outside that call is in none of them, so a program that has any is not
certified (AGORA-1068):

- a module global set at start by a function: the start-up code calls the
  function before `main`. The core IR says so (an `init` record), and the
  reader refuses it (`C.Elab.topLineOk`) until the start sequence is the
  term's (A3.6 has the rules);
- a handle type of the program's own with a copy, share, trace or
  thread-crossing hook: the compiler calls the hook where a value is
  copied, traced or sent, and the core IR has no statement for that call.
  nurlc marks the type (`k` on its `ty` line), and no function with a
  value of it is read (`C.Elab.dName`);
- an `unsafe` function of the program's own: its body is vouched for, not
  proved, so the term holds a stub in its place (`C.Elab.unsafeOk`, a
  conditional certificate) and every claim is `assumed` on that function's
  rows.

## What a certified program computes (F.model)

A certificate's `F.model` (AGORA-1022, spec `spec.program-cert.2` §7 F1)
is to say: **the program's computation is described exactly by the
functions of its `Model.lean`**, each a pure Lean function of its
arguments, derived from the program with a proof that it is the
program's. Everything a certificate later says of what a program does
(contracts, defined behaviour, the arguments of its foreign calls) is said
of that model, so the model must be the program's by proof, never by
reading.

**What is proved today: the deep layer, for integers.** It is a layer over
A2: it gives A2's computations their values and reuses A2's safety
theorems. A2 changed once for it (AGORA-1117: a fresh `Vec` of numbers
may hold any list of them, `A2.NewEls`, so a library call's string has its
bytes, and a static text holds its own bytes); A2's lemmas were proved
again over the new rules, and its headline theorems (`A2.memory_safe`, the
leak theorems) keep their statements, now of those rules.

- *The operators.* `F/Ops.lean` writes each integer operator of
  `docs/spec.md` §6.1 once, over `BitVec`: `+`, `-` and `*` wrap at the
  operand width; division and remainder by zero panic, and so do signed
  `MIN / -1` and `MIN % -1`; signed division truncates toward zero; a shift
  count that is negative or not below the width panics and is never
  masked; `>>` is arithmetic for a signed operand and logical for an
  unsigned one; a comparison is signed or unsigned by its operands' type
  (`F.BinOp.run`, `F.UnOp.run`). The functional model is held to this
  table.
- *The values.* A2 says that a number was computed, not which:
  `A2.Expr.any`, any number. `F.VExpr` names the computation, and erases
  to the very expression the translator emits (`F.VExpr.erase`); every
  number the evaluator computes is one A2 allows (`F.VExpr.eval_sound`).
- *The evaluator.* `F.run` is a total function with fuel: it ends in a
  store, or in a panic with its reason and the store the unwinding left, or
  says the fuel ran out, or that the store does not hold what the
  statement reads (a well-typed program's always does). A run it computes
  is a run of `A2.Steps` of the erased statement, to the same store or the
  same panic (`F.run_ok_steps`, `F.run_panic_steps`), so A2's memory-safety
  and leak theorems hold of it as they stand (`F.run_no_leak`,
  `F.run_panic_no_leak`).
- *A checked operator's panic point.* A2's expressions cannot panic, so the
  erasure puts the point where a division, a remainder or a shift may
  panic before the statement that computes it (`F.guard`): the model has
  the unwinding the binary takes there. The ordinary core IR
  (`nurlc --emit-core`) does not name the operators, so its A2 term has no
  such point and says only that a function may panic somewhere; the values
  core IR (`nurlc --emit-core=values`, AGORA-1021), which this release
  emits and the functional model reads, names each operator and its
  operands' type, and the translator's term of it puts `F.guard`'s point
  before each checked one (`div`, `rem`, `shl`, `shr`).

**Its limits, stated with the claim.** The evaluator covers bindings of
numbers, of structs and enums built from numbers, and of `Vec`s of those
(`F.VRhs`: built, read by field or by index, matched by value, pushed and
popped; a match on the other variant, a read past the end and a pop of an
empty `Vec` panic as A2's do, `F.VRhs.eval_sound`; a scope's end frees
what it owns, `F.dropAlloc`), assignments, `if`, `while`, sequences, `panic`, and blocks,
loops and exits (an exit agrees too: A2 reaches it and the frames of the
scopes it leaves end in the same store, `F.ExitRun`), and calls of the
program's functions with `in`, `sink` and `inout` parameters (a call
unfolds as A2's does: `F.callStmtV_erase`), on one thread. A lent `Vec`'s
length is read through its handle (`F.nodeOf`, sound against A2's
`VecOf`), when the `Vec` is held at the top of an owned binding. Not yet:
an index read or a view through a borrowed `Vec`, the length of a lent
`Vec` nested in another value or held in a shared block, closures and trait objects, destructors, `recover`, a
checked operator in an `if` or `while` condition (only a binding's or an
assignment's right-hand side has its panic point in the erasure); the
evaluator says it is stuck there and never guesses. The generated
`Model.lean`, one function per NURL function, and the per-function link
`model_f_eq` to the evaluator (spec F1, parts 2 and 3) are generated from
AGORA-1021's value-carrying core IR by `nurl-cert fmodel`
(`packages/nurl-cert/src/fmodel.nu`, helpers `F.op2`, `F.op1`,
`F.Outcome.ret`): for a program in the subset it writes the certificate
translator's own terms (`packages/nurl-cert/src/tolean.nu`): `P`, the A2
term of the values IR, and `VP`, the same translation in its values mode,
whose erasure is `P` by `rfl` (`vp_erase`, AGORA-1111: `F.VExpr` mirrors
`A2.Expr` constructor for constructor, so a values term differs only at
its value sites; a print is an event, `F.VStmt.outs`/`.texts`/`.outv`, that
erases to the reads the call makes); then one readable `Model.<f>` per
function (Lean `do` code over the operator table, a loop a bounded
`for`), and `model_main_eq`, that `F.run` of `main` ends as `Model.main`
says, checked by the kernel (`decide +kernel`, axioms printed). A
program whose term holds a construct the value layer does not run (A2's
`Rhs` and `Stmt` less `F.VRhs` and `F.VStmt`) is refused by name before
anything is written. `tools/ncore/fmodel.sh` runs it over the certify corpus, with the
selftest's four kinds of mutation (an operator, a constant, a branch, a
loop cut to one round), each refused somewhere. What a program prints is
part of the claim: a print is an event (`F.runO`, `F.runO_fst`; the
model's `F.M` keeps its output across a panic). A print is taken to write
all of its text. The runtime's printers discard what their writes answer;
libc's puts answers EOF on a write error it detects, but a program that
drops its answer, and output stdio buffers past the call, go unchecked; and
the model has no such outcome. So the claim's sentence says each write is
taken to complete. Today it covers numbers,
`Vec`s of numbers at the library's interface, `if`, loops with `break` and
`continue`, early returns, calls, a function that calls itself (its model
takes a depth, which its callers give as `2 ^ 64`), and the runtime's
printers, structs of numbers (a Lean structure `Ty.«Name»` with the
source's fields) and options of them (`Option`, matched by `isSome`; an
enum's payload read by a match that lends it, `F.VRhs.getl`/`getr`), and
texts as the bytes they hold (`List Nat`): a literal, a join
(`nurl_str_cat`, `cat3`, `cat4`), a copy (`string_from`), a length
(`nurl_str_len`), a text lent to a function (a view of the whole of an
owned text, `F.VRhs.view`, whose bytes are read through the buffer the
view names, `F.dataOf`) and a print of a text a binding holds
(`F.VRhs.text`, `F.VStmt.outv`; A2's fresh `Vec` of numbers may hold any
bytes, `A2.NewEls`, and a literal holds its own, `Rhs.slit`, AGORA-1117);
`examples/collatz.nu`, `fizzbuzz.nu`, `gcd.nu`, `digits.nu`,
`recursion.nu`, `points.nu` and `greetings.nu` among the proved programs,
the others counted by reason (the last full run: 17 programs proved, 131
not modelled, 0 refused by the kernel; the selftest refused 105 mutants
of all four kinds). The harness also runs each proved model against
its binary (Lean's `#eval` of `Model.main`, the binary with stdin empty):
the bytes printed and the exit status must be the same (the last full
run: 17 of 17 agree). A difference fails the run, as a refused proof does.
On each proved model it also states a first F.defined (AGORA-1023):
`main_defined`, that main's run ends and not with a panic, from
`model_main_eq` (main takes no input, so its one run is the program's;
the kernel decides it on `Model.main`). A model that panics is reported,
not claimed (the last full run: 17 of 17 proved). Its first step, the list
of panic points with no reasoning about values, is `nurl-cert panics`
(panics.nu): every inline check (division, remainder, shift, float to
integer, a capture's taken check) and every runtime call nurlc answers
can panic (`--may-panic=`), in each function main reaches, with its
chain from main; what is reached is over-approximated, so a point a run
reaches is never missing. It is not a theorem: the harness holds it
against the model (no point listed and a proved model: main_defined must
be proved; a binary that panics: a point must be listed). Step 2 and
F.term for a program with no input: the program reads no external input
(every runtime call a proved model makes is one the model computes: the
prints, `nurl_print`, `nurl_println`, `nurl_print_int`, `nurl_println_int`;
a text's join, `nurl_str_cat`, `nurl_str_cat3`, `nurl_str_cat4`; its copy,
`string_from`, `nurl_strdup`; its length, `nurl_str_len`; a number's
digits, `nurl_str_int`; none of them reads stdin, the arguments, the
environment, a file or the clock, and any other call is not modelled), so
main's one run is the program's, and `main_defined` discharges every point the list holds
and says the program always finishes. The harness reports both per
program (the last full run: 7 points in 5 programs discharged, F.term
for 17 of 17). Not done yet: a proof per point for a function's every argument
(a program that reads input), and F.term beyond that one run. An immutable binding of a literal, and a
literal handed to a view parameter, is a static text in F as in A2
(`VRhs.slit`, AGORA-1252; a mutable binding gets a copy, as in A2;
F's
stores carry static blocks, `F.SInv`, and are swept as A2's are,
`F.sweepS`). A literal handed straight to a raw-text `sink` parameter is
handed nurlc's copy (`__nurl_sinkstr`), which F's term makes a fresh text
of the literal's bytes (`VRhs.text`, AGORA-1285); F.model does not yet
model a function with a `sink` or `inout` parameter, so no model of such a
program is claimed. A function whose body binds one literal or several, copies one, makes an
empty `Vec` or pushes to one beside one, binds one inside or beside a loop,
calls itself, or calls a function (one that binds a literal too) beside one,
once or more (AGORA-1296: each literal's sweep
frees only its own block, `F.sweepL_view_alloc`, the store's blocks split
at its next fresh address, `F.BlkSplit`), has its equation for every argument (AGORA-1283): it takes the store's blocks as premises,
none at or above the next fresh address and none owning an address at or
above it, and the sweep at the binding's end frees nothing the store had
before (`F.sweepL_slit_alloc`), so `F.Frame` holds; its own equation runs it
from a store with no blocks. A function that calls one such function in straight-line
code has its equation too (AGORA-1296): it takes the same premises and
hands them on at the call, and after a call a bound the callee's frame
gives of `nv` decides the caller's next step (`F.ite_lt_pos`; before it, an equation with a call was generated
but not proved). Not yet: an
equation for a body with a fresh text beside a literal, or for one that binds a view of a buffer, a view of part of
a text, a text's bytes compared or searched, a struct that holds
a `Vec`. A certificate bundle states it with `nurl-cert certify
--model` (`F.model`, `docs/dev/CERTIFICATE.md` §1c): Model.lean adds
`pv_cert`, the verified checker's verdict on `P` (`C.certOK2B`), so M.safe
and M.leak hold of the very program the model runs. Each function besides
`main` whose parameters and result are numbers has its equation for every
argument in its parameters' ranges, `model_<f>_eq`: a run of it from a
store of its arguments that ends within `2 ^ 63` units of fuel (one a
loop's round or a call, `F.step`) ends as its model
says (`F.EndsAs`: a run out of fuel claims nothing). It rests on the
function's body lemma `«f.body»`: from any store that holds its arguments
at a base `b`, its result's slot empty and nothing above, its body's run
relates to its model by `F.FnRel` (the model's number in the result's
slot, or the model's panic; the output; and `F.Frame`: nothing below the
result's slot or above it changed, no address of the heap it began with).
A loop steps by `F.loop_agree` (its rounds `«f.iterN»`, over a relation
`«f.RN»` of the loop's store and the model's state); a call steps by the
callee's body lemma at the call's base (`call_step`); a function that calls
itself is proved by induction on the fuel (`«f.P» k`, at any model depth
from `k`: its own call runs on less fuel). Not yet: an equation for a
function with a loop that holds a call, a loop or a return, for one that
calls one without an equation, or for one whose parameters are texts,
structs, options or `Vec`s; mutual recursion (no model). Over that corpus
the equations of loops and calls (`gcd`, `collatz`, `palindrome`, …) and of
recursive functions (`fact`, `fib`, `pow`, …) are proved; a recursive body
peels its fuel one call at a time, since the evaluators spend fuel only at
a loop's round and a call (AGORA-1296). The heaviest probes, too slow for
the corpus, are in `tools/ncore/fmodel_heavy/`, run on demand. The harness bounds
an equation at `FMODEL_EQ_TIMEOUT` seconds (900 by default). In CI it is
120, so CI reports the recursive ones as not proved within that bound
rather than gating on them. `tools/ncore/fmodel.sh` reports the generation
time, and the proof time per program and per equation. Floats are `not-claimed` (Lean's `Float` does not reduce in the
kernel); a whole concurrent program's `F` claims are `not-claimed` in the
first version.

## Trusted base

Even when every phase is done, these remain trusted rather than proven
(the same list as `docs/MEMORY.md` §6.4, minus what B–D remove):

- the proof assistant's kernel;
- `unsafe` functions outside the standard library — each vouches for
  itself;
- `unsafe % Send` / `unsafe % Sync` assertions outside the standard
  library, on types whose safety the compiler cannot see (a positive
  marker stops the derivation; every other marker only adds checks, so a
  safe module may write it — `docs/MEMORY.md` §3);
- the `in`, `sync` and `nocapture` claims of foreign declarations outside
  the standard library (`sync` is a data-race claim about C code);
- `nurlc --unsafe-report` lists all three, one `file:line` each;
- until B: the standard library's own marker assertions and foreign
  claims, in both directions — each `% Send` / `% Sync` it writes, and each
  `% NotSend`, `% NotSync` and `% Frozen` it must not leave out
  (`% Frozen RGuard {}` in `stdlib/std/rwlock.nu`: what a read guard lends
  is read-only);
- the DRF-SC theorem of the C11 / LLVM memory model: a program none of
  whose sequentially consistent runs has a data race behaves as under
  sequential consistency (Boehm & Adve, PLDI 2008; Batty et al., POPL
  2011). It is cited, not mechanized. It applies because safe NURL's
  `Atomic` operations are all `seq_cst` (`nurl_atomic_i64_*`) and its
  locks are the runtime's. The counts of the library's shared handles are
  `seq_cst` too on every target, each access one atomic instruction (`nurl_rc_share`,
  `nurl_rc_release`, `nurl_arc_share`, `nurl_arc_release`,
  `nurl_arc_downgrade`, `nurl_arc_weak_release`,
  `nurl_atomic_i64_inc_if_live`); a release is several of them with a
  decision between, and that decision is proven for every interleaving of
  them (`B.arc_sole`, `B.rc_sole`, `B.arc_step_live`, in
  `B/ArcSteps.lean`; AGORA-1065: the release used to decide on two
  `acquire` loads of words that could not say it, and freed a block under
  a live `Weak`, `B.old_two_loads_free_under_a_weak`; `nurl_rc_release`'s
  load was `acquire`, and on Windows a volatile read no ordering covers). A scalar module global is read and written with
  relaxed atomics, which DRF-SC as cited does not cover: for those words
  the claim does not appeal to it (A3.6, *Scalar globals and relaxed
  atomics*: the model's atomic operations answer any number, so the proof
  holds for every value such a load returns, and each access is atomic);
- the standard library's summary boundary is tracked in [`B/SUMMARIES.md`](B/SUMMARIES.md)
  (generated from `B/Summaries.lean`, AGORA-1014; it holds the current counts). At the AGORA-1015 milestone 24 operations had a Phase B model (the nine
  `Vec` operations, three on a view, `slice_byte` among them, the six `String` operations,
  `string_push_char` among them, the six channel operations: AGORA-1015), and
  each row holds a refinement (`B.Refines`): from related states the model's run of the library
  code does not go wrong, the A2 form the row shows runs, and the results are related (`proved`;
  the table does not typecheck with a `proved` row that holds none, and a row with a model and no
  refinement is `model`, a premise of every certificate that uses it: no row is today). The heap of
  the model and A2's allocation map are related by a map from A2's addresses to the model's blocks
  (`B.Sim`): the two do not have the same addresses, as A2 gives a `Vec` its control and buffer
  addresses when it is made, the runtime allocates the buffer at the first push, and Phase B's
  model has the control block as a value, so its heap holds the buffers only. Under it A2's
  leak freedom is the model's (`B.Sim.no_leak`): of the buffers and a channel's block; the
  control block's own allocation (`vec_new`: 24 bytes) and release are not in the model. A call
  that does not return is in both (AGORA-1081): `vec_reserve`'s size checks, the count `len + n`
  and the byte size of the capacity the growth rounds it to, are the model's (B8's `reserveZ`),
  and the form the translation writes for it has their panic as its other arm (`.ite .any … .panic`,
  from the store as it was: the checks run before anything changes), so a `recover` around a
  reserve is checked on the panic's path too (`B.vec_reserve_refines`). A push's or an append's
  growth (`vec_push__`, `string_from`, `string_push_str`) has no check and no panic: its count is
  of elements that exist, and so its byte size is below `2^60` (`B.growTo_bytes_fit`, for counts
  of memory below `2^58` bytes). No row's operation runs a caller's closure; one that did would
  state its refinement with a closure that may panic at each call, as B11 does.
  What a refinement does not say: that the relation holds along a whole run. The theorems are one
  call each, and composing them is phase D's: between two calls the program's own code runs, and
  what it does to the same blocks is code nurlc writes, not the library's. A binding's scope end
  frees a node in A2 (`Frees`, whose drop of the elements `B.dropVals` imitates) where the binary
  runs the drop glue nurlc emits and `nurl_vec_drop`; a move, a `sink` handover or a field store
  of a handle is a store of the binary's that A2 reads as a change of slots. The handles B9's
  model counts (`B.RcInv`) are the store's shares only through that code. So the relation at the
  next call, from the one at the last, is a statement about the compiled program between them:
  D4 (`D/Tie.lean`) relates such steps of one frame to the binary's path model one operation at a
  time, and does not yet compose them into a run; a whole run's `B.Sim` waits for that; that the form in the row is the one the translation writes (the translator's, trusted; a form
  is the call's own statement, not the reads and operand statements the translation writes around
  it); and,
  for a `String`, anything of its bytes (A2's node for a string is a list of numbers that stands
  for no content, so the number `string_len` binds in A2 and the length of `string_data`'s view
  there are A2's own, not the model's: `enc-numbers`).
  The runtime's text primitives over libc's `strlen` and `memcpy` are `proved` (AGORA-1164,
  `B/StrRt.lean`): `nurl_str_len` counts a text's bytes, every read inside its block
  (`B.nurl_str_len_refines`); `nurl_str_cat`, `nurl_str_cat3`, `nurl_str_cat4` and `nurl_strdup`
  copy their texts into one fresh block, NUL-terminated, or answer the runtime's shared empty
  string (a static block) for an empty result, the sources as they were (`B.catM_ok`,
  `B.nurl_str_cat_refines`, …). Its comparisons over libc's `strcmp`, `strncmp`, `memcmp` and
  `strstr` are `proved` too (`B/StrCmp.lean`): `nurl_str_eq` answers 1 exactly for equal texts,
  `nurl_str_cmp` their lexicographic order, `nurl_str_starts` / `nurl_str_ends` 1 exactly for a
  prefix / suffix, `nurl_str_find` the first offset of the needle or -1, every read inside the
  texts' blocks and memory unchanged (`B.strcmpM_ok`, `B.strncmpM_prefix`, `B.strEndsM_ok`,
  `B.strstrM_ok`, `B.nurl_str_eq_refines`, …). The printers are `proved` (AGORA-1169,
  `B/RtOut.lean`): `nurl_print`, `nurl_println`, `nurl_eprint` and `nurl_eprintln` write exactly
  the text's bytes (and the newline), every read inside its block (`B.textOutM_ok`,
  `B.nurl_print_refines`, …); the four `_int` printers write the number's decimal text from a
  buffer on the C stack and read nothing of the heap; `nurl_str_int` answers one fresh block of
  the number's decimal text and its NUL, every other block as it was (`B.intStrM_ok`,
  `B.nurl_str_int_refines`); `nurl_str_float` (AGORA-1187) one fresh block of the text its
  formatter makes of the double and its NUL, proved of any text with no NUL, so of every
  spelling the formatter writes (`B.textStrM_ok`, `B.nurl_str_float_refines`), and
  `nurl_argv_get` one fresh block of the argument's text, of any text the process was given
  (`B.nurl_argv_get_refines`); `nurl_argv_count` the number of arguments, heap unchanged
  (`B.nurl_argv_count_refines`); `nurl_read_file` one fresh block, through `nurl_alloc`, of the
  file's bytes and a NUL, its text the bytes up to the first NUL, every other block as it was
  (`B.textJunkM_ok`, `B.nurl_read_file_refines`; on an open or read error the runtime ends the
  process, so a run past the call is one where it returned); `nurl_read_line` the same of a
  line of stdin (`B.nurl_read_line_refines`); libc's `puts` `nurl_println`'s write
  (`B.puts_refines`); and `slice_of_str`
  (`stdlib/core/slice.nu`) the text's pointer and its length, every read inside its block,
  heap unchanged, a copy of the view it is handed (`B.slice_of_str_refines`). The standard
  library's `string_new` and `string_with_cap` (AGORA-1306) make an empty string, a fresh buffer
  with its NUL in the first cell (`B.strFresh`, `B.string_new_refines`), `string_with_cap` with
  room for its count and the NUL, or the count or size check's panic before anything changes
  (`B.string_with_cap_refines`); `string_eq` answers 1 exactly when both strings hold the same
  bytes, NULs among them, every read inside their buffers (`B.memcmpM_cells`,
  `B.string_eq_refines`); `string_push_int` appends `nurl_str_int`'s text by `string_push_str`'s
  append and releases it, the model's heap one block longer that is not live
  (`B.string_push_int_refines`); `string_substr` (AGORA-1187) holds its window into the string's
  length and runs `string_from`'s copy over it: a fresh buffer, the window's bytes read inside the
  string's length, and the NUL, the string as it was (`B.string_substr_refines`);
  `string_to_lower` and `string_to_upper` write each byte of the string mapped (ASCII letters to
  the other case, on the byte's low eight bits) into a fresh buffer and seal it, every read
  inside the string's length, the string as it was (`B.mapAt_ok`, `B.string_case_refines`,
  `B.string_to_lower_refines`, `B.string_to_upper_refines`).
  `slice_index_unquoted` (AGORA-1312) answers the first index of a view at or past a number
  whose byte is the quote, a backslash or a control byte, or -1: the model reads the view's
  cells from there one at a time, each inside its live block, and stops at the first such byte
  or at the view's end, and A2 reads the view (live, where it is typed) and binds a number
  (`B.unqScan_ok`, `B.slice_index_unquoted_refines`). What is proved is the model and its answer;
  that the library's sixteen-byte `nurl_v128_ldn` scan reads only those cells and answers as the
  model does is its trusted SIMD contract. `string_from_slice` (AGORA-1312) holds its
  window into the view's length as `string_substr` holds one into a string's, and copies it into
  a fresh buffer of exactly its length and the NUL (the packed layout), every read inside the
  view, the view's block as it was (`B.stringFromCap`, `B.string_from_cap_agree`,
  `B.string_from_slice_refines`).
  `nurl_str_to_int` is `proved` (AGORA-1170, `B/StrToInt.lean`): it
  is NURL code now, not libc's `atoll` (whose answer ISO C leaves undefined out of range), and
  every read of its scans is inside the text's block, at or before its NUL (`B.strToIntM_ok`,
  `B.nurl_str_to_int_refines`). 4 runtime primitives are `assumed`: `thread_spawn_owned`,
  `thread_join` and the allocation counters. A `model` or `assumed` row appears in the ledger and
  the premises of `M.safe`, `M.leak` and (for a threaded program) `M.race` in every certificate that
  uses it.
  `formal/Check.lean` proves in the Lean kernel (`decide +kernel`) that every intrinsic of
  `C.Elab` has a row, and that every row names one;
- **Phase D (LLVM drop paths, AGORA-1017):** `D/Path.lean` proves that any CFG accepted by
  `D.checkCFGs` never double-frees, never uses a released block, never frees or hands on a borrowed
  parameter, never leaks at return, and drains every live owned block once on panic
  (`D.checkCFGs_sound`), and that no finite run of it takes a failing step (`D.checkCFGs_prefix_sound`);
  `D/Tie.lean` relates single frame operations to A2's `DropSlot`, `exitScopes`, and panic unwinding
  (`FrameRel`, `tie_dropSlot`, `tie_exit_scopes`, `tie_panic_accepted`, `tie_frame_end_no_leak`):
  per-operation lemmas for canonical operation sequences, composed with a function's graph only for a function with an embedding
  record, and only for a run of its body that ends normally (`D.Tie.FnEmb.Holds.sim`,
  AGORA-1100); for any other function the correspondence between its graph and its A2 body is the
  extractor's, and trusted (AGORA-1072; the D section above says what is and is not stated).
  Every bundle nurlc compiled saves `Program.ll`. `Drops.lean` is in the bundle only when at least one
  own function's drop paths were extracted and Lean proved `Cert.drops_safe` for them; otherwise the
  bundle has none, and those functions' `binary` says why.
  What remains trusted on the Phase D path: the pure-NURL LLVM-to-`D.FnCFG` extractor
  (`llvm-path-extractor` in the trust ledger, re-run by `verify` and tested by `tools/ncore/tv/selftest.sh`
  and the certify corpus), which fails closed (`binary: unsupported` with `binary_reason` for a function
  outside the fragment it reads; what it decides with, owning types, summaries and an own function's
  definitions, it reads from `Program.core`, AGORA-1067), and LLVM's lowering from IR to machine code, the linker, the C runtime,
  and the operating system.
