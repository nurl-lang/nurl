# A2: a call that changes memory its arguments view

```
@ f1 ( Vec ( Slice ( Vec i ) ) ) vv → i {
    ( vec_push ( slice_at ( vec_at vv 0 ) 0 ) 7 )
    ^ 0
}
```

`f1` grows a `Vec` that its parameter reaches through a slice. The memory is
not `vv`'s: it is the caller's `w`, whose elements `vv`'s slices view. nurlc
accepts `( f1 vv )` and ends the caller's views into `w`'s elements. A2 types
the call with those views ended first (`HeldViewThruWitness.call_ok`) and
refuses it while one is live (`HeldViewThruWitness.call_alone_refused`).

The Lean comments call this rule *route U*.

## Regions

What a view-holding parameter's views point into is its *region*, a root at
index `fn.nvars + p` (`regionP`, `isRegionIdx`). The parameter holds it by its
handle, `⟨π p, .self⟩`. A region exists in the callee's own typing only: where
a call places the body, the lift replaces it by what the argument depends on,
composing kinds (`RSetup.subD`). No context of a run holds one
(`MInv.noRegion`).

A change through a borrow that reaches a region lands on it, and `ThruCanDo`
allows it only strictly inside the region's elements (`.dropIn`). A lent
parameter is always live, so its own view of the region must survive the
change (`A2/RegionChangeWitness.lean`).

## The effect `.dropIn`

`Eff.dropIn` is a change strictly inside a `Vec` root's elements. It ends
borrows of the insides and spares a view of the root's own buffer.
`Edit.inEff` gives it for a borrow at kind `.inner` of a root that is a
`Vec`. A field of a struct is lent `.inner` too, but it lies at the struct's
top, so on any other root the effect stays `.drop`
(`A2/DropInWitness.lean`). Where the elements hold views, `.dropIn` also ends
the views of the root.

## The call rule

`CallT` accepts a call into through-changing code (`ThruFn`) that passes
views of real memory when `CallThruOK` holds:

- the callee's own calls change nothing through a borrow;
- no argument is a closure;
- an argument to a parameter of a type that holds no view holds no memory;
- an `inout` parameter's type holds no views;
- no two arguments reach one root;
- each root `w` the arguments reach is reached by a view or a handle they
  hold, is no argument, and is not lent out; it is a live owned `Vec` whose
  elements hold no view, before and after the call;
- no live binding of the caller, and no destructor binding, is ended by a
  change inside `w`'s elements. A binding that is, is ended before the call by
  weakening.

The changed roots are left out of what the call freezes. A lent parameter's
view of such a root is then a *held anchor* (`HeldAnch`): it is valid because
the root changes only strictly inside its elements.

A closure argument is typed only where its views are of regions, so A2 types
fewer such calls than nurlc accepts.

`thruPre` (`A2/ThruPre.lean`) defines the weakening before the call, and
`A2/RegionMem.lean` what a region reaches in memory. No typing rule uses
either.

## `HeldZ`, settled

A held anchor's root is not frozen, so another invariant must say that no
step of the callee names it as a binding to change. The danger is a package
that captured the root `inout`: calling it would hand the root to an `inout`
parameter of its code.

The clause is relative to a frame. `Z p` is the list of slots frozen for the
frame of borrowed parameter `p`. It is set when the call makes `p` and never
changes. `HeldZ m Γ Z s` (`A2/FrameClause.lean`) says, for each borrowed
parameter `p` and each root `w` it watches:

- no slot outside `Z p` holds a package that captures `w`, except read-only
  (`FrameCaps`, `A2/CapsLive.lean`);
- the running statement under `p` names nothing in `Z p` to change;
- each `recover` frame's remembered store meets the clause as well.

A slot in `Z p` is not asked about. The caller may hold a live closure that
captures `w` `inout`: the callee cannot reach it.

`HZ` says the clause holds at some lists. Preservation carries it beside
`Inv` (`A2.preservation`), and a call opens a frame that meets it
(`A2/FrameCall.lean`).
