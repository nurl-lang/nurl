module

public import A2.Typing

/-! # A change of one field keeps what is lent of another (AGORA-2256)

`. p b` grown under a view of `. p a`. The view depends on the field at path
`[false]` of `p` (`Kind.fld`, `RhsT.field`), the change is one of the field at
`[true]` (`Eff.dropFld`, `Edit.inEff`), and neither path starts the other
(`apart`), so the change does not end the view. Its soundness is
`MInv.edit_dropE`, which rests on `repl_fieldAt`: what a field apart from the
changed one holds is what it held. -/

@[expose] public section

namespace A2.FieldPathWitness

open A2

/-- The view of field `a` of the pair `0`, as `Rhs.field [false] 0` and then
    `Rhs.view` leave it. -/
def Ea : Entry := ⟨.slice .int, .bor, true, [⟨0, .fld [false]⟩], [], false, false, false, false⟩

/-- The push through a borrow of field `b` changes that field ... -/
theorem push_effect (rv : Bool) : (Edit.push 3).effAt (.fld [true]) false rv = .dropFld [[true]] := by
  cases rv <;> rfl

/-- ... and keeps the view of `a`. -/
theorem other_field_keeps : hits (.dropFld [[true]]) false 0 Ea = false := by decide

/-- A change of `a` itself ends it, and so does one of a field in `a`, one of
    the whole, and another value for the whole. -/
theorem own_field_ends : hits (.dropFld [[false]]) false 0 Ea = true := by decide
theorem inner_field_ends : hits (.dropFld [[false, true]]) false 0 Ea = true := by decide
theorem whole_ends : hits .drop false 0 Ea = true := by decide
theorem replaced_ends : hits .replace false 0 Ea = true := by decide

/-- A borrow that does not say which field it is in (`.inner`, as before) has
    the change end everything. -/
theorem unnamed_field_ends (rv : Bool) :
    hits ((Edit.push 3).effAt .inner false rv) false 0 Ea = true := by cases rv <;> decide

end A2.FieldPathWitness
