# A view kept across its owner's move into a literal (AGORA-1173)

The shape is Agora #799 and the first entry of CLAIM.md's "Outside A2":

```
: ( Vec i ) a ( vec_new [i] )  ( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
: W w @ W { a 1 }          -- a moves into field 0 of w
^ - ( slice_at [i] s 0 ) 5 -- s is read: nurlc accepts it, the program runs clean
```

Probe: `tools/fuzz/holes/view_of_a_vec_kept_across_its_move_into_a_literal_runs_clean.nu`.

A move into a plain binding (`: ( Vec i ) b a`, then `s` read) is refused
by nurlc as well ("'s' uses a view of 'a', which ended … it was moved into
'b'"). A2 and nurlc agree on that one. The gap is the literal's field only.
AGORA-869 extends the same shape to a `sink` callee that hands the value
back whole. That case comes after this one.

## Why A2 refuses it

The literal is `letv w (pair a one)`. `RhsT.pair` moves `a` through
`PushArg.move`, which kills `.replace` at `a`. That ends every entry with a
dependency rooted at `a`, so `s` is dead when it is read.

## Why keeping the view is sound

A view's validity is `ViewAt m dep d o l t`. Its `Landed` case asks for
`RootNode m dep.root n0` and `Lands dep.kind n n0`. For an owned root,
`RootNode` is `m.st r = some ⟨true, some T⟩ ∧ Top n0 T`, and `Top`
descends through `pair`, `inl`, `inr` and `pkg`. After
`letv w (pair a b)`, `m'.st w = some ⟨true, some (.pair Ta Tb)⟩` and `a`'s
slot is empty. So every `n0` that `a` reached (`Top n0 Ta`) is reached by
`w` (`Top.fst`), with the same `Lands` kind. The share case
(`ArcLanded`: `RootMem` and `ShReach`) carries over the same way:
`ShReach.node` starts from a `RootNode`. The blocks themselves are
untouched: a move moves the handle, not the buffer.

So the rule is to re-root, not kill. Every live entry's dependencies
rooted at the moved `a` (and at `b`, if it is moved too) become rooted at
`w`, with their kind unchanged. The re-root is `Dep.moveTo a w`, the same
map S2a (AGORA-1077) uses for the moved owner's own dependencies
(`Rhs.bindE`, `MInv.rootTo`).

No new `Kind` is needed for soundness. A field step (`fieldAt i`) would
only make later kills more precise: a store into `w`'s other field would
not end the view. With the kind unchanged, any change of `w` that kills
`.replace`, `.drop` or `.realloc` ends the re-rooted views, which errs on
the safe side. Precision by field can come later.

## Where it goes in the typing

`RhsT` does not know the binding `w`, and its post-condition (`RhsPost`)
asks `MInv m1 Γ1` of the store after the right-hand side, with `a`
already emptied. Dependencies left rooted at `a` would fail `ViewsOK`
there (`ViewAt.of_empty`). So the re-root happens where `w` is bound, in
one statement rule, `StmtT.letk` (A2/Invariant.lean), beside `letv`:

1. It types `letv w (pair a z) s` for `a` an owner (`own`, of an owning
   type that holds no destructor) and `z` an integer, with `EndOK Γ a`
   (no borrowed parameter pins `a`, no destructor binding views it) and
   no live binding naming `a`.
2. The body is typed in `keepCtx a w Γ Ea .int`: every entry with its
   dependencies rooted at `a` rooted at `w` (`moveCtx`, `Entry.moveAll`,
   path and held), `a` dead, and `w` bound to `keepE`, the literal that
   holds what `a` held.
3. Preservation: the step is `EvalR.pair`, then `set w`.
   `MInv.keepStep` (A2/MoveKeep.lean) proves the invariant in `keepCtx`
   from the invariant before the step, entry by entry. Each re-rooted
   `ViewAt` is carried by `Top.fst` (`MovedInto.viewsOK`). The rest of the
   invariant is the move-and-kill typing's (`RhsT.keepPair`,
   `pres_letv_core`), moved over by `SameShape`: the two contexts agree on
   modes, types, borrowed parameters and destructor bindings.
4. Every induction over `StmtT` takes the case: `CtxWF.keep`,
   `NoSelf.keep`, `NoSelfDep.keep`, `NameWF.keep`, `FreshOK.keep`,
   `DKeep.keepPre`, `CtxRel.keepPre` (a borrowed parameter depends on no
   moved owner: `RootbAnchRS.noRoot`), and the renaming lemma
   (`StmtT.ren`). There the re-root commutes with the lift
   (`RSetup.liftE_moveAll`, `RSetup.subE_moveAll`), and the frame holds
   nothing rooted at a moved owner. A frame binding that is no integer
   and live says so already (`Φsat`, `Φdb`, `Φrbρ`). An integer or dead
   one holds nothing once the call cleans it (`Entry.clean`): the new
   field `RSetup.OK.Φclean` states it (`RSetup.canon_keep_pw`).
5. `EndOK Δ w` at `w`'s scope end already asks that no live entry
   depends on `w`, or kills them. The re-rooted views end with `w`, as
   nurlc ends them (rules/t799.md).

The theorems keep their statements: the rule only adds programs.
`A2/MoveKeepWitness.lean` types the probe and runs it safe and leak-free
by `memory_safe` and `no_leak_end`.

## A view as the second field (AGORA-1174)

`@ W { a t }`, `t` a view of another `Vec`, is `letv w (pair a t)`, and
`letk` types it too. Its premise on the second field is `KeepZ a t Et H`
(A2/Typing.lean). Either `t` is an integer and `H` is empty, or `t` is a
slice (borrowed, or a borrowed parameter) that depends on nothing rooted
at `a`. Then `H = derive t Et .self ++ Et.held` is what the literal holds
of it, as `PushArg.slice` has it. The literal is `keepE Ea Et.ty H`: of
type `prod Ea.ty Et.ty`, holding what `a` held and `H`.

`KeepH Γ a H` says what `H` may hold:

- it is named as a capture may be named (`DepsNamed`);
- each dependency is rooted at a root of `Γ` other than `a`;
- no such root is a live borrowed parameter that reaches `a` (`NoReachX`).

The re-root sends everything that reached `a` to `w`. If `w` held a
borrowed parameter that reached `a`, `w` would then reach itself.
A reach goes on only through borrowed parameters (`Reaches.thru`), so an
owner root that held `a` is no cycle (`Reaches.keepX`). `KeepZ.keepH`
derives `KeepH` from `KeepZ`, `CtxWF`, `NameWF` and that one reach
condition. Where a call places the body:

- the view keeps its form (`RSetup.KeepZ.ren`, `RSetup.canon_noRoot`);
- nothing reaches a callee binding back (`RSetup.noReachX_canon`);
- the lifted literal holds all the canonical one does
  (`RSetup.keepE_weaker`).

At run time the second field's value is a view of `b`'s buffer and holds
no node or package (`KeepZ.flat`). `TakeVal.bor` copies it. Nothing moves
or kills it: a `.replace` of `a` does not hit it (`KeepZ.noHit`).
`A2/MoveKeepViewWitness.lean` types the probe
`view_kept_in_a_literal_beside_its_moved_owner_and_a_second_view_runs_clean`
and runs it safe and leak-free.

## Two moved owners (AGORA-1174)

`@ W { a b }`, `b` another owner whose type holds no destructor, moves
both. `letk` now moves a list of owners `ys = a :: zs`: `KeepZ` gives
`zs = []` for an integer or a view and `zs = [b]` for an owner (`KeepZ.own`:
`b ≠ a`, and the literal holds what `b` held). `MoveOK Γ F ys` asks of
each owner what the one-owner rule asked of `a`: live, owning, no
destructor, not frozen, `EndOK`, and named by no dependency.

`keepCtx ys w Γ Ea tz H` kills every owner in `ys` and roots every view
of any of them at `w` (`Dep.moveToL`, `Entry.moveAllL`). `KeepH Γ ys
(Ea.held ++ H)` covers what the literal holds against every owner at
once: no dependency reaches a moved owner through a live borrowed
parameter. The proofs go through a kill context `KillCtx Γ K ys`: `K`
is `Γ` with the owners dead and each entry either kept or killed with no
dependency on them (`KillCtx.snoc` adds one owner). The pair's `RhsT`
builds it (`RhsT.keepPair`), and `MInv.moveKeep` re-roots from it. At
run time every owner is emptied and its value is a part of `w`'s
(`MovedInto` over the list). Where a call places the body the list maps
through the renaming (`RSetup.KeepZ.ren`, `RSetup.AbsOK.keep`).
`A2/MoveKeepTwoWitness.lean` types the probe
`two_views_kept_in_a_literal_of_both_their_moved_owners_runs_clean` and
runs it safe and leak-free.

## A literal bound with its destructor (AGORA-1174)

`:drop W w @ W { a 1 }` is `letd w f (pair a one)`. `StmtT.letdk` takes
`letk`'s premises (`MoveOK`, `KeepZ`, `KeepH`) and `letd`'s (`LetdFn`,
`hasFn = false`, `x ∉ s.assigns`), and types the body under
`keepCtx ys w Γ Ea (.dtor f (.prod …)) H`: `keepE` now takes the literal's
full type, so `w` is bound at `Ty.dtor f` and its scope runs the
destructor (`.scopeD`). `keepE`'s `dtor` and `view` flags are the
type's `Ty.dtorViews`: `false` as `letk`'s are when the struct holds no
view, `true` when it does.

The owners `letdk` moves may hold destructor values (`MoveOKd`, which is
`MoveOK` without its `holdsDtor` clause). Each owner's binding is
disarmed by `keepPre`, and its `EndOK` carries the `DtorSafe` that
`PushArg.move` asks for. The literal is then bound under its glue, and
the glue's drop runs the values' destructors. The proofs of `letk` and
`letdk` take `MoveOKd` (`MoveOK.d`). `letk` keeps `MoveOK`, because a
literal it binds holds no destructor value. `A2/MoveKeepGlueWitness.lean`
types the probe
`view_of_a_vec_of_destructor_values_kept_across_its_move_into_a_literal_runs_clean`,
where a `Vec` of destructor values moves into a struct whose glue is
`DtorWitness.glueV`.

At run time `Step.letd` sets `w` and pushes the `scopeD` frame, as for a
plain `letd`. Preservation goes through `pres_letd_core`, which the plain
`letd` case shares now, and then `MInv.keepStep` re-roots from the kill
context at either type (`letk`'s product or `letdk`'s destructor type).
Where a call places the body the rule renames as `letk` does
(`RSetup.keepE_weaker` takes the full type). `A2/MoveKeepDtorWitness.lean`
types the probe
`view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_runs_clean`
and runs it safe and leak-free.

### Armed

`:drop W w @ W { a t }`, with `t` a view of a second `Vec`, binds `w`
armed: its destructor may read what `t` views, so the binding carries
`dtor` and `view` flags, and the memory it holds must outlive it. The
rule's held set is `Ey.held ++ H`, as for the unarmed literal, so the
destructor's reach is exactly what the literal holds.

Where a call places the body, the renamed literal may hold more than the
canonical one: lifting a held name through the call can add the memory
behind it, and an armed binding keeps all of it (`HeldUp`, as `letd` has
it). So `letdk` takes the second field's held set `Hz` apart from the
literal's `H`, with `KeepUp Hz H`: `Hz ⊆ H`, and what `H` adds is memory,
never a name. `KeepZ` speaks of `Hz`, and `KeepH` of
`Ey.held ++ H`, which covers `Hz` (`KeepH.ofUp`). In the canonical rule
`Hz = H` (`KeepUp.refl`). In `Rename` the canonical literal is `H' ++ X`,
where `X` is the lifted memory the renamed one holds.

Preservation runs the same `pres_letd_core` and `MInv.keepStep`, which
widen the moved owner's held set into the literal's by
`KillCtx.heldUp`. `A2/MoveKeepArmedWitness.lean` types the probe
`view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_and_a_view_runs_clean`
and runs it safe and leak-free. There `w`, armed, views only what is
rooted at the second `Vec`, so every other end stays `EndOK`
(`ArmedAt`).

## The `sink` callee that hands the value back whole

```
@ wrap sink ( Vec i ) v → W { ^ @ W { v 1 } }
: ( Vec i ) a ( vec_new [i] )
: ( Slice i ) s ( slice_from_vec [i] a )
: W w ( wrap a )
```

nurlc keeps `s`, rooted at `w`. A2 must see why: `wrap` hands the buffer
of its parameter back, at the top of its result, untouched, on every
return.

### The result slot

A callee has no return statement. `^ @ W { v 1 }` assigns the literal to
the result slot, which is bound dead at the start (`sigCtx`). So the
literal's typing must keep views when it assigns, not only when it binds.
`StmtT.assignk` is `letk` for an assignment: the target is a dead owner of
the literal's type, and no live binding depends on it. The views of the
moved owners are rooted at the target (`keepCtx`). Unbinding the dead target
changes nothing that `keepCtx` builds (`keepCtx_unbind`), so the proof
reuses `letk`'s through the unbound context.

### The callee: a ghost view

A caller view is outside the callee's context. The call puts it in the
frame, and the frame does not change while the callee runs. A view of a
`sink` argument would point at the moved buffer, so the call ends it
(`callPost` kills `.replace` at the argument).

To keep it, the callee's typing must carry the view as the buffer moves.
For a kept parameter `j` (`Fn.keeps`), `sigCtxK fn j` binds a ghost view
of `j` at index `fn.nvars + fn.params.length + j`. That index is above
every body variable and every region. `FnOK` types the body once more
from `sigCtxK` (`KeepOK`). This run must end as the plain one does and,
in addition, leave the ghost live and rooted at the result slot only. The
body never names the ghost. Only the typing's kills and re-roots move it:
`assignk` re-roots it from `j` to the result slot.

### The call

A call that keeps view `s` of its `sink` argument at `j` renames the
ghost to `s` (`callS`'s `ρ`). So `s` is in the image of the renaming, and
the callee's typing tracks it. It is not in the frame, nor in the set
the call lends (`zN`). At the step, `BindParams` moves the argument's
handle into `base + j`. `s` still views the same buffer, now through
`base + j`, which is what the lifted ghost says. At the end, the result
slot moves into `x`, and `s` is rooted at `x`. The caller's rule
(`letcallk`) types the continuation with `s` live and rooted at `x`. It
asks that no other binding depend on `s`, and that `s` views the
argument and nothing else.

## Then

- Several views of one kept argument (one ghost each).
- A field step in `Kind`, if per-field precision is wanted.
