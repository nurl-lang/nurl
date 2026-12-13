module

public import D.CallSim

@[expose] public section

/-!
# Statements no exit leaves, and bodies that cannot end normally (AGORA-1127)

A2's `exit n` is taken where it heads the sequences it is in, inside the
scopes and blocks it leaves (`ExitAt`). A statement with no `exit` outside
a call's `frozen` node (`exitFree`) is never at one (`exitFree_not_exitAt`),
and every step keeps it so (`Step.exitFree`): a step only takes its parts
apart, puts a frame or a destructor's call in front, or starts a call, whose
body runs inside `frozen`, which an exit does not pass.

A call's inside and a destructor frame in flight are exit-free from their
start (`exitFree_callIn`, a reap's `scopeD … skip`), so an exit of the
caller's body never reaches into them.

`DeadX` is `Dead` (D/CallSim.lean) with a block around a dead statement:
only a panic can end it, and no exit leaves it. The part in front of a dead
one (`seqR`) is exit-free, so the block cannot be left by an exit of that
part either. Every ok step keeps it (`DeadX.step`), so a run from it never
ends in `skip` (`DeadX.steps0`, `DeadX.steps`). An unwinding call is one
(`Unw.deadX`), and so is the caller around it (`DeadX.ctx`).
-/

namespace D.Tie

open A2 A3

/-- No `exit` outside a call's `frozen` node. -/
def exitFree : Stmt → Bool
  | .skip => true
  | .seq a b => exitFree a && exitFree b
  | .letv _ _ s => exitFree s
  | .letcall _ _ _ s => exitFree s
  | .assign _ _ => true
  | .ite _ a b => exitFree a && exitFree b
  | .while _ s => exitFree s
  | .push _ _ => true
  | .free _ => true
  | .scope _ s => exitFree s
  | .rbind _ s => exitFree s
  | .frozen _ _ _ => true
  | .panic => true
  | .letrec _ _ s => exitFree s
  | .catchR _ _ s => exitFree s
  | .unpair _ _ _ s => exitFree s
  | .callc _ _ _ _ _ s => exitFree s
  | .letd _ _ _ s => exitFree s
  | .scopeD _ _ s => exitFree s
  | .edit _ _ _ => true
  | .withLock _ _ s => exitFree s
  | .scopeL _ _ _ s => exitFree s
  | .insert _ _ _ => true
  | .withElem _ _ _ s => exitFree s
  | .callcE _ _ _ _ s => exitFree s
  | .block s => exitFree s
  | .exit _ => false
  | .loop s => exitFree s
  | .takeB _ _ _ s => exitFree s
  | .give _ _ _ s => exitFree s

/-- **An exit-free statement is at no exit.** -/
theorem exitFree_not_exitAt {s e : Stmt} {n : Nat} (h : ExitAt s n e) : exitFree s = false := by
  induction h with
  | exit => rfl
  | seq _ ih => simp [exitFree, ih]
  | scope _ ih => simpa [exitFree] using ih
  | scopeD _ ih => simpa [exitFree] using ih
  | block _ ih => simpa [exitFree] using ih
  | give _ ih => simpa [exitFree] using ih

theorem exitFree_resFrame (fn : Fn) (r : Var) (s : Stmt) :
    exitFree (A2.resFrame fn r s) = exitFree s := by
  unfold A2.resFrame
  split <;> rfl

/-- A call's inside starts exit-free: the callee's body runs inside `frozen`. -/
theorem exitFree_callIn (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    exitFree (A2.callIn fn args base x) = true := by
  simp [A2.callIn, exitFree_resFrame, exitFree]

/-- **Every ok step keeps a statement exit-free.** -/
theorem Step.exitFree {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {m' : Mem} {s' : Stmt}, r = .ok m' s' → exitFree s = true → exitFree s' = true := by
  induction h with
  | blockExit hx =>
    intro _ _ he hs
    simp only [D.Tie.exitFree] at hs
    rw [exitFree_not_exitAt hx] at hs; cases hs
  | letcall =>
    intro _ _ he hs; cases he
    simp only [D.Tie.exitFree] at hs
    simp [A2.callStmt, D.Tie.exitFree, exitFree_callIn, hs]
  | letrec =>
    intro _ _ he hs; cases he
    simp only [D.Tie.exitFree] at hs
    simp [A2.recStmt, D.Tie.exitFree, exitFree_callIn, hs]
  | seqL _ ih =>
    intro _ _ he hs; cases he
    simp only [D.Tie.exitFree, Bool.and_eq_true] at hs ⊢
    exact ⟨ih rfl hs.1, hs.2⟩
  | frozenIn _ _ => intro _ _ he _; cases he; rfl
  | scopeIn _ ih | rbindIn _ ih | catchIn _ ih | scopeDIn _ ih
  | scopeLIn _ ih | giveIn _ ih | blockIn _ ih =>
    intro _ _ he hs; cases he
    simp only [D.Tie.exitFree] at hs ⊢
    exact ih rfl hs
  | _ =>
    intro _ _ he hs
    cases he
    all_goals simp_all [D.Tie.exitFree, A2.handStmt, A2.handStmtD]

/-! ## Bodies that cannot end normally -/

/-- Only a panic can end it, and no exit leaves it. -/
inductive DeadX : Stmt → Prop
  | panic : DeadX .panic
  | seqL {a : Stmt} (b : Stmt) : DeadX a → DeadX (.seq a b)
  | seqR {a b : Stmt} : exitFree a = true → DeadX b → DeadX (.seq a b)
  | scope (x : Var) {a : Stmt} : DeadX a → DeadX (.scope x a)
  | rbind (p : Var) {a : Stmt} : DeadX a → DeadX (.rbind p a)
  | frozen (z io : List Var) {a : Stmt} : DeadX a → DeadX (.frozen z io a)
  | scopeD (x : Var) (f : Nat) {a : Stmt} : DeadX a → DeadX (.scopeD x f a)
  | block {a : Stmt} : DeadX a → DeadX (.block a)

theorem DeadX.ne_skip {c : Stmt} (h : DeadX c) : c ≠ .skip := by
  cases h <;> simp

/-- A dead statement is at no exit. -/
theorem DeadX.not_exitAt {c : Stmt} (h : DeadX c) : ∀ {n : Nat} {e : Stmt}, ¬ ExitAt c n e := by
  induction h with
  | panic => intro _ _ he; cases he
  | seqL _ _ ih => intro _ _ he; cases he with | seq he => exact ih he
  | seqR ha _ _ =>
    intro _ _ he
    cases he with
    | seq he => rw [exitFree_not_exitAt he] at ha; cases ha
  | scope _ _ ih => intro _ _ he; cases he with | scope he => exact ih he
  | rbind _ _ _ => intro _ _ he; cases he
  | frozen _ _ _ _ => intro _ _ he; cases he
  | scopeD _ _ _ ih => intro _ _ he; cases he with | scopeD he => exact ih he
  | block _ ih => intro _ _ he; cases he with | block he => exact ih he

/-- An ok step keeps a dead statement dead. -/
theorem DeadX.step {P : Prog} {c : Stmt} (hc : DeadX c) :
    ∀ {m m' : Mem} {c' : Stmt}, Step P m c (.ok m' c') → DeadX c' := by
  induction hc with
  | panic =>
    intro m m' c' h
    cases h with
    | reap _ _ _ => exact .seqR rfl .panic
  | seqL b ha ih =>
    intro m m' c' h
    cases h with
    | seqL h1 => exact .seqL _ (ih h1)
    | seqSkip => exact absurd rfl ha.ne_skip
    | reap _ _ _ => exact .seqR rfl (.seqL _ ha)
  | seqR hf hb _ =>
    intro m m' c' h
    cases h with
    | seqL h1 => exact .seqR (Step.exitFree h1 rfl hf) hb
    | seqSkip => exact hb
    | reap _ _ _ => exact .seqR rfl (.seqR hf hb)
  | scope x ha ih =>
    intro m m' c' h
    cases h with
    | scopeIn h1 => exact .scope _ (ih h1)
    | scopeSkip _ _ => exact absurd rfl ha.ne_skip
    | reap hs _ _ => simp [Stmt.src] at hs
  | rbind p ha ih =>
    intro m m' c' h
    cases h with
    | rbindIn h1 => exact .rbind _ (ih h1)
    | rbindSkip _ => exact absurd rfl ha.ne_skip
    | reap hs _ _ => simp [Stmt.src] at hs
  | frozen z io ha ih =>
    intro m m' c' h
    cases h with
    | frozenIn h1 => exact .frozen _ _ (ih h1)
    | frozenSkip => exact absurd rfl ha.ne_skip
    | reap hs _ _ => simp [Stmt.src] at hs
  | scopeD x f ha ih =>
    intro m m' c' h
    cases h with
    | scopeDIn h1 => exact .scopeD _ _ (ih h1)
    | scopeDEnd _ _ => exact absurd rfl ha.ne_skip
    | scopeDMoved _ => exact absurd rfl ha.ne_skip
    | scopeDDrain _ => exact absurd rfl ha.ne_skip
    | scopeDEmpty _ => exact absurd rfl ha.ne_skip
    | scopeDP _ _ _ => exact .seqR rfl .panic
    | scopeDPDrain _ _ => exact .seqR rfl .panic
    | reap hs _ _ => simp [Stmt.src] at hs
  | block ha ih =>
    intro m m' c' h
    cases h with
    | blockIn h1 => exact .block (ih h1)
    | blockSkip => exact absurd rfl ha.ne_skip
    | blockExit he => exact absurd he ha.not_exitAt
    | reap _ _ _ => exact .seqR rfl (.block ha)

/-- **A run from a dead statement never ends normally.** -/
theorem DeadX.steps0 {P : Prog} {m m' : Mem} {c t : Stmt} (h : Steps0 P m c (.ok m' t))
    (hc : DeadX c) : DeadX t := by
  generalize hR : (Res.ok m' t) = R at h
  induction h with
  | refl => cases hR; exact hc
  | step hst _ ih => exact ih (hc.step hst) hR
  | panic => cases hR

/-- A dead statement stays dead over the settling. -/
theorem DeadX.settle {P : Prog} {m m2 : Mem} {s s2 : Stmt} (h : Settle P m s m2 s2)
    (hd : DeadX s) : DeadX s2 := by
  induction h with
  | done _ => exact hd
  | reap hst _ _ ih => exact ih (hd.step hst)

/-- A dead statement stays dead over a run with the sweep. -/
theorem DeadX.steps {P : Prog} {m m' : Mem} {c t : Stmt} (h : Steps P m c (.ok m' t))
    (hc : DeadX c) : DeadX t := by
  generalize hR : (Res.ok m' t) = R0 at h
  induction h with
  | refl => cases hR; exact hc
  | step hst hset _ ih => exact ih (DeadX.settle hset (hc.step hst)) hR
  | panic => cases hR

/-- An unwinding call is dead. -/
theorem Unw.deadX {u : Stmt} (h : Unw u) : DeadX u := by
  induction h with
  | base => exact .seqR rfl .panic
  | nest _ ih => exact .seqL _ ih

/-- The caller around a dead call is dead. -/
theorem DeadX.ctx {x : Var} {u k : Stmt} (hu : DeadX u) :
    ∀ C : ECtx, DeadX (C.plug (.scope x (.seq u k)))
  | .hole => .scope _ (.seqL _ hu)
  | .seqL C _ => .seqL _ (DeadX.ctx hu C)
  | .scope _ C => .scope _ (DeadX.ctx hu C)

end D.Tie
