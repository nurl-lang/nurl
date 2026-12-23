module

public import A2.CallInv

@[expose] public section

/-! A2 — AGORA-1174: a call that keeps a view of a `sink` argument. The
callee, typed beside a ghost view of the kept parameter (`KeepOK`), returns
a result holding the parameter's buffer whole; the caller's view of the
argument follows the buffer into the result (`StmtT.assignm`). -/

namespace A2

/-- Away from a kept parameter's ghost, the kept signature is the plain one. -/
theorem sigOf_notGhost {fn : Fn} {kv : KeptV} {v : Var} (hg : ¬ IsGhost fn kv v) : sigOf fn kv v = sigCtx fn v := by
  rcases kv with _ | ⟨j, u, sv⟩
  · rfl
  · show sigCtxK fn j u v = _
    simp only [sigCtxK, upd_ne _ _ (fun e => hg ⟨j, u, sv, rfl, e⟩)]

/-- Renamings that agree on a statement's variables rename it alike. -/
theorem Expr.rename_congr {f g : Var → Var} (e : Expr) (h : ∀ v ∈ e.vars, f v = g v) : e.rename f = e.rename g := by
  induction e <;> simp_all [Expr.rename, Expr.vars]

theorem Rhs.rename_congr {f g : Var → Var} (r : Rhs) (h : ∀ v ∈ r.vars, f v = g v) : r.rename f = r.rename g := by
  cases r <;> simp only [Rhs.rename, Rhs.vars, List.mem_cons, List.mem_append, List.mem_singleton,
    List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at h ⊢
  all_goals first
    | (simp only [h]; done)
    | (rw [Expr.rename_congr _ h])
    | (rw [h.1, Expr.rename_congr _ h.2])
    | (rw [h.1, h.2])
    | (rw [h.1, Expr.rename_congr _ (fun v hv => h.2 v (Or.inl hv)), Expr.rename_congr _ (fun v hv => h.2 v (Or.inr hv))])
    | (rw [h.1]; congr 1; apply List.map_congr_left; intro c hc; rw [h.2 c.1 (List.mem_map_of_mem hc)])
    | (rename_i a e1 e2; rw [h a (Or.inl (Or.inl rfl)), Expr.rename_congr e1 (fun v hv => h v (Or.inl (Or.inr hv))),
        Expr.rename_congr e2 (fun v hv => h v (Or.inr hv))])

theorem Edit.rename_congr {f g : Var → Var} (op : Edit) (h : ∀ v ∈ op.vars, f v = g v) : op.rename f = op.rename g := by
  cases op <;> simp only [Edit.rename, Edit.vars, List.mem_cons, List.mem_append, List.mem_singleton,
    List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at h ⊢
  all_goals first
    | (simp only [h]; done)
    | (rw [Expr.rename_congr _ h])
    | (rw [Expr.rename_congr _ (fun v hv => h v (Or.inl hv)), h _ (Or.inr rfl)])

theorem Stmt.rename_congr {f g : Var → Var} (s : Stmt) (hs : s.src = true) (h : ∀ v ∈ s.vars, f v = g v) :
    s.rename f = s.rename g := by
  induction s <;> (try simp only [Stmt.src, Bool.and_eq_true] at hs) <;>
    simp only [Stmt.rename, Stmt.vars] at h ⊢
  all_goals (try simp at hs)
  all_goals congr 1
  all_goals first
    | exact h _ (by simp)
    | (apply List.map_congr_left; intro v hv; exact h v (by simp [hv]))
    | exact Rhs.rename_congr _ (fun v hv => h v (by simp [hv]))
    | exact Expr.rename_congr _ (fun v hv => h v (by simp [hv]))
    | exact Edit.rename_congr _ (fun v hv => h v (by simp [hv]))
    | (rename_i ih; exact ih (by simp_all) (fun v hv => h v (by simp [hv])))
    | (rename_i ih _; exact ih (by simp_all) (fun v hv => h v (by simp [hv])))

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

/-- The end of a call, binding by binding, for every binding but `x`, the
    result slot and a kept view: unbound on both sides, or the exits' entry
    is weaker than the summary's, depends on the caller's bindings only,
    and (but at an `inout` argument) still holds what the summary's holds. -/
theorem fin_key (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = []) {Δa : Ctx} (hdt : DomTy (sigOf fn kv) Δa)
    (hio : ∀ i (hi : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δa i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isRegionIdx fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = []))
    (hΔf : ∀ v E, Δa v = some E → E.dtor = false ∧ E.dbind = false)
    (y : Var) (hyx : y ≠ x) (hyr : y ≠ base + fn.params.length)
    (hysv : ∀ j u sv, kv = some (j, u, sv) → y ≠ sv) :
    (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) y = none ∧
      callPost Γ fn args y = none) ∨
    ∃ E Et, exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) y = some E ∧
      callPost Γ fn args y = some Et ∧ (∀ d ∈ E.vdeps, (Γ d.root).isSome) ∧
      ((¬ ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = y) →
        Et.live = true → (Et.ty ≠ .int ∨ Et.mode = .rootb) → ∀ d ∈ Et.vdeps, d ∈ E.vdeps) ∧
      EntryWeaker E Et := by
    have hcases : (∃ v, (callS Γ F fn args base x kv).ρ v = y ∧
        (Δa v = none → (callS Γ F fn args base x kv).canon Δa y = none)) ∨
        ((∀ v, (callS Γ F fn args base x kv).ρ v ≠ y) ∧
          (callS Γ F fn args base x kv).canon Δa y = (callS Γ F fn args base x kv).Φ y) := by
      rcases RSetup.canon_cases_sub h.sOK Δa y with ⟨v, hv, _, hc⟩ | ⟨v, hv, _, hc⟩ | hfr
      · exact Or.inl ⟨v, hv, fun hn => by rw [hc, hn]; rfl⟩
      · exact Or.inl ⟨v, hv, fun _ => hc⟩
      · exact Or.inr hfr
    rcases hcases with ⟨v, hv, hc⟩ | ⟨hy, hc⟩
    · change keptRen fn args base kv v = y at hv
      rcases keptRen_cases fn args base kv v with ⟨hng, hkr⟩ | ⟨j, u, sv, hk, _, hkr⟩
      rotate_left
      · exact absurd (hkr ▸ hv).symm (hysv j u sv hk)
      rw [hkr] at hv
      rcases callRen_cases fn.params args base v with ⟨b, t, hvp, hr⟩ | ⟨hnv, hr⟩
      · -- an `inout` argument
        rw [hr] at hv; subst hv
        have hvl := lt_of_get hvp
        have hpv := get_of hvp
        obtain ⟨Ei, hEi, hEil, hEih, hEi0⟩ := hio v hvl b (by rw [hpv])
        obtain ⟨E0, h0, hm0, ht0⟩ := hdt.2 v Ei hEi
        rw [sigOf_notGhost hng, sigCtx_of hvp] at h0; cases h0
        simp only [paramE, regionP_mode, regionP_ty] at hm0 ht0
        obtain ⟨hat, hheld⟩ := h.inout_at hvp hEi hm0 (fun d hd => isOutRegion.of_nil hton (hEih d hd))
        obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hvl
        obtain ⟨_, h1, _, hok, hmv, _⟩ := h.arg v hvl
        rw [hEa] at h1; cases h1
        simp only [hpv, paramOK] at hok
        obtain ⟨hty, hcan, _⟩ := hok
        have hown : Ea.mode = .own := by
          rcases hcan with hm | ⟨b', hm, _⟩
          · exact hm
          · exact absurd hm (h.noInout _ Ea b' hEa)
        obtain ⟨Et, hEt, _⟩ := h.postdm.get hEa
        have hak : args[v]? = some (args.getD v 0) := by
          simp [List.getD, show v < args.length from h.len ▸ hvl]
        have hu : ∀ k', k' ≠ v → args[k']? ≠ some (args.getD v 0) := by
          intro k' hk' he
          have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
          have hge : args.getD k' 0 = args.getD v 0 := by simp [List.getD, he]
          exact hk' (h.moving hvl (h.len ▸ hk'l) (by rw [hpv]; rfl) hge)
        obtain ⟨E2, h2, ht2, hm2, _, hh2, _⟩ := killNames_get _ hEt
        have hpost := callPostAux_at fn.params args 0 v Γ hak hu hvp rfl E2 h2
        simp only [postEnt, Nat.zero_add, hae] at hpost
        obtain ⟨hpt, hpm, _, hph, _⟩ := hpost
        rw [← ht2] at hpt; rw [← hm2] at hpm; rw [← hh2] at hph
        have hrb : Ei.mode ≠ .rootb := by rw [hm0]; simp
        have hvd : ∀ d ∈ (rrE fn.params base 0 (callPe Γ fn.params args)
            ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v Ei))).vdeps, (Γ d.root).isSome := by
          intro d hd
          have hos : (rrE fn.params base 0 (callPe Γ fn.params args)
              ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v Ei))).mode.ownSlot = true := by
            simp [rrE, liftE_eq _ hrb, hm0, liftMode, Mode.ownSlot]
          simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append] at hd
          exact (hheld d hd).1
        -- A2-drop.2: the argument is no binding `letd` made (`CallDtorSafe`), so neither is it after
        have hEtb : Et.dbind = false := by
          cases hb : Et.dbind with
          | false => rfl
          | true =>
            obtain ⟨E0, h0, hd0⟩ := h.post_dbind hEt hb
            rw [hEa] at h0; cases h0
            rw [h.dsafe.2.2 v hvl b (by rw [hpv]) Ea hEa] at hd0; cases hd0
        refine Or.inr ⟨rrE fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v Ei)),
          Et, hat, hEt, hvd, fun hno => absurd ⟨v, b, t, hvp, rfl⟩ hno, ?_⟩
        refine ⟨?_, ?_, fun hr => by simp [rrE, liftE_eq _ hrb, hm0, liftMode] at hr,
          fun _ => ⟨by simp [rrE, liftE_eq _ hrb, hEil], fun ho => ?_, fun d hd => ?_⟩,
          fun hd => absurd hd (by simp [rrE, liftE_eq _ hrb, (hΔf v Ei hEi).1]),
          by rw [hEtb]; simp [rrE, liftE_eq _ hrb, (hΔf v Ei hEi).2],
          fun hd => absurd (h.postwf.arm _ Et hEt hd) (by rw [hEtb]; simp),
          fun hd => absurd hd (by simp [rrE, liftE_eq _ hrb, (hΔf v Ei hEi).2]),
          fun _ _ hb _ => (by rw [hpm, hown] at hb; cases hb),
          fun _ hb hf => absurd hf (by
            -- AGORA-1179: an `inout` argument whose type holds views is not
            -- held-fresh after the call
            have htv : t.holdsView = true := by
              rcases hb with hb | ⟨_, _, hb⟩
              · rw [hpm, hown] at hb; cases hb
              · rw [hpt, hty] at hb; exact hb
            obtain ⟨E3, h3, hf3⟩ := killNames_hf _ hEt
            rw [hf3, callPostAux_at_hf fn.params args 0 v Γ hak hu hvp htv _ h3]; simp)⟩
        · rw [hpt, hty]; simp [rrE, liftE_eq _ hrb, ht0]
        · rw [hpm, hown]; simp [rrE, liftE_eq _ hrb, hm0, liftMode]
        · simp [rrE, liftE_eq _ hrb, hm0, liftMode, Mode.ownSlot] at ho
        · rw [hph, ← hae]
          by_cases hv : t.holdsView = true
          · simp only [hv, ↓reduceIte]; exact (hheld d hd).2
          · -- an `inout` parameter whose type holds no views holds nothing
            have hv' : t.holdsView = false := by simpa using hv
            have he0 := hEi0 (by rw [hpv]; exact hv')
            simp only [rrE, RSetup.subE_held, liftE_eq _ hrb, he0, ht0, hm0, Mode.ownSlot, hv', ownHeld] at hd
            simp [rds, rrL_nil] at hd
      · -- a parameter slot, the result slot, or a callee local
        rw [hr] at hv; subst hv
        refine Or.inl ⟨?_, h.post_none_ge (Nat.le_add_right _ _)⟩
        rcases Nat.lt_trichotomy v fn.params.length with hlt | heq | hgt
        · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hlt
          have := exits_slot (base := base) (pe := callPe Γ fn.params args) fn.params 0
            ((callS Γ F fn args base x kv).canon Δa) v fn.params[v] hget
            (fun b he => hnv b fn.params[v].2 (by rw [hget, ← he]))
          simpa using this
        · exact absurd (by rw [heq]) hyr
        · apply exits_none
          cases hpv : (callS Γ F fn args base x kv).isPi v
          · have hnone' : Δa v = none := by
              have := hdt.1 v; rw [sigOf_notGhost hng, h.sigCtx_pi hgt, hpv] at this
              cases h' : Δa v <;> simp_all
            exact hc hnone'
          · -- AGORA-937: a region's index: the call binds nothing there
            rw [← hr, ← hkr]
            show (callS Γ F fn args base x kv).canon Δa ((callS Γ F fn args base x kv).ρ v) = none
            rw [RSetup.canon_ρ_sub h.sOK, hpv]; rfl
    · -- the frame
      cases h1 : callPost Γ fn args y with
      | none =>
        refine Or.inl ⟨?_, rfl⟩
        apply exits_none
        rw [hc, h.frame_of hy hyx, h1]; rfl
      | some E1 =>
        obtain ⟨hat, hvd, hw, hin⟩ := h.frame_at (Δa := Δa) hy hyx h1
        exact Or.inr ⟨_, E1, hat, rfl, hvd, fun _ => hin, hw⟩

end CallH

/-- The exits leave a dependency rooted at or past the parameters' slots. -/
theorem rrL_off {base : Nat} {pe : Var → Entry} :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (L : List Dep), (∀ d ∈ L, base + i + ps.length ≤ d.root) →
      rrL ps base i pe L = L := by
  intro ps
  induction ps with
  | nil => intro i L _; rfl
  | cons p ps ih =>
    intro i L hL
    obtain ⟨pm, t⟩ := p
    have hL' : ∀ d ∈ L, base + (i + 1) + ps.length ≤ d.root := fun d hd => by
      have := hL d hd; simp only [List.length_cons] at this; omega
    cases pm with
    | inp =>
      simp only [rrL, ih (i + 1) L hL']
      exact reroot_of_ne (fun d hd he => by
        have := hL d hd; simp only [List.length_cons] at this; rw [he] at this; omega)
    | sink => exact ih (i + 1) L hL'
    | inout b => exact ih (i + 1) L hL'

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}

/-- AGORA-1174: at the call's end, the kept view is the callee's ghost,
    lifted: a view of the result slot. -/
theorem ghost_at {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    (hu : u.hasFn = false) {Δa : Ctx} (hg : Δa (keepIdx fn j) = some (ghostE u fn.params.length)) :
    exitsP fn.params base 0 (callPe Γ fn.params args)
      ((callS Γ F fn args base x (some (j, u, sv))).canon Δa) sv = some (ghostE u (base + fn.params.length)) := by
  have hnp : (callS Γ F fn args base x (some (j, u, sv))).isPi (keepIdx fn j) = false := by
    simp [callS, isRegionIdx_keep]
  have hc := RSetup.canon_some h.sOK hg hnp
  have hρk : (callS Γ F fn args base x (some (j, u, sv))).ρ (keepIdx fn j) = sv := keptRen_ghost fn args base j u sv
  have hρn : (callS Γ F fn args base x (some (j, u, sv))).ρ fn.params.length = base + fn.params.length := by
    rw [h.ρ_le (Nat.le_refl _), ren_res]
  rw [hρk] at hc
  have hsub : (callS Γ F fn args base x (some (j, u, sv))).subD ⟨base + fn.params.length, .view⟩ =
      [⟨base + fn.params.length, .view⟩] :=
    RSetup.subD_keep h.sOK (Or.inr ⟨fn.params.length, hρn.symm, h.isPi_sig (Nat.le_refl _)⟩)
  have hE : (callS Γ F fn args base x (some (j, u, sv))).subE
      ((callS Γ F fn args base x (some (j, u, sv))).liftE (keepIdx fn j) (ghostE u fn.params.length)) =
      ghostE u (base + fn.params.length) := by
    simp only [RSetup.liftE, RSetup.subE, ghostE, RSetup.heldA, ownHeld]
    simp [rds, Dep.ren, hρn, hsub, Ty.hasFn, hu, liftMode]
  rw [hE] at hc
  have hsv := (h.kept_get rfl).2.2.2.2.2.2.2
  refine (exits_at h.pe_lt fn.params 0 _ hc (fun k p hkp _ he => ?_) (fun d hd k t hk => ?_)).trans ?_
  · rw [he] at hsv; exact absurd hsv (Nat.not_lt.mpr (by omega))
  · simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd
    have := lt_of_get hk; intro he; simp only [Nat.add_zero] at he; have := Nat.add_left_cancel he; omega
  · congr 1
    simp only [rrE, ghostE]
    rw [rrL_off fn.params 0 _ (fun d hd => by simp at hd; subst hd; simp), rrL_nil]

/-- At the kept view, the summary has the view as the caller had it, ended
    or not: a view of a slice. -/
theorem post_sv {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) :
    ∃ E, callPost Γ fn args sv = some E ∧ E.ty = .slice u ∧ E.mode = .bor := by
  obtain ⟨_, _, hsv, _, _, hsva, _, _⟩ := h.kept_get rfl
  obtain ⟨E, hE, hm⟩ := h.postdm.get hsv
  refine ⟨E, hE, ?_, by rw [hm]; rfl⟩
  obtain ⟨E2, h2, ht2, _⟩ := killNames_get _ hE
  obtain ⟨E0, h0, ht0, _⟩ := callPostAux_frame fn.params args 0 Γ
    (fun pa hpa _ he => hsva (by rw [← he]; exact (List.of_mem_zip hpa).2)) E2 h2
  rw [hsv] at h0; cases h0
  rw [ht2, ht0]; rfl

end CallH

/-- An owner's entry with another path is as weak: an owner's path is no
    dependency (`Entry.vdeps`), and an owner is fixed only as an `inout`
    binding. -/
theorem EntryWeaker.path_own {E Et : Entry} (hw : EntryWeaker E Et) (hos : E.mode.ownSlot = true)
    (hio : ∀ b, E.mode ≠ .inout b) (p : List Dep) : EntryWeaker { E with path := p } Et := by
  have hnb : E.mode ≠ .bor := fun he => by rw [he] at hos; cases hos
  refine ⟨hw.ty, hw.mode, fun hf => ?_, fun hl => ?_, hw.dtor, hw.dbind, hw.raise, hw.dheld,
    fun hl ht hm _ => absurd (hw.mode ▸ hm) hnb, hw.heldFresh⟩
  · rcases hf with hm | ⟨b, hm, _⟩
    · rw [show E.mode = .rootb from hm] at hos; cases hos
    · exact absurd hm (hio b)
  · obtain ⟨h1, _, h3⟩ := hw.live hl
    exact ⟨h1, fun h => (by simp only at h; rw [hos] at h; cases h), h3⟩

/-- Where nothing an entry depends on, or borrows, is rooted at a moved
    owner, the move leaves it. -/
theorem Entry.moveAllL_off {ys : List Var} {x : Var} {E : Entry} (hp : ∀ d ∈ E.path, d.root ∉ ys)
    (hh : ∀ d ∈ E.held, d.root ∉ ys) : E.moveAllL ys x = E := by
  unfold Entry.moveAllL; rw [rootToL_of_not hp, rootToL_of_not hh]

/-- After `y` moved whole into `x` (`keepCtx`), `y` may end: no binding
    depends on it in memory any more, and no borrowed parameter changes it
    by name that did not before. -/
theorem EndOK.keepCtx {Γ : Ctx} {y x : Var} {Ey : Entry} {t : Ty} (hxy : x ≠ y) (hdv : t.dtorViews = false)
    (hdb : ∀ E0, Γ y = some E0 → E0.dbind = false) (hnp : NoPin Γ y) :
    EndOK (keepCtx [y] x Γ Ey t []) y := by
  have hmv : ∀ E0 : Entry, ∀ d ∈ (E0.moveAllL [y] x).vdeps, d.kind.isName = false → d.root ≠ y := by
    intro E0 d hd hnm he
    rw [Entry.moveAllL_vdeps] at hd
    rcases rootToL_mem_cases hd with ⟨_, hn⟩ | ⟨hx, _, _⟩
    · exact hn ⟨by simp [he], hnm⟩
    · exact hxy (hx ▸ he)
  refine ⟨fun p E hp hm d hd hb he => ?_, fun v E hv hd hos => ?_, fun v E hv hdb' hos hn d hd hnm => ?_⟩
  · rcases keepCtx_get hp with ⟨_, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE] at hm
    · exact hnp p E0 h0 hm d (by simpa [Entry.vdeps] using hd) hb he
    · rw [Entry.moveAllL_vdeps] at hd
      rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨hx, _, _⟩
      · exact hnp p E0 h0 hm d hd hb he
      · exact hxy (hx ▸ he)
  · rcases keepCtx_get hv with ⟨_, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE, hdv] at hd
    · simp at hd
    · unfold hitsMem
      simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq, Bool.not_eq_true']
      exact Or.inr fun d hd' hr => hmv E0 d hd' hr.1.2 hr.1.1
  · rcases keepCtx_get hv with ⟨_, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE, hdv] at hdb'
    · simp only [List.mem_singleton] at hvy; subst hvy
      rw [hdb E0 h0] at hdb'; cases hdb'
    · exact hmv E0 d hd hnm

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}

/-- The end of a kept call is weaker than its summary with the kept view at
    the result: the result's slot moved whole into `x` (`StmtT.assignm`), the
    view with it, and the slot's scope ended. -/
theorem fin_weakerK {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) (hton : fn.thruOn = [])
    {Δa : Ctx} (hdt : DomTy (sigOf fn (some (j, u, sv))) Δa)
    (hio : ∀ i (hi : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δa i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isRegionIdx fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = []))
    (hΔf : ∀ v E, Δa v = some E → E.dtor = false ∧ E.dbind = false)
    {Γb : Ctx} (hΓb : exitsP fn.params base 0 (callPe Γ fn.params args)
      ((callS Γ F fn args base x (some (j, u, sv))).canon Δa) = Γb)
    {Er' : Entry} (hl' : Er'.live = true) (hm' : Er'.mode = .own) (ht' : Er'.ty = fn.resTy)
    (hh' : ∀ d ∈ Er'.held, (Γ d.root).isSome ∧ d ∈ (callRes Γ fn args).held)
    (hro : fn.resOwn = true) (hdv : Er'.ty.dtorViews = false)
    (hg : Γb sv = some (ghostE u (base + fn.params.length))) :
    Weaker (exitScope (base + fn.params.length) (keepCtx [base + fn.params.length] x Γb Er' Er'.ty []))
      (upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x))) := by
  obtain ⟨_, _, hsvΓ, _, hsvx, hsva, _, hsvlt⟩ := h.kept_get rfl
  have hx1 : callPost Γ fn args x = none := by
    have := h.postdm.1 x; rw [h.fresh] at this; cases h' : callPost Γ fn args x <;> simp_all
  have hxr : x ≠ base + fn.params.length := by
    intro e; have := vlt h.xlt; rw [e] at this; exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
  have hsvr : sv ≠ base + fn.params.length := by
    intro e; have := vlt hsvlt; rw [e] at this; exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
  have hT : ∀ y, y ≠ x → y ≠ sv →
      upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x)) y = callPost Γ fn args y :=
    fun y hyx hys => by simp [setE, upd_ne _ _ hyx, upd_ne _ _ hys]
  have hS : ∀ y, y ≠ base + fn.params.length →
      exitScope (base + fn.params.length) (keepCtx [base + fn.params.length] x Γb Er' Er'.ty []) y =
        (keepCtx [base + fn.params.length] x Γb Er' Er'.ty [] y).map (killE .replace false (base + fn.params.length)) :=
    fun y hy => by simp [exitScope, upd_ne _ _ hy, A2.kill]
  have hheldr : ∀ d ∈ Er'.held, d.root ≠ base + fn.params.length := fun d hd => (h.dom_ne (hh' d hd).1).2
  -- the bindings other than `x`, the result slot and the view: as the exits left them
  have hoth : ∀ y E, y ≠ x → y ≠ base + fn.params.length → Γb y = some E →
      (∀ d ∈ E.vdeps, (Γ d.root).isSome) →
      exitScope (base + fn.params.length) (keepCtx [base + fn.params.length] x Γb Er' Er'.ty []) y =
        some { E with path := A2.rootToL [base + fn.params.length] x E.path } ∧
      (E.mode.ownSlot = false → A2.rootToL [base + fn.params.length] x E.path = E.path) := by
    intro y E hyx hyr hy hvd
    have hv : ∀ d ∈ E.vdeps, d.root ∉ [base + fn.params.length] := fun d hd hm => by
      simp only [List.mem_singleton] at hm; exact (h.dom_ne (hvd d hd)).2 hm
    have hheld : ∀ d ∈ E.held, d.root ∉ [base + fn.params.length] := fun d hd =>
      hv d (by unfold Entry.vdeps; exact List.mem_append_right _ hd)
    have hmv : E.moveAllL [base + fn.params.length] x =
        { E with path := A2.rootToL [base + fn.params.length] x E.path } := by
      unfold Entry.moveAllL; rw [rootToL_of_not hheld]
    refine ⟨?_, fun hos => rootToL_of_not fun d hd => hv d (by unfold Entry.vdeps; simp [hos, hd])⟩
    rw [hS y hyr, keepCtx_ne hyx (by simpa using hyr), hy]
    simp only [Option.map_some, hmv]
    rw [killE_nohit]
    intro d hd he
    have : d ∈ E.vdeps := by
      have hvv := Entry.moveAllL_vdeps [base + fn.params.length] x E
      rw [hmv, rootToL_of_not hv] at hvv; rw [hvv] at hd; exact hd
    exact hv d this (by simp [he])
  have hGs : exitScope (base + fn.params.length) (keepCtx [base + fn.params.length] x Γb Er' Er'.ty []) sv =
      some (ghostE u x) := by
    rw [hS sv hsvr, keepCtx_ne hsvx (by simpa using hsvr), hg]
    simp only [Option.map_some, Option.some.injEq]
    have hm : (ghostE u (base + fn.params.length)).moveAllL [base + fn.params.length] x = ghostE u x := by
      simp [ghostE, Entry.moveAllL, A2.rootToL, Dep.moveToL, Kind.isName]
    rw [hm, killE_nohit]
    intro d hd; simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; exact hxr
  have hGx : exitScope (base + fn.params.length) (keepCtx [base + fn.params.length] x Γb Er' Er'.ty []) x =
      some (keepE Er' Er'.ty []) := by
    rw [hS x hxr, keepCtx_x, Option.map_some, killE_nohit]
    intro d hd; rw [keepE_vdeps, List.append_nil] at hd; exact hheldr d hd
  have hkeepE : keepE Er' Er'.ty [] = ⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ := by
    simp [keepE, hdv]
  have hTsv : upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x)) sv =
      some (ghostE u x) := by simp
  have hTx : upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x)) x =
      some (callRes Γ fn args) := by simp [setE, upd_ne _ _ (Ne.symm hsvx)]
  have hTr : upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x))
      (base + fn.params.length) = none := by
    rw [hT _ (Ne.symm hxr) (Ne.symm hsvr)]; exact h.post_none_ge (Nat.le_add_right _ _)
  have hresm : resMode fn = .own := by simp [resMode, hro]
  -- a binding of the summary is no `inout` one
  have hnoio : ∀ y Et, callPost Γ fn args y = some Et → ∀ b, Et.mode ≠ .inout b := by
    intro y Et hy b hb
    obtain ⟨E0, h0, hm0⟩ := h.postdm.2 y Et hy
    exact h.noio y E0 b h0 (hm0 ▸ hb)
  have key : ∀ y, y ≠ x → y ≠ base + fn.params.length → y ≠ sv →
      (Γb y = none ∧ callPost Γ fn args y = none) ∨
      ∃ E Et, Γb y = some E ∧ callPost Γ fn args y = some Et ∧ (∀ d ∈ E.vdeps, (Γ d.root).isSome) ∧
        ((¬ ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = y) →
          Et.live = true → (Et.ty ≠ .int ∨ Et.mode = .rootb) → ∀ d ∈ Et.vdeps, d ∈ E.vdeps) ∧
        EntryWeaker E Et := by
    intro y hyx hyr hys
    have := (h.fin_key hton) hdt hio hΔf y hyx hyr (fun j' u' sv' he => by cases he; exact hys)
    rw [hΓb] at this; exact this
  refine ⟨fun y => ?_, ?_, ?_, ?_⟩
  · by_cases hyr : y = base + fn.params.length
    · rw [hyr, exitScope_none, hTr]; exact ⟨Iff.rfl, fun E _ hE => by cases hE⟩
    by_cases hys : y = sv
    · rw [hys, hGs, hTsv]
      exact ⟨by simp, fun E E' hE hE' => by cases hE; cases hE'; exact EntryWeaker.refl _⟩
    by_cases hyx : y = x
    · rw [hyx, hGx, hTx]
      refine ⟨by simp, fun E E' hE hE' => ?_⟩
      cases hE; cases hE'
      rw [hkeepE]
      exact RSetup.EntryWeaker.mk' (by simp [callRes, ht']) (by simp [callRes, hresm])
        (by simp) (by simp [callRes]) (fun h => by simp [Mode.ownSlot] at h) (fun d hd => (hh' d hd).2)
    rw [hT y hyx hys]
    rcases key y hyx hyr hys with ⟨h1, h2⟩ | ⟨E, Et, h1, h2, hvd, _, hw⟩
    · rw [hS y hyr, keepCtx_ne hyx (by simpa using hyr), h1, h2]
      exact ⟨Iff.rfl, fun E _ hE => by cases hE⟩
    · obtain ⟨he, hp⟩ := hoth y E hyx hyr h1 hvd
      rw [he, h2]
      refine ⟨by simp, fun E1 E2 hE1 hE2 => ?_⟩
      cases hE1; cases hE2
      cases hos : E.mode.ownSlot
      · rw [hp hos]; exact hw
      · exact hw.path_own hos (fun b hb => hnoio y Et h2 b (by rw [hw.mode, hb])) _
  · have hw0 := h.postwf.add hx1 (fun _ _ r hr => h.reswf r hr)
    obtain ⟨Es, hEs, _, hEsm⟩ := h.post_sv
    have hsv0 : setE (callPost Γ fn args) x (callRes Γ fn args) sv = some Es := by
      simp [setE, upd_ne _ _ hsvx, hEs]
    exact hw0.setE (x := sv) ⟨Es, hsv0, fun hr => by rw [hEsm] at hr; cases hr⟩
      (fun _ _ r hr => by
        simp [ghostE, Entry.vdeps, Mode.ownSlot, roots] at hr; subst hr
        exact Or.inr ⟨Ne.symm hsvx, callRes Γ fn args, by simp [setE], by simp [callRes, hresm, Mode.isRoot]⟩)
      (fun hd => by simp [ghostE] at hd) (fun hd => by simp [ghostE] at hd) (fun hd => by simp [ghostE] at hd)
  · obtain ⟨Es, hEs, hEst, hEsm⟩ := h.post_sv
    have hsv0 : setE (callPost Γ fn args) x (callRes Γ fn args) sv = some Es := by
      simp [setE, upd_ne _ _ hsvx, hEs]
    exact NameWF.setE h.resnames (x := sv)
      (fun Ex hEx => by rw [hsv0] at hEx; cases hEx; exact ⟨by simp [ghostE, hEst], by simp [ghostE, hEsm]⟩)
      (fun Ex hEx hn => by rw [hsv0] at hEx; cases hEx; have := hn.2.2.1; rw [hEsm] at this; cases this)
      (fun _ _ d hd b t hk => by simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; cases hk)
  · intro y Et hy hl hn d hd hnm hko
    have hnr : ∀ r, (r = x ∨ ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = r) →
        d.root ≠ r → NoReachX (upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x))) r d := by
      intro r hr hne
      refine ⟨hne, fun Ep hp hm hpl hre => ?_⟩
      obtain ⟨q, Eq, hq, hqm, _, d', hd', hn', hr'⟩ := hre.last Ep hp hm hpl
      have hqs : q ≠ sv := by
        intro e; rw [e, hTsv] at hq; cases hq; simp [ghostE] at hqm
      have hqx : q ≠ x := by
        intro e; rw [e, hTx] at hq; cases hq; exact resMode_ne' fn (by simpa [callRes] using hqm)
      rw [hT q hqx hqs] at hq
      obtain ⟨h1, h2⟩ := h.post_rootb_anch hq hqm hd' hn'
      rcases hr with rfl | ⟨i, b, t, hp, rfl⟩
      · exact h1 hr'
      · exact h2 i b t hp hr'.symm
    by_cases hyr : y = base + fn.params.length
    · rw [hyr, hTr] at hy; cases hy
    by_cases hys : y = sv
    · rw [hys, hTsv] at hy; cases hy
      exact Or.inl ⟨ghostE u x, by rw [hys]; exact hGs, hd⟩
    by_cases hyx : y = x
    · subst hyx; rw [hTx] at hy; cases hy
      refine Or.inr (hnr y (Or.inl rfl) fun he => ?_)
      obtain ⟨Er, hEr, _⟩ := h.reswf d.root (List.mem_map_of_mem hd)
      rw [he, hx1] at hEr; cases hEr
    rw [hT y hyx hys] at hy
    by_cases hio' : ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = y
    · refine Or.inr (hnr y (Or.inr hio') ?_)
      by_cases hk : d.kind = .own
      · exact hko hk
      · exact h.postNoSelfDep y Et hy hl hn d hd hnm hk
    rcases key y hyx hyr hys with ⟨_, h2⟩ | ⟨E, Et', h1, h2, hvd, hin, _⟩
    · rw [h2] at hy; cases hy
    rw [h2] at hy; cases hy
    have hdE := hin hio' hl hn d hd
    obtain ⟨he, hp⟩ := hoth y E hyx hyr h1 hvd
    refine Or.inl ⟨_, he, ?_⟩
    cases hos : E.mode.ownSlot
    · rw [hp hos]; exact hdE
    · unfold Entry.vdeps at hdE ⊢; simp only [hos, ↓reduceIte, List.nil_append] at hdE ⊢; exact hdE

/-- The inside of a kept call is well-typed where the call was, given the
    body's end: the result slot, owned and live, moves whole into `x`
    (`StmtT.assignm`), the views of it with it, and its scope ends. -/
theorem typedIn_ofK {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) (hton : fn.thruOn = [])
    {Δa : Ctx} (habΔ : (callS Γ F fn args base x (some (j, u, sv))).AbsOK Δa)
    (hioΔ : ∀ v ∈ inoutArgs fn.params args, ∃ E,
      exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u, sv))).canon Δa) v = some E ∧
        E.mode.ownSlot = true ∧ E.live = true)
    (hbody : StmtT P .none ((callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))))
      (F ++ zNk Γ fn args base (some (j, u, sv)))
      (fn.body.rename (callRen fn.params args base)) ((callS Γ F fn args base x (some (j, u, sv))).canon Δa))
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false)
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False)
    (hko : KeepOut ((callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))))
      ((callS Γ F fn args base x (some (j, u, sv))).canon Δa) [])
    {Er' : Entry}
    (hr : exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u, sv))).canon Δa)
      (base + fn.params.length) = some Er')
    (hrl : Er'.live = true) (hrm : Er'.mode = .own) (hrt : Er'.ty = fn.resTy) (hrdb : Er'.dbind = false)
    (hro : fn.resOwn = true) (hrd : fn.resTy.holdsDtor = false)
    (hrb : ∀ d ∈ Er'.held, d.root < base)
    (hdeps : ∀ v E, exitsP fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x (some (j, u, sv))).canon Δa) v = some E →
      ∀ d ∈ E.vdeps, d.root ≠ x ∧ (d.kind.isName = true → d.root ≠ base + fn.params.length))
    (hnamed : DepsNamed (exitsP fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x (some (j, u, sv))).canon Δa)) Er'.held)
    {Δ : Ctx}
    (hfin : Weaker (exitScope (base + fn.params.length) (keepCtx [base + fn.params.length] x
        (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u, sv))).canon Δa))
        Er' Er'.ty [])) Δ) :
    StmtT P ξ ((callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv)))) F
      (callIn fn args base x) Δ := by
  obtain ⟨hfz, hQb, hDb, hBb, _, hbx⟩ := h.typedIn_wrap_nil hton habΔ hioΔ hbody hΔd hΔb hko
  generalize hΓb : exitsP fn.params base 0 (callPe Γ fn.params args)
    ((callS Γ F fn args base x (some (j, u, sv))).canon Δa) = Γb at hfz hr hfin hQb hDb hBb hbx hdeps hnamed
  have hge : ¬ (base + fn.params.length < base ∧ (Γ (base + fn.params.length)).isSome) :=
    fun hq => absurd hq.1 (Nat.not_lt.mpr (Nat.le_add_right _ _))
  have hxq : ¬ (x < base ∧ (Γ x).isSome) := fun hq => by simp [h.fresh] at hq
  have hrF : base + fn.params.length ∉ F := fun hm => by have := vlt (h.Flt _ hm); omega
  have hxr' : x ≠ base + fn.params.length := by
    intro he; have := vlt h.xlt; have := veq he; omega
  have hwfin := RSetup.canon_wf_sub h.sOK (h.sigOf_abs hton) h.sigOf_wf h.sigOf_names
  have hnmin := RSetup.canon_names_sub h.sOK (h.sigOf_abs hton) h.sigOf_names
  have hwfb : CtxWF Γb := StmtT.wf h.prog hfz hwfin
  have hdv : Er'.ty.dtorViews = false := by rw [hrt]; exact Ty.dtorViews_of_holdsDtor hrd
  have how : fn.resTy.owning = true := h.fnok.2.2.2.2.2.1 hro
  have hni : Er'.ty ≠ .int := by intro he; rw [hrt] at he; rw [he] at how; cases how
  -- the move of the result slot into `x`, its views with it
  have hX : (callX fn).mode = .own := by simp [callX, resMode, hro]
  have hmove : MoveOK Γb F [base + fn.params.length] := by
    intro w hw
    simp only [List.mem_singleton] at hw; subst hw
    refine ⟨Er', hr, hrl, hrm, by rw [hrt]; exact how, by rw [hrt]; exact hrd, hrF,
      ⟨hQb.noPin hge, hDb.dtorSafe hge _ _, hBb.dbindSafe hge⟩, fun v E hv _ d hd hnm => (hdeps v E hv d hd).2 hnm,
      fun d hd _ he => Nat.not_lt.mpr (Nat.le_add_right _ _) (he ▸ hrb d hd)⟩
  have hkeep : KeepH Γb [base + fn.params.length] Er'.held := by
    refine ⟨hnamed, fun d hd => ⟨fun w hw => ?_, ?_⟩⟩
    · simp only [List.mem_singleton] at hw; subst hw
      refine ⟨fun he => by have := hrb d hd; rw [he] at this; exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _)),
        fun Ep hp hm hl hre => ?_⟩
      obtain ⟨q, Eq, hq, hqm, _, d', hd', _, hr'⟩ := hre.last Ep hp hm hl
      have := (hQb q Eq hq hqm d' hd').1; rw [hr'] at this; exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
    · exact hwfb.live _ Er' hr hrl (Or.inl hni) d.root (List.mem_map_of_mem (by rw [own_vdeps hrm]; exact hd))
  have hasg := StmtT.assignm (P := P) (ξ := .none) (F := F) hbx (by simp [callX]) hX h.xF (by simp [callX, hrt])
    (by simp [callX]) (by simp [callX])
    (fun v E hv _ hx => by obtain ⟨d, hd, he⟩ := List.mem_map.mp hx; exact (hdeps v E hv d hd).1 he)
    ⟨hQb.noPin fun hq => by simp [h.fresh] at hq, hDb.dtorSafe hxq _ _, hBb.dbindSafe hxq⟩ hr hmove hkeep
  have hseq3 := StmtT.seq rfl hfz.ofNone hasg
  have hend : EndOK (keepCtx [base + fn.params.length] x Γb Er' Er'.ty []) (base + fn.params.length) :=
    EndOK.keepCtx hxr' hdv (fun E0 h0 => by rw [hr] at h0; cases h0; exact hrdb) (hQb.noPin hge)
  have hEinr : (callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))) (base + fn.params.length) =
      some ((callS Γ F fn args base x (some (j, u, sv))).liftE fn.params.length
        ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩) := by
    rw [h.canon_sigOf (h.ge_notKept (Nat.le_add_right _ _))]
    rw [show base + fn.params.length = callRen fn.params args base fn.params.length from
      (ren_res fn args base).symm, ← h.ρ_le (Nat.le_refl _)]
    exact h.canon_sig (sigCtx_res fn) (Nat.le_refl _) (fun hvl => absurd hvl (Nat.lt_irrefl _))
  have hEinm : ((callS Γ F fn args base x (some (j, u, sv))).liftE fn.params.length
      ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩).mode = resMode fn := by
    rw [RSetup.liftE_mode _ (resMode_ne' fn), RSetup.liftMode_resMode]
  have hci : callIn fn args base x = resFrame fn (base + fn.params.length)
      (.seq (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base))))
        (.assign x (.var (base + fn.params.length)))) := by
    show resFrame fn _ (.seq (.frozen _ _ (wrapParams fn.wps base 0 _)) _) = _
    rw [Fn.wps_nil hton, Fn.inB_nil hton, show (fun v => !(fn.ownArgs args).contains v) = _ from rfl]; rfl
  rw [hci]
  rcases resFrame_cases fn (base + fn.params.length)
      (.seq (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base))))
        (.assign x (.var (base + fn.params.length)))) with hrf | ⟨g, t, _, hty, _⟩
  · rw [hrf]
    exact StmtT.weakenOut hwfin hnmin
      (StmtT.scope ⟨_, hEinr, by rw [hEinm]; exact resMode_ne' fn⟩ hrF hseq3.ofNone hend) (Or.inr hfin)
  · rw [hty.holdsDtor] at hrd; cases hrd

/-- The inside of a kept call is well-typed where the call was: the caller's
    view of the kept argument ends as a view of the result. -/
theorem typedInK {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) (hton : fn.thruOn = [])
    (hsr : SrcRel P) (hu : u.hasFn = false) (hro : fn.resOwn = true) (hrd : fn.resTy.holdsDtor = false) :
    StmtT P ξ ((callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv)))) F
      (callIn fn args base x) (upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x))) := by
  obtain ⟨hjk, hjp, _, _, hsvx, _, _, hsvlt⟩ := h.kept_get rfl
  obtain ⟨hsrc, hn, hvars, _, hkeeps, _, _, hlends, hrholds, _⟩ := h.fnok
  obtain ⟨_, u', hju', Δa, hbody0, hΔf, ⟨Er, hEr, hErl, hErt, hErm, hErp, hErh, hEr0⟩, hio, hgΔ⟩ := hkeeps j hjk
  have hu' : u' = u := by
    rw [List.getElem?_eq_getElem (lt_of_get hjp), hju'] at hjp
    simp only [Option.some.injEq, Prod.mk.injEq, Ty.vec.injEq, true_and] at hjp; exact hjp
  subst hu'
  have hΔd : ∀ v E, Δa v = some E → E.dtor = false := fun v E h => (hΔf v E h).1
  obtain ⟨hren, habΔ⟩ := RSetup.StmtT.ren h.sOK h.prog hbody0 hsrc (h.sigOf_abs hton) h.sigOf_wf h.sigOf_names
    h.sigOf_freshOK h.sigOf_noSelfDep (fun ht => h.thruOrReady hton ht) (fun v hv => callS_isReg_lt (hvars v hv))
  have hbr : fn.body.rename (callS Γ F fn args base x (some (j, u', sv))).ρ =
      fn.body.rename (callRen fn.params args base) :=
    Stmt.rename_congr _ hsrc (fun v hv => (keptRen_body (kv := some (j, u', sv)) (args := args) (base := base) (hvars v hv) :))
  rw [hbr] at hren
  have hdt : DomTy (sigOf fn (some (j, u', sv))) Δa := StmtT.domTy hbody0 hsrc
  have hErv : ∀ d0 ∈ Er.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root := by
    intro d0 hd0
    unfold Entry.vdeps at hd0
    rcases List.mem_append.mp hd0 with hd | hd
    · split at hd
      · cases hd
      · rcases hErp d0 hd with hr | hr
        · exact Or.inr (Nat.le_trans (Nat.le_of_lt hn) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
        · exact Or.inl (hlends _ hr).1
    · rcases hErh d0 hd with hr | hr
      · exact Or.inr (Nat.le_trans (Nat.le_of_lt hn) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
      · exact Or.inl (hrholds _ hr).1
  obtain ⟨hl', hm', ht', _, hh'⟩ := h.res_props hErl hErt hErm hErp
    hErh hEr0
  have hErdb : Er.dbind = false := (hΔf _ Er hEr).2
  have hrdb : (rrE fn.params base 0 (callPe Γ fn.params args)
      ((callS Γ F fn args base x (some (j, u', sv))).subE
        ((callS Γ F fn args base x (some (j, u', sv))).liftE fn.params.length Er))).dbind = false := by
    simp [rrE, RSetup.liftE, hErm, resMode_ne', hErdb]
  have hres := h.res_at hEr hErm hErv
  have hg := h.ghost_at hu hgΔ
  have hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False := fun v E hv hd hos hn' => by
    obtain ⟨E0, h0, hd0, _⟩ := DKeep.of_src hsrc (StmtT.dkeep hbody0) v E hv hd hos hn' (by simp)
    rw [(sigOf_flags (kv := some (j, u', sv)) h0).2] at hd0; cases hd0
  have hrel := hsr hbody0 hsrc (sigCtxK_anch fn j u' hn) (sigCtxK_names hn j u')
  have hko : KeepOut ((callS Γ F fn args base x (some (j, u', sv))).canon (sigOf fn (some (j, u', sv)))) ((callS Γ F fn args base x (some (j, u', sv))).canon Δa) [] := by
    refine ⟨fun v E hv _ => ?_, fun v E' hv => ⟨by simp, ?_⟩⟩
    · rcases RSetup.canon_cases_sub h.sOK (sigOf fn (some (j, u', sv))) v with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ |
          ⟨hfr, hc⟩
      · rw [hc] at hv
        obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
        rw [RSetup.canon_ρs h.sOK _ hp]
        by_cases hrb : E0.mode = .rootb
        · exact ⟨_, by rw [hrel.rootb w E0 h0 hrb]; rfl, rfl, rfl, fun _ => rfl⟩
        · have hd := hrel.dom w; rw [show sigOf fn (some (j, u', sv)) w = sigCtxK fn j u' w from rfl] at h0
          rw [h0] at hd
          cases h1 : Δa w with
          | none => rw [h1] at hd; cases hd
          | some E1 =>
            obtain ⟨E0', h0', hm1, ht1⟩ := hrel.mode w E1 h1
            rw [h0] at h0'; cases h0'
            have hrb1 : E1.mode ≠ .rootb := by rw [hm1]; exact hrb
            refine ⟨_, rfl, ?_, ?_, fun hr => ?_⟩
            · simp only [Function.comp_apply, RSetup.subE_mode]
              rw [RSetup.liftE_mode _ hrb1, RSetup.liftE_mode _ hrb, hm1]
            · simp only [Function.comp_apply, RSetup.subE_ty]
              rw [RSetup.liftE_ty _ hrb1, RSetup.liftE_ty _ hrb, ht1]
            · simp only [Function.comp_apply, RSetup.subE_mode] at hr
              exact absurd ((RSetup.liftE_rootb h.sOK).mp hr) hrb
      · rw [hc] at hv; cases hv
      · rw [hc] at hv
        exact ⟨E, by rw [RSetup.canon_frame _ hfr]; exact hv, rfl, rfl, fun _ => rfl⟩
    · rcases RSetup.canon_cases_sub h.sOK Δa v with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ | ⟨hfr, hc⟩
      · rw [hc] at hv
        obtain ⟨E1, h1, _⟩ := Option.map_eq_some_iff.mp hv
        obtain ⟨E0, h0, _⟩ := hrel.mode w E1 h1
        exact ⟨_, by rw [RSetup.canon_ρs h.sOK _ hp, show sigOf fn (some (j, u', sv)) w = sigCtxK fn j u' w from rfl, h0]; rfl⟩
      · rw [hc] at hv; cases hv
      · rw [hc] at hv
        exact ⟨E', by rw [RSetup.canon_frame _ hfr]; exact hv⟩
  have hioΔ := h.inout_end_live habΔ (fun i hi b hb => by
    obtain ⟨Ei, a1, a2, a3, a4⟩ := hio i hi b hb
    exact ⟨Ei, a1, a2, fun d hd => isOutRegion.of_nil hton (a3 d hd), a4⟩)
  rw [Fn.wps_nil hton, h.pe_eq hton] at hioΔ
  have hbody := hren.mono (ξ' := .none) (fun _ _ h' => RSetup.liftX_none h')
  have hbx := (h.typedIn_wrap_nil hton habΔ hioΔ hbody hΔd hΔb hko).2.2.2.2.2
  generalize hE' : rrE fn.params base 0 (callPe Γ fn.params args)
      ((callS Γ F fn args base x (some (j, u', sv))).subE ((callS Γ F fn args base x (some (j, u', sv))).liftE fn.params.length Er)) = Er' at hres hl' hm' ht' hh' hrdb
  have hro' : resMode fn = .own := by simp [resMode, hro]
  rw [hro'] at hm'
  have hni : fn.resTy ≠ .int := by
    intro he; have := h.fnok.2.2.2.2.2.1 hro; rw [he] at this; cases this
  have hrn : base + fn.params.length ≠ x := fun he => by
    have := vlt h.xlt; rw [← he] at this; exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
  have key : ∀ y, y ≠ x → y ≠ base + fn.params.length → y ≠ sv →
      (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u', sv))).canon Δa) y = none ∧ callPost Γ fn args y = none) ∨
      ∃ E Et, exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u', sv))).canon Δa) y = some E ∧ callPost Γ fn args y = some Et ∧ (∀ d ∈ E.vdeps, (Γ d.root).isSome) ∧
        ((¬ ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = y) →
          Et.live = true → (Et.ty ≠ .int ∨ Et.mode = .rootb) → ∀ d ∈ Et.vdeps, d ∈ E.vdeps) ∧
        EntryWeaker E Et := fun y hyx hyr hys =>
    (h.fin_key hton) hdt hio hΔf y hyx hyr (fun j' u' sv' he => by cases he; exact hys)
  have hdeps : ∀ v E, exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u', sv))).canon Δa) v = some E →
      ∀ d ∈ E.vdeps, d.root ≠ x ∧ (d.kind.isName = true → d.root ≠ base + fn.params.length) := by
    intro v E hv d hd
    by_cases hvx : v = x
    · rw [hvx, hbx] at hv; cases hv; rw [callX_vdeps] at hd; cases hd
    by_cases hvr : v = base + fn.params.length
    · rw [hvr, hres] at hv; cases hv
      rw [own_vdeps hm'] at hd
      exact ⟨(h.dom_ne (hh' d hd).1).1, fun _ => (h.dom_ne (hh' d hd).1).2⟩
    by_cases hvs : v = sv
    · rw [hvs, hg] at hv; cases hv
      simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd
      exact ⟨hrn, fun hk => by cases hk⟩
    rcases key v hvx hvr hvs with ⟨h1, _⟩ | ⟨E1, _, h1, _, hvd, _⟩
    · rw [h1] at hv; cases hv
    · rw [h1] at hv; cases hv
      exact ⟨(h.dom_ne (hvd d hd)).1, fun _ => (h.dom_ne (hvd d hd)).2⟩
  have hnamed : DepsNamed (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x (some (j, u', sv))).canon Δa)) Er'.held := by
    intro d hd b t hk
    obtain ⟨hdΓ, hdR⟩ := hh' d hd
    have hcv : (callRes Γ fn args).vdeps = (callRes Γ fn args).held := own_vdeps (by simp [callRes, hro'])
    obtain ⟨Er0, h0, hl0, hh0, ht0, hos0, hcan0, hv0⟩ := h.resnames x (callRes Γ fn args) (by simp [setE]) rfl
      (Or.inl (by simpa [callRes] using hni)) d (by rw [hcv]; exact hdR) b t hk
    have hdx := (h.dom_ne hdΓ).1
    simp only [setE, upd_ne _ _ hdx] at h0
    have hds : d.root ≠ sv := by
      intro e; obtain ⟨Es, hEs, _, hEsm⟩ := h.post_sv; rw [e, hEs] at h0; cases h0
      rw [hEsm] at hos0; cases hos0
    rcases key d.root hdx (h.dom_ne hdΓ).2 hds with ⟨_, hn0⟩ | ⟨E, Et, hE, hEt, _, _, hw⟩
    · rw [hn0] at h0; cases h0
    · rw [hEt] at h0; cases h0
      obtain ⟨hlE, _, hhE⟩ := hw.live hl0
      refine ⟨E, hE, hlE, ?_, by rw [← hw.ty]; exact ht0, by rw [← hw.mode]; exact hos0, ?_, hv0⟩
      · rw [hh0] at hhE; exact List.eq_nil_iff_forall_not_mem.mpr (fun a ha => by simpa using hhE ha)
      · rcases hcan0 with h1 | h1
        · exact Or.inl h1
        · exact Or.inr (hw.mode ▸ h1)
  have hdv : Er'.ty.dtorViews = false := by rw [ht']; exact Ty.dtorViews_of_holdsDtor hrd
  have hfin := (h.fin_weakerK hton) hdt hio hΔf rfl hl' hm' ht' hh' hro hdv hg
  exact (h.typedIn_ofK hton) habΔ hioΔ hbody hΔd hΔb hko hres hl' hm' ht' hrdb hro hrd
    (fun d hd => h.domlt _ _ (Option.get_mem (hh' d hd).1)) hdeps hnamed hfin

/-- A kept call's expansion is well-typed where the call was. -/
theorem typedK {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) (hton : fn.thruOn = [])
    (hsr : SrcRel P) (hu : u.hasFn = false) (hro : fn.resOwn = true) (hrd : fn.resTy.holdsDtor = false)
    {k : Stmt} {Δ : Ctx} (hk : k.src = true)
    (hkT : StmtT P (ξ.under x) (upd (setE (callPost Γ fn args) x (callRes Γ fn args)) sv (some (ghostE u x))) F k Δ)
    (hpx : EndOK Δ x) :
    StmtT P ξ ((callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv)))) F
      (callStmt fn args base x k) (exitScope x Δ) :=
  StmtT.scope ⟨callX fn, h.canon_x _, by simp [callX, resMode_ne' fn]⟩ h.xF
    (StmtT.seq hk (h.typedInK hton hsr hu hro hrd) hkT) hpx

end CallH

end A2
