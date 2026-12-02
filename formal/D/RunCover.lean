module

public import D.OwnCover

@[expose] public section

/-!
# A pending panic (AGORA-1100, step 2c-iii)

A destructor frame catches its body's panic as a normal step
(`Step.scopeDP`, `scopeDPDrain`, `scopeLPD`): the frame is left at its end,
followed by the panic raised again (`.seq (.scopeD x f .skip) .panic`). The
body's frozen nodes are abandoned without their ends, so a caller slot one of
them recorded is not handed back owned. The run that follows is a destructor's
and has no normal end: the panic waits on the spine (`Pend`) until it unwinds
through every frame, or a `recover` frame catches it.

`Pend` holds while the panic waits: each normal step keeps it
(`Step.pend_keep`). The panic's frame runs only destructors, and no exit
leaves it (`Stmt.noex`, kept by every step: `Step.noex_keep`), so no `block`
exit drops the waiting panic (`ExitAt.not_pend`).
-/

namespace D.Tie

open A2 A3

/-- The statement has no `exit` outside a frozen node: an exit in a call's
    inside leaves only that inside's blocks. -/
def _root_.A2.Stmt.noex : Stmt → Bool
  | .exit _ => false
  | .seq a b => a.noex && b.noex
  | .ite _ a b => a.noex && b.noex
  | .while _ s => s.noex
  | .letv _ _ s => s.noex
  | .letcall _ _ _ s => s.noex
  | .scope _ s => s.noex
  | .rbind _ s => s.noex
  | .frozen _ _ _ => true
  | .letrec _ _ s => s.noex
  | .catchR _ _ s => s.noex
  | .unpair _ _ _ s => s.noex
  | .callc _ _ _ _ _ s => s.noex
  | .letd _ _ _ s => s.noex
  | .scopeD _ _ s => s.noex
  | .withLock _ _ s => s.noex
  | .scopeL _ _ _ s => s.noex
  | .withElem _ _ _ s => s.noex
  | .callcE _ _ _ _ s => s.noex
  | .block s => s.noex
  | .give _ _ _ s => s.noex
  | .loop s => s.noex
  | .takeB _ _ _ s => s.noex
  | _ => true

/-- A statement an exit leaves has an exit outside its frozen nodes. -/
theorem _root_.A2.ExitAt.noex {s e : Stmt} {n : Nat} (h : ExitAt s n e) : s.noex = false := by
  induction h <;> simp_all [Stmt.noex]

/-- A call's inside has every exit inside its frozen node. -/
theorem callIn_noex (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    (callIn fn args base x).noex = true := by
  unfold callIn resFrame; split <;> rfl

/-- **No step brings an exit outside a frozen node.** -/
theorem Step.noex_keep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {m' : Mem} {s' : Stmt}, r = .ok m' s' → s.noex = true → s'.noex = true := by
  induction h with
  | seqL _ ih =>
    intro m' s' he hs; cases he
    simp only [Stmt.noex, Bool.and_eq_true] at hs ⊢; exact ⟨ih rfl hs.1, hs.2⟩
  | scopeIn _ ih | rbindIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih | blockIn _ ih
  | giveIn _ ih =>
    intro m' s' he hs; cases he; have := ih rfl hs; exact this
  | frozenIn => intro m' s' he _; cases he; rfl
  | blockExit hx => intro m' s' he hs; exact absurd hx.noex (by simp_all [Stmt.noex])
  | _ =>
    intro m' s' he hs; cases he <;>
      simp_all [Stmt.noex, callStmt, recStmt, callIn_noex, handStmt, handStmtD]

/-- A panic waits on the spine, outside every `recover` frame: the spine
    ends at the panic, or goes through frames that the panic follows and no
    exit leaves (a destructor's, `Step.scopeDP`, `Step.reap`). -/
def Pend : Stmt → Prop
  | .panic => True
  | .seq a b => Pend a ∨ (Pend b ∧ a.noex = true)
  | .scope _ s => Pend s
  | .scopeD _ _ s => Pend s
  | .rbind _ s => Pend s
  | .frozen _ _ s => Pend s
  | .scopeL _ _ _ s => Pend s
  | .block s => Pend s
  | .give _ _ _ s => Pend s
  | _ => False

/-- No exit leaves a waiting panic behind. -/
theorem _root_.A2.ExitAt.not_pend {s e : Stmt} {n : Nat} (h : ExitAt s n e) : ¬ Pend s := by
  induction h with
  | exit => simp [Pend]
  | seq hx ih =>
    simp only [Pend, not_or, not_and]
    exact ⟨ih, fun _ hn => by rw [hx.noex] at hn; cases hn⟩
  | scope _ ih | scopeD _ ih | block _ ih | give _ ih => simpa [Pend] using ih

/-- **A waiting panic waits on through every normal step.** -/
theorem Step.pend_keep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {m' : Mem} {s' : Stmt}, r = .ok m' s' → Pend s → Pend s' := by
  induction h with
  | seqSkip => intro m' s' he hp; cases he; simp only [Pend] at hp; simp_all
  | seqL hst ih =>
    intro m' s' he hp; cases he
    simp only [Pend] at hp ⊢
    exact hp.imp (ih rfl) (fun ⟨hb, hn⟩ => ⟨hb, Step.noex_keep hst rfl hn⟩)
  | reap _ _ _ => intro m' s' he hp; cases he; exact .inr ⟨hp, rfl⟩
  | scopeIn _ ih | rbindIn _ ih | scopeDIn _ ih | scopeLIn _ ih | blockIn _ ih | giveIn _ ih
  | frozenIn _ ih =>
    intro m' s' he hp; cases he; have := ih rfl hp; exact this
  | blockExit hx => intro m' s' _ hp; exact absurd hp hx.not_pend
  | scopeDP | scopeDPDrain | scopeLPD =>
    intro m' s' he _; cases he; exact .inr ⟨trivial, rfl⟩
  | _ => intro m' s' he hp; cases he <;> simp [Pend] at hp

end D.Tie
