module

public import A2.Semantics
public import A2.Basic

@[expose] public section

/-!
  A2 — an exit through an element's frame gives the element back
  (AGORA-1058).

  A loop that changes its element hands each one over (`Stmt.withElem`):
  element `n` of the `Vec` `v` moves out to `x` for the round, and back at
  its index after it.  nurlc's element never leaves its slot, so a `break`
  (or a `continue`, or an early `^`) out of the round leaves it in the
  container.  The calculus agrees since AGORA-1058: the round runs in the
  element's frame (`Stmt.give`, inside `x`'s scope), an exit through the
  frame leaves it (`ExitAt.give`), and the frame's end gives `x`'s value
  back (`Step.giveSkip`: an `insert`) before `x`'s scope ends.  Before, the
  give-back was the rest of a sequence, which an exit drops
  (`ExitAt.seq`): the scope's end dropped the element.

  The steps, for any store: `exit_gives_back`.  Witness only: no
  certificate imports this file.
-/

namespace A2.GiveWitness

/-- **An exit through an element's frame gives the element back.**  The
    block is left by an `exit 0` taken inside the frame of element `n` of
    `v`, handed over to `x`: the frames run their ends, and `v` holds the
    element again, at its index, with `x` unbound and nothing freed. -/
theorem exit_gives_back {P : Prog} {m : Mem} {v x : Var} {n : Nat} {e : Val} {t : Ty} {c d : Nat}
    {es : List Val} (hvx : v ≠ x) (hx : m.st x = some ⟨true, some e⟩)
    (hv : m.st v = some ⟨true, some (.node t c d es)⟩) (hc : m.alloc c = true) (hd : m.alloc d = true) :
    Steps0 P m (.block (.scope x (.give v n x (.exit 0))))
      (.ok (((m.set x ⟨true, none⟩).set v ⟨true, some (.node t c d (es.take n ++ e :: es.drop n))⟩).remove x)
        .skip) := by
  -- the exit is taken: the frames it leaves stay, around nothing left to run
  refine .step (.blockExit (.scope (.give .exit))) ?_
  -- the element frame's end: the give-back
  refine .step (.scopeIn .giveSkip) ?_
  -- the element goes back into `v` at index `n`
  have hv1 : (m.set x ⟨true, none⟩).st v = some ⟨true, some (.node t c d es)⟩ := by
    simp [upd_ne _ _ hvx, hv]
  refine .step (.scopeIn (.insert .lit (.own hx) hv1 hc hd)) ?_
  -- `x`'s scope ends: it was moved from, so nothing is dropped
  have hx2 : ((m.set x ⟨true, none⟩).set v ⟨true, some (.node t c d (es.take n ++ e :: es.drop n))⟩).st x =
      some ⟨true, none⟩ := by
    simp [upd_ne _ _ (Ne.symm hvx)]
  exact .step (.scopeSkip hx2 .moved) .refl

end A2.GiveWitness
