# A2 — a lent parameter changed in place (`Fn.thru`, AGORA-1316)

## Status

Design only, no rule change yet. Stages are below; each lands with its full
proof, and none weakens a theorem.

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

`Fn` gains `thru : List (Nat × Eff) := []`, as it gained `keeps` and
`resDyn`. An entry `(p, b)` says lent parameter `p` (`.inp` in `params`)
may be changed through, up to the bound `b` (`.realloc`, `.dropIn` or
`.drop`, never `.replace`: a callee that gives the whole value a new one
still takes it `inout`). This is NURL's plain handle parameter changed in
place.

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

### Callee typing: a bounded region

A change through a borrow lands on the memory roots of the borrow's path,
and each must allow it (`ThruOKR`, `ThruCanDo`). A lent parameter is a
frozen `.rootb` root, so the change needs a root that stands for the
caller's memory and allows the bound. AGORA-937's regions are exactly
roots that stand for caller memory, and `ThruCanDo` already lets a change
land on one (at `.dropIn`):

- A `thru` parameter `p` gets a region `π p`, as a view-holding parameter
  does (`isRegionIdx` also answers for `fn.thru`'s indices; a `thru`
  parameter's type holds no views, so the two never meet).
- `p`'s own entry in the callee (`sigCtx`) is a borrow of that region,
  `⟨t, .bor, true, [⟨π p, .self⟩], [], …⟩`, not a `.rootb` root. A borrow of
  `p` then derives its path through `p`'s (a `.bor` is no root), so its
  memory roots are `π p`, where `ThruCanDo` answers. A `.rootb` entry would
  stop the path at `p` itself, which allows no change. The lift (stage 3)
  takes a `.bor` entry through `RSetup.liftE`'s ordinary case, its path
  renamed (`rds S.ρ`) to the ghost region binding, where a `.rootb` entry
  takes the argument's entry (`S.pe`). Reads of `p` (lending it to an
  `.inp` parameter, reading elements, taking views) type as for any live
  borrow.
- The region's entry records the bound and the parameter's type `t`.
  `ThruCanDo Er e` gains: `Er` is the region of a `thru` parameter of bound
  `b`, and `e.le b`. An ordinary region keeps `.dropIn`, since a lent
  parameter's view of it is always live (`MInv.rootbLive`). Here the
  parameter's view is an `href`, which no change of bound `b` ends.
- The type matters because the effect at a root is computed against it:
  `Edit.effAt` gives a push through `.self` `.realloc` only on a root of the
  changed node's own type (`decide (Er.ty = tx)`), else `.drop`. Today's
  `regionE` has type `.int`, so a push into a `thru` parameter's own `Vec`
  would count as `.drop` and exceed a `.realloc` bound. The region of a
  `thru` parameter of type `t` is therefore an entry of type `t`. A push
  into a `Vec` part of a struct or enum parameter (`json_arr_push`'s payload)
  reaches the region by `.inner`, not `.self`, and is `.drop` there
  (`Edit.inEff`), which is the bound such a summary gives.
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
  another `thru` parameter of bound `b'` with `b'.le b`, the caller rule
  below with the region as its root; never to `inout` or `sink` (`.rootb`
  owns nothing).

### Caller typing (`CallA`, `CallT`)

An argument `a` at a `thru` parameter of bound `b` is one of:

1. an owner or an `inout` binding with `canDo E.mode b`. The change lands
   in `a`'s own tree, and `callPost` kills `b` on `a` as for `inout`;
2. a borrow (`.bor`, `.dyn`, or a region-reached lent parameter of the
   caller) each of whose memory roots `r` of its path `ThruCanDo`s the
   effect there (`Edit.effAt` of the dependency's kind), and is not in `F`,
   not reached by a `.share`, `HeldOK`, `DtorSafe` and `OwnFree`. That is
   `ThruOKR` of the bound, and `callPost` applies the same `killThru` on
   those roots. `a` itself stays live, its node changed in place, as
   `editB` keeps `x`.

In both cases no other argument of the call is `a` itself, nor reaches
the changed roots (`roots (memDeps …)` of every other argument), or a
frozen `.inp` argument into the same tree would see the change. Both
checks are explicit in the `thru` clause: `CallA.arg`'s identity and
dependency clauses are gated on `fn.params[i].1.moves`, which is false for
the `.inp` a `thru` parameter is, and an owner with no dependencies passed
at both a `thru` and an `.inp` parameter would pass the dependency check
alone.

### The call's proof

A call is proved by typing the body where it is placed (`RSetup.StmtT.ren`,
`CallH.typedIn`). This is route U's setting (AGORA-937 stage 3,
THRU_STAGE3_DESIGN.md) with one more kind of region:

- The region `π p` of a `thru` parameter is lifted as a ghost binding, as
  route U lifts a view-holding parameter's region (`RSetup.isReg`). A callee
  change through it becomes a caller-level change through a borrow whose
  memory roots are the argument's roots (case 2) or the argument itself
  (case 1). `editB`/`editBV` type that change at the caller, which is why
  the caller rule is `ThruOKR` of the bound.
- The changed roots are excluded from the frozen roots `RSetup.R`, as route
  U excludes `thruW` (`zN`).
- The kill is exact under the kinds-composed lift (`subDc`, `comp_assoc`,
  `subDc_derive`, AGORA-937 3c): the argument reaches its roots by a path
  dependency (`.self`, `.inner`, `.innerAt`), and `comp` through it ends a
  lifted view exactly when the callee's kill ends it.
- `MInv`: a `thru` parameter's slot is a borrowed slot whose `href c` lands
  where its path says (`RootNode`, `bor_lands_vec`). After a change through
  it, `Repl.keeps_enclosing` and `DataAt.keeps_enclosing` (AGORA-937 3c
  part 3) keep the node's control block and the parameter's landing. The
  bound excludes `.replace`, so the node is never swapped for another.

## Stages, each landing with its full proof

1. **The field.** `Fn.thru` with its well-formedness: indices of `.inp`
   parameters of types that hold no views, bounds in
   `{.realloc, .dropIn, .drop}`. `FnOK` asks
   `thru = []`, so no rule changes and every proof stands.
2. **The callee.** A `thru` parameter's region and its bounded
   `ThruCanDo` case; `FnOK` accepts `thru ≠ []`. `CallA` refuses an
   argument at a `thru` parameter (`thru` entries name no call yet), so the
   call case is untouched. Proved: the body's typing facts for the bounded
   region (`MInv`'s region clause, the `ThruCanDo` users in EditB and
   EditBV).
3. **Callers handing an owner** (case 1). The ghost lift of the region,
   `R` without the changed root, `callPost`'s kill. The witness: `add`
   above called on an owner.
4. **Callers handing a borrow** (case 2). The kinds-composed lift of the
   argument's path, the exit `killThru`. The witness: `put` above, typed,
   and `put` with a second live view of `t`'s element, refused.
5. **The checker and the translator.** `C.A2Call`'s decider for the
   argument rule, with its soundness proof. The translator and C.Elab put
   a changed handle parameter in `thru` where nurlc's flags do not say
   `inout`, and translate its changes through a borrow (`__edit_through`).
   Examples measured: jira_manager, smtp_send, ws_deflate_echo.

## Open questions for review

- How the region's entry records the bound: `Mode.region` taking an
  argument (`.region none` for today's regions; about 110 uses, 48 of them
  `mode ≠ .region`, which become a `Mode.isRegion` test), or `ThruCanDo`
  reading the bound off the signature through the region's index. The
  first is local to the typing, the second keeps `Mode` as it is.

- Should `inout` keep changed `Vec` parameters (AGORA-994) once `thru`
  lands, or should every handle the callee only changes in place be
  `thru`? `thru` admits strictly more callers, and nurlc's `inout` flag would
  then mean exactly "may be given a new value".
- A closure capture changed through a copy of the caller's handle
  (AGORA-1302's caveat) is the same change through a borrow. Its environment
  could hold the handle as a `thru` capture, under the same caller rule, at
  the closure's creation.
