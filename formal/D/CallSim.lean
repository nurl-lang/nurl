module

public import D.Control
public import D.CallWhole

@[expose] public section

/-!
# The simulation of a body with calls (AGORA-1100, step 2c-iii)

`D.Tie.Control` (D8) simulates a body of branches and loops step by step
under `FrameRel`. A call hands its `sink` arguments over through registers
and so needs `FrameRelR` and the journal state (`D/CallWhole.lean`). This
file puts the two on one footing.

First: every step `stepC_low` simulates under `FrameRel` is simulated under
`FrameRelR` as well (`stepC_lowR`). The operations of a path of a body name
only the body's own variables (`Low.slots`), so they name no register, and
`tie_lift` carries the step over.
-/

namespace D.Tie

open A2 A3

/-- Every body has a way through it: an `ite` its first arm, a `while` its
    exit. -/
theorem Low.exists : ∀ s : SC, ∃ p, Low s p
  | .skip => ⟨[], .skip⟩
  | .seq a b => by
    obtain ⟨p, hp⟩ := Low.exists a
    obtain ⟨q, hq⟩ := Low.exists b
    exact ⟨p ++ q, .seq hp hq⟩
  | .letNew _ _ s => by
    obtain ⟨p, hp⟩ := Low.exists s
    exact ⟨_, .letNew hp⟩
  | .letExpr _ _ s => by
    obtain ⟨p, hp⟩ := Low.exists s
    exact ⟨_, .letExpr hp⟩
  | .letVar _ _ s => by
    obtain ⟨p, hp⟩ := Low.exists s
    exact ⟨_, .letVar hp⟩
  | .scope _ s => by
    obtain ⟨p, hp⟩ := Low.exists s
    exact ⟨_, .scope hp⟩
  | .ite _ a _ => by
    obtain ⟨p, hp⟩ := Low.exists a
    exact ⟨p, .iteT hp⟩
  | .while _ _ => ⟨[], .whileExit⟩

/-- The operations of a way through a body name only the body's variables. -/
theorem Low.slots {s : SC} {p : List D.Op} (h : Low s p) :
    ∀ o ∈ p, ∀ x ∈ o.slots, x ∈ s.vars := by
  induction h with
  | skip => intro o ho; cases ho
  | seq _ _ iha ihb =>
    intro o ho x hx
    rcases List.mem_append.mp ho with ho | ho
    · simp [SC.vars, iha o ho x hx]
    · simp [SC.vars, ihb o ho x hx]
  | @letNew y _ _ _ _ ih =>
    intro o ho x hx
    simp only [List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at ho
    rcases ho with rfl | ho | rfl | rfl
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
    · simp [SC.vars, ih o ho x hx]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
  | @letExpr y _ _ _ _ ih =>
    intro o ho x hx
    simp only [List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at ho
    rcases ho with rfl | ho | rfl | rfl
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
    · simp [SC.vars, ih o ho x hx]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
  | @letVar y z _ _ _ ih =>
    intro o ho x hx
    simp only [List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at ho
    rcases ho with rfl | rfl | ho | rfl | rfl
    · simp [D.Op.slots] at hx; rcases hx with rfl | rfl <;> simp [SC.vars]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
    · simp [SC.vars, ih o ho x hx]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
    · simp [D.Op.slots] at hx; simp [SC.vars, hx]
  | @scope y _ _ _ ih =>
    intro o ho x hx
    rcases List.mem_append.mp ho with ho | ho
    · simp [SC.vars, ih o ho x hx]
    · simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
      rcases ho with rfl | rfl <;> (simp [D.Op.slots] at hx; simp [SC.vars, hx])
  | iteT _ ih =>
    intro o ho x hx; simp [SC.vars, ih o ho x hx]
  | iteF _ ih =>
    intro o ho x hx; simp [SC.vars, ih o ho x hx]
  | whileExit => intro o ho; cases ho
  | whileRound _ _ ih1 ih2 =>
    intro o ho x hx
    rcases List.mem_append.mp ho with ho | ho
    · simpa [SC.vars] using ih1 o ho x hx
    · exact ih2 o ho x hx

/-- **One step of a body with branches and loops, with registers**: the step
    `stepC_low` simulates under `FrameRel` runs, as journal operations, from a
    frame related by `FrameRelR` into one related by `FrameRelR`, the
    registers `R` untouched. -/
theorem stepC_lowR {P : Prog} {S R : List Var} (s : SC) {m m' : Mem} {s' : Stmt}
    {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m s.stmt (.ok m' s')) (hS : ∀ x ∈ s.vars, x ∈ S) (hno : ¬ Orphan m)
    (hr : FrameRelR S R m st ownMap) :
    ∃ s2 : SC, s2.stmt = s' ∧ (∀ x ∈ s2.vars, x ∈ S) ∧
      ∃ ops st' ownMap', (∀ p2, Low s2 p2 → Low s (ops ++ p2)) ∧
        runJOps (ops.map D.Op.toJOp) st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨s2, hs2, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := stepC_low s h hS hno hr.rel
  obtain ⟨p2, hp2⟩ := Low.exists s2
  have hops : ∀ o ∈ ops, ∀ x ∈ o.slots, x ∉ R := by
    intro o ho x hx hxR
    have hx' := (hlow p2 hp2).slots o (List.mem_append_left _ ho) x hx
    exact hr.disj x hxR (hS x hx')
  obtain ⟨st', hst', -, hr2⟩ := tie_lift hr hops hrun hr'
  exact ⟨s2, hs2, hS2, ops, st', ow', hlow, hst', hr2⟩

/-! ## The call in flight

While a call runs, its inside is in flight (`InCall`): a frame (`scope` or
`scopeD`, `resFrame`), or such a frame unwinding a panic it caught
(`scopeDP`: `seq F panic`). None of these is source code, so every step of
one is its own rule, never a `reap`. A step leaves the inside in flight,
closes it to `skip` (the call returns), or leaves only the panic to raise
(`Unw`: `seq skip panic`, nested). That last case cannot end a run
normally; the caller's simulation of a returning run excludes it.

So a caller step under the body's frames, while the call runs, is a step of
the inside (`ctx_call_step`), keeps `MidCall`, and emits no operation of the
caller's (`midCall_stepK`). -/

/-- The inside of a call in flight. -/
inductive InCall : Stmt → Prop
  | scope (r : Var) (b : Stmt) : InCall (.scope r b)
  | scopeD (r : Var) (g : Nat) (b : Stmt) : InCall (.scopeD r g b)
  | unw {c : Stmt} : InCall c → InCall (.seq c .panic)

/-- Only a panic left to raise. -/
inductive Unw : Stmt → Prop
  | base : Unw (.seq .skip .panic)
  | nest {d : Stmt} : Unw d → Unw (.seq d .panic)

theorem InCall.src {c : Stmt} (h : InCall c) : c.src = false := by
  induction h with
  | scope => rfl
  | scopeD => rfl
  | unw _ ih => simp [Stmt.src, ih]

theorem InCall.ne_skip {c : Stmt} (h : InCall c) : c ≠ .skip := by
  cases h <;> simp

/-- A step of a call in flight leaves it in flight, closes it, or leaves
    only a panic to raise. -/
theorem InCall.step {P : Prog} {c : Stmt} (hc : InCall c) :
    ∀ {m m' : Mem} {c' : Stmt}, Step P m c (.ok m' c') → InCall c' ∨ c' = .skip ∨ Unw c' := by
  induction hc with
  | scope r b =>
    intro m m' c' h
    cases h with
    | scopeIn _ => exact Or.inl (.scope _ _)
    | scopeSkip _ _ => exact Or.inr (Or.inl rfl)
    | reap hs _ _ => simp [Stmt.src] at hs
  | scopeD r g b =>
    intro m m' c' h
    cases h with
    | scopeDIn _ => exact Or.inl (.scopeD _ _ _)
    | scopeDEnd _ _ => exact Or.inl (.scope _ _)
    | scopeDMoved _ => exact Or.inr (Or.inl rfl)
    | scopeDDrain _ => exact Or.inl (.scopeD _ _ _)
    | scopeDEmpty _ => exact Or.inl (.scope _ _)
    | scopeDP _ _ _ => exact Or.inl (.unw (.scopeD _ _ _))
    | scopeDPDrain _ _ => exact Or.inl (.unw (.scopeD _ _ _))
    | reap hs _ _ => simp [Stmt.src] at hs
  | @unw c0 h0 ih =>
    intro m m' c' h
    cases h with
    | seqL h1 =>
      rcases ih h1 with h2 | rfl | h2
      · exact Or.inl (.unw h2)
      · exact Or.inr (Or.inr .base)
      · exact Or.inr (Or.inr (.nest h2))
    | seqSkip => exact absurd rfl h0.ne_skip
    | reap hs _ _ => simp [Stmt.src, h0.src] at hs

/-- `resFrame` is in flight. -/
theorem InCall.resFrame (fn : Fn) (r : Var) (s : Stmt) : InCall (A2.resFrame fn r s) := by
  unfold A2.resFrame
  split
  · exact .scopeD _ _ _
  · exact .scope _ _

/-- A call's inside starts in flight. -/
theorem InCall.callIn (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    InCall (A2.callIn fn args base x) := InCall.resFrame _ _ _

/-- Plugging a context is injective. -/
theorem ECtx.plug_inj : ∀ (C : ECtx) {a b : Stmt}, C.plug a = C.plug b → a = b
  | .hole, _, _, h => h
  | .seqL C _, _, _, h => by
    simp only [ECtx.plug, Stmt.seq.injEq] at h
    exact ECtx.plug_inj C h.1
  | .scope _ C, _, _, h => by
    simp only [ECtx.plug, Stmt.scope.injEq] at h
    exact ECtx.plug_inj C h.2

/-- **A caller step while the call runs** (the "in flight" case of the
    body's simulation): under the body's frames `C`, the step is a step of
    the call's inside, which stays in flight, closes to `skip`, or has only
    a panic left to raise; `MidCall`
    holds after it; and the caller's frame runs no operation, so its
    `FrameRelR`, kept at the call's start, is untouched. -/
theorem midCall_stepK {P : Prog} (hP : ProgOK P) {x : Var} {c k : Stmt} (C : ECtx) {m : Mem}
    (hfc : InCall c) (hcd : MemCodes P m) (ht : TypedAt P m (C.plug (.scope x (.seq c k))))
    (hck : CatchOK m (C.plug (.scope x (.seq c k))))
    {m' : Mem} {t : Stmt} (hst : Step P m (C.plug (.scope x (.seq c k))) (.ok m' t))
    (hnv : m.nv ≤ m'.nv) {S : List Var} {M : Mem} (hmc : MidCall S x M m c) :
    ∃ c', t = C.plug (.scope x (.seq c' k)) ∧ (InCall c' ∨ c' = .skip ∨ Unw c') ∧ MidCall S x M m' c' := by
  obtain ⟨c', ht', hmc'⟩ := midCall_stepC hP C hcd ht hck hst hfc.src hnv hmc
  obtain ⟨c'', he, hstc⟩ := ctx_call_step hfc.src C hst
  rw [ht'] at he
  have hcc : c' = c'' := by
    have := ECtx.plug_inj C he
    simp only [Stmt.scope.injEq, Stmt.seq.injEq] at this
    exact this.2.1
  subst hcc
  exact ⟨c', ht', hfc.step hstc, hmc'⟩

end D.Tie
