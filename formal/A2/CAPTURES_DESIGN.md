# A2: closures that capture by name

A closure literal may capture a binding by name: it reads the binding, or
changes it in place, instead of owning a copy. A capture that only reads is
a *reader*. A capture that changes the binding is a *writer*: an `inout b`
capture with `b ≠ .none`. This note says how the calculus types and runs
such closures and where the proof is.

## What the typing admits

`CapsOK` (`A2/Typing.lean`) checks a literal's captures. A package holds a
captured `v` as the dependency `⟨v, .name b t⟩` in its `held`: it names `v`
and holds no view of it. A capture is a distinct live binding that owns its
slot, holds nothing, and has a type that holds no views. A writer's capture
is also a `Vec` whose elements hold no views, is not lent out, and is
reached from nothing else the closure holds.

A writer may be called where it is (`callc`), handed to a call, captured by
another closure, or held by a borrowed binding. This program is typed:

```
@ run ( @ v ) g → v { ( g ) }
… : ( @ v ) grow \ → v { ( vec_push [i] v k ) … }
  ( run grow )
```

A closure whose capture is `inout .replace` is more restricted; see the last
section.

## How a call through a package runs

`Step.callc` binds the environment as a fresh borrowed parameter `m.nv` and
calls the code on `m.nv :: zs ++ cs.map (·.1)`, with parameters
`(.inp, te) :: sig.params.tail ++ cs.map (·.2)` (`Implements`). Each
capture is an argument of its own. In nurlc a by-name capture is the
caller's binding, passed by address in the closure's environment; reading
through that address when the call runs is binding the binding's current
value as a parameter.

## The rules

A callee's body is typed once, against its own view of its parameters
(`sigCtx`), and the renaming lemma (`A2/Rename.lean`) lifts it to where a
call places it. The rules below are what that lemma needs.

- **The environment of a package** (`envDeps`, `ValOK.pkg`, `PkgsOK`). It is
  valid through everything the package holds except the package's own change
  of a capture (`ownWriter`). A closure in the environment that changes some
  other binding stays in what the package holds, because running the package
  runs it.
- **Symbolic names** (`symNames`, `paramE`, `Ty.hasFn`). In the callee's
  context, every parameter whose type may hold a closure holds, by name,
  each `inout` parameter that holds no views and may be changed but not
  replaced. Running what such a parameter holds, or handing it on, ends
  those parameters' views. A caller may hand over a closure that changes
  any of them, so without the symbolic names the callee could keep a view
  across the change. The call puts the actual closure's names in their
  place (`RSetup.sym`). The compiler's counterpart is
  `bck_opaque_param_run`.
- **The call rule** (`CallT`, `NamesFree`). An `inout` argument may be
  reached by another argument, or by itself, only by a name of the
  parameter's own bound, never in memory. A `sink` argument is reached by
  nothing. All names the arguments hold on a changed binding carry one
  bound, because the callee cannot tell two closures apart. `callc` adds
  that no argument is a binding the package may change by name.
- **The call setting** (`callS`, `A2/Call.lean`). A borrowed parameter's
  entry holds by name only what its type can (`callPe`, `typedDeps`).

nurlc is stricter than the calculus here: it lets no other argument reach a
binding beside the closure that changes it.

## The proof of the package call (`Closure.lean`)

- `envE` is the receiver's entry: what the package depends on and holds,
  without its own writers' names, with a share of each root it reaches
  memory by (`shareOf`).
- `pkg_cap`, `pkg_cap_mutName` and `pkg_cap_mut`: a capture is live, owned
  and view-free, and holds nothing; one the package may change is among the
  names the call changes (`mutNames`), so `NamesFree` applies to it.
- `open_pkg`: the opened call, with the captures as arguments, satisfies
  `CallT`.
- `weaker_open`: the context after the opened call says no less than the
  context after the call through the package.
- `cloProgress` and `cloCase`: the step and its preservation, by the generic
  call machinery (`CallH.inv`, `typedIn`).

## A closure that replaces a binding it captures by name

```
: ~ String p ( string_from … )
: ( @ v ) f \ → v { : ~ String o ( string_from … ) = o p = p ( string_from … ) … }
( f ) ( nurl_println ( string_data p ) )
```

The closure takes `p` by pointer, moves its value out and gives `p` a new
one. The capture is `inout .replace`:

- **A move out of an `inout .replace` place** is `RhsT.moveOwn` (its
  premise is `canDo E.mode .replace`). The slot is dead until it is given a
  value again: `FnOK` asks every `inout` parameter to be live at the code's
  end, and a dead slot is not released on a panic (`DropSlot.moved`).
- **A name of bound `.replace`** ends everything that depends on the
  binding, names included (`Eff.kills`).
- **Such a closure is called only where it is.** No call hands a callee a
  name that replaces its binding (`NoRepl`), and no closure's environment
  holds one (`CapsOK`, `PkgsOK`). So the callee's symbolic names, which are
  of bindings not replaced, are all a renamed body meets.
- **The call through the package asks what a replace asks**: `NamesFree`'s
  last clause, `d.kind.bound = .replace → NoPin Γ d.root`.

`NoRepl` refuses some programs nurlc accepts: a closure that replaces a
capture and is handed to a call, captured by another closure, or run
through its environment (`callcE`).

A call ends the package too: the package names the binding the call
replaces, so a second call through it is not typed. The translators
therefore make no package where a function only calls such a closure
(`C.Elab`'s `directVals`): its variable holds the environment, and each call
is a `letcall` of the code on the environment, the arguments and the
captures, as `Step.callc` runs it (AGORA-2038).
