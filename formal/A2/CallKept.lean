module

public import A2.CallKeep

@[expose] public section

/-! A2 — AGORA-1174 (item 3): the case of preservation of a call that keeps
a view of a `sink` argument (`KeptCase`). The step is the plain call's: the
kept call's context is the plain call's but at the kept view, which follows
the argument's buffer into the parameter's slot, where the call moved it. -/

namespace A2

theorem setE_get {Γ : Ctx} {x v : Var} {G E : Entry} (h : A2.setE Γ x G v = some E) :
    (v = x ∧ E = G) ∨ (v ≠ x ∧ Γ v = some E) := by
  by_cases hv : v = x
  · subst hv; simp [A2.setE] at h; exact Or.inl ⟨rfl, h.symm⟩
  · simp only [A2.setE, upd_ne _ _ hv] at h; exact Or.inr ⟨hv, h⟩

theorem setE_ne {Γ : Ctx} {x v : Var} {G : Entry} (hv : v ≠ x) : A2.setE Γ x G v = Γ v := by
  simp only [A2.setE, upd_ne _ _ hv]

/-- AGORA-1174 (item 3): re-viewing a borrow that nothing depends on keeps
    every reach: a reach that ends at it would start from a dependency
    rooted at it. -/
theorem NoSelf.reView {Γ0 : Ctx} {sv : Var} {E : Entry} (h : NoSelf Γ0)
    (hno : ∀ v Ev, Γ0 v = some Ev → v ≠ sv → sv ∉ roots Ev.vdeps) (hE : sv ∉ roots E.vdeps)
    (hm : E.mode ≠ .rootb) : NoSelf (A2.setE Γ0 sv E) := by
  have key : ∀ a c, Reaches (A2.setE Γ0 sv E) a c → c ≠ sv ∧ (a ≠ sv → Reaches Γ0 a c) := by
    intro a c hr
    induction hr with
    | @dir v Ev d hv hd hn ho =>
      rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨hvs, hv0⟩
      · exact ⟨fun e => hE (by rw [← e]; exact List.mem_map_of_mem hd), fun h => absurd rfl h⟩
      · exact ⟨fun e => hno v Ev hv0 hvs (by rw [← e]; exact List.mem_map_of_mem hd), fun _ => .dir hv0 hd hn ho⟩
    | @thru v p r Ep _ hp hpm hpl _ ih1 ih2 =>
      have hps : p ≠ sv := fun e => by
        subst e; simp [A2.setE] at hp; subst hp; exact hm hpm
      rw [setE_ne hps] at hp
      exact ⟨ih2.1, fun hv => .thru (ih1.2 hv) hp hpm hpl (ih2.2 hps)⟩
  intro v Ev hv hl hn hr
  have hvs : v ≠ sv := fun e => (key v v hr).1 e
  rw [setE_ne hvs] at hv
  exact h v Ev hv hl hn ((key v v hr).2 hvs)

/-- AGORA-1174 (item 3): **the memory invariant, with a borrow re-viewed**:
    a borrowed binding `sv` of a slice that nothing depends on, given as a
    live view of an owner `b` that its slot's value is valid through
    (`SlotOK`), keeps the memory invariant. -/
theorem MInv.reView {m : Mem} {Γ0 : Ctx} {sv b : Var} {u : Ty} {G0 : Entry} (hi : MInv m Γ0)
    (hG0 : Γ0 sv = some G0) (hG0m : G0.mode = .bor) (hG0t : G0.ty = .slice u)
    {Eb : Entry} (hb : Γ0 b = some Eb) (hbm : Eb.mode = .own) (hbsv : b ≠ sv)
    (hno : ∀ v Ev, Γ0 v = some Ev → v ≠ sv → sv ∉ roots Ev.vdeps)
    {sl : Slot} (hsv : m.st sv = some sl) (hsl : SlotOK m (ghostE u b) sl)
    (hnm : ∀ T, sl.val = some T → NamesIn T [])
    (hpf : ∀ o v, m.st sv = some ⟨o, some v⟩ → ∀ i,
      PkgNames m (A2.setE Γ0 sv (ghostE u b)) (ghostE u b) v i → PkgFreeId m i) :
    MInv m (A2.setE Γ0 sv (ghostE u b)) where
  dom v := by
    by_cases hv : v = sv
    · subst hv; simp [A2.setE, hsv]
    · rw [setE_ne hv]; exact hi.dom v
  slot v E hv := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · obtain ⟨_, _, hok, _⟩ := hi.slot _ G0 hG0
      rw [hG0t] at hok
      exact ⟨sl, hsv, hok, hsl⟩
    · exact hi.slot v E hv0
  heap := hi.heap
  nvSt := hi.nvSt
  selfOwn v E T hv hT ho := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · rw [hsv] at hT; cases hT; cases hsl.1 (by simp [ghostE])
    · exact hi.selfOwn v E T hv0 hT ho
  noInout v E b' hv := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · simp [ghostE]
    · exact hi.noInout v E b' hv0
  noDyn v E hv := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · simp [ghostE]
    · exact hi.noDyn v E hv0
  noRegion v E hv := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · simp [ghostE]
    · exact hi.noRegion v E hv0
  wf := hi.wf.setE (x := sv) ⟨G0, hG0, fun hr => by rw [hG0m] at hr; cases hr⟩
    (fun _ _ r hr => by
      simp [ghostE, Entry.vdeps, roots, Mode.ownSlot] at hr; subst hr
      exact Or.inr ⟨hbsv, Eb, hb, by simp [hbm, Mode.isRoot]⟩)
    (fun hd => by simp [ghostE] at hd) (fun hd => by simp [ghostE] at hd) (fun hd => by simp [ghostE] at hd)
  noSelf := hi.noSelf.reView hno
    (by simp [ghostE, Entry.vdeps, roots, Mode.ownSlot]; exact hbsv.symm) (by simp [ghostE])
  rootbLive p E hp hm := by
    rcases setE_get hp with ⟨rfl, rfl⟩ | ⟨_, hp0⟩
    · simp [ghostE] at hm
    · exact hi.rootbLive p E hp0 hm
  rootbLt p E hp hm := by
    rcases setE_get hp with ⟨rfl, rfl⟩ | ⟨_, hp0⟩
    · simp [ghostE] at hm
    · exact hi.rootbLt p E hp0 hm
  names := NameWF.setE hi.names
    (fun Ex h => by rw [hG0] at h; cases h; exact ⟨by simp [ghostE, hG0t], by simp [ghostE, hG0m]⟩)
    (fun Ex _ _ => Or.inr ⟨fun v Ev hvs hv _ _ d hd _ hr => hno v Ev hv hvs (by rw [← hr]; exact List.mem_map_of_mem hd),
      fun _ _ d hd hk => by simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; cases hk⟩)
    (fun _ _ d hd b t hk => by simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; cases hk)
  fresh := hi.fresh.setE
    (fun _ _ _ _ => ⟨by simp [ghostE], fun d hd => by
      simp [ghostE] at hd; subst hd
      exact ⟨by simp, Eb, by simp [A2.setE, upd_ne _ _ hbsv, hb], Or.inl hbm⟩⟩)
    (fun Ex h hm => by
      rw [hG0] at h; cases h; rw [hG0m] at hm; rcases hm with hm | ⟨_, hm⟩ <;> cases hm)
  held v E sl' T hv hl hs hT := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · rw [hsv] at hs; cases hs; exact hnm T hT
    · exact hi.held v E sl' T hv0 hl hs hT
  pkgs := hi.pkgs
  noPkg v E sl' T hv hs hT hf := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · exact hi.noPkg _ G0 sl' T hG0 hs hT (by rw [hG0t]; exact hf)
    · exact hi.noPkg v E sl' T hv0 hs hT hf
  armed v E sl' hv hs := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · intro hd; simp [ghostE] at hd
    · exact hi.armed v E sl' hv0 hs
  shares v E sl' T hv hs ho hT := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · have := hi.shares _ G0 sl' T hG0 hs ho hT; rwa [hG0t] at this
    · exact hi.shares v E sl' T hv0 hs ho hT
  blocks := hi.blocks
  pkgFree x Ex o v hx hA hs i hp := by
    rcases setE_get hx with ⟨rfl, rfl⟩ | ⟨_, hx0⟩
    · exact hpf o v hs i hp
    · refine hi.pkgFree x Ex o v hx0 hA hs i (PkgNames.mono (CleanLe.of_entries' fun w E' hw => ?_) hp)
      rcases setE_get hw with ⟨rfl, rfl⟩ | ⟨_, hw0⟩
      · exact ⟨G0, hG0, by simp [ghostE, hG0m], fun h => by rw [hG0m] at h; cases h⟩
      · exact ⟨E', hw0, rfl, fun _ => ⟨rfl, fun d hd => (List.mem_filter.mp hd).1⟩⟩

/-- AGORA-1174 (item 3): ... and the whole invariant: the re-viewed borrow
    is no borrowed parameter and no `letd` binding, so every clause on those
    reads the bindings it read. -/
theorem Inv.reView {m : Mem} {Γ0 : Ctx} {F : List Var} {s : Stmt} {sv b : Var} {u : Ty} {G0 : Entry}
    (hi : Inv m Γ0 F s)
    (hG0 : Γ0 sv = some G0) (hG0m : G0.mode = .bor) (hG0t : G0.ty = .slice u)
    {Eb : Entry} (hb : Γ0 b = some Eb) (hbm : Eb.mode = .own) (hbsv : b ≠ sv)
    (hno : ∀ v Ev, Γ0 v = some Ev → v ≠ sv → sv ∉ roots Ev.vdeps)
    {sl : Slot} (hsv : m.st sv = some sl) (hsl : SlotOK m (ghostE u b) sl)
    (hnm : ∀ T, sl.val = some T → NamesIn T [])
    (hpf : ∀ o v, m.st sv = some ⟨o, some v⟩ → ∀ i,
      PkgNames m (A2.setE Γ0 sv (ghostE u b)) (ghostE u b) v i → PkgFreeId m i) :
    Inv m (A2.setE Γ0 sv (ghostE u b)) F s where
  toMInv := hi.toMInv.reView hG0 hG0m hG0t hb hbm hbsv hno hsv hsl hnm hpf
  nvS := hi.nvS
  nvF := hi.nvF
  anch p E hp hm hps := by
    rcases setE_get hp with ⟨rfl, rfl⟩ | ⟨hpsv, hp0⟩
    · simp [ghostE] at hm
    · intro d hd hbd
      rcases hi.anch p E hp0 hm hps d hd hbd with h | ⟨hh, hv, Er, hEr, hty⟩
      · exact Or.inl h
      · have hds : d.root ≠ sv := fun e => hno p E hp0 hpsv (by rw [← e]; exact List.mem_map_of_mem hd)
        exact Or.inr ⟨hh, hv, Er, by rw [setE_ne hds]; exact hEr, hty⟩
  spineNd := hi.spineNd
  spineDom v hv := by
    by_cases hvs : v = sv
    · subst hvs; exact ⟨ghostE u b, by simp [A2.setE]⟩
    · rw [setE_ne hvs]; exact hi.spineDom v hv
  catchOK := hi.catchOK
  cover := hi.cover
  pinOut p E hp hm := by
    rcases setE_get hp with ⟨rfl, rfl⟩ | ⟨_, hp0⟩
    · simp [ghostE] at hm
    · exact hi.pinOut p E hp0 hm
  pinIn := PinOK.of_rootb (fun p E hp hm => by
    rcases setE_get hp with ⟨rfl, rfl⟩ | ⟨_, hp0⟩
    · simp [ghostE] at hm
    · exact hp0) hi.pinIn
  dtorOut v E hv hd := by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · simp [ghostE] at hd
    · exact hi.dtorOut v E hv0 hd
  dtorIn := DtorPinOK.of_dbind (fun v E' hv hd hos hn => by
    rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · simp [ghostE] at hd
    · exact ⟨E', hv0, hd, hos, hn, fun d h _ => h⟩) hi.dtorIn

/-- A signature binding depends on nothing at or past a ghost's index:
    its parameters' symbolic names and regions are below it. -/
theorem sigCtx_root_lt {fn : Fn} {v : Var} {E : Entry} (hv : sigCtx fn v = some E) (j : Nat)
    {d : Dep} (hd : d ∈ E.path ++ E.held) : d.root < keepIdx fn j := by
  unfold keepIdx
  rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · have hp : ∀ d ∈ (paramE fn.params fn.params[v]).path ++ (paramE fn.params fn.params[v]).held,
        d.root < fn.params.length := by
      intro d hd
      generalize fn.params[v] = p at hd
      obtain ⟨pm, t⟩ := p
      have he : (paramE fn.params (pm, t)).path ++ (paramE fn.params (pm, t)).held =
          if t.hasFn then symNames fn.params else [] := by cases pm <;> rfl
      rw [he] at hd
      split at hd
      · obtain ⟨w, b, t', rfl, hp, _⟩ := mem_symNames' hd; exact (List.getElem?_eq_some_iff.mp hp).1
      · cases hd
    simp only [regionP, hvl, dite_true] at hd
    split at hd
    · simp only [List.mem_append, List.mem_cons] at hd
      rcases hd with hd | rfl | hd
      · exact Nat.lt_of_lt_of_le (hp d (List.mem_append_left _ hd)) (by omega)
      · show @LT.lt Nat _ (fn.nvars + v) _; have := vlt hvl; omega
      · exact Nat.lt_of_lt_of_le (hp d (List.mem_append_right _ hd)) (by omega)
    · exact Nat.lt_of_lt_of_le (hp d hd) (by omega)
  · simp at hd
  · simp [regionE] at hd

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}

/-- AGORA-1174: a kept call is a plain call. -/
theorem plain {kv : KeptV} (h : CallH P Γ F x fn args base kv) : CallH P Γ F x fn args base none :=
  { h with kept := trivial, keptLt := fun _ _ _ h => by cases h }

/-- The substitution does not see the kept view: it reads only the
    regions, which the kept call places where the plain one does. -/
theorem subD_kept {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    (d : Dep) :
    (callS Γ F fn args base x (some (j, u, sv))).subD d = (callS Γ F fn args base x none).subD d := by
  have hK := h.sOK
  have h0 := h.plain.sOK
  have key : ∀ v, isRegionIdx fn v = true →
      keptRen fn args base (some (j, u, sv)) v = callRen fn.params args base v := by
    intro v hv; simp only [keptRen]; rw [if_neg]; rintro rfl; rw [isRegionIdx_keep] at hv; cases hv
  unfold RSetup.subD
  cases h0i : (callS Γ F fn args base x none).inv d.root with
  | none =>
    cases hKi : (callS Γ F fn args base x (some (j, u, sv))).inv d.root with
    | none => rfl
    | some v =>
      have hρ := RSetup.ρ_of_inv hKi
      show (if isRegionIdx fn v = true then _ else _) = _
      split
      · rename_i hp
        have hρ0 : (callS Γ F fn args base x none).ρ v = d.root := by
          show callRen fn.params args base v = _; rw [← key v hp]; exact hρ
        rw [← hρ0, RSetup.inv_ρ h0] at h0i; cases h0i
      · rfl
  | some v =>
    have hρ0 := RSetup.ρ_of_inv h0i
    show _ = (if isRegionIdx fn v = true then _ else _)
    by_cases hp : isRegionIdx fn v = true
    · have hρK : (callS Γ F fn args base x (some (j, u, sv))).ρ v = d.root := by
        show keptRen fn args base (some (j, u, sv)) v = _; rw [key v hp]; exact hρ0
      have hKi : (callS Γ F fn args base x (some (j, u, sv))).inv d.root = some v := by
        rw [← hρK]; exact RSetup.inv_ρ hK v
      rw [hKi]; rfl
    · rw [if_neg hp]
      cases hKi : (callS Γ F fn args base x (some (j, u, sv))).inv d.root with
      | none => rfl
      | some w =>
        show (if isRegionIdx fn w = true then _ else _) = _
        split
        · rename_i hw
          have hρw := RSetup.ρ_of_inv hKi
          have hρ0w : (callS Γ F fn args base x none).ρ w = d.root := by
            show callRen fn.params args base w = _; rw [← key w hw]; exact hρw
          rw [← hρ0w, RSetup.inv_ρ h0] at h0i; cases h0i; exact absurd hw hp
        · rfl

theorem subE_kept {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    (E : Entry) :
    (callS Γ F fn args base x (some (j, u, sv))).subE E = (callS Γ F fn args base x none).subE E := by
  have he : (callS Γ F fn args base x (some (j, u, sv))).subD = (callS Γ F fn args base x none).subD :=
    funext h.subD_kept
  simp only [RSetup.subE, he]

/-- The lift does not see the kept view where the entry depends on nothing
    at the ghost's index. -/
theorem liftE_kept {j : Nat} {u : Ty} {sv : Var} (v : Var) {E : Entry}
    (hE : ∀ d ∈ E.path ++ E.held, d.root ≠ keepIdx fn j) :
    (callS Γ F fn args base x (some (j, u, sv))).liftE v E = (callS Γ F fn args base x none).liftE v E := by
  have hr : ∀ D : List Dep, (∀ d ∈ D, d.root ≠ keepIdx fn j) →
      rds (callS Γ F fn args base x (some (j, u, sv))).ρ D = rds (callS Γ F fn args base x none).ρ D := by
    intro D hD; unfold rds; apply List.map_congr_left; intro d hd
    simp only [Dep.ren, callS, keptRen]; rw [if_neg (hD d hd)]
  have hp := hr E.path (fun d hd => hE d (List.mem_append_left _ hd))
  have hh := hr E.held (fun d hd => hE d (List.mem_append_right _ hd))
  have hm := hr (memDeps E.held) (fun d hd => hE d (List.mem_append_right _ (List.mem_filter.mp hd).1))
  unfold RSetup.liftE
  split
  · rw [hm]; rfl
  · rw [hp, hh]; rfl

open Classical in
theorem callS_Φ (kv : KeptV) (y : Var) :
    (callS Γ F fn args base x kv).Φ y = if ∃ v, keptRen fn args base kv v = y then none
      else (A2.setE (callPost Γ fn args) x (callX fn) y).map Entry.clean := rfl

/-- The plain call's place for a ghost's index is none of the kept call's:
    it is past the frame, and the kept view below it. -/
theorem keep_notRen {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    (w : Var) :
    (callS Γ F fn args base x (some (j, u, sv))).ρ w ≠ (callS Γ F fn args base x none).ρ (keepIdx fn j) := by
  intro he
  have hb : (callS Γ F fn args base x none).ρ (keepIdx fn j) = base + keepIdx fn j := by
    show callRen fn.params args base (keepIdx fn j) = _
    unfold callRen; rw [keepIdx_param]
  rcases keptRen_cases fn args base (some (j, u, sv)) w with ⟨hg, hr⟩ | ⟨j', u', sv', hk, rfl, hr⟩
  · have hw : w = keepIdx fn j := h.plain.sOK.inj w (keepIdx fn j) (by
      show callRen fn.params args base w = _; rw [← hr]; exact he)
    exact hg ⟨j, u, sv, rfl, hw⟩
  · cases hk
    have hlt := h.keptLt j u sv rfl
    have : sv = base + keepIdx fn j := by rw [← hb, ← he]; exact hr.symm
    rw [this] at hlt; have := vlt hlt; omega

/-- **Away from the kept view, the kept call's context is the plain
    call's**: the two place every callee binding but the ghost alike, and
    lift and substitute it alike (it depends on nothing at the ghost's
    index); the ghost's plain place is past the frame, bound by neither. -/
theorem canon_kept_ne {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    {y : Var} (hy : y ≠ sv) :
    (callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))) y =
      (callS Γ F fn args base x none).canon (sigCtx fn) y := by
  rw [h.canon_sigOf (fun j' u' sv' he => by cases he; exact hy)]
  have hK := h.sOK
  have h0 := h.plain.sOK
  rcases RSetup.canon_cases_sub h0 (sigCtx fn) y with ⟨v, rfl, hp, hc⟩ | ⟨v, rfl, hp, hc⟩ | ⟨hny, hc⟩
  · rw [hc]
    by_cases hvk : v = keepIdx fn j
    · subst hvk
      rw [sigCtx_keep h.fnok.2.1, RSetup.canon_frame _ h.keep_notRen]
      have hxlt : x < base := h.xlt
      have hge : base ≤ (callS Γ F fn args base x none).ρ (keepIdx fn j) := by
        show base ≤ callRen fn.params args base (keepIdx fn j)
        unfold callRen; rw [keepIdx_param]; exact Nat.le_add_right _ _
      have hxne : (callS Γ F fn args base x none).ρ (keepIdx fn j) ≠ x := fun e => by
        rw [e] at hge; have := vlt hxlt; omega
      rw [callS_Φ, if_neg (fun ⟨w, hw⟩ => h.keep_notRen w hw), setE_ne hxne, h.post_none_ge hge]; rfl
    · have hρ : (callS Γ F fn args base x (some (j, u, sv))).ρ v = (callS Γ F fn args base x none).ρ v := by
        show keptRen fn args base (some (j, u, sv)) v = callRen fn.params args base v
        simp [keptRen, hvk]
      rw [← hρ, RSetup.canon_ρs hK _ hp]
      cases hs : sigCtx fn v with
      | none => rfl
      | some E =>
        simp only [Option.map_some, Function.comp]
        rw [CallH.liftE_kept (fn := fn) v (fun d hd => Nat.ne_of_lt (sigCtx_root_lt hs j hd)), h.subE_kept]
  · have hvk : v ≠ keepIdx fn j := fun e => by rw [e] at hp; simp [callS, isRegionIdx_keep] at hp
    have hρ : (callS Γ F fn args base x (some (j, u, sv))).ρ v = (callS Γ F fn args base x none).ρ v := by
      show keptRen fn args base (some (j, u, sv)) v = callRen fn.params args base v
      simp [keptRen, hvk]
    rw [hc, ← hρ, RSetup.canon_ρ_sub hK]
    have hp' : (callS Γ F fn args base x (some (j, u, sv))).isPi v = true := hp
    simp only [hp', ite_true]
  · rw [hc]
    have hnyK : ∀ w, (callS Γ F fn args base x (some (j, u, sv))).ρ w ≠ y := by
      intro w hw
      rcases keptRen_cases fn args base (some (j, u, sv)) w with ⟨_, hr⟩ | ⟨_, _, _, he, rfl, hr⟩
      · exact hny w (by rw [← hw]; exact hr.symm)
      · cases he; exact hy (by rw [← hw]; exact hr)
    rw [RSetup.canon_frame _ hnyK, callS_Φ, callS_Φ, if_neg (fun ⟨w, hw⟩ => hnyK w hw),
      if_neg (fun ⟨w, hw⟩ => hny w hw)]

/-- **At the kept view, the kept call's context has the ghost, lifted**: a
    live view of the kept parameter's slot. -/
theorem canon_kept_sv {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    (hu : u.hasFn = false) :
    (callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))) sv =
      some (ghostE u (base + j)) := by
  have hK := h.sOK
  obtain ⟨_, hpj, _⟩ := h.kept_get rfl
  have hjl : j < fn.params.length := (List.getElem?_eq_some_iff.mp hpj).1
  have hnp : (callS Γ F fn args base x (some (j, u, sv))).isPi (keepIdx fn j) = false := by
    simp [callS, isRegionIdx_keep]
  have hg : sigOf fn (some (j, u, sv)) (keepIdx fn j) = some (ghostE u j) := by
    show sigCtxK fn j u (keepIdx fn j) = _; simp [sigCtxK]
  have hc := RSetup.canon_some hK hg hnp
  rw [show (callS Γ F fn args base x (some (j, u, sv))).ρ (keepIdx fn j) = sv from
    keptRen_ghost fn args base j u sv] at hc
  have hnpj : (callS Γ F fn args base x (some (j, u, sv))).isPi j = false :=
    callS_isPi_lt (Nat.lt_trans hjl h.fnok.2.1)
  rw [hc, RSetup.liftE_ghost hK hu hnpj, h.ρ_le (Nat.le_of_lt hjl)]
  unfold callRen; rw [hpj]

theorem canon_kept {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv)))
    (hu : u.hasFn = false) :
    (callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))) =
      A2.setE ((callS Γ F fn args base x none).canon (sigCtx fn)) sv (ghostE u (base + j)) := by
  funext y
  by_cases hy : y = sv
  · subst hy; rw [h.canon_kept_sv hu]; simp [A2.setE]
  · rw [h.canon_kept_ne hy, setE_ne hy]

/-- At the kept view, the plain call's context has the view as the
    summary leaves it: a borrow of a slice. -/
theorem canon_plain_sv {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) :
    ∃ G0, (callS Γ F fn args base x none).canon (sigCtx fn) sv = some G0 ∧ G0.mode = .bor ∧
      G0.ty = .slice u := by
  obtain ⟨E, hE, ht, hm⟩ := h.post_sv
  obtain ⟨_, _, _, _, hsvx, hsva, _, hlt⟩ := h.kept_get rfl
  have hny : ∀ v, (callS Γ F fn args base x none).ρ v ≠ sv := by
    intro v hv
    rcases h.plain.kren_dom hv hlt with ⟨b, t, hvp, hav⟩ | ⟨_, _, hk, _⟩
    · have hvl : v < args.length := by rw [h.len]; exact (List.getElem?_eq_some_iff.mp hvp).1
      exact hsva (by rw [← hav]; simp [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hvl])
    · cases hk
  rw [RSetup.canon_frame _ hny, callS_Φ, if_neg (fun ⟨v, hv⟩ => hny v hv), setE_ne hsvx, hE]
  exact ⟨E.clean, rfl, by rw [clean_mode, hm], by rw [clean_ty, ht]⟩

/-- **Nothing depends on the kept view** in the kept call's context: the
    callee's bindings depend on nothing at the ghost's index, and the frame
    on no image of it. -/
theorem kept_noRef {j : Nat} {u : Ty} {sv : Var} (h : CallH P Γ F x fn args base (some (j, u, sv))) (hton : fn.thruOn = []) :
    ∀ w E', (callS Γ F fn args base x (some (j, u, sv))).canon (sigOf fn (some (j, u, sv))) w = some E' →
      sv ∉ roots E'.vdeps := by
  have hK := h.sOK
  obtain ⟨_, hpj, _⟩ := h.kept_get rfl
  have hjl : j < fn.params.length := (List.getElem?_eq_some_iff.mp hpj).1
  have hb : (callS Γ F fn args base x (some (j, u, sv))).bnd (keepIdx fn j) = none := by
    simp [callS, bndOf, keepIdx_param]
  have hr : (callS Γ F fn args base x (some (j, u, sv))).isReg (keepIdx fn j) = false := by
    simp [callS, isRegionIdx_keep]
  have hsub : ∀ {E : Entry} {d : Dep}, d ∈ E.vdeps → d ∈ E.path ++ E.held := by
    intro E d hd; unfold Entry.vdeps at hd; split at hd
    · exact List.mem_append_right _ (by simpa using hd)
    · exact hd
  have hno : ∀ v E, sigOf fn (some (j, u, sv)) v = some E → keepIdx fn j ∉ roots E.vdeps := by
    intro v E hv hm
    obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hm
    rcases sigCtxK_cases hv with ⟨_, rfl⟩ | ⟨_, hs⟩
    · simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd
      have : j = keepIdx fn j := hdr
      unfold keepIdx at this; omega
    · exact absurd hdr (Nat.ne_of_lt (sigCtx_root_lt hs j (hsub hd)))
  have := RSetup.canon_noRef hK (h.sigOf_abs hton) hb hr hno
  rwa [show (callS Γ F fn args base x (some (j, u, sv))).ρ (keepIdx fn j) = sv from
    keptRen_ghost fn args base j u sv] at this

/-! ### The kept view in memory -/

/-- **The kept view follows the moved buffer**: a view of a `sink`
    argument's tree is, once the call has moved the tree into the
    parameter's slot, a view of that slot; the blocks are as they were. -/
theorem landed_sink (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.sink, t))
    {n : Val} (hl : Landed m ⟨args.getD k 0, .view⟩ n) :
    Landed (callMem m m1 fn x) ⟨m.nv + k, .view⟩ n := by
  rcases hl with ⟨n0, hn, hla⟩ | ⟨hks, _, _⟩
  · refine Or.inl ⟨n0, ?_, hla⟩
    obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg k (lt_of_get hk)
    obtain ⟨sl, hsl, _, hso, _⟩ := hi.slotS _ Ea hEa (hi.noDyn _ Ea hEa)
    rw [get_of hk] at hok
    have hown : sl.own = true := by rw [hso, hok.2.1]; rfl
    have hst := h.st_sink hb hk
    rw [Nat.add_zero] at hst
    rcases hn with ⟨T, hT, htop⟩ | ⟨v, c', hv', _⟩ | ⟨v, d', o', l', hv', _⟩ | ⟨v, k', q, hv', _⟩ |
        ⟨v, k', hv', _⟩
    · exact Or.inl ⟨T, by rw [hst, hT]; rfl, htop⟩
    all_goals (rw [hsl] at hv'; cases hv'; simp at hown)
  · cases hks

theorem viewAt_sink (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.sink, t))
    {d o l : Nat} {s : Ty} (hv : ViewAt m ⟨args.getD k 0, .view⟩ d o l s) :
    ViewAt (callMem m m1 fn x) ⟨m.nv + k, .view⟩ d o l s := by
  obtain ⟨c, es, hkd, hl, hle, hw⟩ := hv
  exact ⟨c, es, hkd, h.landed_sink hi hb hk hl, hle, hw⟩

/-- ... so the kept view's slot is valid as a view of the parameter's. -/
theorem slotOK_sink (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.sink, t))
    {u : Ty} {sl : Slot} (hsl : SlotOK m (ghostE u (args.getD k 0)) sl) :
    SlotOK (callMem m m1 fn x) (ghostE u (m.nv + k)) sl := by
  obtain ⟨ho, _, hbr⟩ := hsl
  -- (a ghost is a borrow, never `.dyn`: its slot does not own)
  have hso : sl.own = false := by simpa [ghostE, Mode.ownSlot] using ho (by simp [ghostE])
  refine ⟨fun _ => (by simpa [ghostE, Mode.ownSlot] using hso), fun h => (by rw [hso] at h; cases h), fun _ hl => ?_⟩
  obtain ⟨v, hv, hok⟩ := hbr hso hl
  refine ⟨v, hv, ?_⟩
  simp only [ghostE] at hok ⊢
  cases hok with
  | view hx he =>
    obtain ⟨dep, hd, ha⟩ := hx
    simp only [List.mem_singleton] at hd; subst hd
    refine .view ⟨_, List.mem_singleton_self _, h.viewAt_sink hi hb hk ha⟩ (fun hv => ?_)
    -- (AGORA-1408: the buffer, landed through the parameter as the view is;
    -- its elements' views, held by nothing, are static literals')
    obtain ⟨dep, hd, c, es, hla, hwn, hvs⟩ := he hv
    simp only [List.mem_singleton] at hd; subst hd
    exact ⟨_, List.mem_singleton_self _, c, es, h.landed_sink hi hb hk hla, hwn,
      hvs.keep (fun _ h => nomatch h) (BlkLe.of_eq hb.blk)⟩
  | sview hs => exact .sview (hs.blkLe (BlkLe.of_eq hb.blk))

end CallH

/-- What a re-viewed borrow names a package's view by, it named before the
    re-view: its view's node (of the owned argument's tree, clean) or, through
    a handle, a node of a tree owned before. -/
theorem pkgNames_view {m m' : Mem} {Γ Γ' : Ctx} {u : Ty} {a b : Var} {Ea : Entry} (hEa : Γ a = some Ea)
    (hEam : Ea.mode.ownSlot = true)
    (hown : ∀ r T, m'.st r = some ⟨true, some T⟩ → ∃ r', m.st r' = some ⟨true, some T⟩)
    {v : Val} {i : Nat} (hp : PkgNames m' Γ' (ghostE u b) v i) : PkgNames m Γ (ghostE u a) v i := by
  have hc : CleanDeps Γ (ghostE u a).path := fun d hd => by
    simp [ghostE, memDeps] at hd; obtain ⟨rfl, _⟩ := hd
    exact ⟨Or.inl (by simp), .own hEa hEam⟩
  rcases hp with ⟨hm, _, hr⟩ | ⟨hm, _, hr⟩ | ⟨hm, _, c, r, T, t, d, es, hc', hr, hs, hv⟩ | ⟨ho, _⟩
  · exact Or.inl ⟨hm, hc, hr⟩
  · exact Or.inr (Or.inl ⟨hm, by simpa [ghostE] using hc, hr⟩)
  · obtain ⟨r', hr'⟩ := hown r T hr
    exact Or.inr (Or.inr (Or.inl ⟨hm, fun d hd => by simp [ghostE, memDeps] at hd,
      c, r', T, t, d, es, hc', hr', hs, hv⟩))
  · simp [ghostE, Mode.ownSlot] at ho

/-- A step's context with a borrow re-viewed keeps what the step kept: the
    borrow keeps its mode and type, and is no borrowed parameter and no
    `letd` binding. -/
theorem Keep.reView {Γ Γ0 : Ctx} {s s' : Stmt} (hk : Keep Γ Γ0 s s') {sv : Var} {G0 G : Entry}
    (hG0 : Γ0 sv = some G0) (hm : G.mode = G0.mode) (ht : G.ty = G0.ty) (hrb : G0.mode ≠ .rootb)
    (hd : G.dbind = false) : Keep Γ (A2.setE Γ0 sv G) s s' := by
  obtain ⟨h1, h2, h3⟩ := hk
  refine ⟨fun v E hv hvs => ?_, fun v E' hv hvs => ?_, fun v E' hv hdb => ?_⟩
  · obtain ⟨hvs', E', hE', hme, hte, hre⟩ := h1 v E hv hvs
    by_cases hvsv : v = sv
    · subst hvsv; rw [hG0] at hE'; cases hE'
      exact ⟨hvs', G, by simp [A2.setE], by rw [hm, hme], by rw [ht, hte], fun hr => absurd (hme.trans hr) hrb⟩
    · exact ⟨hvs', E', by rw [setE_ne hvsv]; exact hE', hme, hte, hre⟩
  · rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · exact h2 _ G0 hG0 hvs
    · exact h2 v E' hv0 hvs
  · rcases setE_get hv with ⟨rfl, rfl⟩ | ⟨_, hv0⟩
    · rw [hd] at hdb; cases hdb
    · exact h3 v E' hv0 hdb

/-- AGORA-1174 (item 3): **the case of preservation of a call that keeps a
    view** of a `sink` argument. The step is the plain call's; the kept
    call's context is the plain call's with the kept view re-viewed at the
    parameter's slot, where the call moved the argument's buffer: the view's
    value is unchanged and still valid (`slotOK_sink`), and nothing depends on
    the view (`kept_noRef`). -/
theorem keptCase {P : Prog} (hP : ProgOK P) : KeptCase P := by
  intro ξ Γ F x f args k E Γ1 Δ m m' s' j u sv hk hx hxF hc hK hkT hpx hnrp hi hst hnr Z hz
  cases hst with
  | reap hrs hrk _ => exact absurd ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ hnr
  | letcall hf hmx hb =>
    rename_i m1 fn
    obtain ⟨fn', hf', hlen, hargs, hnf, hds, rfl, rfl, hg⟩ := hc
    rw [hf] at hf'; cases hf'
    have hc' : CallT P Γ F f args (callRes Γ fn args) (callPost Γ fn args) :=
      ⟨fn, hf, hlen, hargs, hnf, hds, rfl, rfl, hg⟩
    have h0 := callH_of hP hf hx hxF hc' hnrp hi
    -- AGORA-1316 (stage 3b): a kept call that hands owners to `thru` parameters
    obtain ⟨fnk, hfk, hro, hrd, hu, hjk, hpj, hsv, hsvF, hsvx, hsva, hno⟩ := hK
    rw [hf] at hfk; cases hfk
    -- AGORA-1316: a callee with `thru` parameters keeps no view (`ThruCallOK`)
    have hton : fn.thruOn = [] := by
      by_cases hne : fn.thruOn = []
      · exact hne
      · have hk := (h0.thruCall.1 hne).2.2.1
        rw [hk] at hjk; cases hjk
    have hsvlt : sv < m.nv := hi.nvSt sv (by rw [← hi.dom, hsv]; rfl)
    have h : CallH P Γ F x fn args m.nv (some (j, u, sv)) :=
      { h0 with
        kept := ⟨hjk, hpj, hsv, hsvF, hsvx, hsva, hno⟩
        keptLt := fun _ _ _ he => by cases he; exact hsvlt }
    have hT := (h.typedK hton) (StmtT.ctxRel hP) hu hro hrd hk hkT hpx
    rw [h.canon_kept hu] at hT
    -- the plain call's context at the kept view and at the parameter's slot
    obtain ⟨G0, hG0, hG0m, hG0t⟩ := h.canon_plain_sv
    have hjl : j < fn.params.length := (List.getElem?_eq_some_iff.mp hpj).1
    obtain ⟨Ej, hEj, hEjm⟩ := sigCtx_kept hpj
    have hb0 := h0.canon_sigR hEj (Nat.le_of_lt hjl)
    rw [h0.ρ_le (Nat.le_of_lt hjl)] at hb0
    have hρj : callRen fn.params args m.nv j = m.nv + j := by unfold callRen; rw [hpj]
    rw [hρj] at hb0
    have hbm : ((callS Γ F fn args m.nv x).subE ((callS Γ F fn args m.nv x).liftE j Ej)).mode = .own := by
      rw [RSetup.subE_mode, RSetup.liftE_mode _ (E := Ej) (by rw [hEjm]; simp), hEjm]; rfl
    have hbsv : m.nv + j ≠ sv := fun e => by rw [← e] at hsvlt; have := vlt hsvlt; omega
    have hno0 : ∀ v Ev, (callS Γ F fn args m.nv x).canon (sigCtx fn) v = some Ev → v ≠ sv →
        sv ∉ roots Ev.vdeps := fun v Ev hv hvs =>
      (h.kept_noRef hton) v Ev (by rw [h.canon_kept_ne hvs]; exact hv)
    -- the kept view's slot, as the call leaves it
    have hsva' : ∀ (k' : Nat) (t : Ty), fn.params[k']? = some (PMode.sink, t) → args.getD k' 0 ≠ sv := by
      intro k' t hk' he
      have hkl : k' < args.length := by rw [hlen]; exact (List.getElem?_eq_some_iff.mp hk').1
      exact hsva (by rw [← he]; simp [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hkl])
    have hst' := h0.st_other hb (h0.untouched_lt hsvlt hsvx hsva')
    obtain ⟨sl, hsl, _, hslok⟩ := hi.slot sv _ hsv
    have hsl' : (callMem m m1 fn x).st sv = some sl := by rw [hst', hsl]
    have hslk := h0.slotOK_sink hi.toMInv hb hpj hslok
    -- the argument it viewed: an owner
    obtain ⟨Ea, hEa, _, hok, _⟩ := h0.arg j hjl
    rw [CallH.get_of hpj] at hok
    have hEam : Ea.mode.ownSlot = true := by rw [hok.2.1]; rfl
    have hown := h0.own_back hi.toMInv hb
    have hI := (h0.inv hton hi hb).reView hG0 hG0m hG0t hb0 hbm hbsv hno0 hsl' hslk
      (fun T hT => hi.held sv _ sl T hsv rfl hsl hT)
      (fun o v hs i hp => by
        have hs0 : m.st sv = some ⟨o, some v⟩ := by rw [← hst']; exact hs
        have hpf := hi.pkgFree sv _ o v hsv (Or.inl rfl) hs0 i (pkgNames_view hEa hEam hown hp)
        intro r T hT
        obtain ⟨r', hr'⟩ := hown r T hT
        exact hpf r' T hr')
    refine ⟨_, hT, hI, Nat.le_add_right _ _,
      (h0.keep hton).reView hG0 (by simp [ghostE, hG0m]) (by simp [ghostE, hG0t]) (by rw [hG0m]; simp) rfl,
      h0.frz hi.toMInv hb, _,
      (h0.heldZ hton hk hi hb hz).of_rootb (fun p E hp hm => by
        rcases setE_get hp with ⟨rfl, rfl⟩ | ⟨_, hp0⟩
        · simp [ghostE] at hm
        · exact hp0),
      fun p E hp _ => by simp [Nat.not_le.mpr (h0.domlt p E hp)], ?_⟩
    -- (AGORA-1274) the result binding is the callee's result type (`callX`)
    simp only [callStmt, CallTy]
    intro _ fn' hf'
    rw [hf] at hf'; cases hf'
    refine ⟨callX fn, ?_, rfl⟩
    have hxs : x ≠ sv := fun e => hsvx e.symm
    simp only [setE, upd_ne _ _ hxs]
    exact h0.canon_x _

end A2
