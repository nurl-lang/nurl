# A2: a take out of an `inout .replace` place

## What nurlc does

A callee may hand its `inout` parameter `p` of a handle type (a `String`, a
`Vec`, a library handle) on to a taker, by name (`( eat p )`) or as the arm
of a join that selects it (`( eat ? c p ( mk ) )`). On those runs nurlc
leaves the type's empty value in the caller's slot, and its summary says the
callee replaces the whole parameter (`__replaces_note`): every borrow and
view the caller holds of its argument ends at the call. The caller drops its
binding as ever, and may read it after the call: `( vec_len w )` reads 0.

## The rule

    @ g inout(replace) String p → i { : q (take p)  ^ 0 }

`take y` is a right-hand side (`Rhs.take`). Its step, `EvalR.take`, on a slot
that owns a `Vec`:

- hands the `Vec` on, owned, to the binding that takes it;
- writes a fresh empty `Vec` of the same element type into `y`'s slot.

Its typing, `RhsT.take`:

- `y` is live, a `Vec` whose elements hold no view, and may be replaced
  (`canDo E.mode .replace`: an owner or an `inout .replace` parameter). It is
  not lent out, and it is no `letd` binding.
- `y` is killed as a replace kills it, with the `NoPin` and `DtorSafe` a move
  asks.
- The new binding is an owner and holds what `y` held. `y`'s entry stays
  live, with its type and mode, and holds nothing.

A move out of an `inout .replace` place (`RhsT.moveOwn`) leaves the slot dead
until it is assigned. `take` moves out and refills in one step, so `y` stays
live.

The elements hold no view because a callee's `inout` parameter is typed,
where the call places the body, with what the arguments hold. For a `Vec`
whose elements hold no view that is nothing, so the entry the take leaves is
the same on both sides of the call (`RhsT.ren`).

## The proof

- Preservation: `rhs_take` (`A2/Steps.lean`).
- Leak freedom: the moved tree goes to the new binding, and the fresh `Vec`
  is `y`'s (`covers_evalR`, `A2/Leak.lean`).
- With threads, a take touches no address another thread may.

`A2/TakeWitness.lean` types a callee that takes its `inout` parameter and a
caller that reads its argument after the call (`g_ok`, `main_safe`,
`main_no_leak`). That nurlc's lowering empties the slot on exactly the runs
the callee takes it is not proven here.

## A take out of an option's place (a run-once closure)

A closure whose body gives a capture away (to a `sink`) owns it in its
environment and marks it taken where it gives it away. The environment's
drop skips a taken capture, and a later run that uses it panics where it
uses it (`__clo_taken_check`).

In A2 the environment is an option, `.sum .int t`: `inr` of the capture at
the literal and `inl 0` once it is taken. The take is `RhsT.takeS`, out of a
place that may be replaced, of an option whose payload holds no view:

- the payload moves out to an owned binding (`EvalR.takeS`), and the place
  keeps `none`, live and holding nothing;
- on `none` the take panics (`EvalR.takeSP`), as the mark's check does.

The closure's code takes its environment `inout .replace`, so a call through
it (`StmtT.callcE`) hands the environment over and back into the package.
The package's drop then releases nothing more. A closure never run releases
its capture there.

Preservation is `rhs_takeS` (`A2/Steps.lean`). `C/TakeSWitness.lean` checks
the translated probe `closure_sinks_its_capture_called_once_runs_clean`
(`once_typed`, `once_entry_ok`) and refuses the same code on a lent
environment (`lent_refused`).

The translation (`__take_scan` in `packages/nurl-cert/src/tolean.nu`, and
`takeCodeB` / `takeValsOf` in `C/Elab.lean`) gives this form to a closure
that gives a capture away in its body's first statement, read nowhere else: a
later run stops there, before anything else of it.

Of several captures (AGORA-1840) each one given away is an option of its own
in the environment, a pair of all of them, and the others stay in it as they
are. The code's first step takes the environment apart (`Stmt.unpair`), each
such capture out of its option (`take`), and puts the environment together
again (`assign 0 (pair …)`); then it reads the others out of it, lent. A
capture taken is declared before that (`Rhs.undef`), so the parts' scopes end
before the body, and an early return leaves none of them. No rule of A2 is new
for it. A run-once closure of another form is left out with its reason.
