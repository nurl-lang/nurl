# A2 — a lent parameter changed in place (`Fn.thru`, AGORA-1316)

## Status

Stages 1, 2, 3a, 3b and 4a have landed (below); the rest of 4, and 5, are
to come. Each
lands with its full proof, and none weakens a theorem. In place:
- `Fn.thru`, `Fn.thruOn` (the entries that name a lent parameter), and
  `thruOK`: a `thru` parameter is lent, of an owning type that holds no
  views, stored into no `inout` parameter (`outHolds`) and lent by no result
  (`lends`, `rholds`);
- the callee's view `sigCtxT` (`sigCtx` when `thruOn = []`, `sigCtxT_nil`),
  in which `FnOK` types the body; a result or an `inout` parameter's end
  keeps no view of a `thru` region (`FnOK`'s `isOutRegion`), since the
  caller's view of the result (`callRes`) records none;
- `ThruCanDo`'s case for a region of owning type, and `RegionSpared` stated
  as what its users need (a region's handles spared);
- the lift of a callee body whose changes go through a `thru` region (stage
  3a, below): `RSetup.StmtT.ren` holds for a setting with changed roots
  (`RSetup.T`), and the call's setting `callS` substitutes each `thru` region
  by its argument;
- the call (stage 3b): `CallT` asks `ThruCallOK` of the callee and each
  argument (`thruOK`, no call into through-changing code, no kept view,
  `ThruArgsOK`), and preservation holds for such a call (`callCase`, with
  `CallH.typedT`, `CallH.invT`, `CallH.keepT` and `CallH.heldZT`). The
  checker's deciders (`fnOK2B`, `callB2`, `implementsB`, `dtorOKB`) still
  refuse a `thru` function, as `DtorOK`, `Implements` and A3's
  `DupFn`/`LockFn` ask `thruOn = []`, and the translator puts no parameter in
  `thru`. Nothing changes for any program today. The rule is met:
  `A2/ThruAddWitness.lean` types `add` below and its call on an owner.

## The program A2 cannot type

In NURL a plain parameter is a borrow its callee may change in place: a
`Vec`, `String` or struct handle is a pointer to a control block, and the
callee's `vec_push` through it is seen by the caller's owner.

```
@ add ( Vec i ) a → v { ( vec_push [i] a 1 ) }
@ put ( Vec ( Vec i ) ) t → v {
    : ?( Vec i ) o ( vec_get [( Vec i )] t 0 )
    ?? o { T a → { ( add a ) } F → {} }
}
```

nurlc accepts `put`: `a` is a part of `t`, nothing else views it, and the
push lands in `t`'s element. A2 has two parameter forms for a change, and
neither fits:

- **`inout b`** renames the callee's parameter to the caller's variable
  (`BindParams.inout`), and its changes step on that slot as an owner's
  (`Step.push` needs `⟨true, .node …⟩`). `canDo.ownSlot` makes every
  `inout` mode own its slot. The caller must hand an owner (`paramOK`,
  `canDo`), and `a` above is a borrow (`.getr` of a lent option).
- **`.inp`** is `rootb`, frozen. A change through a borrow (`editB`,
  `editBV`, `takeB`) must land on roots that `canDo` it, or on regions at
  `.dropIn` (`ThruOKR`, `ThruCanDo`). So no typed body changes its own
  `.inp` parameter's tree.

The translator therefore takes a changed handle parameter `inout` (AGORA-994,
AGORA-1434), and every caller that hands such a parameter a lent part is
refused:
- jira_manager's Json builders (`json_obj_get`'s payload handed to `json_arr_push`);
- smtp_send's and ws_deflate_echo's match payloads handed to `smtp_ehlo` and the deflate state's helpers.

## The design

### `Fn.thru`: a lent parameter the callee changes through

`Fn` gains `thru : List Nat := []`, as it gained `keeps` and `resDyn`.
An index `p` there says lent parameter `p` (`.inp` in `params`) may be
changed through, up to `.drop`: elements pushed, set, truncated or taken
out, the buffer moved, never the whole value given a new one (a callee
that does that still takes it `inout`). This is NURL's plain handle
parameter changed in place. A finer bound per parameter (`.realloc` for a
callee that only pushes) is a later refinement; `.drop` ends a little more
at the caller (the borrows of the argument's elements), which is sound.

**Why a field, not a `PMode` constructor.** A fourth parameter mode
touches every split over `PMode` in A2 and C. A first attempt
(`PMode.thru b`, stage 1 below as a constructor) showed what that costs:
- every `cases pm` and every function defined by matching on parameters gains a case;
- the lemmas stated for `.inp` parameters (`canon_inp`, `mem_rrL`, `exits_at`, the lifts in `CallMem`) would each need generalising before any rule changes.

With a field, every existing proof is unchanged, and each stage adds
exactly the rules it is about.

### Semantics: none new

- A `thru` parameter is bound as the `.inp` it is (`BindParams.inp`): a
  fresh slot holding `lendSlot` of the argument's. For an owner's node that
  is `href c`; for a borrow, the borrow itself.
- The callee's changes are `.edit true x op` and `.takeB` through a borrow
  `x` of the parameter (the translator's `__edit_through` form,
  `(.letv x (.borrow p) (.edit true x op))`). They already step through
  `NodeOf`/`Repl` on `href c`, wherever the owner's slot is.
- An `href c` names the node's control block. A reallocation moves the data
  block `d` (`Step.pushRealloc`) and keeps `c`, so the parameter stays
  valid across every change it allows. `Step`, `Mem` and the crown's
  statement stay byte-identical.

### Callee typing: a region of the parameter's type

A change through a borrow lands on the memory roots of the borrow's path,
and each must allow it (`ThruOKR`, `ThruCanDo`). A lent parameter is a
frozen `.rootb` root, so the change needs a root that stands for the
caller's memory and allows the change. AGORA-937's regions are exactly
roots that stand for caller memory, and `ThruCanDo` already lets a change
land on one (at `.dropIn`):

- A `thru` parameter `p` gets a region at the index a view-holding
  parameter's would have, `π p = nvars + p`. `sigCtxT` makes it from
  `thruOn` directly. `isRegionIdx` answers both for a view-holding
  parameter's region (it tests `holdsView`) and for a `thru` parameter's
  (`thruOn`, `isRegionIdx_iff`), whose type holds no views (`thruOK`): the
  lift substitutes both (`isPi`).
- `p`'s own entry in the callee (`sigCtxT`) is a borrow of that region,
  `⟨t, .bor, true, [⟨π p, .self⟩], [], …⟩`, not a `.rootb` root. A borrow of
  `p` then derives its path through `p`'s (a `.bor` is no root), so its
  memory roots are `π p`, where `ThruCanDo` answers. A `.rootb` entry would
  stop the path at `p` itself, which allows no change. The lift (stage 3)
  takes a `.bor` entry through `RSetup.liftE`'s ordinary case, its path
  renamed (`rds S.ρ`) to the ghost region binding, where a `.rootb` entry
  takes the argument's entry (`S.pe`). Reads of `p` (lending it to an
  `.inp` parameter, reading elements, taking views) type as for any live
  borrow.
- The region's entry has the parameter's type `t`: it stands for the
  parameter's own value. An ordinary region is always `regionE`, of type
  `.int`, a placeholder for the memory a parameter's views point into, of
  no one type. `Mode` is unchanged.
- `ThruCanDo Er e` gains: `Er.mode = .region`, `Er.ty.owning`,
  `e.le .drop`, and `e` no `.dropInAt i`. The lift takes kinds coarse
  (`subD`), so the caller sees a change inside one element as one inside
  every element (`.dropIn`); where the callee's `.dropInAt i` spares a view
  of another element, the caller's `.dropIn` would not. An ordinary region keeps exactly `.dropIn`, since a lent
  parameter's view of it is always live (`MInv.rootbLive`). Here the
  parameter reaches the region by its path, as an `href`, which no change
  up to `.drop` ends.
- The type matters a second time because the effect at a root is computed
  against it:
  `Edit.effAt` gives a push through `.self` `.realloc` only on a root of the
  changed node's own type (`decide (Er.ty = tx)`), else `.drop`. Today's
  `regionE` has type `.int`, so a push into a `thru` parameter's own `Vec`
  would count as `.drop`, which a later `.realloc` bound would refuse; with
  the type, it is `.realloc`. A push into a `Vec` part of a struct or enum
  parameter (`json_arr_push`'s payload) reaches the region by `.inner`, not
  `.self`, and is `.drop` there (`Edit.inEff`).
- First cut: `t` holds no views. A change that stores a view (`editBV`,
  `takeBV`) asks `ThruOK`, which takes no region, and records what it stores
  on each root (`holdThru`, `killThruV`); a region holds nothing to record
  it in. A `thru` parameter of a view-holding type is later work (the
  region would need a `held` the caller's post-context reads back, as
  `outHolds` does for `inout`). jira_manager's `Json`, smtp_send's
  `SmtpClient` and the deflate state hold no views.
- The callee's own views of `p`'s buffer depend on `π p` through the
  borrow's path, and end by `killThru` as they would on an owner.
- The callee is `ThruFn` (its body has `.edit true`).
- Handed on: to an `.inp` parameter `p` is lent (frozen for that call); to
  another `thru` parameter, the caller rule below with the region as its
  root; never to `inout` or `sink` (a `.bor` owns nothing).

### Caller typing (`CallA`, `CallT`)

An argument `a` at a `thru` parameter is one of:

1. an owner or an `inout` binding with `canDo E.mode .drop`, not in `F`,
   with `DtorSafe Γ .drop false a` (no destructor binding views what the
   change ends) and `E.dbind = false` (no `letd` binding is changed through
   a borrow), as `CallDtorSafe` asks of an `inout .drop` argument. That
   rule does not reach the `.inp` a `thru` parameter is, so the `thru`
   clause states both (`ThruArgsOK`). The change lands in `a`'s own tree:
   no live binding is one a `.drop` of `a` ends (a binding that depends on
   `a` by name, or on its handle alone, stays), and what the call does to
   the other arguments, and what the closures handed to it change by name,
   end `a` not (`callPost`'s kills, `Survives`, `mutNames`);
2. a borrow (`.bor`, `.dyn`, or a caller's own `thru` parameter) each of
   whose memory roots `r` of its path `ThruCanDo`s the effect there
   (`Edit.effAt` of the dependency's kind, as a `.trunc` through it
   computes it), and is not in `F`, not reached by a `.share`, `HeldOK`,
   `DtorSafe` and `OwnFree`. That is `ThruOKR` of a truncation through `a`,
   and `callPost` applies the same `killThru` on those roots. `a` itself
   stays live, its node changed in place, as `editB` keeps `x`.

Call the changed roots `a` itself in case 1 and the memory roots of `a`'s
path in case 2. In both cases no other argument of the call is a changed
root or `a`, nor reaches a changed root (`roots (memDeps …)` of its
entry), or a frozen `.inp` argument into the same tree would see the
change. These checks, and case 1's `a ∉ F` and destructor checks, are
explicit in the `thru` clause: `CallA.arg`'s identity, `F` and dependency clauses are gated on
`fn.params[i].1.moves`, which is false for the `.inp` a `thru` parameter
is. Each check closes a case the others miss:
- an owner with no dependencies passed at both a `thru` and an `.inp`
  parameter passes the dependency check alone (the identity check catches it);
- a borrow `a` of an owner `r` at the `thru` parameter, and `r` itself at an
  `.inp` one, passes both identity and dependency checks, since `r` has no
  dependency on itself (the changed-root check catches it).

### The call's proof

A call is proved by typing the body where it is placed (`RSetup.StmtT.ren`,
`CallH.typedIn`). The lift substitutes each region by what it stands for
(`RSetup.σ`, `subD`), and a `thru` region stands for its argument:

- `callST` sets `σ (π p) = [⟨args[p], .self⟩]` for each `thru` index `p`, and
  records the arguments as the roots the call changes, `RSetup.T`, apart
  from the frozen roots `R` (`thruW` keeps them out of the frozen frame,
  `zN`). A `thru` parameter gets no borrowed-parameter view (`thruPe`): in
  the callee it is a borrow, not a `.rootb` root.
- `RSetup.OK` says what a changed root is: frozen by none, named by no
  argument and by no borrowed parameter's view, a live frame binding that
  allows `.drop`, viewed by no destructor, held by no borrowed parameter a
  `.drop` ends, and a live binding a `.drop` of it ends none (`T_ent`); each
  stands for one region, which stands for it alone (`σ_T`, `σ_T_inj`).
- `AbsOK` says what a region binding is (`RegOK`): an ordinary one, of
  `.int`, that stands for no changed root, or a `thru` one, substituted, of
  its argument's type. `Entry.rvec` counts a `thru` region as its type does
  (a region of `.int` as a `Vec`), so a change's effect at the region is
  the effect at the argument.
- A change through a `thru` region lifts to the same change of the
  argument (`editB_ren_facts`): the lifted path reaches the argument where
  it reached the region (`mem_memDeps_subE_liftE_borT`), and the caller's
  kill of the argument ends no more than the callee's kill through the
  region (`canon_kill_T`, `hits_subE_liftE_T`). The lift takes kinds coarse
  (`.innerAt i` becomes `.inner`), so `ThruCanDo`'s `thru` case leaves out
  `.dropInAt`, the change that spares the other elements.
- A route-U inner call (a `ThruFn` callee handed views of the body's
  regions) is lifted only where no root is changed through a `thru` region
  (`ThruOrReady`): a `thru` callee calls no through-changing code
  (`ThruCallOK`, `CallH.thruOrReadyT`).
- The call scopes a `thru` parameter's slot as a plain scope (`Fn.wps`: its
  wrap is `.scope`, where a borrowed parameter's is `.rbind`): the slot holds
  a borrow, which owns nothing. Where the call places the body, the slot is a
  live borrow of the argument itself and of what the arguments hold
  (`CallH.canonT_thru_eq`), and the context is the plain one elsewhere
  (`CallH.canonT_off`, `CallH.ctx_casesT`). The scopes' exits leave what they
  left before, up to owners' paths (`CallH.exitsP_wps_path`, `Weaker.pathEq`),
  since nothing that outlives them depends on a `thru` slot.
- `MInv` (`CallH.minvT`): a `thru` parameter's slot holds its argument's tree
  lent (`BindParams.inp`), valid through the argument (`CallH.slot_thru`);
  its type holds no views, so the slot holds no names and no package that
  captures a binding by name (`MInv.noPkg`). After
  a change through it, `Repl.keeps_enclosing` and `DataAt.keeps_enclosing`
  (AGORA-937 3c part 3) keep the node's control block and the parameter's
  landing. The rule allows nothing above `.drop`, so the node is never
  swapped for another.

## Stages, each landing with its full proof

1. **The field.** `Fn.thru` with its well-formedness: indices of `.inp`
   parameters of owning types that hold no views. `FnOK` asks
   `thru = []`, so no rule changes and every proof stands.
2. **The callee.** A `thru` parameter's region of its type, its entry a
   borrow of it, and `ThruCanDo`'s case for a region of owning type; `FnOK` accepts `thru ≠ []`. `CallA` refuses an
   argument at a `thru` parameter (`thru` entries name no call yet), so the
   call case is untouched. Proved: the `ThruCanDo` users in EditB, EditBV
   and TakeB, which today take a region only under `MInv.noRegion`.
3. **Callers handing an owner** (case 1).
   - 3a (landed): the lift of a body that changes through a `thru` region
     (`callST`, `RSetup.T`, `RegOK`, `canon_kill_T`), above.
   - 3b (landed): `CallT` asks `ThruCallOK` in place of `thruOn = []`, and
     the call's proof runs in `callS` with the body in `sigCtxT`
     (`CallH.typedT`, `CallH.invT`), `T_ent` from `ThruArgsOK`. A `thru`
     callee calls no through-changing code and keeps no view (`ThruCallOK`),
     stores no view of a `thru` parameter and lends none (`thruOK`), and its
     result and `inout` parameters keep none (`isOutRegion`). The witness,
     `A2/ThruAddWitness.lean`: `add` above is well typed (`add_ok`), its push
     through `a` landing at `a`'s region, and `( add v )` on an owner meets
     `CallT` (`call_ok`).
4. **Callers handing a borrow** (case 2). The kinds-composed lift of the
   argument's path, the exit `killThru`. The witness: `put` above, typed,
   and `put` with a second live view of `t`'s element, refused.
5. **The checker and the translator.** `C.A2Call`'s decider for the
   argument rule, with its soundness proof. The translator and C.Elab put
   a changed handle parameter in `thru` where nurlc's flags do not say
   `inout`, and translate its changes through a borrow (`__edit_through`).
   Examples measured: jira_manager, smtp_send, ws_deflate_echo.

## Stage 4: a borrowed argument

`put` hands `add` a borrow, not an owner: `arr` is lent out of `t`. Where the
call places the callee, the `thru` region `π p` then stands for the
argument's path, not for an owner's own tree.

**A borrow of a whole owner (`⟨r, .self⟩`).** A borrow of an owner `r`
reaches it by `.self`. The lift composes exactly (`comp .self k = k`), as
for an owner: `σ (π p) = [⟨r, .self⟩]`, and `r` joins `T`. Where `r` is a
live owner of the frame (a call as it runs: the store binds no region), the
argument itself stays in the frame, and `T_ent` holds for it: it depends on
`r` by `.self`, which a change up to `.drop` spares. The call's `thru` slot
holds the borrow (`lendSlot` of a borrow is the borrow, an `href` to `r`'s
node), as for an owner. This case needs no change to the callee's typing.

**A `thru` parameter passed on** (`__jira_collect_issue_type` hands its own
`statuses` and `transitions` on) is such a borrow where its callee is typed,
but its root there is the parameter's `thru` region, which is no live
binding, so `T_ent` does not hold for it as stated. Such a call is typed in a
`thru` callee's body. The lift places it where the region stands for the
caller's owner, and there it is the owner case above. What the callee's
typing asks of a region root, and how the lift turns it into the caller's
`T_ent`, is unresolved; so is a `thru` callee calling through-changing code
at all (`ThruCallOK` asks none today).

**A part-lend (`⟨t, .inner⟩`).** `arr` reaches `t` only as "inside its
elements". Substituting `π p` by `⟨t, .inner⟩` maps every way the callee
reaches its region to `⟨t, .inner⟩` (`comp .inner k`). The callee's
reallocation through its parameter keeps its handle copies and its elements'
nodes live, but the caller's change inside `t`'s elements (`.dropIn`) ends
them all. So the lift of the body does not type. This is AGORA-933's over-kill
(`A2/ThruLiftKinds.lean`: `comp_inner_push_overkills`), met here through a
`thru` region.

Making the callee kill as coarsely as the caller does not work. The
translator lowers a change through `p` as
`(.letv b (.borrow p) (.edit true b op))` (`C/Elab.lean`, `editS`), so a
callee ending every dependency on its region at a change would end `p`
itself. It could then change its parameter only once, which breaks
usability. (Tried and withdrawn: AGORA-1316 stage 4, step 1 of
github#3266, after review.)

A part-lend gets a precise lift instead, as route U lifts an ordinary region
(AGORA-937 stage 3, `ghostify`):
- the `thru` region stays a binding of its own where the call places the
  body, so the body types there unchanged;
- the frame bears the change: no live binding but the argument is hit, at
  `t`, by what a change inside `t`'s elements ends (the task's rule: never a
  change through a lend that another live view shares);
- the argument is valid after the call, its node changed in place, as
  `StmtT.editB` keeps the borrow it changes through (`MInv.editB_rest`).

Steps:
1. (4a, landed) A borrow of the whole of an owner. `ThruArgsOK` speaks of
   each argument's root (`argRootOf`): the argument itself, or the owner a
   borrow reaches by `.self`, its one dependency in memory. The borrow is
   live, of its root's type (no integer), holds no memory, and depends on
   its root by its path alone. `callS` substitutes the root (`thruArgsL`,
   `σ`). Its `thru` slot holds the borrow (`lendSlot` of a borrow is the
   borrow). The slot is valid through the root, from the borrow's validity
   through its path (`ValOK.memDeps`: a `thru` parameter's type holds no
   closure, `thruOK`), and kept through the call, the root untouched
   (`CallH.thru_arg`, `slot_thru`). A `thru` callee changes something
   through a borrow (`ThruCallOK`'s `hasThru`), so it is through-changing,
   and the lift of a call into it adds no memory to a borrowed argument
   (`callT_ren`, `S.R = []`). Witness: `A2/ThruAddWitness.lean`'s
   `call_ok2`, `( add b )` with `b` a borrow of `v`.
   A `thru` parameter passed on (also landed). Inside a `thru` callee the
   argument's root is the parameter's `thru` region (`ThruRootDo`'s region
   case). The lift (`callT_ren`) places it at the root the region stands for,
   the caller's owner, from `T_ent` and `T_held` (it holds nothing, unarmed).
   A `thru` callee may call through-changing code, in `thru` functions only.
   A `thru` call passes no views (`ThruCallOK`'s `callR = []`, lifted by
   `callR_canon_nil`). `ThruOrReady` allows an inner through-changing callee
   that is a `thru` one. An owner root holds nothing (`ThruRootDo`). Witness:
   `A2/ThruFwdWitness.lean`, `fwd` handing its `thru` parameter on to `add`
   (`fwd_ok`, `call_fwd`).
2. The ghost lift of a `thru` region for a part-lend; the frame's
   condition; the argument kept live after the call.
3. The witness: `put` typed; `put` with a second live view of `t`'s
   element refused.

## Open questions for review

- A bound per parameter (`.realloc`, `.dropIn`) instead of `.drop` for all:
  it needs the region to carry the bound, either `Mode.region` taking an
  argument (about 110 uses, 48 of them `mode ≠ .region`, which would become
  a `Mode.isRegion` test) or `ThruCanDo` reading it off the signature.
- Should `inout` keep changed `Vec` parameters (AGORA-994) once `thru`
  lands, or should every handle the callee only changes in place be
  `thru`? `thru` admits strictly more callers, and nurlc's `inout` flag would
  then mean exactly "may be given a new value".
- A closure capture changed through a copy of the caller's handle
  (AGORA-1302's caveat) is the same change through a borrow. Its environment
  could hold the handle as a `thru` capture, under the same caller rule, at
  the closure's creation.
