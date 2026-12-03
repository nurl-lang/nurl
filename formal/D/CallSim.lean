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

open A2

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

end D.Tie
