module

public import A2.Call

@[expose] public section

/-! A2 — AGORA-1316 (A2/THRU_PARAM_DESIGN.md, stage 3): the setting of a
call that hands owners to its callee's `thru` parameters.

A `thru` parameter `p` is reached in the callee through its region
`π p = nvars + p` (`sigCtxT`). Where the call places the body, that region
stands for the argument itself, `⟨args[p], .self⟩`: so the callee's borrow of
`p` is, at the caller, a borrow of the argument, and a change through it is a
change of the argument's tree. The argument is no frozen root (`R`): it is a
root the call changes (`RSetup.T`), outside the frozen frame (`thruW`).

`callST` is `callS` with that substitution and those roots. Its setting is a
setting (`CallH.sOKT`): only the six clauses that read `σ` or `T` are proved
anew, the rest are `callS`'s. -/

namespace A2

variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}
  {kv : KeptV}

/-- What a region of the callee stands for at the caller, with each `thru`
    parameter's region standing for its argument. -/
noncomputable def thruσ (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var)
    (kv : KeptV) (v : Var) : List Dep :=
  if fn.nvars ≤ v ∧ v < fn.nvars + fn.params.length ∧ fn.thruOn.contains (v - fn.nvars) then
    [⟨args.getD (v - fn.nvars) 0, .self⟩]
  else (callS Γ F fn args base x kv).σ v

/-- The setting of a call to a callee with `thru` parameters. -/
noncomputable def callST (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var)
    (kv : KeptV := none) : RSetup :=
  { callS Γ F fn args base x kv with σ := thruσ Γ F fn args base x kv, T := thruArgsL fn args }

/-- Without `thru` parameters it is the plain call's setting. -/
theorem callST_nil (ht : fn.thruOn = []) : callST Γ F fn args base x kv = callS Γ F fn args base x kv := by
  have hT : thruArgsL fn args = [] := by simp [thruArgsL, ht]
  unfold callST thruσ; simp only [ht, hT, List.contains_nil, Bool.false_eq_true, and_false, ↓reduceIte]
  rfl

theorem mem_thruσ {v : Var} {d : Dep} (hd : d ∈ thruσ Γ F fn args base x kv v) :
    (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn ∧ d = ⟨args.getD (v - fn.nvars) 0, .self⟩) ∨
      d ∈ (callS Γ F fn args base x kv).σ v := by
  unfold thruσ at hd
  split at hd
  · rename_i hc
    obtain ⟨h1, _, h3⟩ := hc
    simp only [List.mem_singleton] at hd
    exact Or.inl ⟨h1, by simpa using h3, hd⟩
  · exact Or.inr hd

/-- A `thru` index's argument is a root the call changes. -/
theorem thruArgsL_of {p : Nat} (hp : p ∈ fn.thruOn) : args.getD p 0 ∈ thruArgsL fn args :=
  List.mem_map.mpr ⟨p, hp, rfl⟩

theorem allKinds_self {rs : List Var} {r : Var} (hr : r ∈ rs) : (⟨r, .self⟩ : Dep) ∈ allKinds rs := by
  unfold allKinds; exact List.mem_flatMap.mpr ⟨r, hr, by simp⟩

theorem allKinds_append_left {rs ts : List Var} {d : Dep} (h : d ∈ allKinds rs) : d ∈ allKinds (rs ++ ts) := by
  unfold allKinds at h ⊢; rw [List.flatMap_append]; exact List.mem_append_left _ h

theorem allKinds_append_right {rs ts : List Var} {d : Dep} (h : d ∈ allKinds ts) : d ∈ allKinds (rs ++ ts) := by
  unfold allKinds at h ⊢; rw [List.flatMap_append]; exact List.mem_append_right _ h

namespace CallH

/-- **The setting of a call with `thru` arguments is a setting.** -/
theorem sOKT (h : CallH P Γ F x fn args base kv) : (callST Γ F fn args base x kv).OK :=
  { h.sOK with
    σ_sub := fun v d hd => by
      rcases mem_thruσ hd with ⟨_, hp, rfl⟩ | hd
      · exact allKinds_append_right (allKinds_self (thruArgsL_of hp))
      · have := h.sOK.σ_sub v hd
        simp only [callS, List.append_nil] at this
        exact allKinds_append_left this
    σ_mem := fun v d hd => by
      rcases mem_thruσ hd with ⟨_, _, rfl⟩ | hd
      · rfl
      · exact h.sOK.σ_mem v d hd
    σ_Rd := fun v d hd => by
      rcases mem_thruσ hd with ⟨_, hp, rfl⟩ | hd
      · exact List.mem_append_right _ (allKinds_self (thruArgsL_of hp))
      · exact List.mem_append_left _ (h.callS_σ_Rd v hd)
    Rout := fun r hr => by
      rcases List.mem_append.mp hr with hr | hr
      · exact (h.R_facts hr).1
      · exact (h.thru_facts hr).1
    Rroot := fun r hr => by
      rcases List.mem_append.mp hr with hr | hr
      · obtain ⟨hout, Er, hEr, hro⟩ := h.R_facts hr
        exact h.frame_root hEr hro hout
      · obtain ⟨hout, Ea, hEa, hro, _⟩ := h.thru_facts hr
        exact h.frame_root hEa hro hout
    N_mut := fun d hd hb => by
      obtain ⟨h1, h2, h3⟩ := h.sOK.N_mut d hd hb
      refine ⟨h1, fun hm => ?_, h3⟩
      rcases List.mem_append.mp hm with hm | hm
      · exact h2 (List.mem_append_left _ hm)
      · -- (a name an argument holds is of no `thru` argument: `ThruArgsOK`)
        obtain ⟨p, hp, hpe⟩ := List.mem_map.mp hm
        obtain ⟨_, _, _, _, _, _, _, hno, _⟩ := h.thruArgs p hp
        have hdN : d ∈ argNames Γ args := (List.mem_filter.mp hd).1
        obtain ⟨j, _, Ea, hEa, hl, _, hdv, _⟩ := h.toCallA.argNames_mem hdN
        exact hno _ Ea hEa hl (by rw [hpe]; exact List.mem_map_of_mem hdv) }

end CallH

end A2
