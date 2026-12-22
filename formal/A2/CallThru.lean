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

/-- A borrowed parameter's view of its argument (`callPe`); a `thru`
    parameter is no borrowed parameter in the callee (`sigCtxT`: a borrow of
    its region), and is given the view of nothing. -/
def thruPe (Γ : Ctx) (fn : Fn) (args : List Var) (v : Var) : Entry :=
  if fn.thruOn.contains v then ⟨.int, .rootb, true, [], [], false, false, false, false⟩
  else callPe Γ fn.params args v

/-- The setting of a call to a callee with `thru` parameters. -/
noncomputable def callST (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var)
    (kv : KeptV := none) : RSetup :=
  { callS Γ F fn args base x kv with
    σ := thruσ Γ F fn args base x kv
    T := thruArgsL fn args
    pe := thruPe Γ fn args }

/-- Without `thru` parameters it is the plain call's setting. -/
theorem callST_nil (ht : fn.thruOn = []) : callST Γ F fn args base x kv = callS Γ F fn args base x kv := by
  have hT : thruArgsL fn args = [] := by simp [thruArgsL, ht]
  have hpe : thruPe Γ fn args = callPe Γ fn.params args := by funext v; simp [thruPe, ht]
  unfold callST thruσ; simp only [ht, hT, hpe, List.contains_nil, Bool.false_eq_true, and_false, ↓reduceIte]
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

theorem callST_pe (v : Var) : (callST Γ F fn args base x kv).pe v = thruPe Γ fn args v := rfl

theorem thruPe_thru {v : Var} (hc : fn.thruOn.contains v = true) :
    thruPe Γ fn args v = ⟨.int, .rootb, true, [], [], false, false, false, false⟩ := by
  unfold thruPe; rw [if_pos hc]

theorem thruPe_not {v : Var} (hc : fn.thruOn.contains v = false) :
    thruPe Γ fn args v = callPe Γ fn.params args v := by
  unfold thruPe; rw [if_neg (by rw [hc]; simp)]

namespace CallH

/-- A `thru` argument is depended on by no live binding (`ThruArgsOK`). -/
theorem thru_free (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL fn args) :
    ∀ v E, Γ v = some E → E.live = true → a ∉ roots E.vdeps := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨_, _, _, _, _, _, _, hno, _, _⟩ := h.thruArgs p hp
  exact hno

/-- ... so it is no root an argument lends (`R`) ... -/
theorem thru_notR (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL fn args) :
    a ∉ callR Γ args := fun hr => by
  obtain ⟨b, hb, _, hrh⟩ := mem_callR.mp hr
  obtain ⟨j, hj, rfl⟩ := mem_args hb
  have hjp : j < fn.params.length := h.len ▸ hj
  obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq hjp
  obtain ⟨_, h1, hl, _⟩ := h.arg j hjp
  rw [hEb] at h1; cases h1
  rw [hae] at hrh
  exact h.thru_free ha _ Eb hEb hl (held_vdeps (roots_memDeps hrh))

/-- ... no frozen binding (`Fc`) ... -/
theorem thru_notFc (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL fn args) :
    a ∉ F ++ zNk Γ fn args base kv := fun hm => by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨_, _, _, _, hF, _⟩ := h.thruArgs p hp
  rcases List.mem_append.mp hm with hm | hm
  · exact hF hm
  · have hz : args.getD p 0 ∈ zN Γ fn args base := by
      cases kv with
      | none => exact hm
      | some k => obtain ⟨_, _, sv⟩ := k; exact (List.mem_filter.mp hm).1
    exact (mem_zN.mp hz).2.2 (List.mem_append_right _ ha)

/-- ... and no root of a name an argument holds (`N`). -/
theorem thru_notN (h : CallH P Γ F x fn args base kv) {d : Dep} (hd : d ∈ argNames Γ args) :
    d.root ∉ thruArgsL fn args := fun ha => by
  obtain ⟨_, _, Ea, hEa, hl, _, hdv, _⟩ := h.toCallA.argNames_mem hd
  exact h.thru_free ha _ Ea hEa hl (List.mem_map_of_mem hdv)

/-- What a region stands for in `callST`: a `thru` region its argument alone. -/
theorem thruσ_T (h : CallH P Γ F x fn args base kv) {v : Var} {d : Dep}
    (hd : d ∈ thruσ Γ F fn args base x kv v) (hT : d.root ∈ thruArgsL fn args) :
    fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn ∧ thruσ Γ F fn args base x kv v = [⟨d.root, .self⟩] ∧
      d.root = args.getD (v - fn.nvars) 0 := by
  rcases mem_thruσ hd with ⟨hv, hp, rfl⟩ | hd
  · obtain ⟨t, ht⟩ := Fn.mem_thruOn hp
    have hlt : v - fn.nvars < fn.params.length := (List.getElem?_eq_some_iff.mp ht).1
    refine ⟨hv, hp, ?_, rfl⟩
    unfold thruσ
    have hc : fn.nvars ≤ v ∧ v < fn.nvars + fn.params.length ∧ fn.thruOn.contains (v - fn.nvars) = true :=
      ⟨hv, by have h2 := Nat.add_lt_add_left hlt fn.nvars; rwa [Nat.add_sub_cancel' hv] at h2,
        by simpa using hp⟩
    rw [if_pos hc]
  · exact absurd (RSetup.mem_allKinds (h.callS_σ_sub v hd)) (fun hr => h.thru_notR hT hr)

/-- What a borrowed parameter that is no `thru` parameter sees of its
    argument reaches no `thru` argument: it is another binding (`ThruArgsOK`),
    and depends on none (`thru_free`). -/
theorem pe_notT (h : CallH P Γ F x fn args base kv) {v : Var} (hc : fn.thruOn.contains v = false) {d : Dep}
    (hd : d ∈ (callPe Γ fn.params args v).vdeps) : d.root ∉ thruArgsL fn args := fun hT => by
  obtain ⟨p, hp, hpe⟩ := List.mem_map.mp hT
  unfold callPe at hd
  split at hd
  · rename_i t hv
    have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hv).1
    obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq hvl
    obtain ⟨_, h1, hl, _⟩ := h.arg v hvl
    rw [hEb] at h1; cases h1
    rw [hae] at hd
    have hfree := h.thru_free hT
    split at hd
    · simp [Entry.vdeps, Mode.ownSlot] at hd
    · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd
      rcases hd with hd | hd
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ hd)
        rw [Dep.coarse_root] at hpe
        rcases roots_derive (List.mem_map_of_mem (f := Dep.root) hd1) with ⟨_, hb⟩ | ⟨ho, hr⟩
        · -- the argument itself: another than the `thru` one
          obtain ⟨_, _, _, _, _, _, _, _, hne, _⟩ := h.thruArgs p hp
          have hvp : v ≠ p := fun e => by subst e; simp [List.contains_eq_mem, hp] at hc
          exact hne v (by rw [h.len]; exact hvl) hvp (hb.symm.trans hpe.symm)
        · refine hfree _ Eb hEb hl ?_
          have h1 : d1.root ∈ roots Eb.vdeps := by
            unfold Entry.vdeps; rw [ho]
            simp only [Bool.false_eq_true, ↓reduceIte, roots, List.map_append, List.mem_append]
            exact Or.inl hr
          simpa using h1
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ hd)
        rw [Dep.coarse_root] at hpe
        have h1 : d1.root ∈ roots Eb.vdeps := held_vdeps (List.mem_map_of_mem hd1)
        exact hfree _ Eb hEb hl (by simpa using h1)
  · simp [Entry.vdeps, Mode.ownSlot] at hd

/-- A `thru` argument, in the frame the call places the body in: bound, of
    the parameter's type. -/
theorem thru_frame (h : CallH P Γ F x fn args base kv) {p : Nat} {t : Ty}
    (hpt : fn.params[p]? = some (.inp, t)) (hp : p ∈ fn.thruOn) :
    ∃ Ea, (callS Γ F fn args base x kv).Φ (args.getD p 0) = some Ea ∧ Ea.ty = t := by
  have ha : args.getD p 0 ∈ thruArgsL fn args := thruArgsL_of hp
  obtain ⟨hout, Ea0, hEa0, _, _⟩ := h.thru_facts ha
  have hax : args.getD p 0 ≠ x := fun e => by rw [e, h.fresh] at hEa0; cases hEa0
  have hplt : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg p hplt
  rw [hEa0] at hEa; cases hEa
  rw [List.getElem?_eq_getElem hplt] at hpt
  have hok' : Ea0.ty = t := by
    have := Option.some.inj hpt
    rw [this] at hok; exact hok
  obtain ⟨E1, h1⟩ : ∃ E1, callPost Γ fn args (args.getD p 0) = some E1 := by
    have := h.postdt.1 (args.getD p 0); rw [hEa0] at this
    exact Option.isSome_iff_exists.mp this
  obtain ⟨E0, h0, _, ht⟩ := h.postdt.2 _ E1 h1
  rw [hEa0] at h0; cases h0
  exact ⟨E1.clean, by rw [h.frame_of hout hax, h1]; rfl, by rw [clean_ty, ht, hok']⟩

/-- What a binding is after the call (`callPost`): the binding it was, only
    ended (an argument the callee may not move or change, or no argument), or
    what the callee made of an argument it moves or changes (`postEnt`). -/
theorem post_src (h : CallH P Γ F x fn args base kv) {y : Var} {E1 : Entry}
    (h1 : callPost Γ fn args y = some E1) :
    (∃ E0, Γ y = some E0 ∧ E1.mode = E0.mode ∧ E1.path = E0.path ∧ E1.held = E0.held ∧
      E1.dtor = E0.dtor ∧ (E1.live = true → E0.live = true) ∧
      ∀ i (hi : i < fn.params.length), fn.params[i].1.moves = true → args.getD i 0 ≠ y) ∨
    (∃ k, ∃ hk : k < fn.params.length, fn.params[k].1.moves = true ∧ args.getD k 0 = y ∧
      E1.mode = (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).mode ∧
      E1.path = (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).path ∧
      E1.held = (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).held ∧
      (E1.live = true → (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).live = true)) := by
  unfold callPost at h1
  rw [RSetup.killNames_eq] at h1
  obtain ⟨E2, h2, rfl⟩ := Option.map_eq_some_iff.mp h1
  have hka : ∀ ds : List Dep, (RSetup.killAll ds E2).mode = E2.mode ∧ (RSetup.killAll ds E2).path = E2.path ∧
      (RSetup.killAll ds E2).held = E2.held ∧ (RSetup.killAll ds E2).dtor = E2.dtor ∧
      ((RSetup.killAll ds E2).live = true → E2.live = true) := fun ds => by
    unfold RSetup.killAll; split
    · exact ⟨rfl, rfl, rfl, rfl, fun h' => by cases h'⟩
    · exact ⟨rfl, rfl, rfl, rfl, id⟩
  obtain ⟨km, kp, kh, kd, kl⟩ := hka (mutNames Γ args)
  by_cases hmv : ∃ k, ∃ hk : k < fn.params.length, fn.params[k].1.moves = true ∧ args.getD k 0 = y
  · obtain ⟨k, hk, hm, rfl⟩ := hmv
    have hka' : k < args.length := by rw [h.len]; exact hk
    have has : args[k]? = some (args.getD k 0) := by simp [List.getD, hka']
    have huniq : ∀ k', k' ≠ k → args[k']? ≠ some (args.getD k 0) := fun k' hne he => by
      have hk' : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
      have := h.moving hk (h.len ▸ hk') hm (by simp [List.getD, hk', (List.getElem?_eq_some_iff.mp he).2])
      exact hne this
    have hps : fn.params[k]? = some (fn.params[k].1, fn.params[k].2) := by simp [hk]
    obtain ⟨_, hm2, hp2, hh2, hl2⟩ := callPostAux_at fn.params args 0 k Γ has huniq hps hm E2 h2
    simp only [Nat.zero_add] at hm2 hp2 hh2 hl2
    exact Or.inr ⟨k, hk, hm, rfl, km.trans hm2, kp.trans hp2, kh.trans hh2, fun hl => hl2 (kl hl)⟩
  · have hnm : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
      intro pa hpa hm he
      obtain ⟨i, hi⟩ := List.getElem_of_mem hpa
      obtain ⟨hi', rfl⟩ := hi
      have hil : i < fn.params.length := by simp at hi'; omega
      have hia : i < args.length := by simp at hi'; omega
      exact hmv ⟨i, hil, by simpa using hm, by simpa [List.getD, hia] using he⟩
    obtain ⟨E0, h0, _, hm0, hp0, hh0, hl0⟩ := callPostAux_frame fn.params args 0 Γ hnm E2 h2
    obtain ⟨E0', h0', hd0, _⟩ := callPostAux_frame_flags fn.params args 0 Γ hnm E2 h2
    rw [h0] at h0'; cases h0'
    refine Or.inl ⟨E0, h0, km.trans hm0, kp.trans hp0, kh.trans hh0, kd.trans hd0,
      fun hl => (hl0 (kl hl)).1, fun i hi hm he => hmv ⟨i, hi, hm, he⟩⟩

/-- **A `thru` argument in the frame the call places the body in**
    (`RSetup.OK.T_ent`): live, allowing `.drop`, holding no view of its own
    tree, and no binding but one already dead before the call reaches it.
    Stage 3b's `CallH.sOKT` (`thruArgs`, `thruOK`). -/
theorem thru_ent (h : CallH P Γ F x fn args base kv) (hthr : thruOK fn) {r : Var}
    (hr : r ∈ thruArgsL fn args) :
    ∃ E, (callS Γ F fn args base x kv).Φ r = some E ∧ E.live = true ∧ canDo E.mode .drop ∧
      OwnFree r E ∧ DtorSafe (callS Γ F fn args base x kv).Φ .drop false r ∧
      HeldOK (callS Γ F fn args base x kv).Φ .drop r ∧
      ∀ y E', (callS Γ F fn args base x kv).Φ y = some E' → E'.live = true → r ∉ roots E'.vdeps := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hr
  obtain ⟨Ea, hEa, hl, hcan, _, _, hds, hno, hne, hpost⟩ := h.thruArgs p hp
  have hpthru : p ∈ fn.thru := (List.mem_filter.mp hp).1
  obtain ⟨t, hpt⟩ := Fn.mem_thruOn hp
  have hplt : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  generalize ha : args.getD p 0 = a at hEa hds hno hne hpost ⊢
  have hfnok := h.fnok
  obtain ⟨_, _, _, _, _, _, _, _, _, houts, _⟩ := hfnok
  -- an argument the call hands reaches `a` in no way but by being it
  have hargNo : ∀ j (hj : j < fn.params.length), j ≠ p → ∀ Eb, Γ (args.getD j 0) = some Eb →
      args.getD j 0 ≠ a ∧ a ∉ roots Eb.vdeps := fun j hj hjp Eb hEb => by
    obtain ⟨Eb', hEb', hlb, _⟩ := h.arg j hj
    rw [hEb] at hEb'; cases hEb'
    exact ⟨hne j (by rw [h.len]; exact hj) hjp, hno _ Eb hEb hlb⟩
  -- what the call adds to an argument it changes reaches no `thru` argument
  have hextra : ∀ k d, d ∈ outHeld Γ fn args k ++ heldOfArgs Γ args → d.root ≠ a := by
    intro k d hd hda
    rcases List.mem_append.mp hd with hd | hd
    · obtain ⟨o, ho, hdo⟩ := List.mem_flatMap.mp hd
      have hoo := (List.mem_filter.mp ho).1
      obtain ⟨⟨hjl, _⟩, _, _⟩ := houts o hoo
      have hjp : o.2.1 ≠ p := fun e => hthr.2 o hoo (e ▸ hpthru)
      unfold argDeps at hdo
      split at hdo
      · cases hdo
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp hdo
        obtain ⟨Eb, hEb, _⟩ := h.arg o.2.1 hjl
        have hae : argE Γ (args.getD o.2.1 0) = Eb := by unfold argE; rw [hEb]; rfl
        rw [hae] at hd1
        obtain ⟨hn1, hn2⟩ := hargNo o.2.1 hjl hjp Eb hEb
        rcases roots_derive (List.mem_map_of_mem (f := Dep.root) hd1) with ⟨_, hb⟩ | ⟨ho', hr'⟩
        · exact hn1 (hb.symm.trans (by simpa using hda))
        · refine hn2 ?_
          have : d1.root ∈ roots Eb.vdeps := by
            unfold Entry.vdeps; rw [ho']
            simp only [Bool.false_eq_true, ↓reduceIte, roots, List.map_append, List.mem_append]
            exact Or.inl hr'
          rw [← hda]; simpa using this
    · unfold heldOfArgs at hd
      rcases List.mem_append.mp hd with hd | hd
      · obtain ⟨e, he, _, _, rfl⟩ := mem_compAll.mp hd
        obtain ⟨b, hb, _, hhe⟩ := mem_argMem.mp he
        obtain ⟨j, hj, rfl⟩ := mem_args hb
        have hjp : j < fn.params.length := h.len ▸ hj
        obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq hjp
        obtain ⟨_, h1, hlb, _⟩ := h.arg j hjp
        rw [hEb] at h1; cases h1
        rw [hae] at hhe
        have := held_vdeps (roots_memDeps (coarseMem_roots hhe))
        exact hno _ Eb hEb hlb (by rw [← hda]; simpa using this)
      · obtain ⟨_, _, Eb, hEb, hlb, _, hdv, _⟩ := h.toCallA.argNames_mem hd
        exact hno _ Eb hEb hlb (by rw [← hda]; exact List.mem_map_of_mem hdv)
  -- after the call, only a binding already dead before it reaches `a`
  have hpostT : ∀ y E1, callPost Γ fn args y = some E1 → a ∈ roots E1.vdeps →
      ∃ E0, Γ y = some E0 ∧ E0.live = false ∧ E1.live = false ∧ E1.vdeps = E0.vdeps ∧
        E1.dtor = E0.dtor ∧ E1.mode = E0.mode := by
    intro y E1 h1 hra
    rcases h.post_src h1 with ⟨E0, h0, hm, hpa, hh, hd, hl0, _⟩ | ⟨k, hk, hmv, rfl, hm, hpa, hh, hl0⟩
    · have hv : E1.vdeps = E0.vdeps := by unfold Entry.vdeps; rw [hm, hpa, hh]
      rw [hv] at hra
      cases hl0' : E0.live
      · refine ⟨E0, h0, hl0', ?_, hv, hd, hm⟩
        cases hl1 : E1.live
        · rfl
        · rw [hl0 hl1] at hl0'; cases hl0'
      · exact absurd hra (hno y E0 h0 hl0')
    · exfalso
      have hkp : k ≠ p := fun e => by
        subst e; rw [List.getElem?_eq_getElem hk] at hpt
        rw [Option.some.inj hpt] at hmv; cases hmv
      obtain ⟨Eb, hEb, hlb, _⟩ := h.arg k hk
      obtain ⟨_, hn2⟩ := hargNo k hk hkp Eb hEb
      have hae : argE Γ (args.getD k 0) = Eb := by unfold argE; rw [hEb]; rfl
      have hv : E1.vdeps ⊆ Eb.vdeps ++ outHeld Γ fn args k ++ heldOfArgs Γ args := by
        intro d hd
        unfold Entry.vdeps at hd; rw [hm, hpa, hh] at hd
        generalize hq : fn.params[k] = q at hd hmv
        obtain ⟨pm, t'⟩ := q
        have hvE : ∀ d, d ∈ (if Eb.mode.ownSlot then [] else Eb.path) ++ Eb.held → d ∈ Eb.vdeps :=
          fun d h => h
        cases pm with
        | inp => simp [PMode.moves] at hmv
        | sink =>
          simp only [postEnt, hae] at hd
          exact List.mem_append_left _ (List.mem_append_left _ (hvE d hd))
        | inout b =>
          simp only [postEnt, hae] at hd
          rcases List.mem_append.mp hd with hd | hd
          · exact List.mem_append_left _ (List.mem_append_left _ (hvE d (List.mem_append_left _ hd)))
          · split at hd
            · rcases List.mem_append.mp hd with hd | hd
              · rcases List.mem_append.mp hd with hd | hd
                · exact List.mem_append_left _ (List.mem_append_left _ (hvE d (List.mem_append_right _ hd)))
                · exact List.mem_append_left _ (List.mem_append_right _ hd)
              · exact List.mem_append_right _ hd
            · exact List.mem_append_left _ (List.mem_append_left _ (hvE d (List.mem_append_right _ hd)))
      obtain ⟨d, hd, hda⟩ := List.mem_map.mp hra
      rcases List.mem_append.mp (hv hd) with hd | hd
      · rcases List.mem_append.mp hd with hd | hd
        · exact hn2 (hda ▸ List.mem_map_of_mem hd)
        · exact hextra k d (List.mem_append_left _ hd) hda
      · exact hextra k d (List.mem_append_right _ hd) hda
  -- `a` itself, after the call: what it was, live
  have hout : ∀ v, keptRen fn args base kv v ≠ a := by
    have := (h.thru_facts (thruArgsL_of (args := args) hp)).1; rw [ha] at this; exact this
  have hax : a ≠ x := fun e => by rw [e, h.fresh] at hEa; cases hEa
  obtain ⟨E1, h1⟩ : ∃ E1, callPost Γ fn args a = some E1 := by
    have := h.postdt.1 a; rw [hEa] at this; exact Option.isSome_iff_exists.mp this
  have hl1 : E1.live = true := hpost E1 h1
  obtain ⟨E0, h0, _, ht0⟩ := h.postdt.2 _ E1 h1
  rw [hEa] at h0; cases h0
  have hm1 : E1.mode = Ea.mode ∧ E1.held = Ea.held := by
    rcases h.post_src h1 with ⟨E0, h0, hm, _, hh, _⟩ | ⟨k, hk, hmv, hka, _⟩
    · rw [hEa] at h0; cases h0; exact ⟨hm, hh⟩
    · exfalso
      by_cases hkp : k = p
      · subst hkp; rw [List.getElem?_eq_getElem hk] at hpt
        rw [Option.some.inj hpt] at hmv; cases hmv
      · exact hne k (by rw [h.len]; exact hk) hkp hka
  have hty : Ea.ty = t := by
    obtain ⟨Eb, hEb, _, hok, _⟩ := h.arg p hplt
    rw [ha, hEa] at hEb; cases hEb
    rw [List.getElem?_eq_getElem hplt] at hpt
    rw [Option.some.inj hpt] at hok; exact hok
  have hnint : E1.ty ≠ .int := by
    obtain ⟨t', ht', hown, _⟩ := hthr.1 p hpthru
    rw [ht'] at hpt; cases hpt
    rw [ht0, hty]; intro he; rw [he] at hown; simp [Ty.owning] at hown
  have hΦa : (callS Γ F fn args base x kv).Φ a = some E1 := by
    rw [h.frame_of hout hax, h1]; simp [clean_id (Or.inl hnint) hl1]
  -- no live binding of the frame reaches `a`
  have hfree : ∀ y E', (callS Γ F fn args base x kv).Φ y = some E' → E'.live = true →
      a ∉ roots E'.vdeps := by
    intro y E' hy hl' hra
    obtain ⟨_, E2, h2, rfl⟩ := h.frame_some hy
    rw [clean_live] at hl'
    have hra' : a ∈ roots E2.vdeps := List.map_subset _ (fun _ hd => Entry.clean_vdeps_sub hd) hra
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h2; subst h2
      rw [callX_vdeps] at hra'; cases hra'
    · simp only [setE, upd_ne _ _ hyx] at h2
      obtain ⟨_, _, _, hd, _, _, _⟩ := hpostT y E2 h2 hra'
      rw [hl'] at hd; cases hd
  refine ⟨E1, hΦa, hl1, by rw [hm1.1]; exact hcan, fun d hd _ hdr => ?_, fun y E hy hdt hos => ?_,
    fun q E hq hrb d hd hdr _ => ?_, hfree⟩
  · rw [hm1.2] at hd
    exact hno _ Ea hEa hl (by rw [← hdr]; exact held_vdeps (List.mem_map_of_mem hd))
  · obtain ⟨_, E2, h2, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dtor] at hdt
    rw [clean_mode] at hos
    cases hm : hitsMem .drop false a E2.clean
    · rfl
    · exfalso
      unfold hitsMem at hm
      simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq, List.any_eq_true,
        Bool.not_eq_true'] at hm
      obtain ⟨hg, d, hd, ⟨hdr, hnm⟩, hk⟩ := hm
      have hd2 := Entry.clean_vdeps_sub hd
      by_cases hyx : y = x
      · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h2; subst h2
        rw [callX_vdeps] at hd2; cases hd2
      · simp only [setE, upd_ne _ _ hyx] at h2
        obtain ⟨E0, h0, _, _, hv, hdt0, hm0⟩ := hpostT y E2 h2 (hdr ▸ List.mem_map_of_mem hd2)
        obtain ⟨E0', h0', _, ht0'⟩ := h.postdt.2 _ E2 h2
        rw [h0] at h0'; cases h0'
        have := hds y E0 h0 (hdt0 ▸ hdt) (hm0 ▸ hos)
        unfold hitsMem at this
        simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq,
          Bool.not_eq_true', not_and] at this
        rcases this with hg0 | hn0
        · rw [clean_ty, clean_mode] at hg
          rcases hg with hg | hg
          · exact (by simpa [ht0'] using hg0 : ¬ (E0.ty ≠ .int ∨ E0.mode = .rootb)) (Or.inl (ht0' ▸ hg))
          · exact (by simpa [ht0'] using hg0 : ¬ (E0.ty ≠ .int ∨ E0.mode = .rootb)) (Or.inr (hm0 ▸ hg))
        · exact hn0 d (hv ▸ hd2) ⟨hdr, hnm⟩ hk
  · have hl' := h.sOK.Φrb q E hq hrb
    exact absurd (by rw [← hdr]; exact held_vdeps (List.mem_map_of_mem hd)) (hfree q E hq hl')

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
      obtain ⟨h1, h2, h3a, h3b, h3c⟩ := h.sOK.N_mut d hd hb
      refine ⟨h1, fun hm => ?_, h3a, fun v d' hd' => ?_, h3c⟩
      case refine_2 =>
        rw [callST_pe] at hd'
        cases hc : fn.thruOn.contains v
        · rw [thruPe_not hc] at hd'; exact h3b v d' hd'
        · rw [thruPe_thru hc] at hd'; simp [Entry.vdeps, Mode.ownSlot] at hd'
      rcases List.mem_append.mp hm with hm | hm
      · exact h2 (List.mem_append_left _ hm)
      · -- (a name an argument holds is of no `thru` argument: `ThruArgsOK`)
        obtain ⟨p, hp, hpe⟩ := List.mem_map.mp hm
        obtain ⟨_, _, _, _, _, _, _, hno, _, _⟩ := h.thruArgs p hp
        have hdN : d ∈ argNames Γ args := (List.mem_filter.mp hd).1
        obtain ⟨j, _, Ea, hEa, hl, _, hdv, _⟩ := h.toCallA.argNames_mem hdN
        exact hno _ Ea hEa hl (by rw [hpe]; exact List.mem_map_of_mem hdv)
    T_R := fun r hr => h.thru_notR hr
    T_Fc := fun r hr => h.thru_notFc hr
    T_N := fun d hd => h.thru_notN (List.mem_filter.mp hd).1
    σ_T := fun v d hd hT => (h.thruσ_T hd hT).2.2.1
    σ_T_inj := fun v w r hv hw hT => by
      have hdv : (⟨r, .self⟩ : Dep) ∈ thruσ Γ F fn args base x kv v := by
        have := List.mem_singleton_self (⟨r, .self⟩ : Dep); rw [← hv] at this; exact this
      have hdw : (⟨r, .self⟩ : Dep) ∈ thruσ Γ F fn args base x kv w := by
        have := List.mem_singleton_self (⟨r, .self⟩ : Dep); rw [← hw] at this; exact this
      obtain ⟨hv1, hpv, _, hrv⟩ := h.thruσ_T hdv hT
      obtain ⟨hw1, hpw, _, hrw⟩ := h.thruσ_T hdw hT
      obtain ⟨_, _, _, _, _, _, _, _, hne, _⟩ := h.thruArgs _ hpv
      obtain ⟨tw, htw⟩ := Fn.mem_thruOn hpw
      have hwl : w - fn.nvars < args.length := by
        rw [h.len]; exact (List.getElem?_eq_some_iff.mp htw).1
      by_cases he : w - fn.nvars = v - fn.nvars
      · exact (Nat.sub_add_cancel hv1).symm.trans (by rw [← he]; exact Nat.sub_add_cancel hw1)
      · exact absurd (hrw.symm.trans hrv) (hne _ hwl he)
    pe_rb := fun v => by
      rw [callST_pe]; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc]; exact h.sOK.pe_rb v
      · rw [thruPe_thru hc]
    pe_out := fun v d hd hn => by
      rw [callST_pe] at hd; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc] at hd; exact h.sOK.pe_out v d hd hn
      · rw [thruPe_thru hc] at hd; simp [Entry.vdeps, Mode.ownSlot] at hd
    pe_dtor := fun v => by
      rw [callST_pe]; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc]; exact h.sOK.pe_dtor v
      · rw [thruPe_thru hc]
    pe_dbind := fun v => by
      rw [callST_pe]; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc]; exact h.sOK.pe_dbind v
      · rw [thruPe_thru hc]
    pe_held := fun v d hd => by
      rw [callST_pe] at hd ⊢; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc] at hd ⊢; exact h.sOK.pe_held v d hd
      · rw [thruPe_thru hc] at hd; cases hd
    pe_names := fun v d hd hn => by
      rw [callST_pe] at hd ⊢; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc] at hd ⊢; exact h.sOK.pe_names v d hd hn
      · rw [thruPe_thru hc] at hd; simp [Entry.vdeps, Mode.ownSlot] at hd
    pe_T := fun v d hd hT => by
      rw [callST_pe] at hd; cases hc : fn.thruOn.contains v
      · rw [thruPe_not hc] at hd; exact h.pe_notT hc hd hT
      · rw [thruPe_thru hc] at hd; simp [Entry.vdeps, Mode.ownSlot] at hd
    -- (no `thru` parameter is called yet, `CallH.thruOn`: no root is changed)
    T_ent := fun r hr => by
      obtain ⟨p, hp, _⟩ := List.mem_map.mp hr
      rw [h.thruOn] at hp; cases hp }

end CallH

end A2

namespace A2

/-! AGORA-1316 stage 3b: the callee's view with `thru` parameters
(`sigCtxT`), what it binds. -/

/-- A binding of the callee's view: `sigCtx`'s, or a `thru` parameter, a
    borrow of its region, or that region, of the parameter's type. -/
theorem sigCtxT_cases {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtxT fn v = some E) :
    (sigCtx fn v = some E ∧ (v < fn.params.length → v ∉ fn.thruOn) ∧
      (fn.params.length ≤ v → fn.nvars ≤ v → v - fn.nvars ∉ fn.thruOn)) ∨
    (∃ h : v < fn.params.length, v ∈ fn.thruOn ∧
      E = ⟨fn.params[v].2, .bor, true, [⟨fn.nvars + v, .self⟩], [], false, false, false, false⟩) ∨
    (fn.params.length ≤ v ∧ ∃ h : fn.nvars ≤ v ∧ v - fn.nvars < fn.params.length, v - fn.nvars ∈ fn.thruOn ∧
      E = ⟨(fn.params[v - fn.nvars]'h.2).2, .region, false, [], [], false, false, false, false⟩) := by
  unfold sigCtxT at hv
  split at hv
  · rename_i ht
    refine Or.inl ⟨hv, fun _ hm => (by rw [ht] at hm; cases hm), fun _ _ hm => (by rw [ht] at hm; cases hm)⟩
  · dsimp only at hv
    split at hv
    · rename_i hvl
      split at hv
      · rename_i hc
        exact Or.inr (Or.inl ⟨hvl, by simpa using hc, (Option.some.inj hv).symm⟩)
      · rename_i hc
        exact Or.inl ⟨hv, fun _ hm => hc (by simpa using hm), fun hle => absurd hvl (Nat.not_lt.mpr hle)⟩
    · rename_i hvl
      split at hv
      · rename_i h'
        split at hv
        · rename_i hc
          exact Or.inr (Or.inr ⟨Nat.le_of_not_lt hvl, h', by simpa using hc, (Option.some.inj hv).symm⟩)
        · rename_i hc
          exact Or.inl ⟨hv, fun h => absurd h hvl, fun _ _ hm => hc (by simpa using hm)⟩
      · rename_i h'
        exact Or.inl ⟨hv, fun h => absurd h hvl, fun _ hle hm => h' ⟨hle,
          (List.getElem?_eq_some_iff.mp (Fn.mem_thruOn hm).choose_spec).1⟩⟩

/-- Where `sigCtxT` is `sigCtx`: at a parameter that is no `thru` one. -/
theorem sigCtxT_param {fn : Fn} {w : Nat} (hw : w < fn.params.length) (hnt : w ∉ fn.thruOn) :
    sigCtxT fn w = sigCtx fn w := by
  unfold sigCtxT
  split
  · rfl
  · dsimp only; rw [dif_pos hw, if_neg (by simpa using hnt)]

/-- ... and at the region of one, or of none at all. -/
theorem sigCtxT_region {fn : Fn} {v : Nat} (hn : fn.params.length < fn.nvars) (hvl : v < fn.params.length)
    (hnt : v ∉ fn.thruOn) : sigCtxT fn (fn.nvars + v) = sigCtx fn (fn.nvars + v) := by
  unfold sigCtxT
  split
  · rfl
  · dsimp only
    have hge : ¬ (fn.nvars + v < fn.params.length) :=
      Nat.not_lt.mpr (Nat.le_of_lt (Nat.lt_of_lt_of_le hn (Nat.le_add_right _ _)))
    rw [dif_neg hge]
    split
    · rw [if_neg (by simpa using hnt)]
    · rfl

/-- A `thru` parameter's region, of the parameter's type. -/
theorem sigCtxT_thruRegion {fn : Fn} {v : Nat} (hn : fn.params.length < fn.nvars) (hvl : v < fn.params.length)
    (hv : v ∈ fn.thruOn) :
    sigCtxT fn (fn.nvars + v) = some ⟨fn.params[v].2, .region, false, [], [], false, false, false, false⟩ := by
  unfold sigCtxT
  have hne : fn.thruOn ≠ [] := fun h => by rw [h] at hv; cases hv
  have hge : ¬ (fn.nvars + v < fn.params.length) :=
    Nat.not_lt.mpr (Nat.le_of_lt (Nat.lt_of_lt_of_le hn (Nat.le_add_right _ _)))
  have hin : fn.nvars ≤ fn.nvars + v ∧ fn.nvars + v - fn.nvars < fn.params.length :=
    ⟨Nat.le_add_right _ _, by rw [Nat.add_sub_cancel_left]; exact hvl⟩
  rw [if_neg hne]
  simp only [dif_neg hge, Nat.add_sub_cancel_left]
  rw [dif_pos ⟨Nat.le_add_right _ _, hvl⟩, if_pos (by simpa using hv)]

/-- What a `sigCtxT` binding sets is never a destructor's. -/
theorem sigCtxT_flags {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtxT fn v = some E) :
    E.dtor = false ∧ E.dbind = false := by
  rcases sigCtxT_cases hv with ⟨h, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
  · exact sigCtx_flags h
  · exact ⟨rfl, rfl⟩
  · exact ⟨rfl, rfl⟩

/-- **The callee's view is well formed**: what a live binding depends on is
    bound as a root. -/
theorem sigCtxT_wf (fn : Fn) (hn : fn.params.length < fn.nvars) : CtxWF (sigCtxT fn) := by
  refine ⟨?_, fun v E hv hd => absurd hd (by simp [(sigCtxT_flags hv).2]),
    fun v E hv hd => absurd hd (by simp [(sigCtxT_flags hv).1]),
    fun v E hv hd => absurd hd (by simp [(sigCtxT_flags hv).2])⟩
  intro v E hv hl _ r hr
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨hvl, hvt, rfl⟩ | ⟨_, _, _, rfl⟩
  · rcases sigCtx_cases hs with ⟨h, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · rcases mem_regionP_vdeps hd with hd | ⟨rfl, hvl, hrg⟩
      · rw [paramE_vdeps] at hd
        split at hd
        · obtain ⟨w, b, t', rfl, hp, _⟩ := mem_symNames' hd
          have hwl : w < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
          have hwt : w ∉ fn.thruOn := fun hm => by
            obtain ⟨t, ht⟩ := Fn.mem_thruOn hm; rw [hp] at ht; cases ht
          exact ⟨_, by rw [sigCtxT_param hwl hwt]; exact sigCtx_of hp, by simp [paramE, Mode.isRoot]⟩
        · cases hd
      · by_cases ht : v ∈ fn.thruOn
        · exact ⟨_, sigCtxT_thruRegion hn hvl ht, rfl⟩
        · refine ⟨regionE, ?_, rfl⟩
          rw [sigCtxT_region hn hvl ht, sigCtx_gt (show fn.params.length < fn.nvars + v by omega)]
          simp [isRegionIdx, Fn.thruOn, hvl, hrg]
    · simp [Entry.vdeps] at hd
    · simp [regionE, Entry.vdeps, Mode.ownSlot] at hd
  · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.append_nil,
      List.mem_singleton] at hd
    subst hd
    exact ⟨_, sigCtxT_thruRegion hn hvl hvt, rfl⟩
  · cases hl


/-- What a live binding of the callee's view holds by name is an `inout`
    parameter's symbolic name, bound and live. -/
theorem sigCtxT_names (fn : Fn) : NameWF (sigCtxT fn) := by
  intro v E hv hl hn d hd b t hk
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
  · obtain ⟨Er, hEr, h1, h2, h3, h4, h5, h6⟩ := sigCtx_names fn v E hs hl hn d hd b t hk
    -- (what is named is an `inout` parameter, no `thru` one)
    rcases sigCtx_cases hEr with ⟨hwl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hwt : d.root ∉ fn.thruOn := fun hm => by
        obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm
        rw [List.getElem?_eq_getElem hwl] at ht'
        rw [regionP_mode, Option.some.inj ht'] at h4
        simp [paramE, Mode.ownSlot] at h4
      exact ⟨_, by rw [sigCtxT_param hwl hwt]; exact hEr, h1, h2, h3, h4, h5, h6⟩
    · simp at h1
    · simp [regionE, Mode.ownSlot] at h4
  · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.append_nil,
      List.mem_singleton] at hd
    subst hd; cases hk
  · cases hl

theorem sigCtx_fresh {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtx fn v = some E) : E.fresh = false := by
  unfold sigCtx at hv
  split at hv
  · simp only [Option.some.injEq] at hv; subst hv
    rw [regionP_fresh]; unfold paramE; split <;> (try split) <;> rfl
  · split at hv
    · simp only [Option.some.injEq] at hv; subst hv; rfl
    · split at hv
      · simp only [Option.some.injEq] at hv; subst hv; rfl
      · cases hv

/-- No binding of the callee's view is fresh. -/
theorem sigCtxT_freshOK (fn : Fn) : FreshOK (sigCtxT fn) := by
  refine FreshOK.of_none fun v E hv => ?_
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
  · exact sigCtx_fresh hs
  · rfl
  · rfl

/-- The callee's view holds nothing in memory rooted at the binding that
    holds it: a `thru` parameter holds its region, past the variables. -/
theorem sigCtxT_noSelfDep (fn : Fn) (hn : fn.params.length < fn.nvars) : NoSelfDep (sigCtxT fn) := by
  intro v E hv hl hne d hd hnm hno
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨hvl, _, rfl⟩ | ⟨_, _, _, rfl⟩
  · exact sigCtx_noSelfDep fn hn v E hs hl hne d hd hnm hno
  · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.append_nil,
      List.mem_singleton] at hd
    subst hd
    intro he
    have h1 : fn.nvars + v = 0 + v := by rw [Nat.zero_add]; exact he
    have h2 := Nat.add_right_cancel h1
    have hvl' : v < fn.params.length := hvl
    omega
  · cases hl


namespace CallH

variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}
  {kv : KeptV}

/-- **The callee's view with `thru` parameters is a callee context as the
    call sets it up** (`sig_abs`, with each `thru` region standing for its
    argument, of the parameter's type). -/
theorem sigT_abs (h : CallH P Γ F x fn args base kv) (hthr : thruOK fn) :
    (callST Γ F fn args base x kv).AbsOK (sigCtxT fn) := by
  have hab := h.sig_abs
  have hn : fn.params.length < fn.nvars := h.fnok.2.1
  have hlt : ∀ {v}, v ∈ fn.thruOn → v < fn.params.length := fun hm =>
    (List.getElem?_eq_some_iff.mp (Fn.mem_thruOn hm).choose_spec).1
  have hpe : ∀ v, v ∉ fn.thruOn → (callST Γ F fn args base x kv).pe v = (callS Γ F fn args base x kv).pe v :=
    fun v hv => by rw [callST_pe, thruPe_not (by simpa using hv)]; rfl
  refine ⟨fun v E hv hrb => ?_, fun v E b hv hm => ?_, fun v bh hb => ?_, fun v E hv => ?_,
    fun v hp => ?_, hab.2.2.2.2.2⟩
  · rcases sigCtxT_cases hv with ⟨hs, h1, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
    · have hnt : v ∉ fn.thruOn := fun hm => h1 (hlt hm) hm
      rw [hpe v hnt]; exact hab.1 v E hs hrb
    · simp at hrb
    · simp at hrb
  · rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
    · exact hab.2.1 v E b hs hm
    · simp at hm
    · simp at hm
  · obtain ⟨E, hs, hm, hty, hfx⟩ := hab.2.2.1 v bh hb
    change bndOf fn.params v = some bh at hb
    unfold bndOf at hb
    split at hb
    · rename_i b t hpv
      have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hpv).1
      have hnt : v ∉ fn.thruOn := fun hm' => by
        obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm'; rw [hpv] at ht'; cases ht'
      exact ⟨E, by rw [sigCtxT_param hvl hnt]; exact hs, hm, hty, hfx⟩
    · cases hb
  · rcases sigCtxT_cases hv with ⟨hs, _, h2⟩ | ⟨hvl, _, rfl⟩ | ⟨hle, h', hvt, rfl⟩
    · obtain ⟨hreg, hrok⟩ := hab.2.2.2.1 v E hs
      refine ⟨hreg, fun hr => Or.inl ?_⟩
      rcases hrok hr with ⟨hi, _⟩ | ⟨_, _, _, hrT, _⟩
      · -- an ordinary region (at no `thru` parameter's index) stands for
        -- frozen memory, no changed root
        refine ⟨hi, fun d hd hT => ?_⟩
        rcases mem_thruσ hd with ⟨hv1, hp, _⟩ | hd'
        · exact h2 (Nat.le_trans (Nat.le_of_lt hn) hv1) hv1 hp
        · exact h.thru_notR hT (RSetup.mem_allKinds (h.callS_σ_sub v hd'))
      · simp [callS] at hrT
    · refine ⟨⟨fun hr => (by cases hr), fun hr => ?_⟩, RSetup.RegOK.of_ne (by simp)⟩
      obtain ⟨hle, _⟩ := isRegionIdx_iff.mp (hr : isRegionIdx fn v = true)
      exact absurd (Nat.lt_of_lt_of_le hvl (Nat.le_trans (Nat.le_of_lt hn) hle)) (Nat.lt_irrefl _)
    · refine ⟨⟨fun _ => isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hvt⟩, fun _ => by rfl⟩, fun _ => Or.inr ?_⟩
      obtain ⟨t, hpt⟩ := Fn.mem_thruOn hvt
      obtain ⟨Ea, hEa, hEt⟩ := h.thru_frame hpt hvt
      have hte : (fn.params[v - fn.nvars]'h'.2).2 = t := by
        rw [List.getElem?_eq_getElem h'.2] at hpt; rw [Option.some.inj hpt]
      obtain ⟨t', ht', hown, _⟩ := hthr.1 _ (List.mem_filter.mp hvt).1
      rw [ht'] at hpt; cases hpt
      refine ⟨isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hvt⟩, args.getD (v - fn.nvars) 0, ?_, thruArgsL_of hvt,
        Ea, hEa, by rw [hEt]; exact hte.symm, ?_⟩
      · show thruσ Γ F fn args base x kv v = _
        unfold thruσ
        rw [if_pos ⟨h'.1, by have := Nat.add_lt_add_left h'.2 fn.nvars; rwa [Nat.add_sub_cancel' h'.1] at this,
          by simpa using hvt⟩]
      · show (fn.params[v - fn.nvars]'h'.2).2 ≠ .int
        rw [hte]; intro he; rw [he] at hown; simp [Ty.owning] at hown
  · obtain ⟨hle, hvl, hrg⟩ := isRegionIdx_iff.mp (hp : isRegionIdx fn v = true)
    by_cases hvt : v - fn.nvars ∈ fn.thruOn
    · have := sigCtxT_thruRegion hn hvl hvt
      rw [Nat.add_sub_cancel' hle] at this
      exact ⟨_, this, rfl⟩
    · obtain ⟨E, hs, hm⟩ := hab.2.2.2.2.1 v hp
      refine ⟨E, ?_, hm⟩
      have := sigCtxT_region hn hvl hvt
      rw [Nat.add_sub_cancel' hle] at this
      rw [this]; exact hs

end CallH

end A2
