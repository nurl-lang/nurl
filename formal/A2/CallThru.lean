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

`callS` makes that substitution and records those roots (`callST` names it
here). What its setting asks of a changed root is proved from the call's
`thru` premises (`CallH.thru_ent`); the callee's view `sigCtxT` is a callee
context of it (`CallH.sigT_abs`). -/

namespace A2

variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}
  {kv : KeptV}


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

end CallH

end A2

namespace A2
namespace CallH

variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}
  {kv : KeptV}

/-- **The callee's view with `thru` parameters is a callee context as the
    call sets it up** (`sig_abs`, where each `thru` region stands for its
    argument, of the parameter's type). -/
theorem sigT_abs (h : CallH P Γ F x fn args base kv) : (callS Γ F fn args base x kv).AbsOK (sigCtxT fn) := by
  obtain ⟨_, hnv, _, _, _, _, hpar, _⟩ := h.fnok
  have hn : fn.params.length < fn.nvars := hnv
  have hlt : ∀ {v}, v ∈ fn.thruOn → v < fn.params.length := fun hm =>
    (List.getElem?_eq_some_iff.mp (Fn.mem_thruOn hm).choose_spec).1
  -- a region's index: a `thru` parameter's region, or an ordinary one
  have hreg : ∀ v, (callS Γ F fn args base x kv).isPi v = true → ∃ E, sigCtxT fn v = some E ∧ E.mode = .region := by
    intro v hp
    obtain ⟨hle, hvl, _⟩ := isRegionIdx_iff.mp (by rw [callS_isPi] at hp; exact hp)
    by_cases hvt : v - fn.nvars ∈ fn.thruOn
    · have := sigCtxT_thruRegion hn hvl hvt
      rw [Nat.add_sub_cancel' hle] at this
      exact ⟨_, this, rfl⟩
    · have := sigCtxT_region hn hvl hvt
      rw [Nat.add_sub_cancel' hle] at this
      rw [this, h.sigCtx_pi (by omega), hp]; exact ⟨_, rfl, rfl⟩
  refine ⟨fun v E hv hm => ?_, fun v E b hv hm => ?_, fun v bh hb => ?_, fun v E hv => ?_,
    fun v hp => hreg v hp, fun v => by simp [callS]⟩
  · rcases sigCtxT_cases hv with ⟨hv, hp1, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
    case inr.inl => simp at hm
    case inr.inr => simp at hm
    rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hvl
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg v hvl
      rw [regionP_mode] at hm
      generalize hp : fn.params[v] = p at hget hok hm
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp =>
        have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
        simp only [paramOK] at hok
        have hheld : (regionP fn v (paramE fn.params (.inp, t))).held =
            (if regioned (PMode.inp, t) then [⟨fn.nvars + v, .self⟩] else []) ++
              (paramE fn.params (.inp, t)).held := by
          unfold regionP; simp only [hvl, ↓reduceDIte]; rw [hp]; split <;> rfl
        refine ⟨?_, by rw [regionP_path]; rfl, _, ?_, by rw [hheld, regionP_ty]; rfl⟩
        · rw [regionP_ty]
          rw [h.pe_not (by simpa using hp1 hvl)]; show t = (callPe Γ fn.params args v).ty
          unfold callPe; rw [hget]; simp only [hae]
          split
          · rename_i hi; rw [← hok, hi]
          · exact hok.symm
        · intro d hd
          split at hd
          · rename_i hr
            simp only [List.mem_singleton] at hd; subst hd
            refine ⟨rfl, ?_⟩
            show isRegionIdx fn (fn.nvars + v) = true
            exact isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hvl, Or.inl (by simpa [hp] using hr)⟩
          · cases hd
      | sink => simp [paramE] at hm
      | inout b => simp [paramE] at hm
    · exact absurd hm (resMode_ne' fn)
    · simp [regionE] at hm
  · rcases sigCtxT_cases hv with ⟨hv, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩
    case inr.inl => simp at hm
    case inr.inr => simp at hm
    rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hvl
      have hmem : fn.params[v] ∈ fn.params := List.getElem_mem hvl
      rw [regionP_mode] at hm
      rw [regionP_ty]
      generalize hp : fn.params[v] = p at hget hm hmem
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inout b' =>
        simp only [paramE, Mode.inout.injEq] at hm; subst hm
        obtain ⟨_, _, hvec⟩ := hpar _ hmem
        exact ⟨hvec b' rfl, by simp [callS, bndOf, hget, paramE]⟩
      | inp => simp [paramE] at hm
      | sink => simp [paramE] at hm
    · exact absurd hm (resMode_inout fn b)
    · simp [regionE] at hm
  · simp only [callS, bndOf] at hb
    split at hb
    · rename_i b t hget
      simp only [Option.some.injEq] at hb; subst hb
      have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hget).1
      have hnt : v ∉ fn.thruOn := fun hm' => by
        obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm'; rw [hget] at ht'; cases ht'
      refine ⟨_, by rw [sigCtxT_param hvl hnt]; exact sigCtx_of hget, by simp [paramE], by simp [callS, paramE, hget],
        fun hfx => ⟨by simp [paramE], ?_⟩⟩
      rcases hfx with hfx | ⟨_, _, _, hhv⟩
      · simp [paramE] at hfx
      · simp only [regionP_ty, paramE] at hhv
        have hf : t.hasFn = false := by
          cases h' : t.hasFn
          · rfl
          · rw [hasFn_holdsView h'] at hhv; cases hhv
        rw [regionP_plain hget (by simp [regioned, hhv])]
        simp [paramE, hf]
    · cases hb
  · rcases sigCtxT_cases hv with ⟨hs, _, h2⟩ | ⟨hvl, _, rfl⟩ | ⟨hle, h', hvt, rfl⟩
    · -- `sigCtx`'s binding, at no `thru` parameter or region
      have hreg0 : E.mode = .region → fn.params.length < v ∧ E = regionE := fun hr => by
        rcases sigCtx_cases hs with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨hgt, _, _, _, rfl⟩
        · rw [regionP_mode] at hr
          generalize fn.params[v] = pt at hr; obtain ⟨pm, t⟩ := pt; cases pm <;> simp [paramE] at hr
        · exact absurd hr (resMode_region fn)
        · exact ⟨hgt, rfl⟩
      refine ⟨⟨fun hr => ?_, fun hp => ?_⟩, fun hr => Or.inl ?_⟩
      · obtain ⟨hgt, rfl⟩ := hreg0 hr
        rcases sigCtx_cases hs with ⟨hvl, h0⟩ | ⟨_, h0⟩ | ⟨_, hle, hvl, hrg, _⟩
        · omega
        · omega
        · rcases hrg with hrg | hrg <;> simp [callS, isRegionIdx, hle, hvl, hrg]
      · have hp' : (callS Γ F fn args base x kv).isPi v = true := hp
        obtain ⟨hle, hvl, hrg⟩ := isRegionIdx_iff.mp (hp : isRegionIdx fn v = true)
        have hgt : fn.params.length < v := Nat.lt_of_lt_of_le hn hle
        rw [h.sigCtx_pi hgt, hp'] at hs; cases hs; rfl
      · obtain ⟨hgt, rfl⟩ := hreg0 hr
        refine ⟨rfl, fun d hd hT => ?_⟩
        rcases h.mem_thruσ hd with ⟨hv1, hp, _⟩ | ⟨_, a, ha, hint, hd'⟩
        · exact h2 (Nat.le_of_lt hgt) hv1 hp
        · exact h.thru_notR hT (mem_callR.mpr ⟨a, ha, hint, coarseMem_roots hd'⟩)
    · -- a `thru` parameter: a borrow of its region
      refine ⟨⟨fun hr => (by cases hr), fun hp => ?_⟩, RSetup.RegOK.of_ne (by simp)⟩
      obtain ⟨hle, _⟩ := isRegionIdx_iff.mp (hp : isRegionIdx fn v = true)
      exact absurd (Nat.lt_of_lt_of_le hvl (Nat.le_trans (Nat.le_of_lt hn) hle)) (Nat.lt_irrefl _)
    · -- a `thru` parameter's region: it stands for its argument, of its type
      refine ⟨⟨fun _ => isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hvt⟩, fun _ => rfl⟩, fun _ => Or.inr ?_⟩
      obtain ⟨t, hpt⟩ := Fn.mem_thruOn hvt
      obtain ⟨Ea, hEa, hEt⟩ := h.thru_frame hpt hvt
      have hte : (fn.params[v - fn.nvars]'h'.2).2 = t := by
        rw [List.getElem?_eq_getElem h'.2] at hpt; rw [Option.some.inj hpt]
      have hthr : thruOK fn := (h.thruCall.1 (fun he => by rw [he] at hvt; cases hvt)).1
      obtain ⟨t', ht', hown, _⟩ := hthr.1 _ (List.mem_filter.mp hvt).1
      rw [ht'] at hpt; cases hpt
      refine ⟨isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hvt⟩, args.getD (v - fn.nvars) 0, ?_, thruArgsL_of hvt,
        Ea, hEa, by rw [hEt]; exact hte.symm, ?_⟩
      · show (callS Γ F fn args base x kv).σ v = _
        simp only [callS]
        rw [if_pos ⟨h'.1, by have := Nat.add_lt_add_left h'.2 fn.nvars; rwa [Nat.add_sub_cancel' h'.1] at this⟩,
          if_pos (by simpa using hvt)]
      · show (fn.params[v - fn.nvars]'h'.2).2 ≠ .int
        rw [hte]; intro he; rw [he] at hown; simp [Ty.owning] at hown

/-- **A call whose callee changes through its body is ready for the lift**
    (`ThruOrReady`), whether it reaches a `thru` parameter or not: route U
    reaches none (`CallThruOK`), so a call that does passes no views, and its
    callee calls no through-changing code (`ThruCallOK`). -/
theorem thruOrReadyT (h : CallH P Γ F x fn args base kv) (ht : fn.body.Thru P) :
    (callS Γ F fn args base x kv).ThruOrReady P fn.body := by
  by_cases hton : fn.thruOn = []
  · exact h.thruOrReady hton ht
  · rcases h.thru ht with hR | hc
    · exact Or.inl ⟨hR, fun g hg hgt => absurd hgt ((h.thruCall.1 hton).2 g hg)⟩
    · exact absurd hc.2.2.2.2.2.2 hton

end CallH
end A2
