module

public import C.CompleteWitness
public import C.CertG

@[expose] public section

/-! C17's witness for a hole among the globals (AGORA-1644): a program whose
second global is made by a function that the term has no picture of, and the
real program, which has it. Apart from `C/CertG.lean` so that a certificate
loads no witness program. -/

namespace C

open A2

/-- `: ( Locked i ) g_count ( locked_new 0 )`'s maker. -/
def holeWitnessMake : Fn :=
  { params := [], resTy := .lk .int, resOwn := true, lends := [], rholds := [], outHolds := [],
    body := .letv 2 (.expr (.lit 0)) (.letv 3 (.lockNew .int 2) (.assign 0 (.var 3))), nvars := 4 }

/-- What makes the other global: past the term's end. -/
def holeWitnessExtra : Fn :=
  { params := [], resTy := .lk (.prod (.vec .int) .int), resOwn := true, lends := [], rholds := [], outHolds := [],
    body := .letv 1 (.new .int) (.letv 2 (.expr (.lit 0)) (.letv 3 (.pair 1 2) (.letv 4 (.lockNew (.prod (.vec .int) .int) 3) (.assign 0 (.var 4))))), nvars := 5 }

/-- `main`, reading both: the hole at the type that what fills it has. -/
def holeWitnessMain : Fn :=
  { condWitnessMain with
    body := .letv 1 (.glob 0 (.lk .int)) (.letv 2 (.glob 1 (.lk (.prod (.vec .int) .int))) (.assign 0 (.expr (.lit 0)))), nvars := 3 }

def holeWitnessP : Prog := [holeWitnessMake, openWitnessStub]
def holeWitnessReal : Prog := [holeWitnessMake, holeWitnessMain, holeWitnessExtra]
/-- The hole's own entry says nothing: `.rv` is no global's type. -/
def holeWitnessD : List A3.Decl := [⟨0, .lk .int⟩, ⟨0, .rv⟩]
def holeWitnessD' : List A3.Decl := [⟨0, .lk .int⟩, ⟨2, .lk (.prod (.vec .int) .int)⟩]

theorem hole_witness_ok : certOKGHA holeWitnessP [] [1] [1] holeWitnessD condWitnessEntry 1 = true := by decide +kernel

/-- Said to be no hole, it is refused. -/
theorem hole_witness_unsaid_refused : certOKGHA holeWitnessP [] [1] [] holeWitnessD condWitnessEntry 1 = false := by
  decide +kernel

/-- A function that is checked and reads the hole is refused, at any type. -/
theorem hole_witness_read_refused :
    certOKGHA [holeWitnessMake, holeWitnessMain] [] [] [1] holeWitnessD condWitnessEntry 1 = false ∧
    certOKGHA [holeWitnessMake, { holeWitnessMain with body := .letv 1 (.glob 1 .rv) (.assign 0 (.expr (.lit 0))) }]
      [] [] [1] holeWitnessD condWitnessEntry 1 = false := by decide +kernel

theorem hole_witness_completes : CompletesOpen [1] holeWitnessP holeWitnessReal where
  len := .inr ⟨by decide, by decide⟩
  keep := by
    intro i hi hlt
    match i with
    | 0 => rfl
    | 1 => exact absurd (List.mem_singleton_self 1) hi
    | n + 2 => simp only [holeWitnessP, List.length_cons, List.length_nil] at hlt; omega
  stub := by
    intro i hi
    rw [List.mem_singleton] at hi; subst hi
    exact ⟨openWitnessStub, holeWitnessMain, rfl, rfl, rfl, .inl rfl, .panic, rfl⟩

theorem hole_witness_fills : Fills [1] holeWitnessD holeWitnessD' where
  len := rfl
  keep := by
    intro g hg
    match g with
    | 0 => rfl
    | 1 => exact absurd (List.mem_singleton_self 1) hg
    | _ + 2 => rfl

theorem hole_witness_assumed :
    AssumedOKGH (openA [1] holeWitnessP holeWitnessReal) holeWitnessP [1] holeWitnessD holeWitnessD' holeWitnessReal := by
  intro i hi
  rcases mem_openA.mp hi with h | ⟨h1, h2⟩
  · rw [List.mem_singleton] at h; subst h
    exact ⟨holeWitnessMain, rfl, fnOK2B_sound (f := 1) rfl (by decide +kernel), stmtCodesB_sound (by decide +kernel),
      stmtGlobsB_sound (by decide +kernel), fun h => absurd h (by decide +kernel)⟩
  · have : i = 2 := by simp only [holeWitnessP, holeWitnessReal, List.length_cons, List.length_nil] at h1 h2; omega
    subst this
    exact ⟨holeWitnessExtra, rfl, fnOK2B_sound (f := 2) rfl (by decide +kernel), stmtCodesB_sound (by decide +kernel),
      stmtGlobsB_sound (by decide +kernel), fun h => absurd h (by decide +kernel)⟩

theorem hole_witness_holes : HolesOK holeWitnessReal [] [1] [2] holeWitnessD' where
  decl := by
    intro g hg d hd
    rw [List.mem_singleton] at hg; subst hg
    cases hd
    exact ⟨List.mem_singleton_self 2, by decide, holeWitnessExtra, rfl, rfl, rfl, rfl⟩
  names := progFnsB_sound (by decide +kernel)
  alone := by intro f hf; cases hf

/-- The real program, with what fills the hole, keeps every claim. -/
theorem hole_witness_claims : ClaimG holeWitnessReal [] holeWitnessD' condWitnessEntry 1 :=
  certOKGHA_open (ex := []) hole_witness_ok hole_witness_completes hole_witness_fills hole_witness_assumed
    hole_witness_holes (by intro f hf; simp at hf) (by intro f hf; cases hf)

end C
