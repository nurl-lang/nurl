module

public import A2.Soundness
public import A2.DynCell
public import C.A2Rhs

@[expose] public section

/-!
  A2 — a range split of a `Vec` (AGORA-1365, github#3070).

  `Rhs.splitOff y i` splits the `Vec` at `y` at index `i`: the source keeps
  `es.take n`, the result is a fresh node with `es.drop n`.  This module
  checks that the C decision procedure `inferRhs2` accepts the operation
  and that A2's typing rule `RhsT.splitOff` applies.
-/

namespace A2.SplitOffWitness

open A2

/-- The element type. -/
def str : Ty := .vec .int

/-- A live owned `Vec` entry with drop capability. -/
def Ev : Entry := ⟨str, .own, true, [], [], false, false, false, false⟩

/-- The result entry: an owned `Vec` of the same element type. -/
def Ew : Entry := ⟨str, .own, true, [], [], false, false, false, false⟩

/-- A context with just `v` (variable 0) as a live owned `Vec`. -/
def Γ0 : Ctx := fun v => if v = 0 then some Ev else none

/-- Every entry in `Γ0` has `dtor = false`. -/
theorem Γ0_dtor_false : ∀ v E, Γ0 v = some E → E.dtor = false := by
  intro v E h
  simp [Γ0] at h
  rcases h with ⟨rfl, rfl⟩
  simp [Ev]

/-- The C decision procedure accepts `splitOff` on a live owned `Vec`. -/
theorem infer_accepts : (C.inferRhs2 [] Γ0 [] (.splitOff 0 (.lit 2))).isSome := by
  unfold C.inferRhs2
  simp [Γ0, Ev, str, C.liveE2, C.vecElem2, C.canDoB2, C.dtorSafeB, ownFreeB, C.checkExpr2]

/-- The A2 typing rule applies: `RhsT.splitOff` types the operation. -/
theorem typ_applies : RhsT Γ0 [] (.splitOff 0 (.lit 2)) Ew (A2.kill .drop Ty.int.holdsView 0 Γ0) := by
  have h := RhsT.splitOff (Γ := Γ0) (F := []) (y := 0) (i := .lit 2) (E := Ev) (t := .int)
    (by simp [Γ0]) rfl rfl (Or.inl rfl) (by simp)
    (DtorSafe.of_none Γ0_dtor_false .drop Ty.int.holdsView 0)
    ExprT.lit (by simp [Ev, OwnFree])
  simpa [popE, Ev, Ew, str] using h

end A2.SplitOffWitness
