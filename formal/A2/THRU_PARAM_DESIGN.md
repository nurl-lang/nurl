# A2: a lent parameter changed in place (`Fn.thru`)

In NURL a plain parameter is a borrow its callee may change in place: a
`Vec`, `String` or struct handle is a pointer to a control block, and the
caller's owner sees the callee's `vec_push` through it.

```
@ add ( Vec i ) a → v { ( vec_push [i] a 1 ) }
@ put ( Vec ( Vec i ) ) t → v {
    : ?( Vec i ) o ( vec_get [( Vec i )] t 0 )
    ?? o { T a → { ( add a ) } F → {} }
}
```

Neither parameter mode of the calculus fits `put`. An `inout` argument must
own its slot, and `a` is a borrow. An `.inp` parameter is frozen. `Fn.thru`
lists the `.inp` parameters the callee changes through, up to `.drop`:
elements pushed, set, truncated or taken out, the buffer moved, the whole
value never replaced. `Fn.thruPart`, a part of that list, names those that
may be handed a *part* of a value, as `a` is a part of `t`.

There are no new steps for the change itself. A `thru` parameter is bound as
the `.inp` it is, and the callee changes the node the slot's handle names. A
reallocation keeps the node's control block, so the handle stays valid.

## Stages

The Lean comments refer to the parts of this by stage number.

| Stage | Part | Where |
|---|---|---|
| 1, 2 | the fields and the callee's typing | `thruOK`, `sigCtxT`, `ThruCanDo` (`A2/Typing.lean`) |
| 3 | an owner handed to a `thru` parameter | `ThruCallOK`, `ThruArgsOK`; `CallH.typedT`, `CallH.invT` |
| 4a | a borrow of a whole owner, and a `thru` parameter handed on | `argRootOf`, `ThruRootDo` |
| 4b | a part handed to a part parameter | `Fn.thruPart`, `thruEff` |
| 4c | a text beside the changed value | `Fn.resFree`, `regionS`, `CallPre` |
| 4d | the part lives on after the call | `backS`, `CallBT`, `BackOK` |
| 5a | the checker | `thruCallB`, `thruArgsB`, `thruOKRB` in `C/` |
| 5b | the translation | `packages/nurl-cert/src/marks.nu`, `markFn` in `C/Elab.lean` |

### The callee

`thruOK` asks that a `thru` parameter is lent, of an owning type that holds
no view and no closure, and that the function stores no view of it in an
`inout` parameter and lends none in its result.

In the callee's view (`sigCtxT`) the parameter is a borrow of a *region*, a
root that stands for the argument's value, of the parameter's own type.
`ThruCanDo` lets a change up to `.drop` land on it. It refuses `.dropInAt`,
the change that spares the other elements, because a call forgets element
indices. A change through a `thru` parameter ends every other dependency on
its region (`thruEff`), since the caller sees the change at the argument's
own, coarser kind.

### The call

`CallT` asks `ThruCallOK`:

- `ThruArgsOK`, of each argument at a `thru` parameter. Its root
  (`argRootOf`: the argument, or the binding it borrows) may undergo `.drop`,
  is not lent out, and is viewed by no destructor. No live binding is ended
  by the change, except the argument itself where it is a part. No other
  argument is the root or depends on it.
- The callee calls through-changing code only in functions with `thru`
  parameters, and a function with a part parameter only in functions whose
  `thru` parameters are all part ones.
- Nothing the arguments hold is frozen for the call.

The call substitutes each region by its argument (`callS`) and types the body
there.

## Stage 4: a borrowed argument

- **A whole owner.** A borrow that reaches its owner `r` by `.self` is placed
  as the owner itself. Inside a `thru` callee the root is the parameter's
  region, so a `thru` parameter may be handed on.
- **A part.** `a` reaches `t` only as "inside its elements", so the callee's
  change ends every dependency inside `t`'s elements, the argument's own
  included. Only a part parameter accepts it.
- **The part lives on.** At the end of a direct call the parameter's slot is
  stored back to its argument (`backS`). The slot holds the same handle, so
  the store changes no value; it makes the argument live again, a borrow of
  the root at the kind it had (`backE`). So a function may hand one part on
  several times. An owner handed to a part parameter is lent first, in a
  binding of its own. Only `StmtT.letcall` types this, because a closure's
  code has no `thru` parameter (`Implements`).
- **A text beside it.** A borrowed result of a type that holds no view, such
  as a part looked up by a name, does not borrow from an argument that is a
  text (`Fn.resFree`). A text may be passed beside the changed value: in a
  function with `thru` parameters an ordinary region is *sealed* (`regionS`),
  and no change goes through it.
- **A stale borrow.** The checker ends borrows of the value the call changes
  before the call (`CallPre`). One read after the call is refused where it is
  read.

## The checker and the translation

`fnOK2B` checks a `thru` function's body in its own view, `callB2` a call into
one. `nurl-cert` infers the marks from the finished term
(`packages/nurl-cert/src/marks.nu`): a parameter the summary says is changed
in place, of a type with no view and no closure, is marked where a call hands
it a borrow or another marked parameter. `C.Elab` infers nothing. It puts the
term's own marks on the term the core IR's words build (`markFn`), and the
`Cert.elab` claim is about that.

Destructors, closure code, and the functions a lock or a payload copy calls
have no `thru` parameter (`DtorOK`, `Implements`, `A3.LockFn`, `A3.DupFn`).

## Witnesses

| File | What it types |
|---|---|
| `A2/ThruAddWitness.lean` | `add`, called on an owner (`call_ok`) and on a borrow of one (`call_ok2`) |
| `A2/ThruFwdWitness.lean` | a function that hands its `thru` parameter on |
| `A2/ThruPartWitness.lean` | `put` and its call on a part (`call_put`, `post_direct`); a second live view of the elements is refused (`refused`), and so is an owner handed over unlent (`owner_refused`) |
| `C/ThruWitness.lean` | the same in the kernel's checker: a part handed on twice and read between is accepted, a view into the part held over the call is refused |
