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
(`D.Tie.preservation_frz`), composed over a whole run (`D.Tie.steps0_frz`),
and read off a frozen body: every step, and every run, of the body inside
`.frozen z s` keeps the part `z'` of `z` the typing lends
(`D.Tie.frozen_step_frz`, `D.Tie.frozen_steps0_frz`). For a call that part is
`zN` (`A2.Call`): the caller's variables but the `inout` arguments, the roots
closures handed to the call may change and those the callee changes through
views; those the simulation composes as the call's effects.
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



/-- **A frozen body's step leaves what it lends out as it was**: a typed step
    inside `.frozen z s` keeps every slot of the `z'` the typing lends (the
    `zN` of a call: its caller's variables but the `inout` arguments, the
    roots closures handed to it may change and those it changes through
    views). -/
theorem frozen_step_frz {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F z : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P ξ Γ F (.frozen z s) Δ) {m m' : Mem} {s' : Stmt}
    (hcd : MemCodes P m) (hi : Inv m Γ F (.frozen z s)) (hz : HZ m Γ (.frozen z s))
    (hst : Step P m s (.ok m' s')) :
    ∃ z' : List Var, (∀ v ∈ z', v ∈ z) ∧ ∀ v ∈ z', m'.st v = m.st v := by
  generalize hs0 : Stmt.frozen z s = t at ht hi hz
  induction ht with
  | @frozen ξ0 Γ0 Δ0 F0 z0 z' k htk hsub _ =>
    cases hs0
    obtain ⟨Z, hZ⟩ := hz
    obtain ⟨_, _, _, _, _, hf⟩ :=
      preservation_frz hP htk hcd (hi.frozenIn hsub) hst ⟨Z, hZ.frozenIn⟩
    exact ⟨z', hsub, fun v hv => hf v (List.mem_append_right _ hv)⟩
  | sub hw _ _ ih =>
    obtain ⟨Z, hZ⟩ := hz
    exact ih hs0 (hi.weaker hw) ⟨Z, hZ.of_rootb hw.rootb_eq⟩
  | _ => cases hs0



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

/-- **A call's frozen body, over its whole run**: a run of the body inside
    `.frozen z s`, from a typed configuration, keeps every slot of the part
    `z'` of `z` the typing lends (for a call, its `zN`). -/
theorem frozen_steps0_frz {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx}
    {F z : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F (.frozen z s) Δ) {m : Mem}
    (hcd : MemCodes P m) (hsc : (Stmt.frozen z s).codesOK P) (hi : Inv m Γ F (.frozen z s))
    (hz : HZ m Γ (.frozen z s)) :
    ∃ z' : List Var, (∀ v ∈ z', v ∈ z) ∧
      ∀ {m' : Mem} {s' : Stmt}, Steps0 P m s (.ok m' s') → ∀ v ∈ z', m'.st v = m.st v := by
  generalize hs0 : Stmt.frozen z s = t at ht hi hz hsc
  induction ht with
  | @frozen ξ0 Γ0 Δ0 F0 z0 z' k htk hsub _ =>
    cases hs0
    obtain ⟨Z, hZ⟩ := hz
    refine ⟨z', hsub, fun hs v hv => ?_⟩
    exact steps0_frz hP hPc htk hcd hsc (hi.frozenIn hsub) ⟨Z, hZ.frozenIn⟩ hs v
      (List.mem_append_right _ hv)
  | sub hw _ _ ih =>
    obtain ⟨Z, hZ⟩ := hz
    exact ih hs0 (hi.weaker hw) ⟨Z, hZ.of_rootb hw.rootb_eq⟩ hsc
  | _ => cases hs0

end D.Tie
