module

public import A2.Soundness

@[expose] public section

/-!
# D9: a call's frame (AGORA-1100, step 2c-iii, first part)

A2 runs a call inline in one store (`A2.callStmt`): the callee's body runs
inside `.frozen z …`, `z` the caller's variables but the `inout` arguments.
The D graph of the caller is one frame, so the simulation composes a call by
its effect on the caller's frame. That needs to know which caller slots the
callee's run leaves as they were.

A2 proves it inside `A2.preserve` (`A2.Frz`: a typed step keeps every slot of
the list it lends out) but its `A2.preservation` drops it. Here it is kept
(`D.Tie.preservation_frz`) and composed over a run that ends without the
sweep (`A2.Steps0`, `D.Tie.steps0_frz`). A frozen body `.frozen z s` is typed
with the frame list `F ++ z'` (`A2.StmtT.frozen`, `z'` the part of `z` the
derivation lends; for a call, `A2.Call` builds it with `z' = zN`: the caller's
variables but the `inout` arguments, the roots closures handed to the call may
change and those the callee changes through views). Applied to that typing,
`steps0_frz` keeps every slot of `z'` over the body's run. Runs of `A2.Steps`,
with the sweep and settling, are not covered here.
-/

namespace D.Tie

open A2
/-- Preservation keeping what `preserve` proves of the lent-out list: a typed
    step leaves every slot of `F` as it was (`Frz`). -/
theorem preservation_frz {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) {m m' : Mem} {s' : Stmt} (hcd : MemCodes P m) (hi : Inv m Γ F s)
    (hst : Step P m s (.ok m' s')) (hz : HZ m Γ s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ Keep Γ Γ' s s' ∧ HZ m' Γ' s' ∧ Frz F m m' := by
  obtain ⟨Z, hz⟩ := hz
  obtain ⟨Γ', ht', hi', _, hk, hf, Z', hz', _⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) ht hcd hi hst Z hz
  exact ⟨Γ', ht', hi', hk, ⟨Z', hz'⟩, hf⟩



/-- **A typed run leaves what is lent out as it was**: every step of a run
    (`Steps0`, the steps without the sweep) from a typed configuration keeps
    the slots of `F` (`preservation_frz`, composed). -/
theorem steps0_frz {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps0 P m s (.ok m' s')) : ∀ v ∈ F, m'.st v = m.st v := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact fun _ _ => rfl
  | step hst _ ih =>
    obtain ⟨Γ', ht', hi', _, hz', hf⟩ := preservation_frz hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    intro v hv
    rw [ih ht' hcd' hsc' hi' hz' hr v hv, hf v hv]
  | panic _ => cases hr

end D.Tie
