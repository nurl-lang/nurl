module

public import A3.LockRoot
public import D.CallFrame

@[expose] public section

/-!
# The caller's slots through a call's steps (AGORA-1100, step 2c-iii)

Building blocks for composing a whole call on the caller's D frame: which
caller slots a step leaves as they were. Binding a call's parameters leaves
every caller slot no `sink` parameter takes (`BindParams.keepNoSink`); unlike
`A3.BindParams.keep`, which asks every argument equal to the slot be an `in`
one, it admits `inout` ones too, which binding never touches (a closure's
captures by name are `in` or `inout`, `A2.PkgsOK`).
-/

namespace D.Tie

open A2 A3

/-- **Binding the parameters leaves a caller slot no `sink` parameter takes.** -/
theorem BindParams.keepNoSink {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') {y : Var} (hlt : y < base)
    (hns : ∀ p ∈ ps.zip as, p.2 = y → p.1.1 ≠ .sink) : m'.st y = m.st y := by
  induction h with
  | nil => rfl
  | inp _ _ _ ih =>
    rw [ih hlt (fun p hp => hns p (List.mem_cons_of_mem _ hp))]
    simp only [Mem.set_st]; exact upd_ne _ _ (ne_add_of_lt hlt _)
  | @sink m0 _ t _ a _ _ _ v _ _ ih =>
    rw [ih hlt (fun p hp => hns p (List.mem_cons_of_mem _ hp))]
    have hay : y ≠ a := fun e => hns ((.sink, t), a) List.mem_cons_self e.symm rfl
    simp only [Mem.set_st]; rw [upd_ne _ _ (ne_add_of_lt hlt _), upd_ne _ _ hay]
  | inout _ ih => exact ih hlt (fun p hp => hns p (List.mem_cons_of_mem _ hp))

end D.Tie
