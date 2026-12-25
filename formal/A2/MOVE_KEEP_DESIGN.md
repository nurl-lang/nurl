# A2: a view kept across its owner's move

```
: ( Vec i ) a ( vec_new [i] )  ( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
: W w @ W { a 1 }          -- a moves into field 0 of w
^ - ( slice_at [i] s 0 ) 5 -- s is read
```

nurlc accepts this program, and so does A2. A move into a plain binding
(`: ( Vec i ) b a`, then `s` read) is refused by nurlc.

## Why keeping the view is sound

A move moves the handle, not the buffer. A view of an owned root is valid
while its node lies in the tree the root's slot owns (`ViewAt`, `Landed`,
`RootNode`). After the move the whole tree lies in `w`'s, so everything `a`
reached, `w` reaches at the same kind. The rule therefore re-roots the views
at `w` instead of ending them (`Dep.moveTo`, `keepCtx`). Any change of `w`
that ends a dependency of that kind ends the re-rooted views, and they end
with `w`.

A view kept in a literal does not say which field it views. A store into
`w`'s other field ends it too, which is stricter than needed and sound.

## The rules

Each is a statement rule (`A2/Invariant.lean`), because a right-hand side's
rule does not know the binding it is bound to.

| Rule | What moves | Module | Witness |
|---|---|---|---|
| `StmtT.letk` | one or two owners into a struct literal | `MoveKeep` | `MoveKeepWitness`, `MoveKeepSwapWitness`, `MoveKeepViewWitness`, `MoveKeepTwoWitness` |
| `StmtT.letdk` | the same, the literal bound with a destructor (`letd`) | `MoveKeep` | `MoveKeepDtorWitness`, `MoveKeepGlueWitness`, `MoveKeepArmedWitness` |
| `StmtT.letki` | an owner into an enum literal | `MoveKeep` | |
| `StmtT.letks` | an owner into a literal beside a view of its own tree | `SelfKeep` | `SelfKeepWitness` |
| `StmtT.letak` | an owner into an `Arc` (`arc_new`) | `ArcKeep` | `ArcKeepWitness`, `ArcSelfWitness` |
| `StmtT.letcallk` | an owner into a `sink` call that hands it back whole | `CallKeep`, `CallKept` | `SinkKeepWitness`, `SinkKeepSwapWitness` |

`box_new` and `rc_new` are read as such a call (`A2/HeldKeep.lean`).

Premises of `letk`:

- `MoveOK`, for each moved owner: live, an owner of a type that holds no
  destructor value, not frozen, named by no live binding, viewed by no
  binding that may run a destructor (`EndOK`), and holding no view of its own
  tree (`OwnFree`). `letdk` drops the clause on destructor values
  (`MoveOKd`): the literal's own drop runs them.
- `KeepZ`, for the other field: an integer, a view of nothing rooted at the
  moved owner, or a second owner that moves too.
- `KeepH`, for what the literal then holds: each dependency is rooted at a
  root other than the moved owners, and at no live borrowed parameter that
  reaches one. Otherwise the literal would reach itself (`NoSelf`).

A literal bound with a destructor whose type holds views is *armed*
(`Ty.dtorViews`): its destructor may read what its fields view, so what it
holds must outlive it.

## The proof

`MInv.keepStep` (`A2/MoveKeep.lean`) proves the invariant in `keepCtx` after
the step from the invariant before it, entry by entry
(`MovedInto.viewsOK`). Where a call places a body, the re-root commutes with
the lift (`RSetup.liftE_moveAll`, `RSetup.canon_keep_pw`).

## The `sink` callee that hands the value back whole

```
@ wrap sink ( Vec i ) v → W { ^ @ W { v 1 } }
: ( Vec i ) a ( vec_new [i] )
: ( Slice i ) s ( slice_from_vec [i] a )
: W w ( wrap a )
```

nurlc keeps `s`, rooted at `w`. For A2, `wrap` must hand its parameter's
buffer back at the top of its result, untouched, on every return.

- **The result slot.** `^ @ W { v 1 }` assigns the literal to the result
  slot, so the typing keeps views when it assigns as well: `StmtT.assignk`
  for a literal, `StmtT.assignm` for an owner moved whole.
- **The callee.** `Fn.keeps` names the kept `sink` parameters. For each,
  `KeepOK` types the body once more beside a *ghost* view of the parameter
  (`sigCtxK`). The body never names the ghost. The typing's kills and
  re-roots move it, and at the end it must be live and rooted at the result
  slot only.
- **The call.** `KeptCall` asks that the caller's view is exactly such a view
  of the argument, that no binding depends on it, and that it is no argument.
  `StmtT.letcallk` then types the continuation with the view live and rooted
  at the result.
