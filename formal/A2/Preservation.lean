module

public import A2.TakeB
public import A2.StepCaps
public import A2.CapsLive
public import A2.FrameClause
public import A2.SelfKeep

@[expose] public section

/-! A2 — preservation: a step of a well-typed configuration leads to a
well-typed configuration. -/

namespace A2


/-- How the context after a step relates to the one before: bindings outside
    the run-time scopes stay, with their mode and type, and a borrowed
    parameter's entry is untouched; new bindings are inside new scopes. -/
def Keep (Γ Γ' : Ctx) (s s' : Stmt) : Prop :=
  (∀ v E, Γ v = some E → v ∉ s.spine → v ∉ s'.spine ∧
      ∃ E', Γ' v = some E' ∧ E'.mode = E.mode ∧ E'.ty = E.ty ∧ (E.mode = .rootb → E' = E)) ∧
  (∀ v E', Γ' v = some E' → v ∉ s'.spine → v ∉ s.spine ∧ ∃ E, Γ v = some E) ∧
  -- A2-drop.2: a destructor binding outside the running scopes gains no view
  DKeep Γ Γ' s'.spine

/-- AGORA-1274: a call's start binds its result binding `x` with the
    callee's result type: the in-flight call's result is typed by its
    function's `resTy`, which `Keep` then keeps through the callee's run
    (`x` is on none of its scopes). -/
def CallTy (P : Prog) (Γ' : Ctx) : Stmt → Stmt → Prop
  | .letcall x f _ _, .scope y _ =>
      y = x → ∀ fn, P[f]? = some fn → ∃ E, Γ' x = some E ∧ E.ty = fn.resTy
  | _, _ => True

/-- A borrowed parameter outside the running scopes after a step was one
    before, with the same entry, outside the old scopes. -/
theorem Keep.rootb_back {Γ Γ' : Ctx} {s s' : Stmt} (hk : Keep Γ Γ' s s') {p : Var} {E : Entry}
    (hp : Γ' p = some E) (hm : E.mode = .rootb) (hps : p ∉ s'.spine) : Γ p = some E ∧ p ∉ s.spine := by
  obtain ⟨hps0, E0, h0⟩ := hk.2.1 p E hp hps
  obtain ⟨_, E', h', hm', _, hrb⟩ := hk.1 p E0 h0 hps0
  rw [hp] at h'; cases h'
  have hm0 : E0.mode = .rootb := by rw [← hm']; exact hm
  rw [hrb hm0]; exact ⟨h0, hps0⟩

structure CtxRel (Γ Γ' : Ctx) : Prop where
  dom   : ∀ x, (Γ' x).isSome = (Γ x).isSome
  mode  : ∀ x E1, Γ' x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty
  rootb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → Γ' p = some Ep
  dkeep : DKeep Γ Γ' []

theorem RhsPost.rel {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (h : RhsPost m m1 Γ Γ1 F) :
    CtxRel Γ Γ1 := ⟨h.cdom, h.cmode, h.rootb, h.dkeep⟩

theorem CtxRel.refl (Γ : Ctx) : CtxRel Γ Γ :=
  ⟨fun _ => rfl, fun _ E h => ⟨E, h, rfl, rfl⟩, fun _ _ h _ => h, DKeep.refl Γ []⟩

theorem CtxRel.trans {Γ1 Γ2 Γ3 : Ctx} (h1 : CtxRel Γ1 Γ2) (h2 : CtxRel Γ2 Γ3) : CtxRel Γ1 Γ3 where
  dom x := (h2.dom x).trans (h1.dom x)
  mode x E h := by
    obtain ⟨E2, h2', hm2, ht2⟩ := h2.mode x E h
    obtain ⟨E1, h1', hm1, ht1⟩ := h1.mode x E2 h2'
    exact ⟨E1, h1', hm2.trans hm1, ht2.trans ht1⟩
  rootb p E h hm := h2.rootb p E (h1.rootb p E h hm) hm
  dkeep := h1.dkeep.trans h2.dkeep (fun _ h => h)

theorem CtxRel.kill {Γ : Ctx} {F : List Var}
    (hanch : RootbAnchR Γ F)
    {x : Var} (hxF : x ∉ F) (e : Eff) (hv : Bool)
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      e.kills hv d.kind = true → d.root ≠ x) (hxr : RegionSpared Γ e hv x) : CtxRel Γ (kill e hv x Γ) where
  dom x := kill_dom ..
  mode _ _ h := kill_cmode h
  rootb p E h hm := by simp only [A2.kill, h, Option.map_some]; rw [killE_rootbR hanch hxF e hv hmn hxr h hm]
  dkeep := (DKeep.refl Γ []).kill e hv x

/-- AGORA-937 (3d, route U, PR B2): ... with a lent `Vec`'s held anchors
    allowed (`RootbAnchRH`) where the kill spares them (`HeldSpared`). -/
theorem CtxRel.killH {Γ : Ctx} {F : List Var}
    (hanch : RootbAnchRH Γ F)
    {x : Var} (hxF : x ∉ F) (e : Eff) (hv : Bool)
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      e.kills hv d.kind = true → d.root ≠ x) (hxr : RegionSpared Γ e hv x) (hxh : HeldSpared Γ e hv x) :
    CtxRel Γ (A2.kill e hv x Γ) where
  dom x := kill_dom ..
  mode _ _ h := kill_cmode h
  rootb p E h hm := by simp only [A2.kill, h, Option.map_some]; rw [killE_rootbRH hanch hxF e hv hmn hxr hxh h hm]
  dkeep := (DKeep.refl Γ []).kill e hv x

theorem CtxRel.setE {Γ : Ctx} {x : Var} {Ex E : Entry} (hx : Γ x = some Ex) (hm : E.mode = Ex.mode)
    (ht : E.ty = Ex.ty) (hnrb : Ex.mode ≠ .rootb)
    (hd : E.dbind = true → Ex.dbind = true ∧ ∀ d ∈ E.vdeps, d.kind.isName = false → d ∈ Ex.vdeps := by
      intro h; simp_all) : CtxRel Γ (setE Γ x E) where
  dom y := by
    by_cases h : y = x
    · subst h; simp [A2.setE, hx]
    · simp [A2.setE, upd_ne _ _ h]
  mode y E1 h := by
    by_cases hy : y = x
    · subst hy; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; exact ⟨Ex, hx, hm, ht⟩
    · simp only [A2.setE, upd_ne _ _ hy] at h; exact ⟨E1, h, rfl, rfl⟩
  rootb p Ep h hmp := by
    have hpx : p ≠ x := fun e => by subst e; rw [hx] at h; cases h; exact hnrb hmp
    simp [A2.setE, upd_ne _ _ hpx, h]
  dkeep := (DKeep.refl Γ []).setE fun hdb hos hn _ => by
    obtain ⟨hdb0, hsub⟩ := hd hdb
    exact ⟨Ex, hx, hdb0, by rw [← hm]; exact hos, by rw [← ht, ← hm]; exact hn, hsub⟩

theorem CtxRel.keep {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {s s' : Stmt} (hs : s.spine = [])
    (hs' : s'.spine = []) : Keep Γ Γ' s s' := by
  refine ⟨fun v E hv _ => ⟨by rw [hs']; simp, ?_⟩, fun v E' hv _ => ⟨by rw [hs]; simp, ?_⟩,
    h.dkeep.mono (fun _ _ h => by cases h)⟩
  · have hd := h.dom v; rw [hv] at hd
    cases hE' : Γ' v with
    | none => rw [hE'] at hd; cases hd
    | some E' =>
      obtain ⟨E0, h0, hm, ht⟩ := h.mode v E' hE'
      rw [hv] at h0; cases h0
      refine ⟨E', rfl, hm, ht, fun hrb => ?_⟩
      have := h.rootb v E hv hrb; rw [hE'] at this; cases this; rfl
  · obtain ⟨E0, h0, _⟩ := h.mode v E' hv; exact ⟨E0, h0⟩

theorem CtxRel.anch {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {F : List Var}
    (hanch : RootbAnch Γ F) : RootbAnch Γ' F :=
  hanch_of hanch h.mode h.rootb

theorem CtxRel.anchF {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {F : List Var}
    (hanch : RootbAnchF Γ F) : RootbAnchF Γ' F :=
  hanch.of_rootb h.mode h.rootb

theorem CtxRel.anchR {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {F : List Var}
    (hanch : RootbAnchR Γ F) : RootbAnchR Γ' F := by
  intro p E hp hm
  obtain ⟨E0, h0, hm0, _⟩ := h.mode p E hp
  have h1 := h.rootb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1
  cases h1
  refine (hanch p _ h0 hm).of_regions fun v Er hEr hr ht => ?_
  -- AGORA-937: a region stays a region
  have hs := h.dom v
  rw [hEr] at hs
  obtain ⟨E1, h1⟩ := Option.isSome_iff_exists.mp hs
  obtain ⟨E0', h0', hm1, ht1⟩ := h.mode v E1 h1
  rw [hEr] at h0'; cases h0'
  exact ⟨E1, h1, hm1.trans hr, by rw [ht1]; exact ht⟩

theorem CtxRel.anchRH {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {F : List Var}
    (hanch : RootbAnchRH Γ F) : RootbAnchRH Γ' F := by
  intro p E hp hm
  obtain ⟨E0, h0, hm0, _⟩ := h.mode p E hp
  have h1 := h.rootb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1
  cases h1
  refine fun d hd hb => (hanch p _ h0 hm d hd hb).imp id (Or.imp (fun ⟨hk, Er, hEr, hr, ht⟩ => ⟨hk, ?_⟩) id)
  -- AGORA-937: a region stays a region
  have hs := h.dom d.root
  rw [hEr] at hs
  obtain ⟨E1, h1⟩ := Option.isSome_iff_exists.mp hs
  obtain ⟨E0', h0', hm1, ht1⟩ := h.mode d.root E1 h1
  rw [hEr] at h0'; cases h0'
  exact ⟨E1, h1, hm1.trans hr, by rw [ht1]; exact ht⟩

/-- ... and a kill's sparing of the held anchors at `x`, where every
    borrowed parameter keeps its entry. -/
theorem CtxRel.heldSpared {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {e : Eff} {hv : Bool} {x : Var}
    (hs : HeldSpared Γ e hv x) : HeldSpared Γ' e hv x := by
  intro p E hp hm d hd hr ha
  obtain ⟨E0, h0, hm0, _⟩ := h.mode p E hp
  have h1 := h.rootb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1; cases h1
  exact hs p _ h0 hm d hd hr ha

theorem CtxRel.noHeld {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {x : Var} (hs : NoHeld Γ x) : NoHeld Γ' x := by
  intro p E hp hm d hd hr ha
  obtain ⟨E0, h0, hm0, _⟩ := h.mode p E hp
  have h1 := h.rootb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1; cases h1
  exact hs p _ h0 hm d hd hr ha

/-- AGORA-937 (3d, route U, PR B2): the relaxed anchors, kept likewise. -/
theorem CtxRel.anchS {Γ Γ' : Ctx} (h : CtxRel Γ Γ') {F V : List Var}
    (hanch : RootbAnchS Γ F V) : RootbAnchS Γ' F V :=
  hanch.of_rel h.dom h.mode h.rootb

/-- A binding moved out: `A2.kill` ends what borrows it, and it is dead. -/
theorem CtxRel.moved {Γ : Ctx} {F : List Var} (hanch : RootbAnchR Γ F) {y : Var} {E : Entry}
    (hy : Γ y = some E) (hm : E.mode ≠ .rootb) (hyF : y ∉ F) (hpin : NoPin Γ y)
    (hr : E.mode ≠ .region) :
    CtxRel Γ (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) :=
  (CtxRel.kill hanch hyF .replace false (hpin.kills .replace false) (RegionSpared.of_ne hy hr _ _)).trans
    (CtxRel.setE (Ex := killE .replace false y E) (by simp [A2.kill, hy]) (by simp [killE_mode])
      (by simp [killE_ty]) (by simp [killE_mode, hm])
      fun hd => ⟨by rw [killE_dbind]; exact hd, fun d hdd _ => by rw [killE_vdeps]; exact hdd⟩)

theorem CtxRel.movedH {Γ : Ctx} {F : List Var} (hanch : RootbAnchRH Γ F) {y : Var} {E : Entry}
    (hy : Γ y = some E) (hm : E.mode ≠ .rootb) (hyF : y ∉ F) (hpin : NoPin Γ y)
    (hr : E.mode ≠ .region) (hyh : NoHeld Γ y) :
    CtxRel Γ (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) :=
  (CtxRel.killH hanch hyF .replace false (hpin.kills .replace false) (RegionSpared.of_ne hy hr _ _)
      (HeldSpared.of_none hyh _ _)).trans
    (CtxRel.setE (Ex := killE .replace false y E) (by simp [A2.kill, hy]) (by simp [killE_mode])
      (by simp [killE_ty]) (by simp [killE_mode, hm])
      fun hd => ⟨by rw [killE_dbind]; exact hd, fun d hdd _ => by rw [killE_vdeps]; exact hdd⟩)

theorem PushArg.ctxRel {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (h : PushArg Γ F y Ey t D Γ1) (hy : Γ y = some Ey) (hanch : RootbAnchR Γ F) : CtxRel Γ Γ1 := by
  cases h with
  | move _ hm hyF hpin => exact CtxRel.moved hanch hy (by rw [hm]; simp) hyF hpin (by rw [hm]; simp)
  | int => exact CtxRel.refl _
  | slice _ => exact CtxRel.refl _

theorem PushArg.ctxRelH {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (h : PushArg Γ F y Ey t D Γ1) (hy : Γ y = some Ey) (hanch : RootbAnchRH Γ F) (hyh : y ∉ F → Ey.mode ≠ .region → NoHeld Γ y) :
    CtxRel Γ Γ1 := by
  cases h with
  | move _ hm hyF hpin => exact CtxRel.movedH hanch hy (by rw [hm]; simp) hyF hpin (by rw [hm]; simp) (hyh hyF (by rw [hm]; simp))
  | int => exact CtxRel.refl _
  | slice _ => exact CtxRel.refl _

/-! ### Agora #295: what a change through a borrow does to its context -/

theorem EditArg.ctxRel {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) (hanch : RootbAnchR Γ F) : CtxRel Γ Γ1 := by
  cases h with
  | push hy _ _ hpa => exact hpa.ctxRel hy hanch
  | trunc _ => exact CtxRel.refl _
  | set _ hy _ _ hpa => exact hpa.ctxRel hy hanch

theorem EditArg.ctxRelH {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) (hanch : RootbAnchRH Γ F) (hyh : ∀ y, op.stored = some y → y ∉ F → (∀ Ey, Γ y = some Ey → Ey.mode ≠ .region) → NoHeld Γ y) :
    CtxRel Γ Γ1 := by
  cases h with
  | push hy _ _ hpa => exact hpa.ctxRelH hy hanch (fun hyF hr => hyh _ rfl hyF (fun Ey' h' => by rw [hy] at h'; cases h'; exact hr))
  | trunc _ => exact CtxRel.refl _
  | set _ hy _ _ hpa => exact hpa.ctxRelH hy hanch (fun hyF hr => hyh _ rfl hyF (fun Ey' h' => by rw [hy] at h'; cases h'; exact hr))

/-- A kill keeps every binding's mode and dependencies. -/
theorem NoRootbOn.kill {Γ : Ctx} {r : Var} (h : NoRootbOn Γ r) (e : Eff) (hv : Bool) (x : Var) :
    NoRootbOn (A2.kill e hv x Γ) r := by
  intro p E hp hm d hd
  simp only [A2.kill] at hp
  obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
  rw [killE_mode] at hm; rw [killE_vdeps] at hd
  exact h p E0 h0 hm d hd

theorem NoRootbOn.killNames {Γ : Ctx} {r : Var} (h : NoRootbOn Γ r) :
    ∀ L : List Dep, NoRootbOn (A2.killNames L Γ) r
  | [] => h
  | _ :: L => (NoRootbOn.killNames h L).kill _ _ _

/-- A borrowed parameter keeps its entry, so what none of them depends on
    stays so. -/
theorem NoRootbOn.of_rel {Γ Γ' : Ctx} {r : Var} (hno : NoRootbOn Γ r) (h : CtxRel Γ Γ') : NoRootbOn Γ' r := by
  intro p E hp hm
  obtain ⟨E0, h0, hm0, _⟩ := h.mode p E hp
  have h1 := h.rootb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1; cases h1
  exact hno p E h0 (hm0 ▸ hm)

/-- Effects below `replace` on roots that are not lent out keep every borrowed
    parameter's entry (AGORA-1316: or a `replace` at a root none of them
    depends on). -/
theorem CtxRel.killNames {Γ : Ctx} {F : List Var} (hanch : RootbAnchR Γ F) :
    ∀ ds : List Dep, (∀ d ∈ ds, d.root ∉ F ∧ (d.kind.bound ≠ .replace ∨ NoRootbOn Γ d.root)) →
      (∀ d ∈ ds, RegionSpared Γ d.kind.bound false d.root) → CtxRel Γ (A2.killNames ds Γ)
  | [], _, _ => CtxRel.refl _
  | d :: ds, h, hr => by
    have h1 := CtxRel.killNames hanch ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd'))
      (fun d' hd' => hr d' (List.mem_cons_of_mem _ hd'))
    exact h1.trans (CtxRel.kill (h1.anchR hanch) (h d (by simp)).1 _ _
      (((h d (by simp)).2.imp (fun hb => hmn_of_ne_replace _ hb _)
        (fun hno => ((hno.of_rel h1).noPin.kills _ _))).elim id id) ((hr d (by simp)).of_killNames ds))

theorem CtxRel.killNamesH {Γ : Ctx} {F : List Var} (hanch : RootbAnchRH Γ F) :
    ∀ ds : List Dep, (∀ d ∈ ds, d.root ∉ F ∧ (d.kind.bound ≠ .replace ∨ NoRootbOn Γ d.root)) →
      (∀ d ∈ ds, RegionSpared Γ d.kind.bound false d.root) →
      (∀ d ∈ ds, HeldSpared Γ d.kind.bound false d.root) → CtxRel Γ (A2.killNames ds Γ)
  | [], _, _, _ => CtxRel.refl _
  | d :: ds, h, hr, hh => by
    have h1 := CtxRel.killNamesH hanch ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd'))
      (fun d' hd' => hr d' (List.mem_cons_of_mem _ hd')) (fun d' hd' => hh d' (List.mem_cons_of_mem _ hd'))
    exact h1.trans (CtxRel.killH (h1.anchRH hanch) (h d (by simp)).1 _ _
      (((h d (by simp)).2.imp (fun hb => hmn_of_ne_replace _ hb _)
        (fun hno => ((hno.of_rel h1).noPin.kills _ _))).elim id id) ((hr d (by simp)).of_killNames ds)
      ((hh d (by simp)).of_killNames ds))

/-- AGORA-937 (item 3): a root a change may reach spares a borrowed
    parameter's hold on a region: it owns its slot, or it is a region whose
    effect ends no handle (AGORA-1316: a `thru` parameter's region, up to
    `.drop`). -/
theorem ThruCanDo.spared {Γ : Ctx} {r : Var} {Er : Entry} {e : Eff} (hEr : Γ r = some Er)
    (h : ThruCanDo Er e) : RegionSpared Γ e false r := by
  rcases h with h | ⟨_, _, rfl⟩ | ⟨_, _, hle, _⟩
  · exact RegionSpared.of_ne hEr (fun hr => by have := h.ownSlot; rw [hr] at this; cases this) _ _
  · exact fun _ => rfl
  · exact fun _ => by cases e <;> simp_all [Eff.kills, Eff.le, Eff.leb]

/-- `StmtT.editB`'s context: every binding keeps its mode and type, and every
    borrowed parameter its entry. -/
theorem CtxRel.editB {Γ Γ1 : Ctx} {F : List Var} (hanch : RootbAnchR Γ F) {x : Var} {op : Edit}
    {Ex Ex1 : Entry} {t : Ty} {D : List Dep} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor)
    (harg : EditArg Γ F op t D Γ1) (hyx : ∀ y, op.stored = some y → y ≠ x) (hx1 : Γ1 x = some Ex1)
    (hl1 : Ex1.live = true) (hthru : ThruOKR Γ1 F op Ex.ty Ex1.path) :
    CtxRel Γ (A2.setE (killThru op Ex.ty Ex1.path Γ1) x Ex1) := by
  have h1 := harg.ctxRel hanch
  have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
  rw [hE1] at hx1 hthru ⊢
  have h2 : CtxRel Γ1 (killThru op Ex.ty Ex.path Γ1) := by
    refine CtxRel.killNames (h1.anchR hanch) _ (fun d hd => ?_) fun d hd => ?_
    · obtain ⟨d0, hd0, rfl⟩ := mem_thruDeps.mp hd
      obtain ⟨hF, _, Er, hEr, _, _, _, _, _, _, hno⟩ := hthru d0 hd0
      have hae : argE Γ1 d0.root = Er := by unfold argE; rw [hEr]; rfl
      refine ⟨hF, ?_⟩
      rcases thruEff_cases Γ1 d0.root (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)
        with he | ⟨_, hm, ht⟩
      · exact Or.inl (by simp only [Kind.bound]; rw [he]; exact Edit.effAt_ne_replace _ _ _ _)
      · rw [hae] at hm ht; exact Or.inr (hno hm ht).1
    · -- AGORA-937: a memory root a change goes through owns its slot, or is a
      -- region the change ends no view of (AGORA-1316: or a `thru` region,
      -- which no borrowed parameter holds)
      obtain ⟨d0, hd0, rfl⟩ := mem_thruDeps.mp hd
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d0 hd0
      have hae : argE Γ1 d0.root = Er := by unfold argE; rw [hEr]; rfl
      rcases thruEff_cases Γ1 d0.root (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)
        with he | ⟨_, _, ht⟩
      · show RegionSpared Γ1 (thruEff Γ1 d0.root
          (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)) false d0.root
        rw [he, hae]; exact hcan.spared hEr
      · rintro ⟨E', hE', hrg, ht'⟩
        rw [hae] at ht; rw [hEr] at hE'; cases hE'; exact absurd (hcan.ordinary hrg ht') ht
  obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex.path) hx1
  have hm' : E'.mode = Ex.mode := by rcases hE'c with rfl | rfl <;> rfl
  have ht' : E'.ty = Ex.ty := by rcases hE'c with rfl | rfl <;> rfl
  have hv' : E'.vdeps = Ex.vdeps := by rcases hE'c with rfl | rfl <;> rfl
  have hd' : E'.dbind = Ex.dbind := by rcases hE'c with rfl | rfl <;> rfl
  exact h1.trans (h2.trans (CtxRel.setE (Ex := E') hE' hm'.symm ht'.symm (by rw [hm', hmx]; simp)
    (fun hdb => ⟨by rw [hd']; exact hdb, fun d hdd _ => by rw [hv']; exact hdd⟩)))

theorem CtxRel.editBH {Γ Γ1 : Ctx} {F : List Var} (hanch : RootbAnchRH Γ F) {x : Var} {op : Edit}
    {Ex Ex1 : Entry} {t : Ty} {D : List Dep} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor)
    (harg : EditArg Γ F op t D Γ1) (hyx : ∀ y, op.stored = some y → y ≠ x) (hx1 : Γ1 x = some Ex1)
    (hl1 : Ex1.live = true) (hthru : ThruOKR Γ1 F op Ex.ty Ex1.path)
    (hyh : ∀ y, op.stored = some y → y ∉ F → (∀ Ey, Γ y = some Ey → Ey.mode ≠ .region) → NoHeld Γ y) :
    CtxRel Γ (A2.setE (killThru op Ex.ty Ex1.path Γ1) x Ex1) := by
  have h1 := harg.ctxRelH hanch hyh
  have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
  rw [hE1] at hx1 hthru ⊢
  have h2 : CtxRel Γ1 (killThru op Ex.ty Ex.path Γ1) := by
    refine CtxRel.killNamesH (h1.anchRH hanch) _ (fun d hd => ?_) (fun d hd => ?_) fun d hd => ?_
    · obtain ⟨d0, hd0, rfl⟩ := mem_thruDeps.mp hd
      obtain ⟨hF, _, Er, hEr, _, _, _, _, _, _, hno⟩ := hthru d0 hd0
      have hae : argE Γ1 d0.root = Er := by unfold argE; rw [hEr]; rfl
      refine ⟨hF, ?_⟩
      rcases thruEff_cases Γ1 d0.root (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)
        with he | ⟨_, hm, ht⟩
      · exact Or.inl (by simp only [Kind.bound]; rw [he]; exact Edit.effAt_ne_replace _ _ _ _)
      · rw [hae] at hm ht; exact Or.inr (hno hm ht).1
    · -- AGORA-937: a memory root a change goes through owns its slot, or is a
      -- region the change ends no view of (AGORA-1316: or a `thru` region,
      -- which no borrowed parameter holds)
      obtain ⟨d0, hd0, rfl⟩ := mem_thruDeps.mp hd
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d0 hd0
      have hae : argE Γ1 d0.root = Er := by unfold argE; rw [hEr]; rfl
      rcases thruEff_cases Γ1 d0.root (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)
        with he | ⟨_, _, ht⟩
      · show RegionSpared Γ1 (thruEff Γ1 d0.root
          (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)) false d0.root
        rw [he, hae]; exact hcan.spared hEr
      · rintro ⟨E', hE', hrg, ht'⟩
        rw [hae] at ht; rw [hEr] at hE'; cases hE'; exact absurd (hcan.ordinary hrg ht') ht
    · -- AGORA-937 (route U, B2): and spares every lent `Vec`'s held anchor
      -- there (the rule's `HeldOK`; at a `thru` region, held by none)
      obtain ⟨d0, hd0, rfl⟩ := mem_thruDeps.mp hd
      obtain ⟨_, _, Er, hEr, _, _, _, _, hho, _, hno⟩ := hthru d0 hd0
      have hae : argE Γ1 d0.root = Er := by unfold argE; rw [hEr]; rfl
      rcases thruEff_cases Γ1 d0.root (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)
        with he | ⟨he, hm, ht⟩
      · show HeldSpared Γ1 (thruEff Γ1 d0.root
          (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)) false d0.root
        rw [he, hae]; exact HeldSpared.of_heldOK hho
      · show HeldSpared Γ1 (thruEff Γ1 d0.root
          (op.effAt d0.kind (decide ((argE Γ1 d0.root).ty = Ex.ty)) (argE Γ1 d0.root).rvec)) false d0.root
        rw [he]; rw [hae] at hm ht; exact HeldSpared.of_heldOK ((hno hm ht).1.heldOK _)
  obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex.path) hx1
  have hm' : E'.mode = Ex.mode := by rcases hE'c with rfl | rfl <;> rfl
  have ht' : E'.ty = Ex.ty := by rcases hE'c with rfl | rfl <;> rfl
  have hv' : E'.vdeps = Ex.vdeps := by rcases hE'c with rfl | rfl <;> rfl
  have hd' : E'.dbind = Ex.dbind := by rcases hE'c with rfl | rfl <;> rfl
  exact h1.trans (h2.trans (CtxRel.setE (Ex := E') hE' hm'.symm ht'.symm (by rw [hm', hmx]; simp)
    (fun hdb => ⟨by rw [hd']; exact hdb, fun d hdd _ => by rw [hv']; exact hdd⟩)))

/-- AGORA-889: **an element moved out through a borrow** (`takeB`): the
    owner's change is a truncation's (`MInv.editB_take`), the context's what
    `editB`'s truncation leaves (`CtxRel.editB`), and the element an owned
    value no owner holds yet (`takeB_outOwn`), which the store covers but for
    it (`covers_takeB`). -/
theorem takeB_pres {m : Mem} {Γ : Ctx} {F V : List Var} (hi : MInv m Γ) (hanchS : RootbAnchS Γ F V)
    {x : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor)
    (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false) (hie : ExprT Γ i)
    (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path)
    {o : Var} {T T' : Val} {t' : Ty} {c d n : Nat} {es : List Val} (hn : n < es.length)
    (hno : NodeOf m x o T t' c d es)
    (hr : Repl (.node t' c d es) (.node t' c d (es.eraseIdx n)) T T') :
    RhsPost m (m.set o ⟨true, some T'⟩) Γ (setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) F ∧
    RhsOut (m.set o ⟨true, some T'⟩) (setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) (compE Ex t)
      es[n] es[n].owns ∧
    (Covers m → CoversBut (m.set o ⟨true, some T'⟩) es[n] es[n].owns) := by
  have hanch : RootbAnch Γ F := hanchS.toH
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, _, _, _, hw0, _, huniq, hsh0⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  have hoF := (hthru dep hdm).1
  have hsfT : SelfFree T := by
    obtain ⟨Er, hEr, hlr, hofr⟩ := hthru.ownFree dep hdm
    exact hi.selfOwn _ Er T hEr hT0 (Or.inl ⟨hlr, hofr⟩)
  have hrel := CtxRel.editBH hanchS.toRH hx hmx (EditArg.trunc (t := t) hie) (fun y h => by cases h) hx hl hthru.toR
    (fun _ h _ => by cases h)
  have hinv := MInv.editB_take hi hanch hx hmx hl hty hhv hthru hthru.spared hn hno hr
  have hst : ∀ w, w ≠ dep.root → (m.set dep.root ⟨true, some T'⟩).st w = m.st w :=
    fun w hw => by simp [upd_ne _ _ hw]
  have hx1 : (setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) x = some Ex := by simp [setE]
  have hnint : Ex.ty ≠ .int := by rw [hty]; simp
  -- where the element lay
  have hsubN : Sub (.node t c d es) T := by
    rcases hno.2.2.2 with ⟨hox, _⟩ | ⟨_, hs⟩
    · rw [hox] at hT0; rw [hT0] at hxs; cases hxs
    · exact hs
  have hem : es[n] ∈ es := List.getElem_mem hn
  have hsube : Sub es[n] T := (Sub.child hem (Sub.refl _)).trans hsubN
  have hperm := HT_ids_perm_erase hn hr
  obtain ⟨-, hnde, hsepT⟩ := List.nodup_append.mp (hperm.nodup_iff.mp (hi.heap.nodup _ _ hT0))
  have hw : WFv t es[n] := hw0.elem rfl hem
  have htok : t.ok = true := Ty.ok_vec_elem (by have h := hi.tyok hx; rw [hty] at h; exact h)
  have hout : RhsOut (m.set dep.root ⟨true, some T'⟩) (setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex)
      (compE Ex t) es[n] es[n].owns := by
    cases ho : t.owning with
    | false =>
      cases t with
      | int => revert hw; generalize es[n] = e; intro hw; cases hw with | int => exact intE_out _
      | slice s => simp [Ty.holdsView] at hhv
      | _ => simp [Ty.owning] at ho
    | true =>
      rw [compE_ownNoView ho hhv]
      refine takeB_outOwn ho htok hw hhv hnde
        (fun j hj => hi.heap.alloc _ _ hT0 j (hsube.ids j hj))
        (fun w U hU j hj hjU => ?_) (hsfT.sub hsube)
        (fun j hj => hi.heap.notPay hT0 (hsube.ids j hj))
        (fun r hr => by simp [roots] at hr)
        (fun dd hdd => by simp [Entry.vdeps] at hdd)
        ((hi.pkgs _ _ _ hT0 rfl).sub hsube) ((hsh0.elem hem).of_blk rfl)
      rcases ownedAt_set.mp hU with ⟨rfl, hUe⟩ | ⟨hw0', hU'⟩
      · cases hUe; exact hsepT j hjU j hj rfl
      · exact hi.heap.disj _ w _ U (Ne.symm hw0') hT0 hU' j (hsube.ids j hj) hjU
  refine ⟨⟨hinv, rfl, Nat.le_refl _, fun w => ?_, fun w hw => hst w (fun e => hoF (e ▸ hw)),
    hrel.rootb, hrel.dom, hrel.mode, hrel.dkeep, BlkLe.refl _⟩, hout, fun hc => covers_takeB hc hT0 hn hr⟩
  by_cases hw' : w = dep.root
  · subst hw'; simp [hT0]
  · rw [hst w hw']

/-- A borrow set to a new entry of its mode and type. -/
theorem CtxRel.setE_bor {Γ : Ctx} {x : Var} {Ex E : Entry} (hx : Γ x = some Ex) (hm : E.mode = Ex.mode)
    (ht : E.ty = Ex.ty) (hnrb : Ex.mode ≠ .rootb) (hos : E.mode.ownSlot = false) :
    CtxRel Γ (A2.setE Γ x E) where
  dom y := by
    by_cases h : y = x
    · subst h; simp [A2.setE, hx]
    · simp [A2.setE, upd_ne _ _ h]
  mode y E1 h := by
    by_cases hy : y = x
    · subst hy; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; exact ⟨Ex, hx, hm, ht⟩
    · simp only [A2.setE, upd_ne _ _ hy] at h; exact ⟨E1, h, rfl, rfl⟩
  rootb p Ep h hmp := by
    have hpx : p ≠ x := fun e => by subst e; rw [hx] at h; cases h; exact hnrb hmp
    simp [A2.setE, upd_ne _ _ hpx, h]
  dkeep := (DKeep.refl Γ []).setE fun _ hos' _ _ => by rw [hos] at hos'; cases hos'

/-- Effects below `replace`, with views or not, on roots not lent out keep
    every borrowed parameter's entry. -/
theorem RegionSpared.of_killHv {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} (h : RegionSpared Γ e hv x) :
    ∀ ks, RegionSpared (A2.killHv ks Γ) e hv x
  | [] => h
  | (_, _, _) :: ks => show RegionSpared (A2.kill _ _ _ (A2.killHv ks Γ)) e hv x from
      (RegionSpared.of_killHv h ks).of_kill _ _ _

theorem CtxRel.killHv {Γ : Ctx} {F : List Var} (hanch : RootbAnchR Γ F) :
    ∀ ks : List (Eff × Bool × Var), (∀ k ∈ ks, k.2.2 ∉ F ∧ k.1 ≠ .replace) →
      (∀ k ∈ ks, RegionSpared Γ k.1 k.2.1 k.2.2) → CtxRel Γ (A2.killHv ks Γ)
  | [], _, _ => CtxRel.refl _
  | (e, b, r) :: ks, h, hr => by
    have h1 := CtxRel.killHv hanch ks (fun k hk => h k (List.mem_cons_of_mem _ hk))
      (fun k hk => hr k (List.mem_cons_of_mem _ hk))
    exact h1.trans (CtxRel.kill (h1.anchR hanch) (h _ List.mem_cons_self).1 _ _
      (hmn_of_ne_replace _ (h _ List.mem_cons_self).2 _) ((hr _ List.mem_cons_self).of_killHv ks))

theorem CtxRel.killHvH {Γ : Ctx} {F : List Var} (hanch : RootbAnchRH Γ F) :
    ∀ ks : List (Eff × Bool × Var), (∀ k ∈ ks, k.2.2 ∉ F ∧ k.1 ≠ .replace) →
      (∀ k ∈ ks, RegionSpared Γ k.1 k.2.1 k.2.2) → (∀ k ∈ ks, HeldSpared Γ k.1 k.2.1 k.2.2) →
      CtxRel Γ (A2.killHv ks Γ)
  | [], _, _, _ => CtxRel.refl _
  | (e, b, r) :: ks, h, hr, hh => by
    have h1 := CtxRel.killHvH hanch ks (fun k hk => h k (List.mem_cons_of_mem _ hk))
      (fun k hk => hr k (List.mem_cons_of_mem _ hk)) (fun k hk => hh k (List.mem_cons_of_mem _ hk))
    exact h1.trans (CtxRel.killH (h1.anchRH hanch) (h _ List.mem_cons_self).1 _ _
      (hmn_of_ne_replace _ (h _ List.mem_cons_self).2 _) ((hr _ List.mem_cons_self).of_killHv ks)
      ((hh _ List.mem_cons_self).of_killHv ks))

/-- Holding more, at bindings that are no borrowed parameter and were not
    made by `letd`. -/
theorem CtxRel.holdOn {Γ : Ctx} {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode ≠ .rootb ∧ E.dbind = false) :
    CtxRel Γ (A2.holdOn rs D Γ) where
  dom x := holdOn_isSome rs D Γ x
  mode x E1 h := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    exact ⟨E, hE, by split <;> rfl, by split <;> rfl⟩
  rootb p Ep h hm := by
    have hpr : p ∉ rs := fun hp => (hrs p hp Ep h).1 hm
    rw [holdOn_some h, ite_eq_right hpr]
  dkeep := (DKeep.refl Γ []).holdOn fun v hv E hE => (hrs v hv E hE).2

/-- `StmtT.editBV`'s context: every binding keeps its mode and type, and
    every borrowed parameter its entry. -/
theorem CtxRel.editBV {Γ Γ1 : Ctx} {F : List Var} (hanch : RootbAnchR Γ F) {x : Var} {op : Edit}
    {Ex Ex1 : Entry} {t : Ty} {D : List Dep} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor)
    (harg : EditArg Γ F op t D Γ1) (hyx : ∀ y, op.stored = some y → y ≠ x) (hx1 : Γ1 x = some Ex1)
    (hl1 : Ex1.live = true) (hthru : ThruOK Γ1 F op Ex.ty Ex1.path)
    (hV : ThruV Γ1 op Ex.ty Ex1.path (memDeps D)) :
    CtxRel Γ (A2.setE (holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1)) x
      { Ex1 with held := Ex1.held ++ memDeps D }) := by
  have h1 := harg.ctxRel hanch
  have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
  rw [hE1] at hx1 hthru hV ⊢
  have h2 : CtxRel Γ1 (killThruV op Ex.ty Ex.path Γ1) :=
    CtxRel.killHv (h1.anchR hanch) _ (thruKills_ok hthru) fun k hk => by
      -- AGORA-937: a memory root a change goes through owns its slot, so is no region
      obtain ⟨d0, hd0, rfl⟩ := mem_thruKills.mp hk
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d0 hd0
      exact RegionSpared.of_ne hEr (fun h => by have := hcan.ownSlot; rw [h] at this; cases this) _ _
  have h3 : CtxRel (killThruV op Ex.ty Ex.path Γ1)
      (holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1)) :=
    CtxRel.holdOn fun v hv E hE => by
      obtain ⟨E0, h0, hm0, _, _, _, _, hb0, _⟩ := killHv_same hE
      obtain ⟨Er, hEr, hos, _⟩ := hthru.root hv
      rw [hEr] at h0; cases h0
      refine ⟨fun h => ?_, by rw [hb0]; exact hV.dbind hv hEr⟩
      rw [hm0] at h; rw [h] at hos; cases hos
  obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex.path) hx1
  have hxr := hthru.not_root hx1 (by rw [hmx]; rfl)
  have hxE : holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1) x = some E' := by
    show A2.holdOn _ _ (A2.killHv _ Γ1) x = some E'; rw [holdOn_some hE', ite_eq_right hxr]
  have hm' : E'.mode = Ex.mode := by rcases hE'c with rfl | rfl <;> rfl
  have ht' : E'.ty = Ex.ty := by rcases hE'c with rfl | rfl <;> rfl
  exact h1.trans (h2.trans (h3.trans (CtxRel.setE_bor hxE hm'.symm ht'.symm (by rw [hm', hmx]; simp)
    (by show Ex.mode.ownSlot = false; rw [hmx]; rfl))))

theorem CtxRel.editBVH {Γ Γ1 : Ctx} {F : List Var} (hanch : RootbAnchRH Γ F) {x : Var} {op : Edit}
    {Ex Ex1 : Entry} {t : Ty} {D : List Dep} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor)
    (harg : EditArg Γ F op t D Γ1) (hyx : ∀ y, op.stored = some y → y ≠ x) (hx1 : Γ1 x = some Ex1)
    (hl1 : Ex1.live = true) (hthru : ThruOK Γ1 F op Ex.ty Ex1.path)
    (hV : ThruV Γ1 op Ex.ty Ex1.path (memDeps D)) (hyh : ∀ y, op.stored = some y → y ∉ F → (∀ Ey, Γ y = some Ey → Ey.mode ≠ .region) → NoHeld Γ y)
    (hnoV : NoHeldV Γ1 Ex1.path) :
    CtxRel Γ (A2.setE (holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1)) x
      { Ex1 with held := Ex1.held ++ memDeps D }) := by
  have h1 := harg.ctxRelH hanch hyh
  have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
  rw [hE1] at hx1 hthru hV hnoV ⊢
  have h2 : CtxRel Γ1 (killThruV op Ex.ty Ex.path Γ1) :=
    CtxRel.killHvH (h1.anchRH hanch) _ (thruKills_ok hthru) (fun k hk => by
      -- AGORA-937: a memory root a change goes through owns its slot, so is no region
      obtain ⟨d0, hd0, rfl⟩ := mem_thruKills.mp hk
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d0 hd0
      exact RegionSpared.of_ne hEr (fun h => by have := hcan.ownSlot; rw [h] at this; cases this) _ _)
      fun k hk => by
        -- AGORA-937 (route U, B2): and spares every lent `Vec`'s held anchor
        obtain ⟨d0, hd0, rfl⟩ := mem_thruKills.mp hk
        exact HeldSpared.of_thru hthru hnoV hd0
  have h3 : CtxRel (killThruV op Ex.ty Ex.path Γ1)
      (holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1)) :=
    CtxRel.holdOn fun v hv E hE => by
      obtain ⟨E0, h0, hm0, _, _, _, _, hb0, _⟩ := killHv_same hE
      obtain ⟨Er, hEr, hos, _⟩ := hthru.root hv
      rw [hEr] at h0; cases h0
      refine ⟨fun h => ?_, by rw [hb0]; exact hV.dbind hv hEr⟩
      rw [hm0] at h; rw [h] at hos; cases hos
  obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex.path) hx1
  have hxr := hthru.not_root hx1 (by rw [hmx]; rfl)
  have hxE : holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1) x = some E' := by
    show A2.holdOn _ _ (A2.killHv _ Γ1) x = some E'; rw [holdOn_some hE', ite_eq_right hxr]
  have hm' : E'.mode = Ex.mode := by rcases hE'c with rfl | rfl <;> rfl
  have ht' : E'.ty = Ex.ty := by rcases hE'c with rfl | rfl <;> rfl
  exact h1.trans (h2.trans (h3.trans (CtxRel.setE_bor hxE hm'.symm ht'.symm (by rw [hm', hmx]; simp)
    (by show Ex.mode.ownSlot = false; rw [hmx]; rfl))))

/-- `editBV`'s truncation, which stores nothing, leaves the context
    `CtxRel.editBV` does with nothing held more (AGORA-897, `takeBV`). -/
theorem CtxRel.editBV_trunc {Γ : Ctx} {F : List Var} (hanch : RootbAnchR Γ F) {x : Var} {i : Expr}
    {Ex : Entry} {t : Ty} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true)
    (hie : ExprT Γ i) (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path)
    (hV : ThruV Γ (.trunc i) Ex.ty Ex.path []) :
    CtxRel Γ (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) := by
  have h := CtxRel.editBV hanch hx hmx (EditArg.trunc (t := t) hie) (fun y h => by cases h) hx hl hthru hV
  rw [show memDeps ([] : List Dep) = [] from rfl, List.append_nil] at h
  exact h

theorem CtxRel.editBV_truncH {Γ : Ctx} {F : List Var} (hanch : RootbAnchRH Γ F) {x : Var} {i : Expr}
    {Ex : Entry} {t : Ty} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true)
    (hie : ExprT Γ i) (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path)
    (hV : ThruV Γ (.trunc i) Ex.ty Ex.path []) (hnoV : NoHeldV Γ Ex.path) :
    CtxRel Γ (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) := by
  have h := CtxRel.editBVH hanch hx hmx (EditArg.trunc (t := t) hie) (fun y h => by cases h) hx hl hthru hV
    (fun _ h _ => by cases h) hnoV
  rw [show memDeps ([] : List Dep) = [] from rfl, List.append_nil] at h
  exact h

/-- AGORA-897: **an element that holds views moved out through a borrow**
    (`takeBV`): the owner's change is `editBV`'s truncation's
    (`MInv.editBV_take`), the context what it leaves (`CtxRel.editBV`, with
    nothing stored), and the element an owned value holding what the borrow
    holds, or a slice borrowed through that (`takeBV_out`), whose views stay
    valid (`takeB_viewsOK`); the store covers all but it (`covers_takeB`). -/
theorem takeBV_pres {m : Mem} {Γ : Ctx} {F V : List Var} (hi : MInv m Γ) (hanchS : RootbAnchS Γ F V)
    {x : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ x = some Ex) (hmx : Ex.mode = .bor)
    (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = true)
    (hie : ExprT Γ i) (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path)
    (hV : ThruV Γ (.trunc i) Ex.ty Ex.path (memDeps Ex.held))
    {o : Var} {T T' : Val} {t' : Ty} {c d n : Nat} {es : List Val} (hn : n < es.length)
    (hno : NodeOf m x o T t' c d es)
    (hr : Repl (.node t' c d es) (.node t' c d (es.eraseIdx n)) T T') :
    RhsPost m (m.set o ⟨true, some T'⟩) Γ (setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) F ∧
    RhsOut (m.set o ⟨true, some T'⟩) (setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) (compE Ex t)
      es[n] es[n].owns ∧
    (Covers m → CoversBut (m.set o ⟨true, some T'⟩) es[n] es[n].owns) := by
  have hanch : RootbAnch Γ F := hanchS.toH
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨hvs0, hns0⟩ := hi.thru_owner_views hx hmx hl hty hro hthru.noShare hno
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, _, _, _, hw0, _, huniq, hsh0⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  have hoF := (hthru dep hdm).1
  have hsfT : SelfFree T := by
    obtain ⟨Er, hEr, hlr, hofr⟩ := hthru.ownFree dep hdm
    exact hi.selfOwn _ Er T hEr hT0 (Or.inl ⟨hlr, hofr⟩)
  have hrel := CtxRel.editBV_truncH (t := t) hanchS.toRH hx hmx hl hie hthru (hV.mono (List.nil_subset _))
    (NoHeldV.of_anchS hanchS hthru)
  have hinv := MInv.editBV_take hi hanch hx hmx hl hty hhv hthru (NoHeldV.of_anchS hanchS hthru) hV hn hno hr
  have hst : ∀ w, w ≠ dep.root → (m.set dep.root ⟨true, some T'⟩).st w = m.st w :=
    fun w hw => by simp [upd_ne _ _ hw]
  have hx1 : (setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) x = some Ex := by simp [setE]
  have hnint : Ex.ty ≠ .int := by rw [hty]; simp
  -- where the element lay
  have hsubN : Sub (.node t c d es) T := by
    rcases hno.2.2.2 with ⟨hox, _⟩ | ⟨_, hs⟩
    · rw [hox] at hT0; rw [hT0] at hxs; cases hxs
    · exact hs
  have hem : es[n] ∈ es := List.getElem_mem hn
  have hsube : Sub es[n] T := (Sub.child hem (Sub.refl _)).trans hsubN
  have hperm := HT_ids_perm_erase hn hr
  obtain ⟨-, hnde, hsepT⟩ := List.nodup_append.mp (hperm.nodup_iff.mp (hi.heap.nodup _ _ hT0))
  have hw : WFv t es[n] := hw0.elem rfl hem
  have htok : t.ok = true := Ty.ok_vec_elem (by have h := hi.tyok hx; rw [hty] at h; exact h)
  have hout : RhsOut (m.set dep.root ⟨true, some T'⟩) (setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex)
      (compE Ex t) es[n] es[n].owns := by
    refine takeBV_out (hinv.names x Ex hx1 hl (Or.inl hnint))
      (fun r hr => hinv.wf x Ex hx1 hl (Or.inl hnint) r (by
        obtain ⟨dd, hdd, rfl⟩ := List.mem_map.mp hr
        exact List.mem_map_of_mem (show dd ∈ Ex.vdeps by unfold Entry.vdeps; exact List.mem_append_right _ hdd)))
      htok (Ty.ok_vec_flat (by have h := hi.tyok hx; rw [hty] at h; exact h)) hinv.heap hw hhv (takeB_viewsOK hi hanch hx hl hnint hT0 hoF hem hsube hvs0 (hV dep hdm).2.2 hsfT)
      (fun cc hcc => hns0 cc (names_elem hem cc hcc)) hnde
      (fun j hj => hi.heap.alloc _ _ hT0 j (hsube.ids j hj))
      (fun w U hU j hj hjU => ?_) (hsfT.sub hsube)
      (fun j hj => hi.heap.notPay hT0 (hsube.ids j hj))
      ((hi.pkgs _ _ _ hT0 rfl).sub hsube) ((hsh0.elem hem).of_blk rfl) (fun hc j o' l' hv => ?_)
    · rcases ownedAt_set.mp hU with ⟨rfl, hUe⟩ | ⟨hw0', hU'⟩
      · cases hUe; exact hsepT j hjU j hj rfl
      · exact hi.heap.disj _ w _ U (Ne.symm hw0') hT0 hU' j (hsube.ids j hj) hjU
    · -- AGORA-901: what the element's views read, the borrow's node's did
      have hc0 : CleanDeps Γ Ex.held := hc.mono (CleanLe.of_entries fun v E' hv' => by
        by_cases hvx : v = x
        · subst hvx; simp only [setE, upd_same, Option.some.injEq] at hv'; subst hv'
          exact ⟨_, hx, rfl, fun _ => ⟨rfl, rfl⟩⟩
        · rw [setE, upd_ne _ _ hvx] at hv'
          obtain ⟨E1, hv1, hE'⟩ := holdOn_get hv'
          have hE1 : E'.mode = E1.mode ∧ E'.path = E1.path ∧ E'.held = E1.held := by
            subst hE'; split <;> simp [Entry.hold, ownHeld]
          obtain ⟨E0, h0, hm0, _, hvd0, hh0, _⟩ := killHv_same hv1
          refine ⟨E0, h0, hE1.1.trans hm0, fun hrb => ⟨?_, hE1.2.2.trans hh0⟩⟩
          rw [hE1.2.1]
          have hos0 : E0.mode.ownSlot = false := by rw [hrb]; rfl
          have hos1 : E1.mode.ownSlot = false := by rw [hm0, hos0]
          have := hvd0
          simp only [Entry.vdeps, hos0, hos1, Bool.false_eq_true, ↓reduceIte, hh0] at this
          exact List.append_cancel_right this)
      have hn0 : PkgNames m Γ Ex (.href c) j :=
        Or.inr (Or.inr (Or.inl ⟨Or.inl hmx, hc0, c, dep.root, T, t, d, es, Or.inl (.refl _), hT0, hsubN, o', l',
          Sub.child hem hv⟩))
      have hfree : PkgFreeIn T c := hi.thru_free hx hmx hl hthru hxs dep.root T hT0
      refine PkgFreeId.of_repl hst hT0 (by simp) hr hfree
        (fun e he => Or.inl (List.mem_of_mem_eraseIdx he)) (fun ⟨h1, h2⟩ => ?_) (hi.pkgFree x Ex false _ hx (Or.inl hl) hxs j hn0)
      rcases hi.named_home hx (Or.inl hl) hxs hn0 with ⟨r, U, hU, hiU⟩ | hp
      · exact h1 r U hU hiU
      · exact h2 hp
  refine ⟨⟨hinv, rfl, Nat.le_refl _, fun w => ?_, fun w hw => hst w (fun e => hoF (e ▸ hw)),
    hrel.rootb, hrel.dom, hrel.mode, hrel.dkeep, BlkLe.refl _⟩, hout, fun hc => covers_takeB hc hT0 hn hr⟩
  by_cases hw' : w = dep.root
  · subst hw'; simp [hT0]
  · rw [hst w hw']

/-- AGORA-937 (B2): a step inside `k` keeps the borrowed parameters off its
    spine (`Keep`), so their anchors hold for `k'`'s variables (the step's
    invariant) and for any others the statement had (`V`). -/
theorem anch_keepIn {Γ Γ' : Ctx} {F V : List Var} {k k' : Stmt} (hk : Keep Γ Γ' k k')
    (hold : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → AnchoredS Γ E F V)
    (hnew : ∀ p E, Γ' p = some E → E.mode = .rootb → p ∉ k'.spine → AnchoredS Γ' E F k'.killVars) :
    ∀ p E, Γ' p = some E → E.mode = .rootb → p ∉ k'.spine → AnchoredS Γ' E F (k'.killVars ++ V) := by
  intro p E hp hm hps
  obtain ⟨h0, hps0⟩ := hk.rootb_back hp hm hps
  exact (hnew p _ hp hm hps).union (hold p _ h0 hm hps0)

/-- AGORA-937 (B2): leaving `x`'s scope keeps every other binding's type. -/
theorem AnchoredS.exitScope {Γ : Ctx} {E : Entry} {F V : List Var} {x : Var} (h : AnchoredS Γ E F V)
    (hxV : x ∈ V) : AnchoredS (exitScope x Γ) E F V :=
  h.of_tyV fun r Er hr hrV => by
    have hrx : r ≠ x := fun e => hrV (e ▸ hxV)
    refine ⟨killE .replace false x Er, ?_, killE_ty ..⟩
    show upd (A2.kill .replace false x Γ) x none r = _
    rw [upd_ne _ _ hrx]; simp [A2.kill, hr]

/-- What a change through a borrow stores is a variable of the statement. -/
theorem Edit.stored_vars {op : Edit} {y : Var} (h : op.stored = some y) {b : Bool} {x : Var} :
    y ∈ (Stmt.edit b x op).killVars := by
  cases op <;> simp_all [Edit.stored, Stmt.killVars, Edit.vars]

/-- The leaf of a step: no run-time scope is open in the statement. -/
theorem Inv.leafAnchS {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s)
    (hs : s.spine = []) : RootbAnchS Γ F s.killVars :=
  fun p E hp hm => hi.anch p E hp hm (by rw [hs]; simp)

theorem Inv.leafAnch {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s)
    (hs : s.spine = []) : RootbAnch Γ F :=
  (hi.leafAnchS hs).toH

/-- AGORA-937 (3d, route U, PR B2): a binding the leaf names, not lent out,
    has no held anchor. -/
theorem Inv.leafNoHeld {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s)
    (hs : s.spine = []) {x : Var} (hxV : x ∈ s.killVars) (hx : x ∉ F) : NoHeld Γ x :=
  NoHeld.of_anchS (hi.leafAnchS hs) hxV hx

theorem Inv.ofLeaf {m m' : Mem} {Γ Γ' : Ctx} {F : List Var} {s s' : Stmt}
    (hi : Inv m Γ F s)
    (hm : MInv m' Γ') (hnv : m.nv ≤ m'.nv) (hvars : ∀ v ∈ s'.vars, v < m'.nv)
    (hanch : RootbAnchS Γ' F s'.killVars)
    (hs' : s'.spine = []) (hc : Covers m') (hck : CatchOK m' s') : Inv m' Γ' F s' :=
  { toMInv := hm
    nvS := hvars
    nvF := fun v hv => Nat.lt_of_lt_of_le (hi.nvF v hv) hnv
    anch := fun p E hp hmd _ => hanch p E hp hmd
    spineNd := by rw [hs']; exact List.nodup_nil
    spineDom := by rw [hs']; simp
    catchOK := hck
    cover := hc
    pinOut := pinOut_nil hs'
    pinIn := PinOK.of_spine_nil hs'
    dtorOut := dtorOut_nil hs'
    dtorIn := DtorPinOK.of_spine_nil hs' }

theorem vars_sub {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s) {s' : Stmt}
    (h : ∀ v ∈ s'.vars, v ∈ s.vars) : ∀ v ∈ s'.vars, v < m.nv := fun v hv => hi.nvS v (h v hv)

theorem Inv.respine {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s) {s' : Stmt}
    (hsp : s'.spine = s.spine) (hvs : ∀ v ∈ s'.vars, v ∈ s.vars) (hck : CatchOK m s')
    (hpin : PinOK Γ s') (hdpin : DtorPinOK Γ s')
    (hkv : ∀ v ∈ s'.killVars, v ∈ s.killVars := by
      first
        | exact fun v hv => hv
        | (intro v hv
           simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false,
             List.mem_singleton] at hv ⊢
           repeat' rcases hv with hv | hv
           all_goals simp_all)) :
    Inv m Γ F s' :=
  { toMInv := hi.toMInv
    nvS := fun v h => hi.nvS v (hvs v h)
    nvF := hi.nvF
    anch := fun p E hp hm hs => (hi.anch p E hp hm (by rw [← hsp]; exact hs)).anti hkv
    spineNd := by rw [hsp]; exact hi.spineNd
    spineDom := by rw [hsp]; exact hi.spineDom
    catchOK := hck
    cover := hi.cover
    pinOut := fun p E hp hm hps r hr hrs =>
      hi.pinOut p E hp hm (by rw [← hsp]; exact hps) r hr (by rw [← hsp]; exact hrs)
    pinIn := hpin
    dtorOut := fun v E hv hd hos hn hvs d hdd hnm hds =>
      hi.dtorOut v E hv hd hos hn (by rw [← hsp]; exact hvs) d hdd hnm (by rw [← hsp]; exact hds)
    dtorIn := hdpin }

/-- A run-time scope binds what was unbound, and a borrowed parameter
    depends only on what is bound: it depends on no scope a step opens. -/
theorem pinOut_fresh {m : Mem} {Γ Γ' : Ctx} (hi : MInv m Γ)
    (hb : ∀ p E, Γ' p = some E → E.mode = .rootb →
      ∃ E0, Γ p = some E0 ∧ E0.mode = .rootb ∧ E0.vdeps = E.vdeps)
    {s : Stmt} (hsp : ∀ v ∈ s.spine, Γ v = none) :
    ∀ p E, Γ' p = some E → E.mode = .rootb → p ∉ s.spine → ∀ r ∈ roots E.vdeps, r ∉ s.spine := by
  intro p E hp hm _ r hr hrs
  obtain ⟨E0, h0, hm0, hv0⟩ := hb p E hp hm
  rw [← hv0] at hr
  obtain ⟨Er, hEr, _⟩ := hi.wf p E0 h0 (hi.rootbLive p E0 h0 hm0) (Or.inr hm0) r hr
  rw [hsp r hrs] at hEr; cases hEr

/-- A2-drop.2: a run-time scope binds what was unbound, and a `letd`
    binding views only what is bound: it views no scope a step opens. -/
theorem dtorOut_fresh {m : Mem} {Γ Γ' : Ctx} (hi : MInv m Γ) {s : Stmt}
    (hb : ∀ v E, Γ' v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → v ∉ s.spine → ∃ E0, Γ v = some E0 ∧ E0.dbind = true ∧
        E0.mode.ownSlot = true ∧ (E0.ty ≠ .int ∨ E0.mode = .rootb) ∧ E.vdeps ⊆ E0.vdeps)
    (hsp : ∀ v ∈ s.spine, Γ v = none) :
    ∀ v E, Γ' v = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      v ∉ s.spine → ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ∉ s.spine := by
  intro v E hv hd hos hn hvs d hdd hnm hds
  obtain ⟨E0, h0, hd0, hos0, hn0, hsub⟩ := hb v E hv hd hos hn hvs
  obtain ⟨Er, hEr, _⟩ := hi.wf.dtor v E0 h0 hd0 hos0 hn0 d (hsub hdd) hnm
  rw [hsp d.root hds] at hEr; cases hEr

/-- A binding no `letd` made pins nothing. -/
theorem DtorIn.of_off {Γ : Ctx} {x : Var} {s : Stmt} (h : ∀ E, Γ x = some E → E.dbind = false) :
    DtorIn Γ x s := fun E hE hd => by rw [h E hE] at hd; cases hd

/-- A borrowed parameter outside the new running scopes was outside the old
    ones, with the same entry. -/
theorem Keep.rootb_old {Γ Γ' : Ctx} {k k' : Stmt} (hk : Keep Γ Γ' k k') {p : Var} {E : Entry}
    (hp : Γ' p = some E) (hm : E.mode = .rootb) (hps : p ∉ k'.spine) : p ∉ k.spine ∧ Γ p = some E :=
  (hk.rootb_back hp hm hps).symm

/-- A frame around a step: what the frame binds (`b`) was bound before the
    step too, so the old frame says a borrowed parameter outside it does not
    depend on it, and the step's own invariant covers the rest. -/
theorem pinOut_cong {Γ Γ' : Ctx} {k k' S S' : Stmt} {b : List Var}
    (hS : S.spine = b ++ k.spine) (hS' : S'.spine = b ++ k'.spine) (hk : Keep Γ Γ' k k')
    (hin : ∀ p E, Γ' p = some E → E.mode = .rootb → p ∉ k'.spine → ∀ r ∈ roots E.vdeps, r ∉ k'.spine)
    (hout : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ S.spine → ∀ r ∈ roots E.vdeps, r ∉ S.spine) :
    ∀ p E, Γ' p = some E → E.mode = .rootb → p ∉ S'.spine → ∀ r ∈ roots E.vdeps, r ∉ S'.spine := by
  intro p E hp hm hps r hr hrs
  rw [hS'] at hps hrs
  have hpk' : p ∉ k'.spine := fun h => hps (List.mem_append_right _ h)
  rcases List.mem_append.mp hrs with hrb | hrk
  · obtain ⟨hpk, h0⟩ := hk.rootb_old hp hm hpk'
    refine hout p E h0 hm ?_ r hr (by rw [hS]; exact List.mem_append_left _ hrb)
    rw [hS]; intro h
    rcases List.mem_append.mp h with h | h
    · exact hps (List.mem_append_left _ h)
    · exact hpk h
  · exact hin p E hp hm hpk' r hr hrk

/-- So for a binding `letd` made, in memory: outside the step's scopes it
    gained no view (`DKeep`), so the old frame covers what it views. -/
theorem dtorOut_cong {Γ Γ' : Ctx} {k k' S S' : Stmt} {b : List Var}
    (hS : S.spine = b ++ k.spine) (hS' : S'.spine = b ++ k'.spine) (hk : Keep Γ Γ' k k')
    (hin : ∀ v E, Γ' v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → v ∉ k'.spine → ∀ d ∈ E.vdeps, d.kind.isName = false →
        d.root ∉ k'.spine)
    (hout : ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → v ∉ S.spine → ∀ d ∈ E.vdeps, d.kind.isName = false →
        d.root ∉ S.spine) :
    ∀ v E, Γ' v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → v ∉ S'.spine → ∀ d ∈ E.vdeps, d.kind.isName = false →
        d.root ∉ S'.spine := by
  intro v E hv hd hos hn hvs d hdd hnm hrs
  rw [hS'] at hvs hrs
  have hvk' : v ∉ k'.spine := fun h => hvs (List.mem_append_right _ h)
  rcases List.mem_append.mp hrs with hrb | hrk
  · obtain ⟨E0, h0, hd0, hos0, hn0, hsub⟩ := hk.2.2 v E hv hd hos hn hvk'
    have hvk : v ∉ k.spine := (hk.2.1 v E hv hvk').1
    refine hout v E0 h0 hd0 hos0 hn0 ?_ d (hsub d hdd hnm) hnm (by rw [hS]; exact List.mem_append_left _ hrb)
    rw [hS]; intro h
    rcases List.mem_append.mp h with h | h
    · exact hvs (List.mem_append_left _ h)
    · exact hvk h
  · exact hin v E hv hd hos hn hvk' d hdd hnm hrk

/-- What a run-time frame's typing asks of its body's output, outside the
    running scopes, survives a step of the body. -/
theorem KeepOut.step {Γ Γ' Δ : Ctx} {k k' : Stmt} (hKO : KeepOut Γ Δ k.spine) (hk : Keep Γ Γ' k k') :
    KeepOut Γ' Δ k'.spine := by
  refine ⟨fun v E' hv hvs => ?_, fun v E' hv => ?_⟩
  · obtain ⟨hvs0, E0, h0⟩ := hk.2.1 v E' hv hvs
    obtain ⟨_, E1, h1, hm1, ht1, hrb1⟩ := hk.1 v E0 h0 hvs0
    rw [hv] at h1; cases h1
    obtain ⟨E'', h'', hm'', ht'', hrb''⟩ := hKO.1 v E0 h0 hvs0
    refine ⟨E'', h'', hm''.trans hm1.symm, ht''.trans ht1.symm, fun hr => ?_⟩
    have hr0 : E0.mode = .rootb := hm1 ▸ hr
    rw [hrb'' hr0, hrb1 hr0]
  · obtain ⟨hvs0, E0, h0⟩ := hKO.2 v E' hv
    obtain ⟨hvs', E1, h1, _⟩ := hk.1 v E0 h0 hvs0
    exact ⟨hvs', E1, h1⟩

theorem CtxRel.rootb_back {Γ Γ1 : Ctx} (h : CtxRel Γ Γ1) {p : Var} {E : Entry} (hp : Γ1 p = some E)
    (hm : E.mode = .rootb) : Γ p = some E := by
  obtain ⟨E0, h0, hm0, _⟩ := h.mode p E hp
  have := h.rootb p E0 h0 (by rw [← hm0]; exact hm)
  rw [hp] at this; cases this; exact h0

/-- A step leaves what is lent out as it was. -/
def Frz (F : List Var) (m m' : Mem) : Prop := ∀ v ∈ F, m'.st v = m.st v

/-- Agora #610: the step is `Step.reap`'s, taken from the statement itself
    (not from inside it): the cases proven apart from `preserve` are asked
    for the other steps only, and `preserve` answers this one (`pres_reap`). -/
def IsReap (m : Mem) (s : Stmt) (m' : Mem) (s' : Stmt) : Prop :=
  ∃ k n f u p, s.src = true ∧ m.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some p⟩ ∧
    m' = { (m.set m.nv ⟨true, some p⟩) with
            nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } ∧
    s' = .seq (.scopeD m.nv f .skip) s

theorem reap_or {P : Prog} {m m' : Mem} {s s' : Stmt} (_ : Step P m s (.ok m' s')) :
    IsReap m s m' s' ∨ ¬ IsReap m s m' s' := Classical.em _

/-- The call case, proven separately (`Call.lean`). -/
def CallCase (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {k : Stmt} {E : Entry}
    {Γ1 Δ : Ctx} {m m' : Mem} {s' : Stmt},
    k.src = true → Γ x = none → x ∉ F → CallBT P Γ F f args E Γ1 → StmtT P (ξ.under x) (setE Γ1 x E) F k Δ →
    EndOK Δ x → NoRepl Γ args → Inv m Γ F (.letcall x f args k) → Step P m (.letcall x f args k) (.ok m' s') →
    ¬ IsReap m (.letcall x f args k) m' s' →
    ∀ (Z : Var → List Var), HeldZ m Γ Z (.letcall x f args k) →
    ∃ Γ', StmtT P ξ Γ' F s' (exitScope x Δ) ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.letcall x f args k) s' ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z' ∧
      CallTy P Γ' (.letcall x f args k) s'

/-- The `recover` case, proven with the call case. -/
def RecCase (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ : Ctx} {F : List Var} {x : Var} {f : Nat} {k : Stmt} {E : Entry} {fn : Fn}
    {Γ1 Δ : Ctx} {m m' : Mem} {s' : Stmt},
    k.src = true → Γ x = none → x ∉ F → P[f]? = some fn → fn.params = [] → fn.resTy = .int →
    fn.resOwn = false → CallT P Γ F f [] E Γ1 → StmtT P (ξ.under x) (setE Γ1 x E) F k Δ →
    EndOK Δ x → Inv m Γ F (.letrec x f k) → Step P m (.letrec x f k) (.ok m' s') →
    ¬ IsReap m (.letrec x f k) m' s' →
    ∀ (Z : Var → List Var), HeldZ m Γ Z (.letrec x f k) →
    ∃ Γ', StmtT P ξ Γ' F s' (exitScope x Δ) ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.letrec x f k) s' ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z'

/-- AGORA-1174 (item 3): the case of a call that keeps a view of a `sink`
    argument, proven with the call case (`CallKeep.lean`). -/
def KeptCase (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {k : Stmt} {E : Entry}
    {Γ1 Δ : Ctx} {m m' : Mem} {s' : Stmt} {j : Nat} {u : Ty} {sv : Var},
    k.src = true → Γ x = none → x ∉ F → CallT P Γ F f args E Γ1 → KeptCall P Γ F x f args j u sv →
    StmtT P (ξ.under x) (upd (setE Γ1 x E) sv (some (ghostE u x))) F k Δ →
    EndOK Δ x → NoRepl Γ args → Inv m Γ F (.letcall x f args k) → Step P m (.letcall x f args k) (.ok m' s') →
    ¬ IsReap m (.letcall x f args k) m' s' →
    ∀ (Z : Var → List Var), HeldZ m Γ Z (.letcall x f args k) →
    ∃ Γ', StmtT P ξ Γ' F s' (exitScope x Δ) ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.letcall x f args k) s' ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z' ∧
      CallTy P Γ' (.letcall x f args k) s'

/-- The case of a call through a package, proven with the call case
    (`Closure.lean`).  It reads which code the package holds from memory. -/
def CloCase (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ Γ1 : Ctx} {F : List Var} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt} {Ec E : Entry}
    {ms : List Nat} {q : Cross} {σ : Nat} {sig : Fn} {Δ : Ctx} {m m' : Mem} {s' : Stmt},
    k.src = true → Γ x = none → x ∉ F → Γ c = some Ec → Ec.ty.undtor = .fn ms q → ms[j]? = some σ →
    P[σ]? = some sig → sig.params.head? = some (.inp, Ec.ty) → (∀ o ∈ sig.outHolds, o.2.1 ≠ 0) →
    CallT P Γ F σ (c :: zs) E Γ1 → (∀ z ∈ zs, ∀ d ∈ Ec.vdeps, d.kind.bound ≠ .none → d.root ≠ z) →
    StmtT P (ξ.under x) (setE Γ1 x (recvRes c Ec E)) F k Δ →
    EndOK Δ x → NoRepl Γ zs → MemCodes P m → Inv m Γ F (.callc x c j σ zs k) →
    Step P m (.callc x c j σ zs k) (.ok m' s') → ¬ IsReap m (.callc x c j σ zs k) m' s' →
    ∀ (Z : Var → List Var), HeldZ m Γ Z (.callc x c j σ zs k) →
    ∃ Γ', StmtT P ξ Γ' F s' (exitScope x Δ) ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.callc x c j σ zs k) s' ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z'

/-- A2-envhand: the case of a call that hands the environment over, proven with
    the store it leaves and the typing of its run-time form (`EnvHand.lean`). -/
def HandCase (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ Γ1 : Ctx} {F : List Var} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt} {Ec E : Entry}
    {ms : List Nat} {q : Cross} {σ : Nat} {sig : Fn} {b : Eff} {Δ : Ctx} {m m' : Mem} {s' : Stmt},
    k.src = true → Γ x = none → x ∉ F → Γ c = some Ec → Ec.ty.undtor = .fn ms q → canDo Ec.mode .replace →
    ms[j]? = some σ → P[σ]? = some sig →
    ((∃ ps, sig.params = (.inout b, .fn ms q) :: ps ∧ Ec.ty = .fn ms q ∧ Cross.send.Le q ∧
          ∀ z ∈ zs, ∀ d ∈ (argE Γ z).vdeps, (Γ d.root).isSome) ∨
      (sig.params = [(.sink, Ec.ty)] ∧ zs = [] ∧ Ec.vdeps = [] ∧ Ec.mode = .own ∧ Ec.live = true ∧
        q.drops = true ∧ sig.resOwn = false)) →
    sig.lends = [] → sig.rholds = [] → sig.outHolds = [] →
    NoPin Γ c → DtorSafe Γ .replace false c → OwnFree c Ec →
    CallT P (kill .replace false c Γ) F σ (c :: zs) E Γ1 →
    StmtT P (ξ.under x) (kill .replace false c (setE Γ1 x E)) F k Δ →
    EndOK Δ x → NoRepl (kill .replace false c Γ) (c :: zs) → MemCodes P m → Inv m Γ F (.callcE x c j zs k) →
    Step P m (.callcE x c j zs k) (.ok m' s') → ¬ IsReap m (.callcE x c j zs k) m' s' →
    ∀ (Z : Var → List Var), HeldZ m Γ Z (.callcE x c j zs k) →
    ∃ Γ', StmtT P ξ Γ' F s' (exitScope x Δ) ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.callcE x c j zs k) s' ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z'

/-- What source typing keeps of a context (`StmtT.ctxRel`, `A2/SrcKeep.lean`),
    as a hypothesis of the call's typing, which is stated before it. -/
def SrcRel (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}, StmtT P ξ Γ F s Δ → s.src = true →
    RootbAnchR Γ F → NameWF Γ → CtxRel Γ Δ

/-- What a destructor's frame needs of its body's typing, proven separately
    (`SrcKeep.lean`): source typing keeps every binding with its mode and
    type, and a borrowed parameter whose sources are lent out with its entry,
    and keeps the context well-formed and what it holds by name valid. -/
def SrcCase (P : Prog) : Prop :=
  ∀ {ξ : Exits} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}, StmtT P ξ Γ F s Δ → s.src = true →
    RootbAnchRS Γ F s.killVars → CtxWF Γ → NameWF Γ → FreshOK Γ → NoSelfDep Γ →
    KeepOut Γ Δ [] ∧ CtxWF Δ ∧ NameWF Δ ∧ FreshOK Δ ∧ NoSelfDep Δ

/-- A borrowed parameter outside the step's scopes was there before,
    unchanged: it keeps its anchors. -/
theorem Keep.anchOut {Γ Γ' : Ctx} {s s' : Stmt} {F : List Var} (hk : Keep Γ Γ' s s')
    (hA : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → Anchored E F) :
    ∀ p E, Γ' p = some E → E.mode = .rootb → p ∉ s'.spine → Anchored E F := by
  intro p E hp hm hps
  obtain ⟨hpa, E0, h0⟩ := hk.2.1 p E hp hps
  obtain ⟨_, E1, h1, hm1, _, hrb1⟩ := hk.1 p E0 h0 hpa
  rw [hp] at h1; cases h1
  have hE : E = E0 := hrb1 (hm1 ▸ hm)
  subst hE; exact hA p E h0 hm hpa

theorem NoPin.weaker {Γ Γ' : Ctx} (hw : Weaker Γ Γ') {x : Var} (h : NoPin Γ' x) : NoPin Γ x := by
  intro p E hp hm
  obtain ⟨E', h', hwe⟩ := hw.get hp
  rw [hwe.fixed (Or.inl hm)] at h'
  exact h p E h' hm

/-- A2-drop.2: a weaker context flags every binding the stronger one does,
    with what it views; so an effect safe there is safe here. -/
theorem DtorSafe.weaker {Γ Γ' : Ctx} (hw : Weaker Γ Γ') {e : Eff} {hv : Bool} {x : Var}
    (h : DtorSafe Γ' e hv x) : DtorSafe Γ e hv x := by
  intro v E hE hd hos
  obtain ⟨E', h', hwe⟩ := hw.get hE
  obtain ⟨hd', hh⟩ := hwe.dtor hd
  have hos' : E'.mode.ownSlot = true := by rw [hwe.mode]; exact hos
  have h1 := h v E' h' hd' hos'
  unfold hitsMem at h1 ⊢
  rw [hwe.ty, hwe.mode] at h1
  simp only [Bool.and_eq_false_iff, List.any_eq_false] at h1 ⊢
  rcases h1 with h1 | h1
  · exact Or.inl h1
  · refine Or.inr fun d hdd => h1 d ?_
    simp only [Entry.vdeps, hos, hos', ↓reduceIte, List.nil_append] at hdd ⊢
    exact hh hdd

/-- ... and a weaker context keeps a `letd` binding's views as they are. -/
theorem DbindSafe.weaker {Γ Γ' : Ctx} (hw : Weaker Γ Γ') {x : Var} (h : DbindSafe Γ' x) :
    DbindSafe Γ x := by
  intro v E hE hd hos hn d hdd hnm
  obtain ⟨E', h', hwe⟩ := hw.get hE
  have hd' : E'.dbind = true := by rw [hwe.dbind]; exact hd
  have hos' : E'.mode.ownSlot = true := by rw [hwe.mode]; exact hos
  have hn' : E'.ty ≠ .int ∨ E'.mode = .rootb := by rw [hwe.ty, hwe.mode]; exact hn
  refine h v E' h' hd' hos' hn' d ?_ hnm
  simp only [Entry.vdeps, hos, hos', ↓reduceIte, List.nil_append] at hdd ⊢
  exact (hwe.dheld hd hos hn d hnm).mpr hdd

theorem EndOK.weaker {Γ Γ' : Ctx} (hw : Weaker Γ Γ') {x : Var} (h : EndOK Γ' x) : EndOK Γ x :=
  ⟨NoPin.weaker hw h.1, DtorSafe.weaker hw h.2.1, DbindSafe.weaker hw h.2.2⟩

theorem Keep.weaker {Γ Γ0 Γ' : Ctx} {s s' : Stmt} (hw : Weaker Γ Γ0) (h : Keep Γ0 Γ' s s') :
    Keep Γ Γ' s s' := by
  refine ⟨fun v E hv hs => ?_, fun v E' hv hs => ?_, h.2.2.weaker_left hw⟩
  · obtain ⟨E0, h0, hw0⟩ := hw.get hv
    obtain ⟨hs', E', h', hm, hty, hrb⟩ := h.1 v E0 h0 hs
    refine ⟨hs', E', h', hm.trans hw0.mode, hty.trans hw0.1, fun hr => ?_⟩
    rw [hrb (hw0.mode ▸ hr), hw0.fixed (Or.inl hr)]
  · obtain ⟨hs', E0, h0⟩ := h.2.1 v E' hv hs
    obtain ⟨E, hE, _⟩ := hw.get' h0
    exact ⟨hs', E, hE⟩

/-- …and a weaker context after the step: its run-time scopes and borrowed
    parameters are the stronger one's (AGORA-374: `insert` reorders in the
    push's typed outcome, a weakening of what the push step leaves). -/
theorem Keep.weakerOut {Γ Γ0 Γ' : Ctx} {s s' : Stmt} (h : Keep Γ Γ0 s s') (hw : Weaker Γ0 Γ') :
    Keep Γ Γ' s s' := by
  refine ⟨fun v E hv hs => ?_, fun v E' hv hs => ?_, h.2.2.weaker_right hw⟩
  · obtain ⟨hs', E0, h0, hm, hty, hrb⟩ := h.1 v E hv hs
    obtain ⟨E', h', hw0⟩ := hw.get h0
    exact ⟨hs', E', h', hw0.mode.trans hm, hw0.1.trans hty, fun hr => by
      rw [hw0.fixed (Or.inl (hm.trans hr)), hrb hr]⟩
  · obtain ⟨E0, h0, _⟩ := hw.get' hv
    exact h.2.1 v E0 h0 hs


/-! ### Taking a struct apart -/

/-- What a right-hand side hands over stays valid when a fresh binding takes
    another value beside it. -/
theorem RhsOut.add {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {E2 : Entry} {w : Val} {o2 : Bool}
    (hout : RhsOut m Γ E2 w o2)
    {x : Var} (hx : Γ x = none) (hmx : m.st x = none) {E1 : Entry} {v : Val} {o1 : Bool}
    (hdisj : ∀ i ∈ w.ids, i ∉ v.ids) (hfr : o1 = true → ∀ i ∈ v.ids, FreshAddr m i) :
    RhsOut (m.set x ⟨o1, some v⟩) (setE Γ x E1) E2 w o2 := by
  have hext : ∀ o', m.st o' ≠ none → (m.set x ⟨o1, some v⟩).st o' = m.st o' := by
    intro o' ho'
    have : o' ≠ x := fun h => ho' (h ▸ hmx)
    simp [upd_ne _ _ this]
  have hk : ∀ dep : Dep, VKeep m (m.set x ⟨o1, some v⟩) dep ∧ HKeep m (m.set x ⟨o1, some v⟩) dep :=
    fun dep => ⟨(rootKeep_ext hext dep.root).vkeep, (rootKeep_ext hext dep.root).hkeep⟩
  refine ⟨hout.own, hout.mode, hout.live, hout.tyok, fun hn r hr => ?_, fun hm => ?_, fun hm => ?_,
    fun hn => (hout.names hn).transport (fun r Er _ hr hl hh _ => ⟨Er, by
      have hrx : r ≠ x := fun h => by rw [h, hx] at hr; cases hr
      simp [setE, upd_ne _ _ hrx, hr], hl, hh, rfl, rfl⟩) (List.Subset.refl _), hout.held, hout.pkgs,
    (fun h => (hout.shares h).of_blk rfl), fun i hn => ?_⟩
  rotate_right
  · -- AGORA-901: what the value names lies in memory, where the fresh value does not
    have hst : ∀ r, r ≠ x → (m.set x ⟨o1, some v⟩).st r = m.st r := fun r hr => by simp [upd_ne _ _ hr]
    have hint : E2.ty ≠ .int := by
      intro ht
      rcases hout.mode with h | h
      · have := (hout.valOwn h).1; rw [ht] at this; simp [Ty.owning] at this
      · have hok := hout.valBor h; rw [ht] at hok
        obtain ⟨k, rfl⟩ := valOK_int.mp hok
        exact PkgNames.none_int hn
    have hbd : ∀ d ∈ E2.vdeps, (Γ d.root).isSome := fun d hd => by
      obtain ⟨Er, hEr, _⟩ := hout.wf hint d.root (List.mem_map_of_mem hd)
      rw [hEr]; rfl
    have hn1 : PkgNames (m.set x ⟨o1, some v⟩) Γ E2 w i := hn.of_setE hi.rootb_bound hx
      (fun hm d hd => hbd d (by
        have hos : E2.mode.ownSlot = false := by rcases hm with h | h <;> rw [h] <;> rfl
        simp [Entry.vdeps, hos]; exact Or.inl (List.mem_filter.mp hd).1))
      (fun d hd => hbd d (by simp [Entry.vdeps]; exact Or.inr (List.mem_filter.mp hd).1))
    have hhome : ∀ j, ((∃ r T, m.st r = some ⟨true, some T⟩ ∧ j ∈ T.ids) ∨ PayAddr m j) →
        o1 = true → j ∉ v.ids := by
      rintro j (⟨r, T, hT, hjT⟩ | hp) ho hjv
      · exact (hfr ho j hjv).1 r T hT hjT
      · exact (hfr ho j hjv).2 hp
    have hn0 : PkgNames m Γ E2 w i := by
      rcases hn1 with h1 | h2 | ⟨hm, hc, c, r, T, t, d, es, hb, hT, hsn, hvn⟩ | h4
      · exact Or.inl h1
      · exact Or.inr (Or.inl h2)
      · refine Or.inr (Or.inr (Or.inl ⟨hm, hc, c, r, T, t, d, es, hb, ?_, hsn, hvn⟩))
        by_cases hrx : r = x
        · exfalso
          subst hrx
          simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
          obtain ⟨ho, rfl⟩ := hT
          have hbm : E2.mode = .bor := by
            rcases hout.mode with h | h
            · rw [h] at hm; rcases hm with h' | h' <;> cases h'
            · exact h
          rcases hb with hb | ⟨o2, l2, rfl⟩
          rotate_left
          · -- (AGORA-1408: a view's buffer is in memory, no fresh address)
            obtain ⟨s, ⟨⟨dep, _, hva⟩, _⟩ | hsv⟩ := (hout.valBor hbm).view_elems rfl
            · exact hhome d (hva.home hi.heap) ho (hsn.ids d (by simp [Val.ids]))
            · exact hhome d (.inr hsv.payAddr) ho (hsn.ids d (by simp [Val.ids]))
          obtain ⟨dep, t', H', d', es', hlan, _⟩ := (hout.valBor hbm).bare_href c hb
          refine hhome c ?_ ho (hsn.ids c (by simp [Val.ids]))
          rcases hlan.home with ⟨x', T', hT', hsT'⟩ | hp
          · exact Or.inl ⟨x', T', hT', hsT'.ids c (by simp [Val.ids])⟩
          · exact Or.inr (hp.payAddr hi.heap c (by simp [Val.ids]))
        · rw [hst r hrx] at hT; exact hT
      · exact Or.inr (Or.inr (Or.inr h4))
    have hf0 := hout.pkgFree i hn0
    have hh0 := hout.named_home hi hn0
    intro r T hT fs te ms ev cs hP t c d es hN
    by_cases hrx : r = x
    · subst hrx
      simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
      obtain ⟨ho, rfl⟩ := hT
      have hsT := hN.trans ((Sub.pkg (Sub.refl _)).trans hP)
      exact ⟨fun h1 => hhome i hh0 ho (h1 ▸ hsT.ids c (by simp [Val.ids])),
        fun h2 => hhome i hh0 ho (h2 ▸ hsT.ids d (by simp [Val.ids]))⟩
    · rw [hst r hrx] at hT; exact hf0 r T hT fs te ms ev cs hP t c d es hN
  · obtain ⟨Er, hEr, hro⟩ := hout.wf hn r hr
    have hrx : r ≠ x := fun h => by rw [h, hx] at hEr; cases hEr
    exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hEr], hro⟩
  · obtain ⟨ho, hw, hvs, hnd, hal, hdis, hsf⟩ := hout.valOwn hm
    refine ⟨ho, hw, hvs.keep fun dep _ => (hk dep).1, hnd, hal, fun o U hU i hi => ?_, hsf⟩
    rcases ownedAt_set.mp hU with ⟨_, h⟩ | ⟨_, h⟩
    · cases h; exact hdisj i hi
    · exact hdis o U h i hi
  · exact (hout.valBor hm).keep (fun dep _ => hk dep) (fun dep _ => hk dep)

theorem compE_mode_ne (E : Entry) (t : Ty) : (compE E t).mode ≠ .rootb := by
  cases t <;> simp [compE, intE]

theorem compE_mode_ne_region (E : Entry) (t : Ty) : (compE E t).mode ≠ .region := by
  cases t <;> simp [compE, intE]

/-- Binding a fresh variable and ending its scope at once leaves a context
    as it was: nothing live depends on a variable it does not bind. -/
theorem exitScope_setE_fresh' {Γ : Ctx} {r : Var}
    (hw : ∀ v Ev, Γ v = some Ev → Ev.live = true → (Ev.ty ≠ .int ∨ Ev.mode = .rootb) → r ∉ roots Ev.vdeps)
    (hr : Γ r = none) (E : Entry) :
    exitScope r (setE Γ r E) = Γ := by
  funext v
  by_cases hvr : v = r
  · subst hvr; simp [exitScope, hr]
  · simp only [exitScope, upd_ne _ _ hvr, A2.kill, setE]
    cases hE : Γ v with
    | none => rfl
    | some Ev =>
      simp only [Option.map_some, Option.some.injEq]
      unfold killE
      split
      · rename_i hhit
        cases hl : Ev.live with
        | false => cases Ev; simp_all
        | true =>
          exfalso
          simp only [hits, Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq,
            List.any_eq_true] at hhit
          obtain ⟨hni, d, hd, hdr, _⟩ := hhit
          exact hw v Ev hE hl hni (by
            simp only [roots, List.mem_map]; exact ⟨d, hd, by simpa using hdr⟩)
      · rfl

theorem exitScope_setE_fresh {Γ : Ctx} (hw : CtxWF Γ) {r : Var} (hr : Γ r = none) (E : Entry) :
    exitScope r (setE Γ r E) = Γ :=
  exitScope_setE_fresh' (fun v Ev hE hl hni hmem => by
    obtain ⟨Er, hEr, _⟩ := hw.live v Ev hE hl hni r hmem
    rw [hr] at hEr; cases hEr) hr E

/-- Agora #610, **reaping an orphan keeps the invariant and the typing**
    (`Step.reap`, from any source statement `r` typed in `Γ`): the `dead`
    block `k`'s payload moves to the fresh binding `m.nv`, typed as an owned,
    live value of the block's destructor type that holds nothing (`reap_pres`,
    as a lock's payload is checked out); the destructor frame put before `r`
    is typed as a `letd`'s frame at its end is (`StmtT.scopeD` over `skip`: the
    invariant says the type holds no closure and no views, `MemCodes` that the
    destructor is one the program checked), and it leaves the context as it
    was, so `r` is typed after it as before.  (A run takes the step right
    after the marking sweep marks an orphan, `Settle`.) -/
theorem pres_reap {P : Prog} {Γ Δ : Ctx} {F : List Var} {r : Stmt} (ht : StmtT P ξ Γ F r Δ)
    (hsrc : r.src = true) {m : Mem} {k n f : Nat} {u : Ty} {p : Val} (hcd : MemCodes P m)
    (hi : Inv m Γ F r) (hk : m.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some p⟩)
    (Z : Var → List Var) (hz : HeldZ m Γ Z r) :
    ∃ Γ', StmtT P ξ Γ' F (.seq (.scopeD m.nv f .skip) r) Δ ∧
      Inv { (m.set m.nv ⟨true, some p⟩) with
              nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ' F
        (.seq (.scopeD m.nv f .skip) r) ∧
      m.nv ≤ m.nv + 1 ∧ Keep Γ Γ' r (.seq (.scopeD m.nv f .skip) r) ∧
      Frz F m { (m.set m.nv ⟨true, some p⟩) with
              nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } ∧
      ∃ Z', HeldZ { (m.set m.nv ⟨true, some p⟩) with
              nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ' Z'
        (.seq (.scopeD m.nv f .skip) r) ∧ ZKeep Γ Z Z' := by
  have hsp : r.spine = [] := src_spine hsrc
  have hanch := hi.leafAnch hsp
  have hanchS := hi.leafAnchS hsp
  -- what the invariant says of the block
  obtain ⟨htok, hvf, _, _, hdead, _⟩ := hi.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  have hstr : u.isStruct = true := by
    have := Ty.ok_of_nest htok; simp [Ty.ok] at this; exact this.1
  have hfn : (Ty.nest n (.dtor f u)).hasFn = false := by
    obtain ⟨n', f', u', he, h⟩ := hdead.dead rfl
    obtain ⟨rfl, rfl, rfl⟩ := Ty.nest_dtor_inj (show Ty.nest n (.dtor f u) = _ from he)
    simpa [Ty.hasFn] using h
  have hdrop : DropFnOK P f u := hcd.dead.nest hk
  -- the fresh variable
  have hmz : m.st m.nv = none := by
    cases h : m.st m.nv with
    | none => rfl
    | some sl => exact absurd (hi.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
  have hΓz : Γ m.nv = none := by
    have := hi.dom m.nv; rw [hmz] at this
    cases h : Γ m.nv <;> simp_all
  have hzF : m.nv ∉ F := fun h => Nat.lt_irrefl _ (hi.nvF _ h)
  -- the store with the variable counted, then the payload moved out
  have hm0 : MInv { m with nv := m.nv + 1 } Γ :=
    hi.toMInv.of_st rfl ⟨hi.heap.nodup, hi.heap.disj, hi.heap.alloc, hi.heap.blk, hi.heap.views⟩
      (Nat.le_succ _)
  obtain ⟨post, out⟩ := reap_pres (F := F) (m := { m with nv := m.nv + 1 }) hm0 hk
  generalize hE : (⟨Ty.nest n (.dtor f u), .own, true, [], [], false, false, false, false⟩ : Entry) = E at out
  have hEty : E.ty = Ty.nest n (.dtor f u) := by rw [← hE]
  have hEmo : E.mode = .own := by rw [← hE]
  have hEdb : E.dbind = false := by rw [← hE]
  have hEdt : E.dtor = false := by rw [← hE]
  have hEvd : E.vdeps = [] := by rw [← hE]; rfl
  have hm := post.inv.add hΓz (Nat.lt_succ_self _) out (fun h => by rw [hEdt] at h; cases h)
    (fun h => by rw [hEdb] at h; cases h) (fun h => by rw [hEdb] at h; cases h)
    (FreshE.of_ownSlot (by rw [hEmo]; rfl))
  have hnrb : E.mode ≠ .rootb := by rw [hEmo]; simp
  have hwf : CtxWF Γ := hi.wf
  -- the frame's typing
  have hEnd : EndOK (setE Γ m.nv E) m.nv := by
    refine ⟨fun q Eq hq hmq d hd _ => ?_, (DtorSafe.of_fresh hwf hΓz _ _).setE_off hEdt,
      (DbindSafe.of_fresh hwf hΓz).setE_off hEdb⟩
    by_cases hqz : q = m.nv
    · subst hqz; simp [setE] at hq; subst hq; exact absurd hmq hnrb
    · simp only [setE, upd_ne _ _ hqz] at hq
      have hlt := hi.rootbLt q Eq hq hmq d.root (List.mem_map_of_mem hd)
      have hqn : q < m.nv := hi.nvSt q (by
        have := hi.dom q; rw [hq] at this; exact this.symm)
      intro h; rw [h] at hlt; exact absurd hqn (Nat.lt_asymm hlt)
  have hfr := StmtT.scopeD (P := P) (ξ := ξ) (F := F) (x := m.nv) (f := f) (s := .skip)
    ⟨E, u, by simp [setE], hEmo, hEty ▸ ScopeDTy.nest n f u, by rw [hEty]; exact hfn, hdrop, hstr⟩ hzF StmtT.skip hEnd
    ⟨fun v Ev hv _ => ⟨Ev, hv, rfl, rfl, fun _ => rfl⟩, fun v Ev hv => ⟨by simp [Stmt.spine], Ev, hv⟩⟩
    hm.wf hm.names
    (fun E' hE' hv' => by
      simp [setE] at hE'; subst hE'; rw [hEty] at hv'; rw [hvf] at hv'; cases hv')
    (DSelf.of_dbind fun E' hE' => by simp [setE] at hE'; subst hE'; exact hEdb) hm.fresh hm.noSelf.noSelfDep
  rw [exitScope_setE_fresh hwf hΓz] at hfr
  refine ⟨setE Γ m.nv E, StmtT.seq hsrc hfr ht, ?_, Nat.le_succ _, ?_, fun v hv => ?_,
    Z, ?_, ZKeep.refl _ _⟩
  rotate_right
  · -- (AGORA-937 B4: the payload reaped from the block holds no names, and no handle)
    refine hz.leaf hsp (by simp [Stmt.catchFrames]) (Nat.le_succ _) (fun q Eq hq hmq => ?_)
      (fun v hv => by simp [Stmt.spine] at hv; subst hv; exact hΓz)
      (fun v hv => ?_) (fun _ _ _ _ _ _ _ hcw => ?_)
    · have hqz : q ≠ m.nv := fun h => by
        rw [h] at hq; simp [setE] at hq; rw [← hq] at hmq; exact hnrb hmq
      simpa only [setE, upd_ne _ _ hqz] using hq
    · simp only [Stmt.killVars, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hv
      rcases hv with rfl | hv
      · exact Or.inr (Nat.le_refl _)
      · exact Or.inl hv
    · exact (hcw.set (y := m.nv) (o := true) (v := some p) (fun V e => by
        cases e
        exact ⟨fun n hn => (hi.toMInv.blkCapsInp _ k _ p hk rfl).sub hn,
          fun c hc => (hi.toMInv.pay_no_href hk rfl hc).elim⟩)).of_st rfl
  · -- (AGORA-963 step 3: the payload reaped from the block holds no names)
    refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine])
      (by simp [Stmt.spine, setE]) (by simp [CatchOK])
      (covers_take (covers_reap (m := { m with nv := m.nv + 1 }) hi.cover hk) (fun T h => by
        unfold OwnedAt at h; simp [hmz] at h))
      (pinOut_fresh hi.toMInv (fun q Eq hq hmq => by
        have hqz : q ≠ m.nv := fun h => by
          rw [h] at hq; simp [setE] at hq; rw [← hq] at hmq; exact hnrb hmq
        simp only [setE, upd_ne _ _ hqz] at hq
        exact ⟨Eq, hq, hmq, rfl⟩)
        (fun v hv => by
          simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at hv
          rw [hv]; exact hΓz))
      trivial
      (dtorOut_fresh hi.toMInv (fun v Ev hv hd hos hn hvs => by
        have hvz : v ≠ m.nv := fun h => hvs (by simp [Stmt.spine, h])
        simp only [setE, upd_ne _ _ hvz] at hv
        exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
        (fun v hv => by
          simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at hv
          rw [hv]; exact hΓz))
      ⟨fun _ _ _ _ _ _ _ _ hdk => (by simp [Stmt.spine] at hdk), trivial⟩
    · show v < m.nv + 1
      simp only [Stmt.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv
      rcases hv with rfl | hv
      · exact Nat.lt_succ_self _
      · exact Nat.lt_succ_of_lt (hi.nvS v hv)
    · show v < m.nv + 1
      exact Nat.lt_succ_of_lt (hi.nvF v hv)
    · intro q Eq hq hmq _
      by_cases hqz : q = m.nv
      · subst hqz; simp only [setE, upd_same, Option.some.injEq] at hq; subst hq
        exact absurd hmq hnrb
      · simp only [setE, upd_ne _ _ hqz] at hq
        refine ((hanchS q Eq hq hmq).extend fun v hv => ?_).of_ty fun r Er hr => ?_
        · simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv
          rcases hv with rfl | hv
          · exact Or.inr hΓz
          · exact Or.inl hv
        · have hrz : r ≠ m.nv := fun e => by subst e; rw [hΓz] at hr; cases hr
          exact ⟨Er, by simp [setE, upd_ne _ _ hrz, hr], rfl⟩
  · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
      (DKeep.refl Γ _).setE (fun _ _ _ hxs => absurd (by simp [Stmt.spine]) hxs)⟩
    · have hvz : v ≠ m.nv := fun h => by subst h; rw [hΓz] at hv; cases hv
      exact ⟨by simp [Stmt.spine, hvz], Ev, by simp [setE, upd_ne _ _ hvz, hv], rfl, rfl, fun _ => rfl⟩
    · have hvz : v ≠ m.nv := fun h => by subst h; simp [Stmt.spine] at hvs
      simp only [setE, upd_ne _ _ hvz] at hv
      exact ⟨by rw [hsp]; simp, Ev, hv⟩
  · have hvz : v ≠ m.nv := fun e => hzF (e ▸ hv)
    simp only [Mem.set_st, upd_ne _ _ hvz]


/-- `pres_reap`, with `CallTy`: a reap starts no call (AGORA-1274). -/
theorem pres_reapT {P : Prog} {Γ Δ : Ctx} {F : List Var} {r : Stmt} (ht : StmtT P ξ Γ F r Δ)
    (hsrc : r.src = true) {m : Mem} {k n f : Nat} {u : Ty} {p : Val} (hcd : MemCodes P m)
    (hi : Inv m Γ F r) (hk : m.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some p⟩)
    (Z : Var → List Var) (hz : HeldZ m Γ Z r) :
    ∃ Γ', StmtT P ξ Γ' F (.seq (.scopeD m.nv f .skip) r) Δ ∧
      Inv { (m.set m.nv ⟨true, some p⟩) with
              nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ' F
        (.seq (.scopeD m.nv f .skip) r) ∧
      m.nv ≤ m.nv + 1 ∧ Keep Γ Γ' r (.seq (.scopeD m.nv f .skip) r) ∧
      Frz F m { (m.set m.nv ⟨true, some p⟩) with
              nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } ∧
      ∃ Z', HeldZ { (m.set m.nv ⟨true, some p⟩) with
              nv := m.nv + 1, blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ' Z'
        (.seq (.scopeD m.nv f .skip) r) ∧ ZKeep Γ Z Z' ∧
      CallTy P Γ' r (.seq (.scopeD m.nv f .skip) r) := by
  obtain ⟨Γ', h1, h2, h3, h4, h5, Z', h6, h7⟩ := pres_reap ht hsrc hcd hi hk Z hz
  exact ⟨Γ', h1, h2, h3, h4, h5, Z', h6, h7, by cases r <;> trivial⟩

/-- `unpair`: the struct moves apart into its fields. -/
theorem pres_unpair {P : Prog} {Γ Δ : Ctx} {F : List Var} {y x z : Var} {s : Stmt} {E : Entry} {a b : Ty}
    (hsrc : s.src = true) (hy : Γ y = some E) (hl : E.live = true) (hm : canDo E.mode .replace)
    (hty : E.ty = .prod a b ∨ ∃ f, E.ty = .dtor f (.prod a b)) (hyF : y ∉ F) (hx : Γ x = none) (hz : Γ z = none) (hxz : x ≠ z)
    (hxF : x ∉ F) (hzF : z ∉ F)
    (hs : StmtT P ((ξ.under x).under z) (setE (setE (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) x
      ((Rhs.var y).bindE x (compE E a))) z ((Rhs.var y).bindE z (compE E b))) F s Δ) (hny : NoPin Γ y) (hdy : DtorSafe Γ .replace false y) (hpz : EndOK Δ z)
    (hpx : EndOK (exitScope z Δ) x) (hof : OwnFree y E)
    {m m' : Mem} {s' : Stmt} (hi : Inv m Γ F (.unpair y x z s)) (hst : Step P m (.unpair y x z s) (.ok m' s'))
    (hnr : ¬ IsReap m (.unpair y x z s) m' s') (Z : Var → List Var) (hzz : HeldZ m Γ Z (.unpair y x z s)) :
    ∃ Γ', StmtT P ξ Γ' F s' (exitScope x (exitScope z Δ)) ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.unpair y x z s) s' ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z' := by
  cases hst with
  | reap hrs hrk _ => exact absurd ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ hnr
  | unpair hvy hmx hmz hxz' =>
    rename_i v w
    have hanch := hi.leafAnch rfl
    have hanchS := hi.leafAnchS rfl
    have hos : E.mode.ownSlot = true := by rcases hm with h | ⟨b, h, _⟩ <;> rw [h] <;> rfl
    obtain ⟨post, out⟩ := rhs_move' hi.toMInv hanch hy hl hos hyF hny (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hyF) _ _) hvy hdy hof
    have hxy : x ≠ y := fun h => by rw [h, hy] at hx; cases hx
    have hzy : z ≠ y := fun h => by rw [h, hy] at hz; cases hz
    have hx1 : setE (kill .replace false y Γ) y { E with live := false, dtor := false } x = none := by
      simp [setE, upd_ne _ _ hxy, kill, hx]
    have hz1 : setE (kill .replace false y Γ) y { E with live := false, dtor := false } z = none := by
      simp [setE, upd_ne _ _ hzy, kill, hz]
    have hτ : E.ty ≠ .int := by rcases hty with h | ⟨f, h⟩ <;> rw [h] <;> simp
    obtain ⟨_, hwT, _, hnd, _, _, _⟩ := out.valOwn rfl
    have hwT' : WFv (.prod a b) (.pair v w) := by
      rcases hty with h | ⟨f, h⟩
      · rw [h] at hwT; exact hwT
      · rw [h] at hwT; exact (WFv.dtor_iff.mp hwT).2
    have hvin : ∀ s u, ViewIn (.prod a b) (.pair v w) s u → ViewIn E.ty (.pair v w) s u := fun s u hh => by
      rcases hty with h | ⟨f, h⟩ <;> rw [h]
      · exact hh
      · exact ViewIn.dtor hh
    have hain : ∀ u k p, ArcIn (.prod a b) (.pair v w) u k p → ArcIn E.ty (.pair v w) u k p := fun u k p hh => by
      rcases hty with h | ⟨f, h⟩ <;> rw [h]
      · exact hh
      · exact ArcIn.dtor hh
    cases hwT' with
    | pair hwa hwb =>
    have hok : a.ok = true ∧ b.ok = true := by
      have h0 := hi.tyok hy
      rcases hty with h | ⟨f, h⟩ <;> rw [h] at h0
      · exact Ty.ok_prod h0
      · simp only [Ty.ok, Ty.isStruct, Bool.and_eq_true] at h0; exact h0.2.1.1
    have hfl : a.viewsFlat = true ∧ b.viewsFlat = true := by
      have h0 := hi.tyok hy
      rcases hty with h | ⟨f, h⟩ <;> rw [h] at h0
      · exact Ty.ok_prod_flat h0
      · simp only [Ty.ok, Ty.isStruct, Bool.and_eq_true] at h0
        exact ⟨Ty.ok_flat h0.2.1.1.1 h0.2.1.2, Ty.ok_flat h0.2.1.1.2 h0.2.2⟩
    have outx := out_part out hτ hwa (Sub.fst (Sub.refl _)) (fun s u h => hvin s u (ViewIn.fst h))
      (by simp only [ids_pair]; exact List.sublist_append_left _ _) hok.1 (fun u k p h => hain u k p (ArcIn.fst h)) hfl.1 post.inv.heap
    have outz := out_part out hτ hwb (Sub.snd (Sub.refl _)) (fun s u h => hvin s u (ViewIn.snd h))
      (by simp only [ids_pair]; exact List.sublist_append_right _ _) hok.2 (fun u k p h => hain u k p (ArcIn.snd h)) hfl.2 post.inv.heap
    have hvars : ∀ u ∈ (Stmt.unpair y x z s).vars, u < m.nv := hi.nvS
    have hxn : x < (m.set y ⟨true, none⟩).nv := by simpa using hvars x (by simp [Stmt.vars])
    have hzn : z < ((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).nv := by
      simpa using hvars z (by simp [Stmt.vars])
    have hi2 := post.inv.add hx1 hxn outx
    have hmz1 : (m.set y ⟨true, none⟩).st z = none := by simp [upd_ne _ _ hzy, hmz]
    have hdisj : ∀ i ∈ w.ids, i ∉ v.ids := by
      simp only [ids_pair, List.nodup_append] at hnd
      exact fun i hi hi' => hnd.2.2 i hi' i hi rfl
    have hmx1 : (m.set y ⟨true, none⟩).st x = none := by simp [upd_ne _ _ hxy, hmx]
    have outz' := outz.add (E1 := compE E a) (o1 := v.owns) post.inv hx1 hmx1 hdisj outx.fresh
    have hz2 : setE (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) x (compE E a) z = none := by
      simp [setE, upd_ne _ _ (Ne.symm hxz), upd_ne _ _ hzy, kill, hz]
    have hi3' := hi2.add hz2 hzn outz'
    -- S2b: each field holds what was rooted at `y` as rooted at itself
    have hy3 : (((m.set y ⟨true, none⟩).set x ⟨v.owns, some v⟩).set z ⟨w.owns, some w⟩).st y =
        some ⟨true, Option.none⟩ := by
      simp [Mem.set, upd_ne _ _ (Ne.symm hxy), upd_ne _ _ (Ne.symm hzy)]
    have hyo : ∀ Ax Bz, ∃ Ey, setE (setE (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) x Ax)
        z Bz y = some Ey ∧ Ey.mode.ownSlot = true := fun _ _ =>
      ⟨{ E with live := false, dtor := false }, by simp [setE, upd_ne _ _ (Ne.symm hxy), upd_ne _ _ (Ne.symm hzy)], hos⟩
    have hyE : ∀ c, ∀ d ∈ (compE E c).held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y := fun _ d hd hnm =>
      hi.toMInv.noSelf.dir hy hl (Or.inl hτ) (List.mem_append_right _ (compE_held_sub hd)) hnm
    have hi4 := hi3'.bindEvar (x := z) (y := y) (E := compE E b) (by simp [setE]) hy3 (hyo _ _)
      (fun _ _ => hyE b)
    rw [setE_setE_same, setE_comm hxz] at hi4
    have hi3 := hi4.bindEvar (x := x) (y := y) (E := compE E a) (by simp [setE]) hy3
      ⟨{ E with live := false, dtor := false }, by simp [setE, upd_ne _ _ (Ne.symm hxy), upd_ne _ _ (Ne.symm hzy)], hos⟩
      (fun _ _ => hyE a)
    rw [setE_setE_same, ← setE_comm hxz] at hi3
    have hrel := post.rel
    have hanch1 := hrel.anchS hanchS
    refine ⟨_, StmtT.scope ⟨(Rhs.var y).bindE x (compE E a), by simp [setE, upd_ne _ _ hxz],
        by simpa using compE_mode_ne E a⟩ hxF
      (StmtT.scope ⟨(Rhs.var y).bindE z (compE E b), by simp [setE], by simpa using compE_mode_ne E b⟩ hzF hs hpz) hpx, ?_, by simp, ?_, ?_,
      Z, ?_, ZKeep.refl _ _⟩
    rotate_right
    · -- (AGORA-937 B4: the pair's halves were the pair's, a binding of the frame)
      have hsp : s.spine = [] := src_spine hsrc
      refine hzz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp)
        (fun p Ep hp hmp => ?_) (fun v hv => ?_) (fun v hv => ?_) (fun _ _ _ _ _ _ hD hcw => ?_)
      · have hpz : p ≠ z := fun h => by
          rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact compE_mode_ne E b (by simpa using hmp)
        have hpx : p ≠ x := fun h => by
          rw [h] at hp; simp [setE, upd_ne _ _ hxz] at hp; rw [← hp] at hmp; exact compE_mode_ne E a (by simpa using hmp)
        simp only [setE, upd_ne _ _ hpz, upd_ne _ _ hpx] at hp
        exact hrel.rootb_back hp hmp
      · simp [Stmt.spine, hsp] at hv; rcases hv with rfl | rfl
        · exact hx
        · exact hz
      · simp only [Stmt.killVars, List.mem_cons] at hv ⊢
        rcases hv with h | h | h <;> simp [h]
      · exact hcw.unpair (hD y (by simp [Stmt.killVars])) hvy hxy hzy hxz
    · have hyx : y ≠ x := fun h => by rw [h, hx] at hy; cases hy
      have hyz : y ≠ z := fun h => by rw [h, hz] at hy; cases hy
      -- (AGORA-963 step 3: the pair's halves were the pair's)
      refine Inv.mk₀ hi3 (fun u hu => ?_) (fun u hu => ?_) (fun p Ep hp hmp _ => ?_) ?_ ?_
        (show CatchOK _ s from catchOK_src hsrc) ?_
        (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
          have hpz : p ≠ z := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact compE_mode_ne E b (by simpa using hmp)
          have hpx : p ≠ x := fun h => by
            rw [h] at hp; simp [setE, upd_ne _ _ hxz] at hp; rw [← hp] at hmp; exact compE_mode_ne E a (by simpa using hmp)
          have hpy : p ≠ y := fun h => by
            rw [h] at hp; simp [setE, upd_ne _ _ hyx, upd_ne _ _ hyz] at hp; rw [← hp] at hmp
            rcases canDo_replace_cases hm with h' | h' <;> rw [h'] at hmp <;> cases hmp
          simp only [setE, upd_ne _ _ hpz, upd_ne _ _ hpx, upd_ne _ _ hpy, kill] at hp
          obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
          exact ⟨E0, h0, by rw [← killE_mode .replace false y E0]; exact hmp, (killE_vdeps ..).symm⟩)
          (fun v hv => by
            simp only [Stmt.spine, src_spine hsrc, List.mem_cons, List.not_mem_nil, or_false] at hv
            rcases hv with rfl | rfl
            · exact hx
            · exact hz))
        (show PinOK _ s from PinOK.of_spine_nil (src_spine hsrc))
        (dtorOut_fresh hi.toMInv (fun v Ev hv hd hos hn hvs => by
          have hvz : v ≠ z := fun h => hvs (by simp [Stmt.spine, h])
          have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
          simp only [setE, upd_ne _ _ hvz, upd_ne _ _ hvx] at hv
          by_cases hvy : v = y
          · subst hvy; simp only [upd_same, Option.some.injEq] at hv; subst hv
            exact ⟨E, hy, hd, hos, hn, List.Subset.refl _⟩
          · simp only [upd_ne _ _ hvy, kill] at hv
            obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
            rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hn
            exact ⟨E0, h0, hd, hos, hn, by rw [killE_vdeps]; exact List.Subset.refl _⟩)
          (fun v hv => by
            simp only [Stmt.spine, src_spine hsrc, List.mem_cons, List.not_mem_nil, or_false] at hv
            rcases hv with rfl | rfl
            · exact hx
            · exact hz))
        ⟨DtorIn.of_off (fun E0 h0 => by
            simp [setE, upd_ne _ _ hxz] at h0; subst h0; simp),
          DtorIn.of_off (fun E0 h0 => by simp [setE] at h0; subst h0; simp),
          DtorPinOK.of_spine_nil (src_spine hsrc)⟩
      · simp only [Stmt.vars, List.mem_cons] at hu
        simp only [Mem.set_nv]
        rcases hu with rfl | rfl | hu
        · exact hvars _ (by simp [Stmt.vars])
        · exact hvars _ (by simp [Stmt.vars])
        · exact hvars u (by simp [Stmt.vars, hu])
      · simp only [Mem.set_nv]; exact hi.nvF u hu
      · by_cases hpz : p = z
        · subst hpz; simp [setE] at hp; subst hp; exact absurd (by simpa using hmp) (compE_mode_ne E b)
        by_cases hpx : p = x
        · subst hpx; simp [setE, upd_ne _ _ hxz] at hp; subst hp; exact absurd (by simpa using hmp) (compE_mode_ne E a)
        simp only [setE, upd_ne _ _ hpz, upd_ne _ _ hpx] at hp
        exact ((((hanch1 p Ep hp hmp).anti fun v hv => by
          simp only [Stmt.killVars, List.mem_cons] at hv ⊢; rcases hv with h | h | h <;> simp [h]).setE_none hx1 _).setE_none
          (by simp [setE, upd_ne _ _ (Ne.symm hxz), upd_ne _ _ hzy, kill, hz]) _)
      · simp [Stmt.spine, src_spine hsrc, hxz]
      · intro u hu
        simp only [Stmt.spine, src_spine hsrc, List.mem_cons, List.not_mem_nil, or_false] at hu
        rcases hu with hu | hu <;> rw [hu]
        · exact ⟨(Rhs.var y).bindE x (compE E a), by simp [setE, upd_ne _ _ hxz]⟩
        · exact ⟨(Rhs.var y).bindE z (compE E b), by simp [setE]⟩
      · intro i hia
        simp only [Mem.set_alloc] at hia
        rcases hi.cover i hia with ⟨o, U, hU, hiU⟩ | hp
        rotate_left
        · exact Or.inr hp
        by_cases hoy : o = y
        · subst hoy
          unfold OwnedAt at hU; rw [hvy] at hU; cases hU
          simp only [ids_pair, List.mem_append] at hiU
          rcases hiU with hiv | hiw
          · have hv : v.owns = true := by
              cases h : v.owns
              · rw [ids_nonNode h] at hiv; cases hiv
              · rfl
            exact Or.inl ⟨x, v, by unfold OwnedAt; simp [upd_ne _ _ hxz, hv], hiv⟩
          · have hw : w.owns = true := by
              cases h : w.owns
              · rw [ids_nonNode h] at hiw; cases hiw
              · rfl
            exact Or.inl ⟨z, w, by unfold OwnedAt; simp [hw], hiw⟩
        · have hox : o ≠ x := fun h => by subst h; unfold OwnedAt at hU; rw [hmx] at hU; cases hU
          have hoz : o ≠ z := fun h => by subst h; unfold OwnedAt at hU; rw [hmz] at hU; cases hU
          exact Or.inl ⟨o, U, by unfold OwnedAt at hU ⊢; simp [upd_ne _ _ hox, upd_ne _ _ hoz, upd_ne _ _ hoy, hU],
            hiU⟩
    · refine ⟨fun u Eu hu _ => ?_, fun u Eu hu hus => ?_,
        ((hrel.dkeep.setE (fun h => by simp at h)).setE (fun h => by simp at h)).mono
          (fun _ _ h => by cases h)⟩
      · have hux : u ≠ x := fun h => by rw [h, hx] at hu; cases hu
        have huz : u ≠ z := fun h => by rw [h, hz] at hu; cases hu
        refine ⟨by simp [Stmt.spine, src_spine hsrc, hux, huz], ?_⟩
        have hk := hrel.keep (s := .skip) (s' := .skip) rfl rfl
        obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 u Eu hu (by simp [Stmt.spine])
        exact ⟨E', by simp [setE, upd_ne _ _ hux, upd_ne _ _ huz]; exact h', hm', ht', hrb'⟩
      · have hux : u ≠ x := fun h => hus (by simp [Stmt.spine, h])
        have huz : u ≠ z := fun h => hus (by simp [Stmt.spine, h])
        simp only [setE, upd_ne _ _ hux, upd_ne _ _ huz] at hu
        obtain ⟨E0, h0, _⟩ := hrel.mode u Eu hu
        exact ⟨by simp [Stmt.spine], E0, h0⟩
    · intro u hu
      have huy : u ≠ y := fun h => hyF (h ▸ hu)
      have hux : u ≠ x := fun h => hxF (h ▸ hu)
      have huz : u ≠ z := fun h => hzF (h ▸ hu)
      simp [upd_ne _ _ huy, upd_ne _ _ hux, upd_ne _ _ huz]

/-- A2-drop.2: a destructor's binding made live again for its call. It keeps
    what it views in memory if it is `letd`'s (its type holds views), but
    not itself (a value holds no view into its own tree) except through a
    share it holds (A3.1: a view of a payload, valid while the binding
    holds its value, `RootMem`); one of a type that holds no views views
    nothing. Its destructor is the one about to run: it runs no other, and
    is no longer `letd`'s. -/
def Entry.revive (x : Var) (E : Entry) : Entry :=
  { E with
    live := true
    dtor := false
    dbind := false
    held := if E.dbind = true then (memDeps E.held).filter (fun d => d.root != x || d.kind == .share) else [] }

/-- An entry of a type that holds no views is unarmed: an armed one's type
    holds views (`CtxWF.view`). -/
theorem CtxWF.dbind_of_noView {Γ : Ctx} (hw : CtxWF Γ) {x : Var} {E : Entry} (hx : Γ x = some E)
    (hv : E.ty.holdsView = false) : E.dbind = false := by
  cases h : E.dbind
  · rfl
  · have := hw.view x E hx h; rw [hv] at this; cases this

/-- **Revived, an entry of a type that holds no views holds nothing**, whatever
    its `letd` recorded (`HeldUp`): it is unarmed, and `Entry.revive` keeps
    held dependencies only for an armed entry.  So a call handed it passes no
    views — `CallT`'s `ThruFn` premise, for the drop a frame's end makes. -/
theorem callR_revive_noView {Γ : Ctx} (hw : CtxWF Γ) {x : Var} {E : Entry} (hx : Γ x = some E)
    (hv : E.ty.holdsView = false) : callR (setE Γ x (E.revive x)) [x] = [] := by
  simp [callR, argE, setE, Entry.revive, hw.dbind_of_noView hx hv, memDeps, roots]

theorem revive_dep {x : Var} {E : Entry} (hos : E.mode.ownSlot = true) {d : Dep}
    (hd : d ∈ (E.revive x).vdeps) :
    E.dbind = true ∧ d ∈ E.held ∧ d.kind.isName = false ∧ (d.root ≠ x ∨ d.kind = .share) := by
  simp only [Entry.revive, Entry.vdeps, hos, ↓reduceIte, List.nil_append] at hd
  split at hd
  · rename_i hdb
    simp only [memDeps, List.mem_filter] at hd
    refine ⟨hdb, hd.1.1, by simpa using hd.1.2, ?_⟩
    have := hd.2
    simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq] at this
    exact this
  · cases hd

/-- Agora #633: ... and none of itself, where `letd`'s binding viewed none
    (`DSelf`; `revive` keeps a view through a share the binding holds). -/
theorem revive_self {Γ : Ctx} {x : Var} {Ex : Entry} (hx : Γ x = some Ex) (hos : Ex.mode.ownSlot = true)
    (hn : Ex.ty ≠ .int) (h : DSelf Γ x) : x ∉ roots (Ex.revive x).vdeps := by
  intro hr
  obtain ⟨d, hd, hdx⟩ := List.mem_map.mp hr
  obtain ⟨hdb, hdh, hnm, _⟩ := revive_dep hos hd
  exact h Ex hx hdb hos (Or.inl hn) d (by simp [Entry.vdeps, hos, hdh]) hnm hdx

/-- AGORA-1077: ... so, not lent out and no held anchor, it reaches itself
    through nothing it keeps. -/
theorem revive_ne {Γ : Ctx} (hw : CtxWF Γ) {x : Var} {Ex : Entry}
    (hx : Γ x = some Ex) (hos : Ex.mode.ownSlot = true) (hself : DSelf Γ x) :
    ∀ d ∈ (Ex.revive x).vdeps, d.root ≠ x := fun d hd he => by
  obtain ⟨hdb, _, _, _⟩ := revive_dep hos hd
  have hn : Ex.ty ≠ .int := fun h => by have := hw.view x Ex hx hdb; rw [h] at this; cases this
  have := List.mem_map_of_mem (f := Dep.root) hd
  rw [he] at this
  exact revive_self hx hos hn hself this

/-- AGORA-1077: at the end of `x`'s scope, no live borrowed parameter
    reaches `x`: the last step of such a reach is out of one outside the
    spine, whose roots are outside it too (`Inv.pinOut`). -/
theorem Inv.scope_noReach {m : Mem} {Γ : Ctx} {F : List Var} {x : Var} {k : Stmt}
    (hi : Inv m Γ F (.scope x k)) (hk : k.spine = []) {Ex : Entry} (hx : Γ x = some Ex)
    (hxm : Ex.mode ≠ .rootb) {p : Var} :
    ∀ Ep, Γ p = some Ep → Ep.mode = .rootb → Ep.live = true → ¬ Reaches Γ p x := fun Ep hp hm hl hr => by
  obtain ⟨q, Eq, hq, hqm, _, d, hd, _, hdx⟩ := hr.last Ep hp hm hl
  have hqx : q ≠ x := fun h => by subst h; rw [hx] at hq; cases hq; exact hxm hqm
  exact hi.pinOut q Eq hq hqm (by simp [Stmt.spine, hk, hqx]) d.root (List.mem_map_of_mem hd)
    (by simp [Stmt.spine, hdx])

/-- A value holds no view into its own tree: what it views through its own
    binding, it views through nothing (A3.1: but a share it holds, as
    `viewAt_not_self` has it). -/
theorem ViewsOK.dropSelf {m : Mem} {x : Var} {T : Val} (hT : m.st x = some ⟨true, some T⟩)
    (hsf : SelfFree T) {τ : Ty} {H : List Dep} (h : ViewsOK m τ T H)
    (hno : ∀ d ∈ H, d.root = x → d.kind ≠ .own) :
    ViewsOK m τ T (H.filter (fun d => d.root != x || d.kind == .share)) := by
  intro s v hin
  obtain ⟨d, o, l, rfl, hvo⟩ := h s v hin
  rcases hvo.symm with hsv | ⟨dep, hd, ha⟩
  · exact ⟨d, o, l, rfl, .inr (by sview_keep hsv)⟩
  refine ⟨d, o, l, rfl, .inl ⟨dep, List.mem_filter.mpr ⟨hd, ?_⟩, ha⟩⟩
  by_cases hrx : dep.root = x
  · by_cases hks : dep.kind = .share
    · simp [hks]
    · exfalso
      have hko := hno dep hd hrx
      obtain ⟨r, k⟩ := dep
      simp only at hrx hks hko; subst hrx
      exact viewAt_not_self hT hsf hin (fun h => (Kind.viaPay_cases h).elim hks hko) ha
  · simp [hrx]

/-- The value of a destructor's binding, revived: its views are valid
    (`MInv.armed`), or it has none. -/
theorem revive_views {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {Ex : Entry} (hx : Γ x = some Ex)
    (hos : Ex.mode.ownSlot = true) (hdbv : Ex.ty.holdsView = true → Ex.dbind = true) {v : Val}
    (hsl : m.st x = some ⟨true, some v⟩) (hds : DSelf Γ x) : ViewsOK m Ex.ty v (Ex.revive x).held := by
  by_cases hdb : Ex.dbind = true
  · obtain ⟨_, hvs⟩ := hi.armed x Ex _ hx hsl hdb hos v rfl
    simp only [Entry.revive, hdb, ↓reduceIte]
    have hnint : Ex.ty ≠ .int := fun h => by have := hi.wf.view x Ex hx hdb; rw [h] at this; cases this
    -- AGORA-1180: a destructor binding holds no view of its own tree (`DSelf`)
    refine hvs.memDeps.dropSelf hsl (hi.selfOwn x Ex v hx hsl (Or.inr hdb)) fun d hd hdx hko => ?_
    have hd' : d ∈ Ex.held := (List.mem_filter.mp hd).1
    exact hds Ex hx hdb hos (Or.inl hnint) d (by unfold Entry.vdeps; exact List.mem_append_right _ hd')
      (by rw [hko]; rfl) hdx
  · have hhv : Ex.ty.holdsView = false := by
      cases h : Ex.ty.holdsView with
      | false => rfl
      | true => exact absurd (hdbv h) hdb
    exact ViewsOK.none hhv v _

/-- A2-drop: an owner whose slot still holds its value may be made live
    again for its destructor (`Entry.revive`): its tree is well-formed
    whether the binding died or not (`SlotOK`), and the views it keeps are
    valid (`MInv.armed`). Its type holds no closure, so it holds no name. -/
theorem MInv.revive {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {Ex : Entry} (hx : Γ x = some Ex)
    (hmo : Ex.mode = .own) (hfn : Ex.ty.hasFn = false) (hdbv : Ex.ty.holdsView = true → Ex.dbind = true)
    {v : Val} (hsl : m.st x = some ⟨true, some v⟩)
    (hS : ∀ d ∈ (Ex.revive x).vdeps, d.kind.isName = false → (d.kind = .own → d.root ≠ x) → NoReachX Γ x d)
    (hds : DSelf Γ x) :
    MInv m (setE Γ x (Ex.revive x)) := by
  obtain ⟨sl0, hsl0, hok0, hslot0⟩ := hi.slot x Ex hx
  rw [hsl] at hsl0; cases hsl0
  obtain ⟨_, hown0, _⟩ := hslot0
  have hos : Ex.mode.ownSlot = true := by rw [hmo]; rfl
  obtain ⟨howning, hwf, _⟩ := hown0 rfl
  have hwfv : WFv Ex.ty v := hwf v rfl
  have hvs := revive_views hi hx hos hdbv hsl hds
  -- what the revived binding depends on: bound roots (`x` itself, through a share)
  have hroots : ∀ d ∈ (Ex.revive x).vdeps, ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := by
    intro d hd
    obtain ⟨hdb, hdh, hnm, _⟩ := revive_dep hos hd
    have hnint : Ex.ty ≠ .int := fun h => by have := hi.wf.view x Ex hx hdb; rw [h] at this; cases this
    exact hi.wf.dtor x Ex hx hdb hos (Or.inl hnint) d
      (by unfold Entry.vdeps; exact List.mem_append_right _ hdh) hnm
  have hgen : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, setE Γ x (Ex.revive x) r = some Er ∧ Er.mode.isRoot = true := by
    intro r ⟨Er, hEr, hro⟩
    by_cases hrx : r = x
    · subst hrx; rw [hx] at hEr; cases hEr
      exact ⟨Ex.revive r, by simp [setE], by simp [Entry.revive, hmo, Mode.isRoot]⟩
    · exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hEr], hro⟩
  have hroot' : ∀ d ∈ (Ex.revive x).vdeps,
      ∃ Er, setE Γ x (Ex.revive x) d.root = some Er ∧ Er.mode.isRoot = true :=
    fun d hd => hgen d.root (hroots d hd)
  -- AGORA-901: what the revived owner names it named, armed or live; the rest is as it was
  have hpf : ∀ y Ey o w, setE Γ x (Ex.revive x) y = some Ey → Alive Ey → m.st y = some ⟨o, some w⟩ →
      ∀ i, PkgNames m (setE Γ x (Ex.revive x)) Ey w i → PkgFreeId m i := by
    have hcl : CleanLe (setE Γ x (Ex.revive x)) Γ := CleanLe.of_entries fun w E' hw => by
      by_cases hwx : w = x
      · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
        exact ⟨Ex, hx, rfl, fun hrb => by have := hos; rw [hrb] at this; cases this⟩
      · rw [setE, upd_ne _ _ hwx] at hw; exact ⟨E', hw, rfl, fun _ => ⟨rfl, rfl⟩⟩
    intro y Ey o w hy hl hs i hn
    by_cases hyx : y = x
    · subst hyx
      simp only [setE, upd_same, Option.some.injEq] at hy; subst hy
      rw [hsl] at hs; cases hs
      obtain ⟨hc, o', l, hv⟩ := PkgNames.own (E := Ex.revive y) (by simp [Entry.revive, hos]) hn
      cases hdb : Ex.dbind
      · have hhv : Ex.ty.holdsView = false := by
          cases h : Ex.ty.holdsView with
          | false => rfl
          | true => rw [hdbv h] at hdb; cases hdb
        exact absurd hv (hwfv.noView hhv)
      · -- what it held, but for views of its own, which are through an owner, clean
        have hc0 : CleanDeps Γ Ex.held := fun d hd => by
          by_cases hk : d.root ≠ y ∨ d.kind = .share
          · have hdr : d ∈ (Ex.revive y).held := by
              simp only [Entry.revive, hdb, ↓reduceIte]
              refine List.mem_filter.mpr ⟨hd, ?_⟩
              rcases hk with h | h <;> simp [h]
            exact (hc.mono hcl) d (List.mem_filter.mpr ⟨hdr, (List.mem_filter.mp hd).2⟩)
          · simp only [not_or, ne_eq, Decidable.not_not] at hk
            refine ⟨.of_kind hk.2, ?_⟩
            rw [hk.1]; exact .own hx hos
        exact hi.pkgFree y Ex true v hx (Or.inr ⟨hdb, hos⟩) hsl i (Or.inr (Or.inr (Or.inr ⟨hos, hc0, o', l, hv⟩)))
    · rw [setE, upd_ne _ _ hyx] at hy
      exact hi.pkgFree y Ey o w hy hl hs i (hn.mono hcl)
  refine
    { dom := fun w => ?_
      slot := fun w E hw => ?_
      heap := hi.heap
      fresh := hi.fresh.setE (FreshE.of_ownSlot (by simp [Entry.revive, hmo, Mode.ownSlot])) (fun Ek h hm => by
        rw [hx] at h; cases h; simpa [Entry.revive] using hm)
      shares := fun w E sl T hw hsw hown hT => by
        by_cases hwx : w = x
        · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
          exact hi.shares w Ex sl T hx hsw hown hT
        · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.shares w E sl T hw hsw hown hT
      blocks := hi.blocks
      nvSt := hi.nvSt
      noInout := fun w E b hw => ?_
      noRegion := fun w E hw => by
        by_cases hwx : w = x
        · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; simp [Entry.revive, hmo]
        · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noRegion w E hw
      noDyn := fun w E hw => by
        by_cases hwx : w = x
        · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; simp [Entry.revive, hmo]
        · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noDyn w E hw
      wf := ⟨fun w E hw hl hni r hr => ?_, fun w E hw hd hos' hni dep hdd hnm => ?_, fun w E hw ha => ?_,
        fun w E hw hd => ?_⟩
      noSelf := noSelf_upd hi.noSelf (fun hm => by simp [Entry.revive, hmo] at hm)
        (fun _ _ d hd hnm => hS d hd hnm)
      rootbLive := fun p E hp hm => ?_
      rootbLt := fun p E hp hm => ?_
      names := ?_
      held := fun w E sl T hw hl hsw hT => ?_
      pkgs := hi.pkgs
      noPkg := fun w E sl T hw hsw hT hfn => by
        by_cases hwx : w = x
        · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
          exact hi.noPkg w Ex sl T hx hsw hT hfn
        · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noPkg w E sl T hw hsw hT hfn
      pkgFree := hpf
      selfOwn := fun w E T hw hT ho => by
        by_cases hwx : w = x
        · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
          by_cases hdb : Ex.dbind = true
          · exact hi.selfOwn w Ex T hx hT (Or.inr hdb)
          · rw [hsl] at hT; cases hT
            have hhv : Ex.ty.holdsView = false := by
              cases h : Ex.ty.holdsView with
              | false => rfl
              | true => exact absurd (hdbv h) hdb
            exact fun d o l hs => absurd hs (hwfv.noView hhv)
        · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.selfOwn w E T hw hT ho
      armed := fun w E sl hw hsw => ?_ }
  · by_cases hwx : w = x
    · subst hwx; simp [setE, hsl]
    · simp only [setE, upd_ne _ _ hwx]; exact hi.dom w
  · by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      refine ⟨⟨true, some v⟩, hsl, hok0, ?_, fun _ => ⟨howning, fun T hT => ?_, fun _ => ⟨v, rfl, hvs⟩⟩,
        fun h => by simp [Entry.revive, hos] at h⟩
      · simp [Entry.revive, hmo, Mode.ownSlot]
      · cases hT; exact hwfv
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.slot w E hw
  · by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; simp [Entry.revive, hmo]
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noInout w E b hw
  · -- live
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      exact hroot' d hd
    · simp only [setE, upd_ne _ _ hwx] at hw
      exact hgen r (hi.wf w E hw hl hni r hr)
  · -- dtor
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      simp [Entry.revive] at hd
    · simp only [setE, upd_ne _ _ hwx] at hw
      exact hgen dep.root (hi.wf.dtor w E hw hd hos' hni dep hdd hnm)
  · -- arm
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      simp [Entry.revive] at ha
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.wf.arm w E hw ha
  · -- view
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      simp [Entry.revive] at hd
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.wf.view w E hw hd
  · by_cases hpx : p = x
    · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp; simp [Entry.revive, hmo] at hm
    · simp only [setE, upd_ne _ _ hpx] at hp; exact hi.rootbLive p E hp hm
  · by_cases hpx : p = x
    · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp; simp [Entry.revive, hmo] at hm
    · simp only [setE, upd_ne _ _ hpx] at hp; exact hi.rootbLt p E hp hm
  · intro w E hw hl hni d hd b t hk
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      have := (revive_dep hos hd).2.2.1
      rw [hk] at this; cases this
    · simp only [setE, upd_ne _ _ hwx] at hw
      obtain ⟨Er, hEr, hlr, hhr, htr, hor, hbr, htv⟩ := hi.names w E hw hl hni d hd b t hk
      by_cases hrx : d.root = x
      · rw [hrx] at hEr; rw [hx] at hEr; cases hEr
        -- what is captured by name holds no views, so its entry is unarmed
        -- (`CtxWF.dbind_of_noView`) and `Entry.revive` clears its held list
        have hdb : Ex.dbind = false := hi.wf.dbind_of_noView hx (by rw [htr, htv])
        refine ⟨Ex.revive x, by rw [hrx]; simp [setE], rfl, by simp [Entry.revive, hdb], htr,
          by simp [Entry.revive, hos], hbr, htv⟩
      · exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hEr], hlr, hhr, htr, hor, hbr, htv⟩
  · by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      rw [hsl] at hsw; cases hsw; cases hT
      intro c hc; rw [WFv.names_nil_fn hwfv hfn] at hc; cases hc
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.held w E sl T hw hl hsw hT
  · by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw
      intro hd; simp [Entry.revive] at hd
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.armed w E sl hw hsw

/-- Agora #782: a live owner whose type holds views, armed in place: what
    it views is valid (its slot says so), of bound roots (it is live). -/
theorem MInv.rearm {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {E : Entry} (hx : Γ x = some E)
    (hl : E.live = true) (hos : E.mode.ownSlot = true) (hv : E.ty.holdsView = true) (hof : OwnFree x E) :
    MInv m (setE Γ x { E with dtor := true, dbind := true }) := by
  have hnint : E.ty ≠ .int := fun h => by rw [h] at hv; cases hv
  have hgen : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, setE Γ x { E with dtor := true, dbind := true } r = some Er ∧ Er.mode.isRoot = true := by
    intro r ⟨Er, hEr, hro⟩
    by_cases hrx : r = x
    · subst hrx; rw [hx] at hEr; cases hEr
      exact ⟨{ E with dtor := true, dbind := true }, by simp [setE], hro⟩
    · exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hEr], hro⟩
  have hnames : ∀ w Ew, Γ w = some Ew → Ew.live = true → (Ew.ty ≠ .int ∨ Ew.mode = .rootb) →
      NameOK (setE Γ x { E with dtor := true, dbind := true }) Ew := by
    intro w Ew hw hlw hnw
    refine NameOK.transport (hi.names w Ew hw hlw hnw) (fun r Er _ hEr hlr hhr _ => ?_) (List.Subset.refl _)
    by_cases hrx : r = x
    · subst hrx; rw [hx] at hEr; cases hEr
      exact ⟨{ E with dtor := true, dbind := true }, by simp [setE], hlr, hhr, rfl, rfl⟩
    · exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hEr], hlr, hhr, rfl, rfl⟩
  have hcase : ∀ w Ew, setE Γ x { E with dtor := true, dbind := true } w = some Ew →
      (w = x ∧ Ew = { E with dtor := true, dbind := true }) ∨ (w ≠ x ∧ Γ w = some Ew) := by
    intro w Ew hw
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; exact Or.inl ⟨rfl, hw.symm⟩
    · simp only [setE, upd_ne _ _ hwx] at hw; exact Or.inr ⟨hwx, hw⟩
  -- AGORA-901: arming changes nothing the binding names
  have hpf : ∀ y Ey o w, setE Γ x { E with dtor := true, dbind := true } y = some Ey → Alive Ey →
      m.st y = some ⟨o, some w⟩ →
      ∀ i, PkgNames m (setE Γ x { E with dtor := true, dbind := true }) Ey w i → PkgFreeId m i := by
    have hcl : CleanLe (setE Γ x { E with dtor := true, dbind := true }) Γ :=
      CleanLe.of_entries fun w E' hw => by
        rcases hcase w E' hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
        · exact ⟨E, hx, rfl, fun _ => ⟨rfl, rfl⟩⟩
        · exact ⟨E', hw', rfl, fun _ => ⟨rfl, rfl⟩⟩
    intro y Ey o w hy hly hs i hn
    rcases hcase y Ey hy with ⟨rfl, rfl⟩ | ⟨_, hy'⟩
    · exact hi.pkgFree y E o w hx (Or.inl hl) hs i
        ((hn.mono hcl).weaken (E' := { E with dtor := true, dbind := true }) rfl (fun _ _ h => h)
          (fun _ h => (List.mem_filter.mp h).1))
    · exact hi.pkgFree y Ey o w hy' hly hs i (hn.mono hcl)
  refine
    { dom := fun w => ?_
      slot := fun w Ew hw => ?_
      heap := hi.heap
      fresh := hi.fresh.setE (FreshE.of_ownSlot hos) (fun Ek h hm => by rw [hx] at h; cases h; exact hm)
      shares := fun w Ew sl T hw hsw hown hT => ?_
      pkgFree := hpf
      blocks := hi.blocks
      nvSt := hi.nvSt
      noInout := fun w Ew b hw => ?_
      noRegion := fun w Ew hw => by
        rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
        · exact hi.noRegion w E hx
        · exact hi.noRegion w Ew hw'
      noDyn := fun w Ew hw => by
        rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
        · exact hi.noDyn w E hx
        · exact hi.noDyn w Ew hw'
      wf := ⟨fun w Ew hw hlw hni r hr => ?_, fun w Ew hw hd hos' hni dep hdd hnm => ?_, fun w Ew hw ha => ?_,
        fun w Ew hw hd => ?_⟩
      noSelf := noSelf_upd hi.noSelf (fun hm => by simp only at hm; rw [hm] at hos; cases hos)
        (fun _ _ d hd hnm hko => noSelf_old hi.noSelf hx hl (Or.inl hnint) hd hnm hko)
      rootbLive := fun p Ep hp hm => ?_
      rootbLt := fun p Ep hp hm => ?_
      names := fun w Ew hw hlw hnw => ?_
      held := fun w Ew sl T hw hlw hsw hT => ?_
      pkgs := hi.pkgs
      noPkg := fun w Ew sl T hw hsw hT hfn => by
        rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
        · exact hi.noPkg w E sl T hx hsw hT hfn
        · exact hi.noPkg w Ew sl T hw' hsw hT hfn
      selfOwn := fun w Ew T hw hT ho => by
        rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
        · exact hi.selfOwn w E T hx hT (Or.inl ⟨hl, hof⟩)
        · exact hi.selfOwn w Ew T hw' hT ho
      armed := fun w Ew sl hw hsw => ?_ }
  · by_cases hwx : w = x
    · subst hwx; have := hi.dom w; rw [hx] at this; simpa [setE] using this
    · simp only [setE, upd_ne _ _ hwx]; exact hi.dom w
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · obtain ⟨sl, hsl, hok, hs⟩ := hi.slot w E hx; exact ⟨sl, hsl, hok, hs⟩
    · exact hi.slot w Ew hw'
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hi.noInout w E b hx
    · exact hi.noInout w Ew b hw'
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hgen r (hi.wf w E hx hlw hni r hr)
    · exact hgen r (hi.wf w Ew hw' hlw hni r hr)
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hgen _ (hi.wf w E hx hl (Or.inl hnint) dep.root (List.mem_map_of_mem hdd))
    · exact hgen _ (hi.wf.dtor w Ew hw' hd hos' hni dep hdd hnm)
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · rfl
    · exact hi.wf.arm w Ew hw' ha
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hv
    · exact hi.wf.view w Ew hw' hd
  · rcases hcase p Ep hp with ⟨rfl, rfl⟩ | ⟨_, hp'⟩
    · exfalso; have : E.mode = .rootb := hm; rw [this] at hos; cases hos
    · exact hi.rootbLive p Ep hp' hm
  · rcases hcase p Ep hp with ⟨rfl, rfl⟩ | ⟨_, hp'⟩
    · exfalso; have : E.mode = .rootb := hm; rw [this] at hos; cases hos
    · exact hi.rootbLt p Ep hp' hm
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hnames w E hx hlw hnw
    · exact hnames w Ew hw' hlw hnw
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hi.held w E sl T hx hlw hsw hT
    · exact hi.held w Ew sl T hw' hlw hsw hT
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · intro _ _ T hT
      obtain ⟨sl0, hsl0, _, hs0⟩ := hi.slot w E hx
      rw [hsw] at hsl0; cases hsl0
      obtain ⟨T1, hT1, hvs⟩ := (hs0.2.1 (SlotOK.own_of_ownSlot hs0.1 hos)).2.2 hl
      rw [hT] at hT1; cases hT1
      exact ⟨rfl, hvs⟩
    · exact hi.armed w Ew sl hw' hsw
  · rcases hcase w Ew hw with ⟨rfl, rfl⟩ | ⟨_, hw'⟩
    · exact hi.shares w E sl T hx hsw hown hT
    · exact hi.shares w Ew sl T hw' hsw hown hT

/-- Agora #782: a drained `Vec`'s binding, made live again for its drain
    (`Entry.revive`), but still armed if `letd`'s: its elements, still to
    have their destructors run, hold what it views. -/
def Entry.reviveD (x : Var) (E : Entry) : Entry := { E.revive x with dtor := E.dbind, dbind := E.dbind }

theorem Entry.reviveD_of_not {x : Var} {E : Entry} (h : E.dbind = false) : E.reviveD x = E.revive x := by
  cases E; simp_all [Entry.reviveD, Entry.revive]

theorem Entry.reviveD_of_dbind {x : Var} {E : Entry} (h : E.dbind = true) :
    E.reviveD x = { E.revive x with dtor := true, dbind := true } := by
  simp [Entry.reviveD, h]

theorem setE_self_eq {Γ : Ctx} {x : Var} {E : Entry} (h : Γ x = some E) : setE Γ x E = Γ := by
  funext w; by_cases hwx : w = x
  · subst hwx; simp [setE, h]
  · simp [setE, upd_ne _ _ hwx]

theorem setE_setE_eq (Γ : Ctx) (x : Var) (E E' : Entry) : setE (setE Γ x E) x E' = setE Γ x E' := by
  funext w; by_cases hwx : w = x
  · subst hwx; simp [setE]
  · simp [setE, upd_ne _ _ hwx]

/-- ... in a context that holds it revived: its views are valid, of bound roots. -/
theorem MInv.reviveD {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {Ex : Entry}
    (hx : Γ x = some (Ex.revive x)) (hos : Ex.mode.ownSlot = true)
    (hv : Ex.dbind = true → Ex.ty.holdsView = true) : MInv m (setE Γ x (Ex.reviveD x)) := by
  cases hdb : Ex.dbind
  · rw [Entry.reviveD_of_not hdb, setE_self_eq hx]; exact hi
  · rw [Entry.reviveD_of_dbind hdb]; refine hi.rearm hx rfl hos (hv hdb) fun d hd hk => ?_
    simp only [Entry.revive, hdb, ↓reduceIte] at hd
    have h := (List.mem_filter.mp hd).2
    simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq] at h
    exact h.resolve_right (by rw [hk]; decide)

/-- Binding an entry that views nothing of `x` in memory keeps both checks. -/
theorem DtorSafe.setE_away {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} (h : DtorSafe Γ e hv x)
    {y : Var} {E : Entry} (hE : ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ≠ x) :
    DtorSafe (setE Γ y E) e hv x := by
  intro v E' hv' hd hos
  by_cases hvy : v = y
  · subst hvy; simp only [setE, upd_same, Option.some.injEq] at hv'; subst hv'
    cases hg : (E.ty != .int || E.mode == .rootb)
    · simp [hitsMem, hg]
    · unfold hitsMem; rw [hg, Bool.true_and, List.any_eq_false]
      intro d hd hc
      simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_true'] at hc
      exact hE d hd hc.1.2 hc.1.1
  · simp only [setE, upd_ne _ _ hvy] at hv'; exact h v E' hv' hd hos

theorem DbindSafe.setE_away {Γ : Ctx} {x : Var} (h : DbindSafe Γ x) {y : Var} {E : Entry}
    (hE : ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ≠ x) : DbindSafe (setE Γ y E) x := by
  intro v E' hv' hd hos hn d hdd hnm
  by_cases hvy : v = y
  · subst hvy; simp only [setE, upd_same, Option.some.injEq] at hv'; subst hv'
    exact hE d hdd hnm
  · simp only [setE, upd_ne _ _ hvy] at hv'; exact h v E' hv' hd hos hn d hdd hnm

/-- What a revived binding views in memory is of what `letd`'s binding did. -/
theorem reviveD_away {x y : Var} {Ex : Entry} (hos : Ex.mode.ownSlot = true)
    (h : Ex.dbind = true → ∀ d ∈ Ex.vdeps, d.kind.isName = false → d.root ≠ y) :
    ∀ d ∈ (Ex.reviveD x).vdeps, d.kind.isName = false → d.root ≠ y := by
  intro d hd hnm
  obtain ⟨hdb, hdh, _, _⟩ := revive_dep (x := x) hos hd
  exact h hdb d (by simp [Entry.vdeps, hos, hdh]) hnm

theorem exitScope_setE_over (Γ : Ctx) (x : Var) (E : Entry) :
    exitScope x (setE Γ x E) = exitScope x Γ := by
  funext w
  by_cases hwx : w = x
  · subst hwx; simp [exitScope]
  · simp [exitScope, upd_ne _ _ hwx, A2.kill, setE]

/-- A2-drop.3b: what a destructor frame's binding owns says which frame it
    is: a struct or an enum (no node) is of the destructor type, and a node
    is a `Vec` of destructor values, to drain. -/
theorem ScopeDTy.shape {f : Nat} {t τ : Ty} (h : ScopeDTy f t τ) (hstr : t.isStruct = true) {v : Val}
    (hw : WFv τ v) : (v.isNode = false ∧ τ = .dtor f t) ∨
      (∃ n c d es, v = .node (Ty.nest n (.dtor f t)) c d es ∧ τ = .vec (Ty.nest n (.dtor f t))) := by
  rcases h with rfl | ⟨n, rfl⟩
  · left
    refine ⟨?_, rfl⟩
    have hw' := (WFv.dtor_iff.mp hw).2
    cases t <;> simp [Ty.isStruct] at hstr <;> cases hw' <;> rfl
  · right
    cases hw
    exact ⟨n, _, _, _, rfl, rfl⟩

/-- Ending `x` ends whatever any other effect on `x` ends. -/
theorem hitsMem_of_replace {e : Eff} {hv hv' : Bool} {x : Var} {E : Entry}
    (h : hitsMem .replace hv' x E = false) : hitsMem e hv x E = false := by
  cases hg : (E.ty != .int || E.mode == .rootb)
  · simp [hitsMem, hg]
  · unfold hitsMem at h ⊢
    rw [hg, Bool.true_and, List.any_eq_false] at h ⊢
    intro d hd
    have := h d hd
    cases hk : d.kind <;> simp_all [Eff.kills]

/-- ... so a scope's end after such an effect leaves what it leaves alone. -/
theorem exitScope_kill (e : Eff) (hv : Bool) (x : Var) (Γ : Ctx) :
    exitScope x (A2.kill e hv x Γ) = exitScope x Γ := by
  funext w
  by_cases hwx : w = x
  · subst hwx; simp [exitScope]
  · simp only [exitScope, upd_ne _ _ hwx, A2.kill, Option.map_map]
    congr 1; funext E
    show killE .replace false x (killE e hv x E) = killE .replace false x E
    have h1 : ∀ (E : Entry) (l : Bool), hits .replace false x { E with live := l } = hits .replace false x E :=
      fun _ _ => rfl
    have h3 : hits e hv x E = true → hits .replace false x E = true := by
      intro h; unfold hits at h ⊢
      simp only [Bool.and_eq_true, List.any_eq_true] at h ⊢
      obtain ⟨hg, d, hd, hr, _⟩ := h
      exact ⟨hg, d, hd, hr, by cases d.kind <;> rfl⟩
    unfold killE
    by_cases hA : hits e hv x E = true
    · simp [hA, h3 hA, h1]
    · simp [hA]

/-- A destructor's call changes nothing in its caller's context: its one
    parameter is borrowed, and its argument hands it no closure. -/
theorem callPost_dtor {Γ : Ctx} {fn : Fn} {t : Ty} {x : Var} (hps : fn.params = [(.inp, t)])
    (hnm : mutNames Γ [x] = []) (hth : fn.thruOn = []) : callPost Γ fn [x] = Γ := by
  simp [callPost, hnm, killNames, hps, callPostAux, hth]

/-! ### A2-drop.1: what a panic leaves at a destructor's frame -/

/-- An entry depends on one of the bindings `sp`. -/
def HitsSp (sp : List Var) (E : Entry) : Prop := ∃ r ∈ roots E.vdeps, r ∈ sp

instance (sp : List Var) (E : Entry) : Decidable (HitsSp sp E) := by
  unfold HitsSp; infer_instance

/-- A binding that depended on an unwound scope is dead. -/
def unwE (sp : List Var) (E : Entry) : Entry := if HitsSp sp E then { E with live := false } else E

theorem unwE_mode (sp : List Var) (E : Entry) : (unwE sp E).mode = E.mode := by
  unfold unwE; split <;> rfl

theorem unwE_ty (sp : List Var) (E : Entry) : (unwE sp E).ty = E.ty := by
  unfold unwE; split <;> rfl

theorem unwE_dbind (sp : List Var) (E : Entry) : (unwE sp E).dbind = E.dbind := by
  unfold unwE; split <;> rfl

theorem unwE_vdeps (sp : List Var) (E : Entry) : (unwE sp E).vdeps = E.vdeps := by
  unfold unwE; split <;> rfl

theorem unwE_of_not {sp : List Var} {E : Entry} (h : ¬ HitsSp sp E) : unwE sp E = E := by
  simp [unwE, h]

/-- The context a panic leaves at a destructor's frame `x`, once it has
    unwound the scopes `sp` inside: their bindings are gone, a binding that
    depended on one of them is dead, and `x` is live again, holding nothing,
    for its destructor. -/
def unwindCtx (sp : List Var) (x : Var) (Γ : Ctx) : Ctx := fun v =>
  if v ∈ sp then none
  else if v = x then (Γ x).map (Entry.revive x)
  else (Γ v).map (unwE sp)

theorem unwindCtx_sp {sp : List Var} {x v : Var} {Γ : Ctx} (h : v ∈ sp) :
    unwindCtx sp x Γ v = none := by simp [unwindCtx, h]

theorem unwindCtx_x {sp : List Var} {x : Var} {Γ : Ctx} (h : x ∉ sp) :
    unwindCtx sp x Γ x = (Γ x).map (Entry.revive x) := by
  simp [unwindCtx, h]

theorem unwindCtx_other {sp : List Var} {x v : Var} {Γ : Ctx} (h : v ∉ sp) (hvx : v ≠ x) :
    unwindCtx sp x Γ v = (Γ v).map (unwE sp) := by
  simp [unwindCtx, h, hvx]

/-- Away from the frame, an entry is the old one, or the old one dead. -/
theorem unwindCtx_cases {sp : List Var} {x v : Var} {Γ : Ctx} {E : Entry}
    (h : unwindCtx sp x Γ v = some E) (hvx : v ≠ x) : v ∉ sp ∧ ∃ E0, Γ v = some E0 ∧
      ((HitsSp sp E0 ∧ { E0 with live := false } = E) ∨ (¬ HitsSp sp E0 ∧ E0 = E)) := by
  by_cases hv : v ∈ sp
  · rw [unwindCtx_sp hv] at h; cases h
  · rw [unwindCtx_other hv hvx] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    refine ⟨hv, E0, h0, ?_⟩
    by_cases hh : HitsSp sp E0
    · exact Or.inl ⟨hh, by simp [unwE, hh]⟩
    · exact Or.inr ⟨hh, by simp [unwE, hh]⟩

/-- Away from the frame, unwinding changes only liveness: an entry keeps its
    mode, type, destructor flags and dependencies. -/
theorem unwindCtx_same {sp : List Var} {x v : Var} {Γ : Ctx} {E : Entry}
    (h : unwindCtx sp x Γ v = some E) (hvx : v ≠ x) : v ∉ sp ∧ ∃ E0, Γ v = some E0 ∧
      E.dbind = E0.dbind ∧ E.dtor = E0.dtor ∧ E.mode = E0.mode ∧ E.ty = E0.ty ∧ E.vdeps = E0.vdeps := by
  obtain ⟨hv, E0, h0, hc⟩ := unwindCtx_cases h hvx
  refine ⟨hv, E0, h0, ?_⟩
  rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> simp [Entry.vdeps]

/-- A slot keeps its meaning when every root its entry depends on reaches
    the same memory; an integer's depends on none. -/
theorem SlotOK.keepRoots {m m1 : Mem} {E : Entry} {sl : Slot} (hs : SlotOK m E sl)
    (hk : E.ty ≠ .int → ∀ dep ∈ E.vdeps, VKeep m m1 dep ∧ HKeep m m1 dep)
    (hb : m1.blk = m.blk := by rfl) : SlotOK m1 E sl := by
  obtain ⟨h1, h2, h3⟩ := hs
  by_cases hty : E.ty = .int
  · refine ⟨h1, fun ho => ?_, fun ho hl => ?_⟩
    · obtain ⟨hown, hwf, hv⟩ := h2 ho
      refine ⟨hown, hwf, fun hl => ?_⟩
      obtain ⟨T, hT, _⟩ := hv hl
      exact ⟨T, hT, ViewsOK.none (by rw [hty]; rfl) T _⟩
    · obtain ⟨v, hv, hok⟩ := h3 ho hl
      refine ⟨v, hv, ?_⟩
      rw [hty] at hok ⊢; cases hok; exact .int
  · have hk' := hk hty
    refine ⟨h1, fun ho => ?_, fun ho hl => ?_⟩
    · obtain ⟨hown, hwf, hv⟩ := h2 ho
      refine ⟨hown, hwf, fun hl => ?_⟩
      obtain ⟨T, hT, hvs⟩ := hv hl
      exact ⟨T, hT, hvs.keep (hb := BlkLe.of_eq hb) fun h hh => (hk' h (by simp [Entry.vdeps, ho, hh])).1⟩
    · obtain ⟨v, hv, hok⟩ := h3 ho hl
      have hos := SlotOK.ownSlot_false h1 ho
      exact ⟨v, hv, hok.keep (fun dep hd => hk' dep (by simp [Entry.vdeps, hos, hd]))
        (fun dep hd => hk' dep (by simp [Entry.vdeps, hos, hd])) hb⟩

/-- Agora #909: the unwind keeps fresh borrows fresh: what depended on the
    unwound scope is dead, and the scope's owner keeps its mode. -/
theorem FreshOK.unwind {Γ : Ctx} (h : FreshOK Γ) (sp : List Var) {x : Var}
    (hx : ∀ Ex, Γ x = some Ex → Ex.mode.ownSlot = true) : FreshOK (unwindCtx sp x Γ) := by
  have hr : ∀ r Er, Γ r = some Er → Er.mode.frame → r ∉ sp →
      ∃ Er', unwindCtx sp x Γ r = some Er' ∧ Er'.mode.frame := by
    intro r Er hEr hm hrs
    by_cases hrx : r = x
    · subst hrx; exact ⟨Er.revive r, by simp [unwindCtx, hrs, hEr], hm⟩
    · exact ⟨unwE sp Er, by simp [unwindCtx, hrs, hrx, hEr], by rw [unwE_mode]; exact hm⟩
  intro v E' hv
  by_cases hvs : v ∈ sp
  · simp [unwindCtx, hvs] at hv
  by_cases hvx : v = x
  · subst hvx
    simp only [unwindCtx, hvs, ↓reduceIte, Option.map_eq_some_iff] at hv
    obtain ⟨E, hE, rfl⟩ := hv
    exact FreshE.of_ownSlot (by simpa [Entry.revive] using hx E hE)
  · simp only [unwindCtx, hvs, hvx, ↓reduceIte, Option.map_eq_some_iff] at hv
    obtain ⟨E, hE, rfl⟩ := hv
    unfold unwE
    split
    · exact FreshE.of_live rfl
    · rename_i hns
      intro hl hn hb hf
      obtain ⟨hne, hd⟩ := h v E hE hl hn hb hf
      refine ⟨hne, fun d hdd => ?_⟩
      obtain ⟨hk, Er, hEr, hm⟩ := hd d hdd
      refine ⟨hk, hr d.root Er hEr hm (fun hds => hns ⟨d.root, ?_, hds⟩)⟩
      exact List.mem_map_of_mem (by simp [Entry.vdeps, hb, Mode.ownSlot, hdd])

/-- What a panic leaves at a destructor's frame satisfies the memory
    invariant, in the unwind context: the unwound scopes owned trees
    disjoint from every other binding's, a binding that viewed one of them
    is dead, and what survives reaches the same memory (`pinOut`,
    `rootKeep_frame_sp`). -/
theorem MInv.unwind0 {m m1 : Mem} {Γ : Ctx} {F : List Var} {x : Var} {k : Stmt} {Ex : Entry} {v0 : Val}
    (hi : Inv m Γ F (.scope x k)) (hx : Γ x = some Ex) (hmo : Ex.mode = .own)
    (hfn : Ex.ty.hasFn = false) (hdbv : Ex.ty.holdsView = true → Ex.dbind = true) (hxk : x ∉ k.spine)
    (hout : ∀ v, v ∉ k.spine → m1.st v = m.st v) (hin : ∀ v ∈ k.spine, m1.st v = none)
    (hh1 : HeapOK m1) (hnv : m1.nv = m.nv) (hsl : m1.st x = some ⟨true, some v0⟩)
    (hkF : ∀ v ∈ k.spine, v ∉ F) (hblk : m1.blk = m.blk)
    (hS : ∀ d ∈ (Ex.revive x).vdeps, d.root ≠ x) (hds : DSelf Γ x) :
    MInv m1 (unwindCtx k.spine x Γ) := by
  have hnx : ∀ p E, Γ p = some E → E.mode = .rootb → p ≠ x := fun p E hp hm h => by
    rw [h, hx] at hp; cases hp; simp [hmo] at hm
  have hanch : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → AnchoredH E F :=
    fun p E hp hm hps => (hi.anch p E hp hm (by simp [Stmt.spine, hnx p E hp hm, hps])).toH
  have hpin : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → ∀ r ∈ roots E.vdeps, r ∉ k.spine :=
    fun p E hp hm hps r hr hrk =>
      hi.pinOut p E hp hm (by simp [Stmt.spine, hnx p E hp hm, hps]) r hr (by simp [Stmt.spine, hrk])
  have hF : ∀ o ∈ F, m1.st o = m.st o := fun o ho => hout o (fun h => hkF o h ho)
  have hrbk : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → ¬ HitsSp k.spine E :=
    fun p E hp hm hps ⟨r, hr, hrk⟩ => hpin p E hp hm hps r hr hrk
  have hkeep : ∀ w E, Γ w = some E → E.live = true → ¬ HitsSp k.spine E → E.ty ≠ .int →
      ∀ dep ∈ E.vdeps, VKeep m m1 dep ∧ HKeep m m1 dep := fun w E hw hl hns hty dep hd => by
    have hr : dep.root ∈ roots E.vdeps := List.mem_map_of_mem hd
    obtain ⟨Er, hEr, hro⟩ := hi.wf w E hw hl (Or.inl hty) dep.root hr
    have hrs : dep.root ∉ k.spine := fun h => hns ⟨dep.root, hr, h⟩
    have hrk := rootKeep_frame_sp hi.toMInv hanch hpin hF hEr hrs hro (hout _ hrs) (BlkLe.of_eq hblk)
    exact ⟨hrk.vkeep (BlkLe.of_eq hblk), hrk.hkeep⟩
  obtain ⟨sl0, hsl0, hok0, hslot0⟩ := hi.slot x Ex hx
  rw [← hout x hxk, hsl] at hsl0; cases hsl0
  obtain ⟨_, hown0, _⟩ := hslot0
  have hos : Ex.mode.ownSlot = true := by rw [hmo]; rfl
  obtain ⟨howning, hwf, _⟩ := hown0 rfl
  have hwfv : WFv Ex.ty v0 := hwf v0 rfl
  have hux : unwindCtx k.spine x Γ x = some (Ex.revive x) := by
    rw [unwindCtx_x hxk, hx]; rfl
  -- the frame's binding, revived: what it views is outside the unwound scopes (`DtorIn`)
  have hslm : m.st x = some ⟨true, some v0⟩ := by rw [← hout x hxk]; exact hsl
  have hxd : ∀ d ∈ (Ex.revive x).vdeps, d.root ∉ k.spine ∧
      ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := by
    intro d hd
    obtain ⟨hdb, hdh, hnm, _⟩ := revive_dep hos hd
    have hnint : Ex.ty ≠ .int := fun h => by have := hi.wf.view x Ex hx hdb; rw [h] at this; cases this
    have hdv : d ∈ Ex.vdeps := by unfold Entry.vdeps; exact List.mem_append_right _ hdh
    exact ⟨hi.dtorIn.1 Ex hx hdb hos (Or.inl hnint) d hdv hnm,
      hi.wf.dtor x Ex hx hdb hos (Or.inl hnint) d hdv hnm⟩
  have hvs1 : ViewsOK m1 Ex.ty v0 (Ex.revive x).held := by
    refine (revive_views hi.toMInv hx hos hdbv hslm hds).keep (hb := BlkLe.of_eq hblk) fun d hd => ?_
    have hdv : d ∈ (Ex.revive x).vdeps := by unfold Entry.vdeps; exact List.mem_append_right _ hd
    obtain ⟨hrs, Er, hEr, hro⟩ := hxd d hdv
    exact (rootKeep_frame_sp hi.toMInv hanch hpin hF hEr hrs hro (hout _ hrs) (BlkLe.of_eq hblk)).vkeep
      (BlkLe.of_eq hblk)
  have hroot1 : ∀ d ∈ (Ex.revive x).vdeps,
      ∃ Er, unwindCtx k.spine x Γ d.root = some Er ∧ Er.mode.isRoot = true := by
    intro d hd
    obtain ⟨hrs, Er, hEr, hro⟩ := hxd d hd
    by_cases hrx : d.root = x
    · rw [hrx, hux]; exact ⟨_, rfl, by simp [Entry.revive, hmo, Mode.isRoot]⟩
    · rw [unwindCtx_other hrs hrx, hEr]
      exact ⟨_, rfl, by rw [unwE_mode]; exact hro⟩
  -- AGORA-901: the unwound store's owned trees are the old store's; what is
  -- named is what was, and the frame's binding names what it did, revived
  have hfew : ∀ r T, m1.st r = some ⟨true, some T⟩ → m.st r = some ⟨true, some T⟩ := fun r T hT => by
    by_cases hr : r ∈ k.spine
    · rw [hin r hr] at hT; cases hT
    · rw [← hout r hr]; exact hT
  have hpf : ∀ y Ey o w, unwindCtx k.spine x Γ y = some Ey → Alive Ey → m1.st y = some ⟨o, some w⟩ →
      ∀ i, PkgNames m1 (unwindCtx k.spine x Γ) Ey w i → PkgFreeId m1 i := by
    have hcl : CleanLe (unwindCtx k.spine x Γ) Γ := CleanLe.of_entries fun w E' hw => by
      by_cases hwx : w = x
      · subst hwx; rw [hux] at hw; cases hw
        exact ⟨Ex, hx, rfl, fun hrb => by have := hos; rw [hrb] at this; cases this⟩
      · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
        rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
        · exact ⟨E0, h0, rfl, fun _ => ⟨rfl, rfl⟩⟩
        · exact ⟨_, h0, rfl, fun _ => ⟨rfl, rfl⟩⟩
    intro y Ey o w hy hl hs i hn
    have hn0 := (hn.mono hcl).of_fewer hfew
    by_cases hyx : y = x
    · subst hyx
      rw [hux] at hy; cases hy
      rw [hsl] at hs; cases hs
      obtain ⟨hc, o', l, hv⟩ := PkgNames.own (E := Ex.revive y) (by simp [Entry.revive, hos]) hn0
      cases hdb : Ex.dbind
      · have hhv : Ex.ty.holdsView = false := by
          cases h : Ex.ty.holdsView with
          | false => rfl
          | true => rw [hdbv h] at hdb; cases hdb
        exact absurd hv (hwfv.noView hhv)
      · have hc0 : CleanDeps Γ Ex.held := fun d hd => by
          by_cases hk : d.root ≠ y ∨ d.kind = .share
          · have hdr : d ∈ (Ex.revive y).held := by
              simp only [Entry.revive, hdb, ↓reduceIte]
              refine List.mem_filter.mpr ⟨hd, ?_⟩
              rcases hk with h | h <;> simp [h]
            exact hc d (List.mem_filter.mpr ⟨hdr, (List.mem_filter.mp hd).2⟩)
          · simp only [not_or, ne_eq, Decidable.not_not] at hk
            refine ⟨.of_kind hk.2, ?_⟩
            rw [hk.1]; exact .own hx hos
        exact (hi.pkgFree y Ex true v0 hx (Or.inr ⟨hdb, hos⟩) hslm i
          (Or.inr (Or.inr (Or.inr ⟨hos, hc0, o', l, hv⟩)))).of_fewer hfew
    · obtain ⟨hys, E0, h0, hc⟩ := unwindCtx_cases hy hyx
      rw [hout y hys] at hs
      have hl0 : Alive E0 := by
        rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
        · rcases hl with h | h
          · cases h
          · exact Or.inr h
        · exact hl
      have hn1 : PkgNames m Γ E0 w i := by
        rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
        · exact hn0.weaken (E' := { E0 with live := false }) rfl (fun _ _ h => h) (fun _ h => (List.mem_filter.mp h).1)
        · exact hn0
      exact (hi.pkgFree y E0 o w h0 hl0 hs i hn1).of_fewer hfew
  refine
    { dom := fun w => ?_
      slot := fun w E hw => ?_
      pkgFree := hpf
      selfOwn := fun w E T hw hT ho => by
        by_cases hwk : w ∈ k.spine
        · rw [unwindCtx_sp hwk] at hw; cases hw
        by_cases hwx : w = x
        · subst hwx; rw [hux] at hw; cases hw
          rw [hsl] at hT; cases hT
          cases hdb : Ex.dbind
          · have hhv : Ex.ty.holdsView = false := by
              cases h : Ex.ty.holdsView with
              | false => rfl
              | true => rw [hdbv h] at hdb; cases hdb
            exact fun d o l hs => absurd hs (hwfv.noView hhv)
          · exact hi.selfOwn w Ex v0 hx hslm (Or.inr hdb)
        · obtain ⟨hws, E0, h0, hc⟩ := unwindCtx_cases hw hwx
          rw [hout w hws] at hT
          rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
          · rcases ho with ⟨h, _⟩ | h
            · cases h
            · exact hi.selfOwn w E0 T h0 hT (Or.inr h)
          · exact hi.selfOwn w E0 T h0 hT ho
      heap := hh1
      fresh := hi.fresh.unwind k.spine (fun E h => by rw [hx] at h; cases h; rw [hmo]; rfl)
      nvSt := fun w hw => ?_
      noInout := fun w E b hw => ?_
      noRegion := fun w E hw => by
        by_cases hwk : w ∈ k.spine
        · rw [unwindCtx_sp hwk] at hw; cases hw
        by_cases hwx : w = x
        · rw [hwx, hux] at hw; cases hw; simp [Entry.revive, hmo]
        · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
          rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hi.noRegion w E0 h0
      noDyn := fun w E hw => by
        by_cases hwk : w ∈ k.spine
        · rw [unwindCtx_sp hwk] at hw; cases hw
        by_cases hwx : w = x
        · rw [hwx, hux] at hw; cases hw; simp [Entry.revive, hmo]
        · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
          rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hi.noDyn w E0 h0
      wf := ?_
      noSelf := ?noSelf
      rootbLive := fun p E hp hm => ?_
      rootbLt := fun p E hp hm => ?_
      names := ?_
      held := fun w E sl T hw hl hsw hT => ?_
      pkgs := fun w sl T hsw hT => ?_
      noPkg := fun w E sl T hw hsw hT hfn => ?_
      armed := fun w E sl hw hsw => ?_
      shares := fun w E sl T hw hsw hown hT => ?_
      blocks := fun k' bl hk' => ?_ }
  · by_cases hwk : w ∈ k.spine
    · rw [unwindCtx_sp hwk, hin w hwk]; rfl
    by_cases hwx : w = x
    · rw [hwx, hux, hsl]; rfl
    · rw [unwindCtx_other hwk hwx, hout w hwk, Option.isSome_map]; exact hi.dom w
  · by_cases hwk : w ∈ k.spine
    · rw [unwindCtx_sp hwk] at hw; cases hw
    by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw
      rw [hwx]
      refine ⟨⟨true, some v0⟩, hsl, hok0, ?_, fun _ => ⟨howning, fun T hT => ?_,
        fun _ => ⟨v0, rfl, hvs1⟩⟩, fun h => by simp [Entry.revive, hos] at h⟩
      · simp [Entry.revive, hmo, Mode.ownSlot]
      · cases hT; exact hwfv
    · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      obtain ⟨sl, hsw, hok, hslot⟩ := hi.slot w E0 h0
      refine ⟨sl, by rw [hout w hwk]; exact hsw, ?_, ?_⟩
      · rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hok
      · rcases hc with ⟨_, rfl⟩ | ⟨hns, rfl⟩
        · obtain ⟨h1, h2, _⟩ := hslot
          refine ⟨h1, fun ho => ?_, fun _ hl => by cases hl⟩
          obtain ⟨hown, hwf', _⟩ := h2 ho
          exact ⟨hown, hwf', fun hl => by cases hl⟩
        · by_cases hl : E0.live = true
          · exact hslot.keepRoots (hkeep w E0 h0 hl hns) hblk
          · obtain ⟨h1, h2, _⟩ := hslot
            refine ⟨h1, fun ho => ?_, fun _ hl' => absurd hl' hl⟩
            obtain ⟨hown, hwf', _⟩ := h2 ho
            exact ⟨hown, hwf', fun hl' => absurd hl' hl⟩
  · by_cases hwk : w ∈ k.spine
    · rw [hin w hwk] at hw; cases hw
    · rw [hout w hwk] at hw; rw [hnv]; exact hi.nvSt w hw
  · by_cases hwk : w ∈ k.spine
    · rw [unwindCtx_sp hwk] at hw; cases hw
    by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw; simp [Entry.revive, hmo]
    · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hi.noInout w E0 b h0
  case noSelf =>
    -- AGORA-1077: the frame's binding, revived, reaches itself through
    -- nothing (`hS`); the rest is as it was, or dead, or gone
    have hle : ReachLe (upd (unwindCtx k.spine x Γ) x none) Γ := by
      intro w E' hw
      by_cases hwx : w = x
      · subst hwx; simp [upd] at hw
      rw [upd_ne _ _ hwx] at hw
      by_cases hwk : w ∈ k.spine
      · rw [unwindCtx_sp hwk] at hw; cases hw
      rw [unwindCtx_other hwk hwx] at hw
      obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hw
      unfold unwE; split
      · exact ⟨E, hE, rfl, fun h => by simp at h, fun d hd _ => hd⟩
      · exact ⟨E, hE, rfl, id, fun d hd _ => hd⟩
    have hty : ∀ w E', upd (unwindCtx k.spine x Γ) x none w = some E' → ∃ E, Γ w = some E ∧ E'.ty = E.ty := by
      intro w E' hw
      by_cases hwx : w = x
      · subst hwx; simp [upd] at hw
      rw [upd_ne _ _ hwx] at hw
      by_cases hwk : w ∈ k.spine
      · rw [unwindCtx_sp hwk] at hw; cases hw
      rw [unwindCtx_other hwk hwx] at hw
      obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hw
      exact ⟨E, hE, by unfold unwE; split <;> rfl⟩
    have heq : upd (upd (unwindCtx k.spine x Γ) x none) x (some (Ex.revive x)) = unwindCtx k.spine x Γ := by
      funext w
      by_cases hwx : w = x
      · subst hwx; rw [upd_same, hux]
      · rw [upd_ne _ _ hwx, upd_ne _ _ hwx]
    -- the last step of a reach of `x` is out of a borrowed parameter left
    -- by the unwind, outside the spine, whose roots are outside it too
    have hX : ∀ d ∈ (Ex.revive x).vdeps, d.kind.isName = false → (d.kind = .own → d.root ≠ x) →
        NoReachX (upd (unwindCtx k.spine x Γ) x none) x d := fun d hd _ _ =>
      ⟨hS d hd, fun Ep hp hm hl hr => by
        obtain ⟨q, Eq, hq, hqm, _, d', hd', _, hdx⟩ := hr.last Ep hp hm hl
        have hqx : q ≠ x := fun h => by subst h; simp [upd] at hq
        rw [upd_ne _ _ hqx] at hq
        have hqk : q ∉ k.spine := fun h => by rw [unwindCtx_sp h] at hq; cases hq
        rw [unwindCtx_other hqk hqx] at hq
        obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hq
        rw [unwE_mode] at hqm; rw [unwE_vdeps] at hd'
        exact hi.pinOut q E0 h0 hqm (by simp [Stmt.spine, hqk, hqx]) d'.root (List.mem_map_of_mem hd')
          (by simp [Stmt.spine, hdx])⟩
    have := noSelf_upd (hi.noSelf.le hle hty) (fun hm => by simp [Entry.revive, hmo] at hm)
      (fun _ _ d hd hnm hko => hX d hd hnm hko)
    rwa [heq] at this
  · refine ⟨fun w E hw hl hn r hr => ?_, fun w E hw hd hos' hn d hdd hnm => ?_, fun w E hw ha => ?_,
      fun w E hw hd => ?_⟩
    · by_cases hwx : w = x
      · rw [hwx, hux] at hw; cases hw
        obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
        exact hroot1 d hd
      · obtain ⟨hwk, E0, h0, hc⟩ := unwindCtx_cases hw hwx
        rcases hc with ⟨_, rfl⟩ | ⟨hns, rfl⟩
        · cases hl
        · obtain ⟨Er, hEr, hro⟩ := hi.wf w E0 h0 hl hn r hr
          have hrk : r ∉ k.spine := fun h => hns ⟨r, hr, h⟩
          by_cases hrx : r = x
          · rw [hrx] at hEr ⊢; rw [hx] at hEr; cases hEr
            exact ⟨_, hux, by simp [Entry.revive, hmo, Mode.isRoot]⟩
          · rw [unwindCtx_other hrk hrx, hEr]
            exact ⟨_, rfl, by rw [unwE_mode]; exact hro⟩
    · -- A `letd` binding's views, unwound or not, are outside the frame
      -- (`dtorOut`): bound still.
      by_cases hwx : w = x
      · rw [hwx, hux] at hw; cases hw
        simp [Entry.revive] at hd
      · obtain ⟨hwk, E0, h0, hb, _, hmd, hty, hvd⟩ := unwindCtx_same hw hwx
        have hd0 : E0.dbind = true := by rw [← hb]; exact hd
        have hos0 : E0.mode.ownSlot = true := by rw [← hmd]; exact hos'
        have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := by rw [← hty, ← hmd]; exact hn
        have hdd0 : d ∈ E0.vdeps := by rw [← hvd]; exact hdd
        have hrsp := hi.dtorOut w E0 h0 hd0 hos0 hn0 (by simp [Stmt.spine, hwx, hwk]) d hdd0 hnm
        simp only [Stmt.spine, List.mem_cons, not_or] at hrsp
        obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor w E0 h0 hd0 hos0 hn0 d hdd0 hnm
        rw [unwindCtx_other hrsp.2 hrsp.1, hEr]
        exact ⟨_, rfl, by rw [unwE_mode]; exact hro⟩
    · by_cases hwx : w = x
      · rw [hwx, hux] at hw; cases hw; simp [Entry.revive] at ha
      · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
        rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hi.wf.arm w E0 h0 ha
    · by_cases hwx : w = x
      · rw [hwx, hux] at hw; cases hw; simp [Entry.revive] at hd
      · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
        rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hi.wf.view w E0 h0 hd
  · by_cases hpx : p = x
    · rw [hpx, hux] at hp; cases hp; simp [Entry.revive, hmo] at hm
    · obtain ⟨hpk, E0, h0, hc⟩ := unwindCtx_cases hp hpx
      rcases hc with ⟨hh, rfl⟩ | ⟨_, rfl⟩
      · exact absurd hh (hrbk p E0 h0 hm hpk)
      · exact hi.rootbLive p E0 h0 hm
  · by_cases hpx : p = x
    · rw [hpx, hux] at hp; cases hp; simp [Entry.revive, hmo] at hm
    · obtain ⟨hpk, E0, h0, hc⟩ := unwindCtx_cases hp hpx
      rcases hc with ⟨hh, rfl⟩ | ⟨_, rfl⟩
      · exact absurd hh (hrbk p E0 h0 hm hpk)
      · exact hi.rootbLt p E0 h0 hm
  · intro w E hw hl hn d hd b t hkd
    by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw
      have := (revive_dep hos hd).2.2.1; rw [hkd] at this; cases this
    · obtain ⟨hwk, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      rcases hc with ⟨_, rfl⟩ | ⟨hns, rfl⟩
      · cases hl
      · obtain ⟨Er, hEr, hlr, hhr, htr, hor, hbr, htv⟩ := hi.names w E0 h0 hl hn d hd b t hkd
        have hrk : d.root ∉ k.spine := fun h => hns ⟨d.root, List.mem_map_of_mem hd, h⟩
        by_cases hrx : d.root = x
        · rw [hrx] at hEr; rw [hx] at hEr; cases hEr
          -- what is captured by name holds no views, so its entry is unarmed
          -- (`CtxWF.dbind_of_noView`) and `Entry.revive` clears its held list
          have hdb : Ex.dbind = false := hi.wf.dbind_of_noView hx (by rw [htr, htv])
          exact ⟨Ex.revive x, by rw [hrx]; exact hux, rfl, by simp [Entry.revive, hdb], htr,
            by simp [Entry.revive, hos], hbr, htv⟩
        · have hnr : ¬ HitsSp k.spine Er := fun ⟨r, hr, _⟩ => by
            simp [Entry.vdeps, hor, hhr, roots] at hr
          exact ⟨Er, by rw [unwindCtx_other hrk hrx, hEr, Option.map_some, unwE_of_not hnr], hlr, hhr, htr,
            hor, hbr, htv⟩
  · by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw
      rw [hwx, hsl] at hsw; cases hsw; cases hT
      intro c hc; rw [WFv.names_nil_fn hwfv hfn] at hc; cases hc
    · obtain ⟨hwk, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
      · cases hl
      · exact hi.held w E0 sl T h0 hl (by rw [← hout w hwk]; exact hsw) hT
  · by_cases hwk : w ∈ k.spine
    · rw [hin w hwk] at hsw; cases hsw
    · exact hi.pkgs w sl T (by rw [← hout w hwk]; exact hsw) hT
  · -- AGORA-937: the revived binding's value is of its type; the others' as they were
    by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw
      rw [hwx, hsl] at hsw; cases hsw; cases hT
      exact fun _ _ _ _ _ hs => hwfv.no_pkg hfn hs
    · obtain ⟨hwk, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      refine hi.noPkg w E0 sl T h0 (by rw [← hout w hwk]; exact hsw) hT ?_
      rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> exact hfn
  · -- A2-drop.2: an armed binding outside the frame views nothing the unwind ended
    by_cases hwk : w ∈ k.spine
    · rw [unwindCtx_sp hwk] at hw; cases hw
    by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw
      intro hd; simp [Entry.revive] at hd
    · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      rw [hout w hwk] at hsw
      have hE0 : ArmOK m1 E0 sl := (hi.armed w E0 sl h0 hsw).keep (hb := BlkLe.of_eq hblk) fun _ hd hos dep hdm => by
        have hdm' := List.mem_filter.mp hdm
        have hnm : dep.kind.isName = false := by simpa using hdm'.2
        have hdv : dep ∈ E0.vdeps := by unfold Entry.vdeps; exact List.mem_append_right _ hdm'.1
        have hnint : E0.ty ≠ .int := fun h => by have := hi.wf.view w E0 h0 hd; rw [h] at this; cases this
        have hrs := hi.dtorOut w E0 h0 hd hos (Or.inl hnint) (by simp [Stmt.spine, hwx, hwk]) dep hdv hnm
        simp only [Stmt.spine, List.mem_cons, not_or] at hrs
        obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor w E0 h0 hd hos (Or.inl hnint) dep hdv hnm
        exact (rootKeep_frame_sp hi.toMInv hanch hpin hF hEr hrs.2 hro (hout _ hrs.2) (BlkLe.of_eq hblk)).vkeep
          (BlkLe.of_eq hblk)
      rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
      · exact hE0.entry rfl rfl rfl (fun h => h) (fun d hd => (List.mem_filter.mp hd).1)
      · exact hE0
  · -- A3.1: an owned slot outside the frame is as it was, and so are the blocks
    by_cases hwk : w ∈ k.spine
    · rw [unwindCtx_sp hwk] at hw; cases hw
    by_cases hwx : w = x
    · rw [hwx, hux] at hw; cases hw
      rw [hwx, hsl] at hsw; cases hsw
      cases hT
      exact (hi.shares x Ex _ v0 hx hslm rfl rfl).of_blk hblk
    · obtain ⟨_, E0, h0, hc⟩ := unwindCtx_cases hw hwx
      rw [hout w hwk] at hsw
      have h := (hi.shares w E0 sl T h0 hsw hown hT).of_blk hblk
      rcases hc with ⟨_, rfl⟩ | ⟨_, rfl⟩
      · exact h
      · exact h
  · rw [hblk] at hk'
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k' bl hk'
    exact ⟨h1, h2.of_blk hblk, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.of_blk hblk⟩, h4⟩

/-- **What a panic leaves at a destructor's frame**, (A3.3) whatever lock
    payloads its unwinding gave back (`BlkBack`): the invariant over the
    unwound slots with the blocks as they were (`MInv.unwind0`), then grown
    to the blocks given back to (`MInv.grow`, `MInv.blocks_back`). -/
theorem MInv.unwind {m m1 : Mem} {Γ : Ctx} {F : List Var} {x : Var} {k : Stmt} {Ex : Entry} {v0 : Val}
    (hi : Inv m Γ F (.scope x k)) (hx : Γ x = some Ex) (hmo : Ex.mode = .own)
    (hfn : Ex.ty.hasFn = false) (hdbv : Ex.ty.holdsView = true → Ex.dbind = true) (hxk : x ∉ k.spine)
    (hout : ∀ v, v ∉ k.spine → m1.st v = m.st v) (hin : ∀ v ∈ k.spine, m1.st v = none)
    (hh1 : HeapOK m1) (hnv : m1.nv = m.nv) (hsl : m1.st x = some ⟨true, some v0⟩)
    (hkF : ∀ v ∈ k.spine, v ∉ F) (hblk : BlkBack m.blk m1.blk)
    (hS : ∀ d ∈ (Ex.revive x).vdeps, d.root ≠ x) (hds : DSelf Γ x) :
    MInv m1 (unwindCtx k.spine x Γ) := by
  have h0 : MInv { m1 with blk := m.blk } (unwindCtx k.spine x Γ) :=
    MInv.unwind0 (m1 := { m1 with blk := m.blk }) hi hx hmo hfn hdbv hxk hout hin (hi.heap.unback hh1 hblk)
      hnv hsl hkF rfl hS hds
  exact h0.grow rfl hh1 (Nat.le_refl _) hblk.1 (hi.toMInv.blocks_back hblk)

/-- What a panic leaves at a destructor's frame `x`: no binding `letd`
    made views `x` in memory (`dtorOut`), so `x`'s destructor may run and
    its scope end. -/
theorem Inv.unwind_dbind {m : Mem} {Γ : Ctx} {F : List Var} {x : Var} {k : Stmt} {Ex : Entry}
    (hi : Inv m Γ F (.scope x k)) (hx : Γ x = some Ex) (_hmo : Ex.mode = .own) (hxk : x ∉ k.spine) :
    DbindSafe (unwindCtx k.spine x Γ) x := by
  intro w E hw hd hos hn d hdd hnm hdx
  by_cases hwx : w = x
  · have hux : unwindCtx k.spine x Γ x = some (Ex.revive x) := by
      rw [unwindCtx_x hxk, hx]; rfl
    rw [hwx, hux] at hw; cases hw
    simp [Entry.revive] at hd
  · obtain ⟨hwk, E0, h0, hb, _, hmd, hty, hvd⟩ := unwindCtx_same hw hwx
    exact hi.dtorOut w E0 h0 (by rw [← hb]; exact hd) (by rw [← hmd]; exact hos)
      (by rw [← hty, ← hmd]; exact hn) (by simp [Stmt.spine, hwx, hwk]) d (by rw [← hvd]; exact hdd) hnm
      (by simp [Stmt.spine, hdx])

/-- ... and every one of them, outside the frame, is as it was. -/
theorem DKeep.unwind {Γ : Ctx} {sp : List Var} {x : Var} (b : List Var) (hb : ∀ v, v ∉ b → v ≠ x) :
    DKeep Γ (unwindCtx sp x Γ) b := by
  intro w E hw hd hos hn hws
  obtain ⟨_, E0, h0, hdb, _, hmd, hty, hvd⟩ := unwindCtx_same hw (hb w hws)
  exact ⟨E0, h0, by rw [← hdb]; exact hd, by rw [← hmd]; exact hos, by rw [← hty, ← hmd]; exact hn,
    fun d hdd _ => by rw [← hvd]; exact hdd⟩

/-- A destructor's call on `x`, from any context where `x` owns a value of a
    type that holds no views and holds nothing: the destructor lends, holds
    and stores nothing, so the call changes no binding, and `x`'s scope ends
    after it. -/
theorem dtorCall_typed {P : Prog} {m : Mem} {Γ0 : Ctx} {F : List Var} {x : Var} {f : Nat}
    {E : Entry} {fn : Fn} (hm : MInv m Γ0) (hx : Γ0 x = some E) (hmo : E.mode = .own)
    (hlive : E.live = true) (hnn : ∀ d ∈ E.vdeps, d.kind.isName = false) (hfn : P[f]? = some fn)
    (hps : fn.params = [(.inp, E.ty)])
    (hro : fn.resOwn = false) (hxF : x ∉ F) (hnF : m.nv ∉ F) (hpin : EndOK Γ0 x)
    (hnt : ¬ ThruFn P f) (hth : fn.thruOn = []) :
    StmtT P ξ Γ0 F (.scope x (.letcall m.nv f [x] .skip)) (exitScope x Γ0) := by
  have hos : E.mode.ownSlot = true := by rw [hmo]; rfl
  have hmr : m.st m.nv = none := by
    cases h : m.st m.nv with
    | none => rfl
    | some sl => exact absurd (hm.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
  have hrΓ : Γ0 m.nv = none := by
    have := hm.dom m.nv; rw [hmr] at this
    cases h : Γ0 m.nv <;> simp_all
  have hnd : nameDeps E.vdeps = [] := List.filter_eq_nil_iff.mpr fun d hd => by simp [hnn d hd]
  have hnm : mutNames Γ0 [x] = [] := by
    simp [mutNames, argNames, argE, hx, hnd]
  have hcall : CallT P Γ0 F f [x] (callRes Γ0 fn [x]) Γ0 := by
    refine ⟨fn, hfn, by simp [hps], fun i hi => ?_, fun d hd => ?_,
      CallDtorSafe.of_inp (by simp [hps]) hnm, rfl, (callPost_dtor hps hnm hth).symm,
      fun h => absurd h hnt, ThruCallOK.nil hth⟩
    · have hi0 : i = 0 := by simp [hps] at hi; omega
      subst hi0
      refine ⟨E, by simp [hx], hlive, ?_, fun h => ?_, fun h => ?_⟩
      · simp [hps, paramOK]
      · simp [hps, PMode.moves] at h
      · simp [hps] at h
    · rw [hnm] at hd; cases hd
  have hNoPinR : NoPin (setE Γ0 m.nv (callRes Γ0 fn [x])) m.nv := by
    intro p Ep hp hmp d hd _
    by_cases hpr : p = m.nv
    · subst hpr; simp [setE] at hp; subst hp; simp [callRes, resMode, hro] at hmp
    · simp only [setE, upd_ne _ _ hpr] at hp
      have hlt := hm.rootbLt p Ep hp hmp d.root (List.mem_map_of_mem hd)
      have hpn : p < m.nv := hm.nvSt p (by
        have := hm.dom p; rw [hp] at this; exact this.symm)
      intro h; rw [h] at hlt; exact absurd hpn (Nat.lt_asymm hlt)
  have hEndR : EndOK (setE Γ0 m.nv (callRes Γ0 fn [x])) m.nv :=
    ⟨hNoPinR, (DtorSafe.of_fresh hm.wf hrΓ _ _).setE_off rfl, (DbindSafe.of_fresh hm.wf hrΓ).setE_off rfl⟩
  have hlc := StmtT.letcall (P := P) (ξ := ξ.under x) (F := F) (x := m.nv) (f := f) (args := [x]) (s := .skip)
    rfl hrΓ hnF (hcall.back fun _ h => by rw [hfn] at h; cases h; exact hth) StmtT.skip hEndR
    (fun fn' hf' ho _ => by rw [hfn] at hf'; cases hf'; rw [hro] at ho; cases ho)
    (fun d hd => by rw [hnm] at hd; cases hd)
  rw [exitScope_setE_fresh hm.wf hrΓ] at hlc
  exact StmtT.scope ⟨E, hx, by simp [hmo]⟩ hxF hlc hpin

/-- `EndOK` reads an entry's type, mode, dependencies and whether it may run
    a destructor: a context whose entries are another's in these has it too. -/
theorem endOK_of_same {Γ Γ1 : Ctx} {y : Var}
    (h : ∀ v E1, Γ1 v = some E1 → ∃ E0, Γ v = some E0 ∧ E1.ty = E0.ty ∧ E1.mode = E0.mode ∧
      E1.vdeps = E0.vdeps ∧ (E1.dtor = true → E0.dtor = true) ∧ (E1.dbind = true → E0.dbind = true))
    (he : EndOK Γ y) : EndOK Γ1 y := by
  refine ⟨fun p E1 hp hm d hd hb => ?_, fun v E1 hv hdt hos => ?_, fun v E1 hv hdb hos hn d hd hnm => ?_⟩
  · obtain ⟨E0, h0, _, hmo, hvd, _, _⟩ := h p E1 hp
    exact he.1 p E0 h0 (hmo ▸ hm) d (hvd ▸ hd) hb
  · obtain ⟨E0, h0, hty, hmo, hvd, hd', _⟩ := h v E1 hv
    have := he.2.1 v E0 h0 (hd' hdt) (hmo ▸ hos)
    unfold hitsMem at this ⊢
    rw [hty, hmo, hvd]; exact this
  · obtain ⟨E0, h0, hty, hmo, hvd, _, hb'⟩ := h v E1 hv
    exact he.2.2 v E0 h0 (hb' hdb) (hmo ▸ hos) (by rw [← hty, ← hmo]; exact hn) d (hvd ▸ hd) hnm

/-- A fresh binding that runs no armed destructor and is no borrowed
    parameter may end where the context before it lets it. -/
theorem endOK_bind {Γ : Ctx} {y : Var} {E : Entry} (he : EndOK Γ y) (hy : Γ y = none)
    (hm : E.mode ≠ .rootb) (hd : E.dtor = false) (hb : E.dbind = false) : EndOK (setE Γ y E) y := by
  refine ⟨fun p E1 hp hm1 d hdd hbd => ?_, fun v E1 hv hdt hos => ?_, fun v E1 hv hdb hos hn d hdd hnm => ?_⟩
  · by_cases hpy : p = y
    · subst hpy; simp [setE] at hp; subst hp; exact absurd hm1 hm
    · rw [setE, upd_ne _ _ hpy] at hp; exact he.1 p E1 hp hm1 d hdd hbd
  · by_cases hvy : v = y
    · subst hvy; simp [setE] at hv; subst hv; rw [hd] at hdt; cases hdt
    · rw [setE, upd_ne _ _ hvy] at hv; exact he.2.1 v E1 hv hdt hos
  · by_cases hvy : v = y
    · subst hvy; simp [setE] at hv; subst hv; rw [hb] at hdb; cases hdb
    · rw [setE, upd_ne _ _ hvy] at hv; exact he.2.2 v E1 hv hdb hos hn d hdd hnm

/-- Agora #616: a struct's glue called on `x` at the end of its frame, from
    any context where `x` owns a value: the value moves into the glue (its
    parameter is `sink`), and `x`'s scope ends after it, moved out.  Agora
    #633: the value may hold views (of other bindings, in memory: `CallT`'s
    `sink` argument reaches nothing of itself), as any `sink` argument. -/
theorem glueCall_typed {P : Prog} {m : Mem} {Γ0 : Ctx} {F : List Var} {x : Var} {f : Nat}
    {E : Entry} {fn : Fn} (hm : MInv m Γ0) (hx : Γ0 x = some E) (hmo : E.mode = .own)
    (hlive : E.live = true) (hnn : ∀ d ∈ E.vdeps, d.kind.isName = false) (hself : x ∉ roots E.vdeps)
    (hfn : P[f]? = some fn)
    (hps : fn.params = [(.sink, E.ty)]) (hown : E.ty.owning = true)
    (hro : fn.resOwn = false) (hxF : x ∉ F) (hnF : m.nv ∉ F) (hpin : EndOK Γ0 x)
    (hthr : ThruFn P f → callR Γ0 [x] = []) :
    StmtT P ξ Γ0 F (.scope x (.letcall m.nv f [x] .skip)) (exitScope x Γ0) := by
  have hmr : m.st m.nv = none := by
    cases h : m.st m.nv with
    | none => rfl
    | some sl => exact absurd (hm.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
  have hrΓ : Γ0 m.nv = none := by
    have := hm.dom m.nv; rw [hmr] at this
    cases h : Γ0 m.nv <;> simp_all
  have hxr : m.nv ≠ x := fun h => by rw [h, hx] at hrΓ; cases hrΓ
  have hnd : nameDeps E.vdeps = [] := List.filter_eq_nil_iff.mpr fun d hd => by simp [hnn d hd]
  have hnm : mutNames Γ0 [x] = [] := by
    simp [mutNames, argNames, argE, hx, hnd]
  have hmem : x ∉ roots (memDeps E.vdeps) := fun h => hself (by
    simp only [roots, memDeps, List.mem_map, List.mem_filter] at h ⊢
    obtain ⟨d, ⟨hd, _⟩, hdx⟩ := h
    exact ⟨d, hd, hdx⟩)
  let Γp : Ctx := setE (kill .replace false x Γ0) x { E with live := false, dtor := false }
  have hpost : callPost Γ0 fn [x] = Γp := by
    simp [callPost, hnm, killNames, hps, callPostAux, argE, hx, Γp]
  have hcall : CallT P Γ0 F f [x] (callRes Γ0 fn [x]) Γp := by
    refine ⟨fn, hfn, by simp [hps], fun i hi => ?_, fun d hd => ?_, ?_, rfl, hpost.symm, fun ht => Or.inl (callR_regions_of_nil (hthr ht)),
      ThruCallOK.nil (Fn.thruOn_nil (by simp [hps]))⟩
    · have hi0 : i = 0 := by simp [hps] at hi; omega
      subst hi0
      refine ⟨E, by simp [hx], hlive, ?_, fun _ => ⟨by simpa using hxF, by simpa using hmem,
        fun _ => by simpa using hself, fun b hb => by simp [hps] at hb, fun j hj hne => ?_⟩,
        fun _ => by simpa using hpin.1⟩
      · simp [hps, paramOK, hmo, hown]
      · simp [hps] at hj; omega
    · rw [hnm] at hd; cases hd
    · refine ⟨fun i hi => ⟨fun _ => ?_, fun b hb => ?_⟩, fun d hd => ?_, fun i hi b hb => ?_⟩
      · have hi0 : i = 0 := by simp [hps] at hi; omega
        subst hi0; simpa using hpin.2.1
      · have hi0 : i = 0 := by simp [hps] at hi; omega
        subst hi0; simp [hps] at hb
      · rw [hnm] at hd; cases hd
      · have hi0 : i = 0 := by simp [hps] at hi; omega
        subst hi0; simp [hps] at hb
  have hwp : ∀ v Ev, Γp v = some Ev → Ev.live = true → (Ev.ty ≠ .int ∨ Ev.mode = .rootb) →
      m.nv ∉ roots Ev.vdeps := by
    intro v Ev hv hl hni hmem
    by_cases hvx : v = x
    · subst hvx; simp [Γp, setE] at hv; subst hv; simp at hl
    · simp only [Γp, setE, upd_ne _ _ hvx, A2.kill] at hv
      cases h0 : Γ0 v with
      | none => rw [h0] at hv; cases hv
      | some E0 =>
        rw [h0] at hv; simp only [Option.map_some, Option.some.injEq] at hv; subst hv
        have hl0 : E0.live = true := by
          unfold killE at hl; split at hl
          · simp at hl
          · exact hl
        rw [killE_ty, killE_mode] at hni; rw [killE_vdeps] at hmem
        obtain ⟨Er, hEr, _⟩ := hm.wf.live v E0 h0 hl0 hni _ hmem
        rw [hrΓ] at hEr; cases hEr
  have hrp : Γp m.nv = none := by simp [Γp, setE, upd_ne _ _ hxr, A2.kill, hrΓ]
  have hsame : ∀ v E1, Γp v = some E1 → ∃ E0, Γ0 v = some E0 ∧ E1.ty = E0.ty ∧ E1.mode = E0.mode ∧
      E1.vdeps = E0.vdeps ∧ (E1.dtor = true → E0.dtor = true) ∧ (E1.dbind = true → E0.dbind = true) := by
    intro v E1 hv1
    by_cases hvx : v = x
    · subst hvx
      simp [Γp, setE] at hv1; subst hv1
      exact ⟨E, hx, rfl, rfl, rfl, by simp, by simp⟩
    · simp only [Γp, setE, upd_ne _ _ hvx, A2.kill] at hv1
      cases h0 : Γ0 v with
      | none => rw [h0] at hv1; cases hv1
      | some E0 =>
        rw [h0] at hv1; simp only [Option.map_some, Option.some.injEq] at hv1; subst hv1
        refine ⟨E0, rfl, ?_, ?_, ?_, ?_, ?_⟩ <;> (unfold killE; split <;> first | rfl | exact id | simp [Entry.vdeps])
  have hNoPin0 : NoPin Γ0 m.nv := by
    intro p Ep hp hmp d hd _
    have hlt := hm.rootbLt p Ep hp hmp d.root (List.mem_map_of_mem hd)
    have hpn : p < m.nv := hm.nvSt p (by
      have := hm.dom p; rw [hp] at this; exact this.symm)
    intro h; rw [h] at hlt; exact absurd hpn (Nat.lt_asymm hlt)
  have hE0 : EndOK Γ0 m.nv := ⟨hNoPin0, DtorSafe.of_fresh hm.wf hrΓ _ _, DbindSafe.of_fresh hm.wf hrΓ⟩
  have hEndR : EndOK (setE Γp m.nv (callRes Γ0 fn [x])) m.nv :=
    endOK_bind (endOK_of_same hsame hE0) hrp (by simp [callRes, resMode, hro]) rfl rfl
  have hlc := StmtT.letcall (P := P) (ξ := ξ.under x) (F := F) (x := m.nv) (f := f) (args := [x]) (s := .skip)
    rfl hrΓ hnF (hcall.back fun _ h => by rw [hfn] at h; cases h; exact Fn.thruOn_nil (by simp [hps])) StmtT.skip hEndR
    (fun fn' hf' ho _ => by rw [hfn] at hf'; cases hf'; rw [hro] at ho; cases ho)
    (fun d hd => by rw [hnm] at hd; cases hd)
  rw [exitScope_setE_fresh' hwp hrp] at hlc
  have hsc := StmtT.scope ⟨E, hx, by simp [hmo]⟩ hxF hlc (endOK_of_same hsame hpin)
  have hex : exitScope x Γp = exitScope x Γ0 := by
    funext w
    by_cases hwx : w = x
    · subst hwx; simp [exitScope]
    · simp only [exitScope, upd_ne _ _ hwx, Γp, setE, A2.kill, Option.map_map]
      cases Γ0 w with
      | none => rfl
      | some E0 => simp [killE_idem]
  rw [hex] at hsc
  exact hsc

/-- **A panic stops at a destructor frame** (`Step.scopeDP`,
    `Step.scopeDPDrain`): the frame is left at its end, followed by the
    panic raised again, typed by the body's end.  Agora #803: stated apart
    from `preserve`'s `scopeD` case so the check-out's frame of a
    destructor payload that fails the give-back's check, which becomes one
    (`Step.scopeLPD`), shares it. -/
theorem pres_unwindD {P : Prog} {Γ Δ1 : Ctx} {F : List Var} {x : Var} {f : Nat} {k : Stmt}
    {Ex : Entry} {tx : Ty} (hx : Γ x = some Ex) (hmo : Ex.mode = .own) (htx : ScopeDTy f tx Ex.ty)
    (hhf : Ex.ty.hasFn = false) (hdtor : DropFnOK P f tx) (hstr : tx.isStruct = true)
    (hxF : x ∉ F) {ξb : Exits} (hs : StmtT P ξb Γ F k Δ1) (hpx : EndOK Δ1 x) (hKO : KeepOut Γ Δ1 k.spine)
    (hWd : CtxWF Δ1) (hNd : NameWF Δ1) (hFd : FreshOK Δ1) (hSd : NoSelfDep Δ1)
    (hdbv : Ex.ty.holdsView = true → Ex.dbind = true)
    (hself : DSelf Γ x) {m m' : Mem} (hiS : Inv m Γ F (.scope x k)) (hp : Step P m k (.panic m'))
    {v : Val} (hsl : m'.st x = some ⟨true, some v⟩) (Z : Var → List Var) (hz : HeldZ m Γ Z (.scope x k)) :
    ∃ Γ', StmtT P ξ Γ' F (.seq (.scopeD x f .skip) .panic) (exitScope x Δ1) ∧
      Inv m' Γ' F (.seq (.scopeD x f .skip) .panic) ∧ m.nv ≤ m'.nv ∧
      Keep Γ Γ' (.scope x k) (.seq (.scopeD x f .skip) .panic) ∧ Frz F m m' ∧
      ∃ Z', HeldZ m' Γ' Z' (.seq (.scopeD x f .skip) .panic) ∧ ZKeep Γ Z Z' ∧
        CallTy P Γ' (.scope x k) (.seq (.scopeD x f .skip) .panic) := by
  have hxsp : x ∉ k.spine := by
    have := hiS.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
  have hos : Ex.mode.ownSlot = true := by rw [hmo]; rfl
  have hux : unwindCtx k.spine x Γ x = some (Ex.revive x) := by
    rw [unwindCtx_x hxsp, hx]; rfl
  -- a borrowed parameter the unwind left is the old one, outside the frame
  have hrbU : ∀ p E, unwindCtx k.spine x Γ p = some E → E.mode = .rootb →
      p ≠ x ∧ p ∉ k.spine ∧ Γ p = some E := by
    intro p E hp hm
    have hpx : p ≠ x := fun h => by
      rw [h, hux] at hp; cases hp; simp [Entry.revive, hmo] at hm
    obtain ⟨hpk, E0, h0, hc⟩ := unwindCtx_cases hp hpx
    rcases hc with ⟨hh, rfl⟩ | ⟨_, rfl⟩
    · exfalso
      obtain ⟨r, hr, hrk⟩ := hh
      exact hiS.pinOut p E0 h0 hm (by simp [Stmt.spine, hpx, hpk]) r hr (by simp [Stmt.spine, hrk])
    · exact ⟨hpx, hpk, h0⟩
  have hdbU := hiS.unwind_dbind hx hmo hxsp
  -- the panic is raised again: the body's typing kept what the unwind kept
  have hpan : StmtT P ξ (exitScope x (unwindCtx k.spine x Γ)) F .panic (exitScope x Δ1) := by
    have hwk := (Weaker.refl hWd hNd).exitScope x hpx.2.2
    -- the body gave no `letd` binding outside it a view the unwind lost
    have hdk1 : DKeep Γ Δ1 k.spine := StmtT.dkeep hs (DtorOut.inner hiS.dtorOut hiS.dtorIn.1) hiS.dtorIn.2
    have hdkP : DKeep (exitScope x (unwindCtx k.spine x Γ)) (exitScope x Δ1) [] := by
      intro v E' hv hd hos hn _
      have hvx : v ≠ x := fun e => by subst e; simp [exitScope] at hv
      simp only [exitScope, upd_ne _ _ hvx, A2.kill] at hv
      obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hv
      have hvk : v ∉ k.spine := (hKO.2 v E1 h1).1
      obtain ⟨E0, h0, hd0, hos0, hn0, hs0⟩ := hdk1 v E1 h1 (by rwa [killE_dbind] at hd)
        (by rwa [killE_mode] at hos) (by rwa [killE_ty, killE_mode] at hn) hvk
      refine ⟨killE .replace false x (unwE k.spine E0), ?_, ?_, ?_, ?_, fun d hdd hnm => ?_⟩
      · simp only [exitScope, upd_ne _ _ hvx, A2.kill, unwindCtx_other hvk hvx, h0, Option.map_some]
      · rw [killE_dbind, unwE_dbind]; exact hd0
      · rw [killE_mode, unwE_mode]; exact hos0
      · rw [killE_ty, killE_mode, unwE_ty, unwE_mode]; exact hn0
      · rw [killE_vdeps, unwE_vdeps]; exact hs0 d (by rwa [killE_vdeps] at hdd) hnm
    -- ... and kept every `letd` binding outside it
    have hds1 : DStay Γ Δ1 k.spine := StmtT.dstay hs
    have hdsP : DStay (exitScope x (unwindCtx k.spine x Γ)) (exitScope x Δ1) [] := by
      intro v E' hv hd hos' _
      have hvx : v ≠ x := fun e => by subst e; simp [exitScope] at hv
      simp only [exitScope, upd_ne _ _ hvx, A2.kill] at hv
      obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hv
      obtain ⟨hvk, E0, h0, hb, _, hmd, _, _⟩ := unwindCtx_same h1 hvx
      obtain ⟨E2, h2, hd2, hos2⟩ := hds1 v E0 h0 (by rw [← hb]; rwa [killE_dbind] at hd)
        (by rw [← hmd]; rwa [killE_mode] at hos') hvk
      exact ⟨killE .replace false x E2, by simp [exitScope, upd_ne _ _ hvx, A2.kill, h2],
        by rw [killE_dbind]; exact hd2, by rw [killE_mode]; exact hos2⟩
    refine StmtT.panic hwk.2.1 hwk.names (fun v => ?_) (fun v E hv => ?_) hdkP hdsP (fun _ => FreshOK.exitScope hFd x)
      (fun _ => hSd.exitScope x)
    · by_cases hvx : v = x
      · rw [hvx]; simp [exitScope]
      · simp only [exitScope, upd_ne _ _ hvx, A2.kill, Option.isSome_map]
        by_cases hvk : v ∈ k.spine
        · rw [unwindCtx_sp hvk]
          cases hd : Δ1 v with
          | none => rfl
          | some Ed => exact absurd hvk (hKO.2 v Ed hd).1
        · rw [unwindCtx_other hvk hvx, Option.isSome_map]
          cases hg : Γ v with
          | none =>
            cases hd : Δ1 v with
            | none => rfl
            | some Ed =>
              obtain ⟨_, E0, h0⟩ := hKO.2 v Ed hd
              rw [hg] at h0; cases h0
          | some Eg =>
            obtain ⟨Ed, hd, _⟩ := hKO.1 v Eg hg hvk
            rw [hd]; rfl
    · have hvx : v ≠ x := fun h => by rw [h] at hv; simp [exitScope] at hv
      simp only [exitScope, upd_ne _ _ hvx, A2.kill] at hv
      obtain ⟨Ed, hd, rfl⟩ := Option.map_eq_some_iff.mp hv
      obtain ⟨hvk, Eg, hg⟩ := hKO.2 v Ed hd
      obtain ⟨Ed', hd', hmd, htd, hrbd⟩ := hKO.1 v Eg hg hvk
      rw [hd] at hd'; cases hd'
      have hu := unwindCtx_other (x := x) (Γ := Γ) hvk hvx
      rw [hg] at hu
      refine ⟨killE .replace false x (unwE k.spine Eg), ?_, ?_, ?_, ?_⟩
      · simp only [exitScope, upd_ne _ _ hvx, A2.kill, hu, Option.map_some]
      · rw [killE_mode, killE_mode, unwE_mode]; exact hmd
      · rw [killE_ty, killE_ty, unwE_ty]; exact htd
      · intro hfx
        -- a fixed entry here is a borrowed parameter (the invariant has no
        -- `inout` entry): the unwind and the body's typing both left it
        have hrb : Eg.mode = .rootb := by
          rcases hfx with h | ⟨b, h, _⟩
          · rw [killE_mode, unwE_mode] at h; exact h
          · rw [killE_mode, unwE_mode] at h; exact absurd h (hiS.noInout v Eg b hg)
        have hnh : ¬ HitsSp k.spine Eg := fun ⟨r, hr, hrk⟩ =>
          hiS.pinOut v Eg hg hrb (by simp [Stmt.spine, hvx, hvk]) r hr (by simp [Stmt.spine, hrk])
        rw [hrbd hrb, unwE_of_not hnh]
  -- A2-drop.3b: a panic stops at the frame (Agora #790: of any destructor
  -- value, not only a `Vec`'s): it is left at its end, then the panic goes on
  have hkn : k.spine.Nodup := by
    have := hiS.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.2
  obtain ⟨hout, hin, hh1, hc1, hnv1, _, hblk1⟩ := panic_unwind hp hiS.heap hiS.cover hkn
  have hkF : ∀ v ∈ k.spine, v ∉ F := hs.spine_F
  have hMu := MInv.unwind hiS hx hmo hhf hdbv hxsp hout hin hh1 hnv1 hsl hkF hblk1
    (revive_ne hiS.wf hx hos hself) hself
  have hpinU : EndOK (unwindCtx k.spine x Γ) x := by
    refine ⟨fun p E hp hm d hd _ hdx => ?_, DtorSafe.of_dbind hMu.wf hdbU _ _, hdbU⟩
    obtain ⟨hpx, hpk, h0⟩ := hrbU p E hp hm
    exact hiS.pinOut p E h0 hm (by simp [Stmt.spine, hpx, hpk]) d.root (List.mem_map_of_mem hd)
      (by simp [Stmt.spine, hdx])
  have hnint : Ex.ty ≠ .int := by rcases htx with h | ⟨n, h⟩ <;> rw [h] <;> simp
  have hdbh : Ex.dbind = true → Ex.ty.holdsView = true := fun h => hiS.wf.view x Ex hx h
  -- Agora #782: the binding, revived for the drain, stays armed if
  -- `letd`'s: the elements still to drain hold what it views
  have hMu' : MInv m' (setE (unwindCtx k.spine x Γ) x (Ex.reviveD x)) := hMu.reviveD hux hos hdbh
  have hEaway : ∀ d ∈ (Ex.reviveD x).vdeps, d.kind.isName = false → d.root ≠ x :=
    reviveD_away hos fun hdb => hself Ex hx hdb hos (Or.inl hnint)
  have hUx : ∀ w E, setE (unwindCtx k.spine x Γ) x (Ex.reviveD x) w = some E → w ≠ x →
      unwindCtx k.spine x Γ w = some E := fun w E h hwx => by
    simpa [setE, upd_ne _ _ hwx] using h
  have hrbU' : ∀ p E, setE (unwindCtx k.spine x Γ) x (Ex.reviveD x) p = some E → E.mode = .rootb →
      p ≠ x ∧ p ∉ k.spine ∧ Γ p = some E := by
    intro p E hp hm
    have hpx : p ≠ x := fun h => by
      subst h; simp [setE] at hp; subst hp; simp [Entry.reviveD, Entry.revive, hmo] at hm
    exact hrbU p E (hUx p E hp hpx) hm
  have hpinU' : EndOK (setE (unwindCtx k.spine x Γ) x (Ex.reviveD x)) x := by
    refine ⟨fun p E hp hm => ?_, hpinU.2.1.setE_away hEaway, hpinU.2.2.setE_away hEaway⟩
    have hpx := (hrbU' p E hp hm).1
    exact hpinU.1 p E (hUx p E hp hpx) hm
  have hsc : StmtT P ξ (setE (unwindCtx k.spine x Γ) x (Ex.reviveD x)) F (.scopeD x f .skip)
      (exitScope x (unwindCtx k.spine x Γ)) := by
    have h0 := StmtT.scopeD (P := P) (ξ := ξ) (F := F) (f := f)
      ⟨Ex.reviveD x, tx, by simp [setE], hmo, htx, hhf, hdtor, hstr⟩ hxF StmtT.skip hpinU'
      ⟨fun v E hv _ => ⟨E, hv, rfl, rfl, fun _ => rfl⟩, fun v E' hv => ⟨by simp [Stmt.spine], E', hv⟩⟩
      hMu'.wf hMu'.names (fun E hE hv => by
        simp only [setE, upd_same, Option.some.injEq] at hE; subst hE; exact hdbv hv)
      (fun E hE _ _ _ d hd hnm => by
        simp only [setE, upd_same, Option.some.injEq] at hE; subst hE; exact hEaway d hd hnm)
      hMu'.fresh hMu'.noSelf.noSelfDep
    rwa [exitScope_setE_over] at h0
  refine ⟨setE (unwindCtx k.spine x Γ) x (Ex.reviveD x), StmtT.seq rfl hsc hpan, ?_,
    by show m.nv ≤ m'.nv; rw [hnv1]; exact Nat.le_refl _,
    ⟨?_, ?_, (DKeep.unwind _ fun w hw h => hw (by simp [Stmt.spine, h])).setE
      fun _ _ _ h => absurd (by simp [Stmt.spine]) h⟩, ?_, Z, ?_, ZKeep.refl _ _,
      trivial⟩
  rotate_right
  · -- (AGORA-937 B4: the panicking step writes no slot, `Step.panic_st`; the
    -- unwound context's borrowed parameters are old ones, off the body's spine)
    refine
      { caps := fun q E hq hmq w hW => ?_
        reach := fun q E hq hmq w hw => ?_
        bound := fun q E hq hmq w hw => ?_
        frames := fun x0 m0 b0 h => by simp [Stmt.catchFrames] at h }
    · obtain ⟨_, _, h0⟩ := hrbU' q E hq hmq
      exact (hz.caps q E h0 hmq w hW).of_shrink hp.panic_st
    · obtain ⟨hqx, hqk, h0⟩ := hrbU' q E hq hmq
      have hqs : q ∉ (Stmt.seq (.scopeD x f .skip) .panic).spine := by simp [Stmt.spine, hqx]
      rw [Stmt.under_off hqs] at hw
      simp [Stmt.killVars] at hw
      subst hw
      exact hz.reach q E h0 hmq _ (by simp [Stmt.under, hqk, Stmt.killVars])
    · obtain ⟨_, _, h0⟩ := hrbU' q E hq hmq
      rw [hnv1]; exact hz.bound q E h0 hmq w hw
  · exact
    { toMInv := hMu'
      nvS := fun w hw => by
        simp only [Stmt.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hw
        have hxl : x < m'.nv := by rw [hnv1]; exact hiS.nvS x (by simp [Stmt.vars])
        rw [hw]; exact hxl
      nvF := fun w hw => by
        show w < m'.nv; rw [hnv1]; exact hiS.nvF w hw
      anch := fun p E hp hm _ => by
        obtain ⟨hpx, hpk, h0⟩ := hrbU' p E hp hm
        refine ((hiS.anch p E h0 hm (by simp [Stmt.spine, hpx, hpk])).of_tyV fun r Er hr hrV => ?_).anti
          fun v hv => ?_
        · -- AGORA-937 (B2): a held anchor's root is none of the statement's
          -- variables, so neither an unwound scope nor the frame
          have hrk : r ∉ k.spine := fun h => hrV (by simp [Stmt.killVars, Stmt.spine_sub_killVars k r h])
          have hrx : r ≠ x := fun h => hrV (by simp [Stmt.killVars, h])
          refine ⟨unwE k.spine Er, by simp [setE, upd_ne _ _ hrx, unwindCtx_other hrk hrx, hr], ?_⟩
          unfold unwE; split <;> rfl
        · simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv
          simp [Stmt.killVars, hv]
      spineNd := by simp [Stmt.spine]
      spineDom := fun w hw => by
        simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at hw
        rw [hw]; exact ⟨Ex.reviveD x, by simp [setE]⟩
      catchOK := by simp [CatchOK]
      cover := hc1
      pinOut := fun p E hp hm _ r hr hrs => by
        obtain ⟨hpx, hpk, h0⟩ := hrbU' p E hp hm
        simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at hrs
        exact hiS.pinOut p E h0 hm (by simp [Stmt.spine, hpx, hpk]) r hr (by simp [Stmt.spine, hrs])
      pinIn := trivial
      dtorOut := fun w E hw hd hos hn _ d hdd hnm hrs =>
        hpinU'.2.2 w E hw hd hos hn d hdd hnm (by simpa [Stmt.spine] using hrs)
      dtorIn := ⟨fun _ _ _ _ _ _ _ _ => by simp [Stmt.spine], trivial⟩ }
  · intro w E hw hws
    have hwx : w ≠ x := fun h => hws (by simp [Stmt.spine, h])
    have hwk : w ∉ k.spine := fun h => hws (by simp [Stmt.spine, h])
    refine ⟨by simp [Stmt.spine, hwx], ?_⟩
    rw [show setE (unwindCtx k.spine x Γ) x (Ex.reviveD x) w = unwindCtx k.spine x Γ w from by
      simp [setE, upd_ne _ _ hwx]]
    rw [unwindCtx_other hwk hwx, hw]
    refine ⟨_, rfl, unwE_mode .., unwE_ty .., fun hrb => ?_⟩
    have hnh : ¬ HitsSp k.spine E := fun ⟨r, hr, hrk⟩ =>
      hiS.pinOut w E hw hrb (by simp [Stmt.spine, hwx, hwk]) r hr (by simp [Stmt.spine, hrk])
    exact unwE_of_not hnh
  · intro w E' hw hws
    have hwx : w ≠ x := fun h => hws (by simp [Stmt.spine, h])
    obtain ⟨hwk, E0, h0, _⟩ := unwindCtx_cases (hUx w E' hw hwx) hwx
    exact ⟨by simp [Stmt.spine, hwx, hwk], E0, h0⟩
  · intro w hw
    show m'.st w = m.st w
    exact hout w (fun h => hkF w h hw)

/-! ### Agora #871: the frames an exit leaves

An exit is taken from the block it leaves (`Step.blockExit`): the scopes
between are left behind as their own ends (`ExitAt`).  Those are typed from
the block's context, and end at a context the exit's target takes it from
(`ExitAt.typed`): for a block's `exit 0`, one weaker than the block's end. -/

theorem Exits.up_weaker {ξ : Exits} {n : Nat} {Γ Γ0 : Ctx} (hw : Weaker Γ Γ0) (h : ξ.up n Γ0) :
    ξ.up n Γ := by
  rcases h with h | ⟨Γ1, hw1, h⟩
  · exact Or.inr ⟨Γ0, hw, h⟩
  · exact Or.inr ⟨Γ1, hw.trans hw1, h⟩

/-- An exit of a scope's body is taken where the scope may end, and goes on
    from the scope's end. -/
theorem Exits.under_up {ξ : Exits} {x : Var} {n : Nat} {Γ : Ctx} (h : (ξ.under x).up n Γ) :
    EndOK Γ x ∧ ξ.up n (exitScope x Γ) := by
  rcases h with ⟨he, h⟩ | ⟨Γ0, hw, he, h⟩
  · exact ⟨he, Or.inl h⟩
  · exact ⟨he.weaker hw, Or.inr ⟨_, hw.exitScope x he.2.2, h⟩⟩

/-- ... and of a destructor frame's body, where its binding is `letd`'s if
    its type holds views. -/
theorem Exits.underD_up {ξ : Exits} {x : Var} {n : Nat} {Γ : Ctx} (h : (ξ.underD x).up n Γ) :
    EndOK Γ x ∧ (∀ E, Γ x = some E → E.ty.holdsView = true → E.dbind = true) ∧
      ξ.up n (exitScope x Γ) := by
  rcases h with ⟨he, hd, h⟩ | ⟨Γ0, hw, he, hd, h⟩
  · exact ⟨he, fun E hE => (hd E hE).2, Or.inl h⟩
  · refine ⟨he.weaker hw, fun E hE hv => ?_, Or.inr ⟨_, hw.exitScope x he.2.2, h⟩⟩
    obtain ⟨E0, h0, hwe⟩ := hw.get hE
    rw [← hwe.dbind]; exact (hd E0 h0).2 (by rw [hwe.ty]; exact hv)

/-- AGORA-1058: an exit of an element frame's body is taken where the
    element may go back, and goes on from where that leaves. -/
theorem Exits.give_up {P : Prog} {ξ : Exits} {F : List Var} {v x : Var} {n : Nat} {Γ : Ctx}
    (hwf : CtxWF Γ) (hnm : NameWF Γ) (h : (ξ.give F v x).up n Γ) :
    ∃ Δ, StmtT P .none Γ F (.push v x) Δ ∧ NoIdx Δ v ∧ ξ.up n Δ := by
  rcases h with ⟨Δ0, Δ, hp, ho, hn, hu⟩ | ⟨Γ0, hw, Δ0, Δ, hp, ho, hn, hu⟩
  · exact ⟨Δ, hp.stmt.weakenOut hwf hnm ho, hn, hu⟩
  · exact ⟨Δ, StmtT.sub hw hp.stmt ho, hn, hu⟩

theorem KeepOut.trans0 {Γ Γ1 Δ : Ctx} {sp : List Var} (h1 : KeepOut Γ Γ1 sp) (h2 : KeepOut Γ1 Δ []) :
    KeepOut Γ Δ sp := by
  refine ⟨fun v E hv hvs => ?_, fun v E' hv => ?_⟩
  · obtain ⟨E1, he1, hm1, ht1, hr1⟩ := h1.1 v E hv hvs
    obtain ⟨E', he', hm', ht', hr'⟩ := h2.1 v E1 he1 (by simp)
    exact ⟨E', he', hm'.trans hm1, ht'.trans ht1, fun hr => by
      have := hr1 hr; subst this; exact hr' hr⟩
  · obtain ⟨_, E1, he1⟩ := h2.2 v E' hv
    exact h1.2 v E1 he1

/-- A block's `exit (n + 1)` is the block's own `exit n`. -/
theorem Exits.blk_up {ξ : Exits} {Δ : Ctx} {n : Nat} {Γ : Ctx} (h : (ξ.blk Δ).up (n + 1) Γ) :
    ξ.up n Γ := h

/-- A block's `exit 0` reaches its end. -/
theorem Exits.blk_up0 {ξ : Exits} {Δ Γ : Ctx} (h : (ξ.blk Δ).up 0 Γ) : Γ = Δ ∨ Weaker Γ Δ := by
  rcases h with h | ⟨Γ0, hw, h⟩
  · exact h
  · rcases h with rfl | h
    · exact Or.inr hw
    · exact Or.inr (hw.trans h)

/-- No exit leaves a statement typed under `Exits.none`. -/
theorem Exits.none_up {n : Nat} {Γ : Ctx} (h : Exits.none.up n Γ) : False := by
  rcases h with h | ⟨_, _, h⟩ <;> exact h

theorem KeepOut.refl0 (Γ : Ctx) : KeepOut Γ Γ [] :=
  ⟨fun _ E hv _ => ⟨E, hv, rfl, rfl, fun _ => rfl⟩, fun _ E' hv => ⟨by simp, E', hv⟩⟩

theorem KeepOut.weaker_left {Γ Γ0 Δ : Ctx} {sp : List Var} (hw : Weaker Γ Γ0) (h : KeepOut Γ0 Δ sp) :
    KeepOut Γ Δ sp := by
  refine ⟨fun v E hv hs => ?_, fun v E' hv => ?_⟩
  · obtain ⟨E0, h0, hwe⟩ := hw.get hv
    obtain ⟨E', h', hm, ht, hrb⟩ := h.1 v E0 h0 hs
    refine ⟨E', h', by rw [hm, hwe.mode], by rw [ht, hwe.ty], fun hr => ?_⟩
    have he0 : E0 = E := hwe.fixed (Or.inl hr)
    subst he0; exact hrb hr
  · obtain ⟨hs, E0, h0⟩ := h.2 v E' hv
    obtain ⟨E, hE, _⟩ := hw.get' h0
    exact ⟨hs, E, hE⟩

/-- What the end of a scope an exit leaves keeps: the context well-formed,
    and every binding outside the frames as it was (a borrowed parameter's
    entry too: no scope inside its call ends what it borrows). -/
theorem exit_post {k e0 : Stmt} {n : Nat} (hs : ExitAt k n e0) {Γ Γp : Ctx} {F : List Var} {x : Var}
    {Ex : Entry} (hx : Γ x = some Ex) (hxF : x ∉ F) (h3 : CtxWF Γp)
    (h4 : NameWF Γp) (h5 : KeepOut Γ Γp e0.spine) (hend : EndOK Γp x)
    {Γ0 : Ctx} {V : List Var}
    (hanchk : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → AnchoredS Γ0 E F V) (hxV : x ∈ V) :
    CtxWF (exitScope x Γp) ∧ NameWF (exitScope x Γp) ∧ KeepOut Γ (exitScope x Γp) (x :: e0.spine) := by
  have hwk := (Weaker.refl h3 h4).exitScope x hend.2.2
  have hanchPF : ∀ p E, Γp p = some E → E.mode = .rootb → AnchoredS Γ0 E F V := fun p E hp hm => by
    obtain ⟨hps, E0, h0⟩ := h5.2 p E hp
    obtain ⟨E', h', hm', _, hrb⟩ := h5.1 p E0 h0 hps
    rw [hp] at h'; cases h'
    have hm0 : E0.mode = .rootb := by rw [← hm']; exact hm
    rw [hrb hm0]
    exact hanchk p E0 h0 hm0 (by rw [← hs.spine]; exact hps)
  have hanchP : RootbAnch Γp F := fun p E hp hm => (hanchPF p E hp hm).toH
  refine ⟨hwk.2.1, hwk.names, fun v E hv hvs => ?_, fun v E' hv => ?_⟩
  · simp only [List.mem_cons, not_or] at hvs
    obtain ⟨hvx, hvs'⟩ := hvs
    obtain ⟨E', h', hm, ht, hrb⟩ := h5.1 v E hv hvs'
    refine ⟨killE .replace false x E', by simp [exitScope, upd_ne _ _ hvx, A2.kill, h'],
      by rw [killE_mode, hm], by rw [killE_ty, ht], fun hr => ?_⟩
    have hr' : E'.mode = .rootb := by rw [hm]; exact hr
    rw [killE_rootb hanchP hxF _ _ (hend.1.kills _ _) (HeldSpared.of_none (NoHeld.of_anchS0 hanchPF hxV hxF) _ _) h' hr']
    exact hrb hr
  · have hvx : v ≠ x := fun h => by subst h; simp [exitScope] at hv
    simp only [exitScope, upd_ne _ _ hvx, A2.kill] at hv
    obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hv
    obtain ⟨hs1, E0, h0⟩ := h5.2 v E1 h1
    exact ⟨by simp only [List.mem_cons, not_or]; exact ⟨hvx, hs1⟩, E0, h0⟩

/-- **The frames an exit leaves are typed**: from the context of the
    statement it is taken in, to one its target takes it from, keeping the
    bindings outside them. -/
theorem ExitAt.typed {P : Prog} (hsk : SrcCase P) {ξ : Exits} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) :
    ∀ {n : Nat} {e : Stmt} {Γ0 : Ctx} {V : List Var}, ExitAt s n e → CtxWF Γ → NameWF Γ → FreshOK Γ →
      NoSelfDep Γ →
      (∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → AnchoredS Γ0 E F V) →
      -- (AGORA-1058: the anchors' context has the bindings of the statement's,
      -- with their types: an element's give-back is typed where the exit leaves)
      (∀ v E0, Γ0 v = some E0 → ∃ E, Γ v = some E ∧ E.ty = E0.ty) →
      (∀ v ∈ s.killVars, v ∈ V) → ∀ ξ0 : Exits,
      ∃ Γp, StmtT P ξ0 Γ F e Γp ∧ ξ.up n Γp ∧ CtxWF Γp ∧ NameWF Γp ∧ KeepOut Γ Γp e.spine ∧ FreshOK Γp ∧
        NoSelfDep Γp := by
  induction ht with
  | sub hw0 _ _ ih =>
    intro n e Γ0 V he _ _ hf hsd hanch hty0 hV ξ0
    have hanch0 : ∀ p E, _ = some E → E.mode = .rootb → p ∉ _ → AnchoredS Γ0 E _ V := fun p E0 hp hm hps => by
      obtain ⟨E, hE, hwe⟩ := hw0.get' hp
      have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
      have he0 : E0 = E := hwe.fixed (Or.inl hm')
      subst he0; exact hanch p E0 hE hm' hps
    have hty1 : ∀ v E0, Γ0 v = some E0 → ∃ E : Entry, _ = some E ∧ E.ty = E0.ty := fun v E0 h0 => by
      obtain ⟨E, hE, hty⟩ := hty0 v E0 h0
      obtain ⟨E', hE', hwe⟩ := hw0.get hE
      exact ⟨E', hE', hwe.ty.trans hty⟩
    obtain ⟨Γp, h1, h2, h3, h4, h5, h6, h7⟩ := ih he hw0.wf hw0.names (hf.weaker hw0) (hw0.noSelfDep hsd)
      hanch0 hty1 hV ξ0
    exact ⟨Γp, h1.weakenIn hw0, Exits.up_weaker (Weaker.refl h3 h4) h2, h3, h4, h5.weaker_left hw0, h6, h7⟩
  | exit hup _ _ _ _ _ _ =>
    intro n e Γ0 V he hw hn hf hsd _ _ _ ξ0
    cases he
    exact ⟨_, StmtT.skip, hup, hw, hn, KeepOut.refl0 _, hf, hsd⟩
  | seq _ _ _ iha _ =>
    intro n e Γ0 V he hw hn hf hsd hanch hty0 hV ξ0
    cases he with
    | seq ha => exact iha ha hw hn hf hsd hanch hty0 (fun v h => hV v (by simp [Stmt.killVars, h])) ξ0
  | block _ ih =>
    intro n e Γ0 V he hw hn hf hsd hanch hty0 hV ξ0
    cases he with
    | block hs =>
      obtain ⟨Γp, h1, h2, h3, h4, h5, h6, h7⟩ := ih hs hw hn hf hsd hanch hty0 hV ξ0
      exact ⟨Γp, h1, Exits.blk_up h2, h3, h4, h5, h6, h7⟩
  | @scope ξ Γ Δ1 F x k hxE hxF _ _ ih =>
    intro n e Γ0 V he hw hn hf hsd hanch hty0 hV ξ0
    cases he with
    | @scope _ _ e0 _ hs =>
      obtain ⟨Ex, hx, hnrb⟩ := hxE
      have hanchk : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → AnchoredS Γ0 E F V :=
        fun p E hp hm hps => hanch p E hp hm (by
          simp only [Stmt.spine, List.mem_cons, not_or]
          refine ⟨fun h => ?_, hps⟩
          subst h; rw [hx] at hp; cases hp; exact hnrb hm)
      obtain ⟨Γp, h1, h2, h3, h4, h5, h6, h7⟩ := ih hs hw hn hf hsd hanchk hty0 (fun v h => hV v (by simp [Stmt.killVars, h])) (ξ0.under x)
      obtain ⟨hend, hup⟩ := Exits.under_up h2
      obtain ⟨q1, q2, q3⟩ := exit_post hs hx hxF h3 h4 h5 hend hanchk (hV x (by simp [Stmt.killVars]))
      exact ⟨_, StmtT.scope ⟨Ex, hx, hnrb⟩ hxF h1 hend, hup, q1, q2, q3, FreshOK.exitScope h6 x, h7.exitScope x⟩
  | @scopeD ξ Γ Δ1 F x f k hxE hxF _ _ _ _ _ _ hself hfd _ ih =>
    intro n e Γ0 V he hw hn hf hsd hanch hty0 hV ξ0
    cases he with
    | @scopeD _ _ _ e0 _ hs =>
      obtain ⟨Ex, tx, hx, hmo, hrest⟩ := hxE
      have hnrb : Ex.mode ≠ .rootb := by rw [hmo]; simp
      have hanchk : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → AnchoredS Γ0 E F V :=
        fun p E hp hm hps => hanch p E hp hm (by
          simp only [Stmt.spine, List.mem_cons, not_or]
          refine ⟨fun h => ?_, hps⟩
          subst h; rw [hx] at hp; cases hp; exact hnrb hm)
      obtain ⟨Γp, h1, h2, h3, h4, h5, h6, h7⟩ := ih hs hw hn hf hsd hanchk hty0 (fun v h => hV v (by simp [Stmt.killVars, h])) (ξ0.underD x)
      obtain ⟨hend, hdb, hup⟩ := Exits.underD_up h2
      obtain ⟨q1, q2, q3⟩ := exit_post hs hx hxF h3 h4 h5 hend hanchk (hV x (by simp [Stmt.killVars]))
      exact ⟨_, StmtT.scopeD ⟨Ex, tx, hx, hmo, hrest⟩ hxF h1 hend h5 h3 h4 hdb hself h6 h7, hup,
        q1, q2, q3, FreshOK.exitScope h6 x, h7.exitScope x⟩
  | @give ξ Γ Δ1 Δ F w x k0 k hwF _ _ _ ih _ =>
    -- AGORA-1058: the frame is left around the frames inside; where they end,
    -- the element goes back (`Exits.give`), typed as a source push
    intro n e Γ0 V he hw hn hf hsd hanch hty0 hV ξ0
    cases he with
    | @give _ _ _ _ e0 _ hs =>
      obtain ⟨Γp, h1, h2, h3, h4, h5, h6, h7⟩ := ih hs hw hn hf hsd hanch hty0
        (fun v h => hV v (by simp [Stmt.killVars, h])) (ξ0.give F w x)
      obtain ⟨Δe, hpu, hnix, hup⟩ := Exits.give_up (P := P) h3 h4 h2
      have hanchP : RootbAnchRS Γp F (Stmt.push w x).killVars := by
        refine RootbAnchS.toRS fun p E hp hm d hd hb => ?_
        obtain ⟨hps, E0, h0⟩ := h5.2 p E hp
        obtain ⟨E', h', hm', _, hrb⟩ := h5.1 p E0 h0 hps
        rw [hp] at h'; cases h'
        have hm0 : E0.mode = .rootb := by rw [← hm']; exact hm
        have hEE : E = E0 := hrb hm0
        subst hEE
        rcases hanch p E h0 hm (by show p ∉ k.spine; rw [← hs.spine]; exact hps) d hd hb with hF | ⟨ha, hnV, Er, hEr, hhv⟩
        · exact Or.inl hF
        · obtain ⟨E1, hE1, hty1⟩ := hty0 _ _ hEr
          have hrs : d.root ∉ e0.spine := fun hin => hnV (hV _ (by
            rw [hs.spine] at hin
            simp [Stmt.killVars, Stmt.spine_sub_killVars _ _ hin]))
          obtain ⟨E2, hE2, _, hty2, _⟩ := h5.1 _ E1 hE1 hrs
          refine Or.inr ⟨ha, fun hin => hnV (hV _ ?_), E2, hE2, by rw [hty2, hty1]; exact hhv⟩
          simp only [Stmt.killVars, List.mem_cons, List.not_mem_nil, or_false] at hin ⊢
          rcases hin with h | h
          · exact Or.inl h
          · exact Or.inr (Or.inl h)
      obtain ⟨hKO, hWd, hNd, hFd, hSd⟩ := hsk hpu rfl hanchP h3 h4 h6 h7
      exact ⟨Δe, StmtT.give hwF h1 hpu hnix, hup, hWd, hNd, h5.trans0 hKO, hFd, hSd⟩
  | _ => intro n e Γ0 V he; cases he

/-- A weaker context's borrowed parameters are the context's, with the same
    (fixed) entries. -/
theorem Weaker.rootb_eq {Γ Γ' : Ctx} (hw : Weaker Γ Γ') :
    ∀ p E', Γ' p = some E' → E'.mode = .rootb → Γ p = some E' := fun p E' hp hm => by
  obtain ⟨E, hE, hwe⟩ := hw.get' hp
  have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
  rw [hwe.fixed (Or.inl hm')]; exact hE

theorem Weaker.rootb_fwd {Γ Γ' : Ctx} (hw : Weaker Γ Γ') :
    ∀ p E, Γ p = some E → E.mode = .rootb → ∃ E', Γ' p = some E' ∧ E'.mode = .rootb := fun p E hp hm => by
  obtain ⟨E', h', hwe⟩ := hw.get hp
  exact ⟨E', h', by rw [hwe.mode]; exact hm⟩

/-- AGORA-1173: `Γ'` has `Γ`'s shape: the same bindings, of the same modes,
    types and `letd` marks, the same borrowed parameters, and its `letd`
    owners view in memory no more than `Γ`'s. What the invariant asks beyond
    the store's own facts (`MInv`) reads no more than that. -/
structure SameShape (Γ Γ' : Ctx) : Prop where
  get : ∀ v E', Γ' v = some E' → ∃ E, Γ v = some E ∧ E'.mode = E.mode ∧ E'.ty = E.ty ∧
    E'.dbind = E.dbind ∧ (E.mode = .rootb → E' = E) ∧
    (E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E'.vdeps, d.kind.isName = false → d ∈ E.vdeps)
  back : ∀ v E, Γ v = some E → ∃ E', Γ' v = some E'

theorem SameShape.rootb {Γ Γ' : Ctx} (h : SameShape Γ Γ') :
    ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E := fun p E hp hm => by
  obtain ⟨E0, h0, hm', _, _, hrb, _⟩ := h.get p E hp
  rw [hrb (by rw [← hm']; exact hm)]; exact h0

theorem SameShape.ty {Γ Γ' : Ctx} (h : SameShape Γ Γ') :
    ∀ r Er, Γ r = some Er → ∃ Er', Γ' r = some Er' ∧ Er'.ty = Er.ty := fun r Er hr => by
  obtain ⟨Er', h'⟩ := h.back r Er hr
  obtain ⟨E0, h0, _, ht, _⟩ := h.get r Er' h'
  rw [hr] at h0; cases h0; exact ⟨Er', h', ht⟩

theorem SameShape.dkeep {Γ Γ' : Ctx} (h : SameShape Γ Γ') (sp : List Var) : DKeep Γ Γ' sp :=
  fun v E' hv hd hos hn _ => by
    obtain ⟨E, hE, hm, ht, hdb, _, hdd⟩ := h.get v E' hv
    have hd0 : E.dbind = true := by rw [← hdb]; exact hd
    have hos0 : E.mode.ownSlot = true := by rw [← hm]; exact hos
    have hn0 : E.ty ≠ .int ∨ E.mode = .rootb := by rw [← ht, ← hm]; exact hn
    exact ⟨E, hE, hd0, hos0, hn0, hdd hd0 hos0 hn0⟩

/-- AGORA-1173: the invariant moves to a context of the same shape that the
    store's own facts hold of. -/
theorem Inv.reshape {m : Mem} {Γ Γ' : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s)
    (hm : MInv m Γ') (h : SameShape Γ Γ') : Inv m Γ' F s where
  toMInv := hm
  nvS := hi.nvS
  nvF := hi.nvF
  anch p E hp hrm hps := (hi.anch p E (h.rootb p E hp hrm) hrm hps).of_ty h.ty
  spineNd := hi.spineNd
  spineDom v hv := by
    obtain ⟨E, hE⟩ := hi.spineDom v hv
    exact h.back v E hE
  catchOK := hi.catchOK
  cover := hi.cover
  pinOut p E hp hrm hps := hi.pinOut p E (h.rootb p E hp hrm) hrm hps
  pinIn := hi.pinIn.of_rootb h.rootb
  dtorOut v E' hv hd hos hn hvs d hdd hnm := by
    obtain ⟨E, hE, hd0, hos0, hn0, hsub⟩ := h.dkeep [] v E' hv hd hos hn (by simp)
    exact hi.dtorOut v E hE hd0 hos0 hn0 hvs d (hsub d hdd hnm) hnm
  dtorIn := hi.dtorIn.of_dbind fun v E' hv hd hos hn => h.dkeep [] v E' hv hd hos hn (by simp)

/-- ... and so does what a step keeps of the context before it. -/
theorem Keep.reshape {Γ0 Γ Γ' : Ctx} {s s' : Stmt} (hk : Keep Γ0 Γ s s') (h : SameShape Γ Γ') :
    Keep Γ0 Γ' s s' := by
  refine ⟨fun v E hv hs => ?_, fun v E' hv hs => ?_, hk.2.2.trans (h.dkeep _) fun _ h => h⟩
  · obtain ⟨hs', E1, h1, hm1, ht1, hrb1⟩ := hk.1 v E hv hs
    obtain ⟨E2, h2⟩ := h.back v E1 h1
    obtain ⟨E3, h3, hm, ht, _, hrb, _⟩ := h.get v E2 h2
    rw [h1] at h3; cases h3
    refine ⟨hs', E2, h2, hm.trans hm1, ht.trans ht1, fun hr => ?_⟩
    rw [hrb (by rw [hm1]; exact hr), hrb1 hr]
  · obtain ⟨E, hE, _⟩ := h.get v E' hv
    exact hk.2.1 v E hE hs

/-- AGORA-1173: the context `letk` binds has the shape of the one the
    move-and-kill typing would (`RhsT.pair`): the kill changes no borrowed
    parameter (`hrb`), and no `letd` owner views `y` in memory (`DbindSafe`). -/
theorem SameShape.keepB {Γ K : Ctx} {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty} {H : List Dep} {hf : Bool}
    (hK : KillCtx Γ K ys) (hxy : x ∉ ys)
    (hds : ∀ w ∈ ys, DbindSafe Γ w) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hrb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → K p = some Ep) :
    SameShape (setE K x (keepEB Ey tz H hf)) (keepCtxB ys x Γ Ey tz H hf) := by
  have hkE : ∀ E0 E : Entry, KilledFrom ys E0 E → E.ty = E0.ty ∧ E.mode = E0.mode ∧
      E.dbind = E0.dbind ∧ E.vdeps = E0.vdeps := by
    intro E0 E h; rcases h.1 with rfl | ⟨rfl, _⟩ <;> exact ⟨rfl, rfl, rfl, rfl⟩
  refine ⟨fun v E' hv => ?_, fun v E hv => ?_⟩
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact ⟨_, by simp [setE], rfl, rfl, rfl, fun _ => rfl, fun _ _ _ d hd _ => hd⟩
    · obtain ⟨Ew, h1, h2⟩ := hK.dead v hvy
      rw [h0] at h1; cases h1
      exact ⟨_, by simp [setE, upd_ne _ _ hvx, h2], rfl, rfl, rfl, fun _ => rfl, fun _ _ _ d hd _ => hd⟩
    · rcases hK.rest v hvy with ⟨h1, _⟩ | ⟨E1, E, h1, h2, hkf⟩
      · rw [h0] at h1; cases h1
      rw [h0] at h1; cases h1
      obtain ⟨hty, hmo, hdb, hvd⟩ := hkE _ _ hkf
      refine ⟨E, by simp [setE, upd_ne _ _ hvx, h2], hmo.symm, hty.symm, hdb.symm, fun hm => ?_,
        fun hd hos hn d hd' hnm => ?_⟩
      · rw [hmo] at hm
        have h3 := hrb v E0 h0 hm
        rw [h2] at h3; cases h3
        have hnd := hkf.2 (hrl v _ h0 hm) (Or.inr hm)
        unfold Entry.moveAllL
        rw [rootToL_of_not fun d hd => hnd d (by simp [Entry.vdeps, hm, Mode.ownSlot, hd]),
          rootToL_of_not fun d hd => hnd d (by simp [Entry.vdeps, hd])]
      · rw [hvd]
        rw [Entry.moveAllL_vdeps] at hd'
        rcases rootToL_mem_cases hd' with ⟨h, _⟩ | ⟨_, hnm', w, hw, hdy⟩
        · exact h
        · rw [hdb] at hd; rw [hmo] at hos; rw [hty, hmo] at hn
          exact absurd rfl (hds w hw v E0 h0 hd hos hn _ hdy hnm')
  · by_cases hvx : v = x
    · subst hvx; exact ⟨_, keepCtx_xB⟩
    by_cases hvy : v ∈ ys
    · obtain ⟨Ew, h1, _⟩ := hK.dead v hvy
      exact ⟨_, by rw [keepCtx_memB hvx hvy, h1]; rfl⟩
    · simp only [setE, upd_ne _ _ hvx] at hv
      rcases hK.rest v hvy with ⟨_, h2⟩ | ⟨E0, _, h0, _⟩
      · rw [h2] at hv; cases hv
      · exact ⟨E0.moveAllL ys x, by rw [keepCtx_neB hvx hvy, h0]; rfl⟩

theorem SameShape.keep {Γ K : Ctx} {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}
    (hK : KillCtx Γ K ys) (hxy : x ∉ ys)
    (hds : ∀ w ∈ ys, DbindSafe Γ w) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hrb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → K p = some Ep) :
    SameShape (setE K x (keepE Ey tz H)) (keepCtx ys x Γ Ey tz H) :=
  SameShape.keepB (hf := false) hK hxy hds hrl hrb


/-- AGORA-1177: `letak`'s context has the shape of the move and kill's:
    what it re-roots at `x`'s share no `letd` binding depends on. -/
theorem SameShape.arcKeep {Γ K : Ctx} {y x : Var} {t : Ty}
    (hK : KillCtx Γ K [y]) (hxy : x ≠ y)
    (hds : DbindSafe Γ y) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hrb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → K p = some Ep) :
    SameShape (setE K x (arcOwnE t)) (arcKeepCtx y x Γ t) := by
  have hkE : ∀ E0 E : Entry, KilledFrom [y] E0 E → E.ty = E0.ty ∧ E.mode = E0.mode ∧
      E.dbind = E0.dbind ∧ E.vdeps = E0.vdeps := by
    intro E0 E h; rcases h.1 with rfl | ⟨rfl, _⟩ <;> exact ⟨rfl, rfl, rfl, rfl⟩
  refine ⟨fun v E' hv => ?_, fun v E hv => ?_⟩
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact ⟨_, by simp [setE], rfl, rfl, rfl, fun _ => rfl, fun _ _ _ d hd _ => hd⟩
    · obtain ⟨Ew, h1, h2⟩ := hK.dead v (by simp [hvy])
      rw [h0] at h1; cases h1
      exact ⟨_, by simp [setE, upd_ne _ _ hvx, h2], rfl, rfl, rfl, fun _ => rfl, fun _ _ _ d hd _ => hd⟩
    · rcases hK.rest v (by simpa using hvy) with ⟨h1, _⟩ | ⟨E1, E, h1, h2, hkf⟩
      · rw [h0] at h1; cases h1
      rw [h0] at h1; cases h1
      obtain ⟨hty, hmo, hdb, hvd⟩ := hkE _ _ hkf
      refine ⟨E, by simp [setE, upd_ne _ _ hvx, h2], by simp [hmo], by simp [hty], by simp [hdb],
        fun hm => ?_, fun hd hos hn d hd' hnm => ?_⟩
      · rw [hmo] at hm
        have h3 := hrb v E0 h0 hm
        rw [h2] at h3; cases h3
        have hnd := hkf.2 (hrl v _ h0 hm) (Or.inr hm)
        apply Entry.arcTo_of_not
        apply Entry.hitsMem_false
        intro d hd hr
        exact absurd (by simp [hr]) (hnd d (by simpa [Entry.vdeps, hm, Mode.ownSlot] using hd))
      · rw [hvd]
        rw [Entry.arcTo_vdeps] at hd'
        rcases arcTo_mem_cases hd' with ⟨h, _⟩ | ⟨_, e, he, hey, hen⟩
        · exact h
        · rw [hdb] at hd; rw [hmo] at hos; rw [hty, hmo] at hn
          exact absurd hey (hds v E0 h0 hd hos hn e he hen)
  · by_cases hvx : v = x
    · subst hvx; exact ⟨_, arcKeepCtx_x⟩
    by_cases hvy : v = y
    · obtain ⟨Ew, h1, _⟩ := hK.dead y (by simp)
      exact ⟨_, by rw [hvy, arcKeepCtx_y (Ne.symm hxy), h1]; rfl⟩
    · simp only [setE, upd_ne _ _ hvx] at hv
      rcases hK.rest v (by simpa using hvy) with ⟨_, h2⟩ | ⟨E0, _, h0, _⟩
      · rw [h2] at hv; cases hv
      · exact ⟨_, by rw [arcKeepCtx_ne hvx hvy, h0]; rfl⟩

/-- AGORA-1173: a borrowed parameter depends on no owner the statement moves
    out of a slot outside the frame: what it may change by name is not the
    owner (`NoPin`), and what it views is anchored elsewhere (`RootbAnchRS`). -/
theorem RootbAnchRS.noRoot {Γ : Ctx} {F V : List Var} (hanch : RootbAnchRS Γ F V) {y : Var} {Ey : Entry}
    (hy : Γ y = some Ey) (hyr : Ey.mode ≠ .region) (hyF : y ∉ F) (hyV : y ∈ V) (hpin : NoPin Γ y)
    {p : Var} {Ep : Entry} (hp : Γ p = some Ep) (hm : Ep.mode = .rootb) : ∀ d ∈ Ep.vdeps, d.root ≠ y := by
  intro d hd hr
  by_cases hb : d.kind.bound = .none
  · rcases hanch p Ep hp hm d hd hb with h | ⟨_, Er, hEr, hrg⟩ | ⟨_, hV, _⟩
    · exact hyF (hr ▸ h)
    · rw [hr, hy] at hEr; cases hEr; exact hyr hrg.1
    · exact hV (hr ▸ hyV)
  · exact hpin p Ep hp hm d hd hb hr

/-- AGORA-1173: the move into a literal, before the literal is bound, keeps
    every binding's mode and type and every borrowed parameter's entry. -/
theorem CtxRel.keepPre {Γ : Ctx} {F V : List Var} (hanch : RootbAnchRS Γ F V) {ys : List Var} {x : Var}
    (hys : ∀ w ∈ ys, ∃ Ew, Γ w = some Ew ∧ Ew.mode = .own ∧ w ∉ F ∧ w ∈ V ∧ EndOK Γ w) :
    CtxRel Γ (keepPre ys x Γ) where
  dom v := by unfold A2.keepPre; split <;> simp
  mode v E1 h := by
    rcases keepPre_get h with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩
    · exact ⟨E0, h0, rfl, rfl⟩
    · exact ⟨E0, h0, rfl, rfl⟩
  rootb p Ep hp hm := by
    have hpy : p ∉ ys := fun hw => by
      obtain ⟨Ew, h1, h2, _⟩ := hys p hw
      rw [hp] at h1; cases h1; rw [h2] at hm; cases hm
    have hno : ∀ d ∈ Ep.vdeps, d.root ∉ ys := fun d hd hw => by
      obtain ⟨Ew, h1, h2, h3, h4, h5⟩ := hys _ hw
      exact hanch.noRoot h1 (by rw [h2]; simp) h3 h4 h5.1 hp hm d hd rfl
    have hos : Ep.mode.ownSlot = false := by rw [hm]; rfl
    simp only [A2.keepPre, if_neg hpy, hp, Option.map_some, Option.some.injEq]
    unfold Entry.moveAllL
    rw [rootToL_of_not fun d hd => hno d (by unfold Entry.vdeps; rw [hos]; exact List.mem_append_left _ hd),
      rootToL_of_not fun d hd => hno d (by unfold Entry.vdeps; exact List.mem_append_right _ hd)]
  dkeep := DKeep.keepPre fun w hw => by obtain ⟨_, _, _, _, _, h5⟩ := hys w hw; exact h5.2.2

/-- AGORA-1177: `arcPre` keeps the context's shape: a borrowed parameter
    holds nothing of the moved owner, so it is not re-rooted. -/
theorem CtxRel.arcPre {Γ : Ctx} {F V : List Var} (hanch : RootbAnchRS Γ F V) {y x : Var} {Ey : Entry}
    (hy : Γ y = some Ey) (hym : Ey.mode = .own) (hyF : y ∉ F) (hyV : y ∈ V) (hend : EndOK Γ y) :
    CtxRel Γ (arcPre y x Γ) where
  dom v := by unfold A2.arcPre; split <;> simp
  mode v E1 h := by
    unfold A2.arcPre at h
    split at h <;> obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h <;> exact ⟨E0, h0, by simp, by simp⟩
  rootb p Ep hp hm := by
    have hpy : p ≠ y := fun e => by rw [e, hy] at hp; cases hp; rw [hym] at hm; cases hm
    have hno : ∀ d ∈ Ep.vdeps, d.root ≠ y := fun d hd =>
      hanch.noRoot hy (by rw [hym]; simp) hyF hyV hend.1 hp hm d hd
    have hos : Ep.mode.ownSlot = false := by rw [hm]; rfl
    show (if p = y then _ else _) = _
    rw [if_neg hpy, hp]
    simp only [Option.map_some, Option.some.injEq]
    apply Entry.arcTo_of_not
    exact Entry.hitsMem_false fun d hd hr => absurd hr (hno d (by unfold Entry.vdeps; rw [hos]; exact hd))
  dkeep := DKeep.arcPre hend.2.2

/-- AGORA-1179: `letks`'s literal, `y`'s tree beside a view, holds what
    the tree held: the frame clause of the store before holds of it. -/
theorem FrameCaps.wrapSelf {m : Mem} {D : List Var} {w y x : Var} {T : Val} {sw : Bool} {d o l : Nat}
    (h : FrameCaps m D w) (hyD : y ∉ D) (hT : m.st y = some ⟨true, some T⟩) :
    FrameCaps ((m.set y ⟨true, none⟩).set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) D w := by
  obtain ⟨hcT, hhT⟩ := h y true T hyD hT
  have hcK : ValCapsInp (Val.kpair sw T (.view d o l)) w := fun fs te ms e cs hs => by
    rcases Sub.kpair_inv hs with h | h | h
    · cases sw <;> simp [Val.kpair] at h
    · cases h
    · exact hcT fs te ms e cs h
  refine (h.set_none y true).set fun V hV => ?_
  cases hV
  refine ⟨fun n hn => hcK.sub hn, fun c hc x' t n hx' hsn hnd => ?_⟩
  have hcT' : Sub (.href c) T := by
    rcases Sub.kpair_inv hc with h | h | h
    · cases sw <;> simp [Val.kpair] at h
    · cases h
    · exact h
  have hx'y : x' ≠ y := fun e => by subst e; simp at hx'
  simp [upd_ne _ _ hx'y] at hx'
  exact hhT c hcT' x' t n hx' hsn hnd

/-- AGORA-1257: `pres_letv_gen` over the slot the binding gets, given the
    store covers its allocations: a right-hand side's value, or an owner
    declared before its value, whose slot holds none (`Step.letvU`). -/
theorem pres_letv_genS {Γ Γ1 : Ctx} {F : List Var} {x : Var} {r : Rhs} {k : Stmt} {E : Entry}
    {m m1 : Mem} {sl : Slot} (hsrc : k.src = true) (hx : Γ x = none) (hxF : x ∉ F)
    (hi : Inv m Γ F (.letv x r k))
    (hcov : Covers (m1.set x sl)) (Z : Var → List Var) (hz : HeldZ m Γ Z (.letv x r k))
    (post : RhsPost m m1 Γ Γ1 F) (hx1 : Γ1 x = none) (hm : MInv (m1.set x sl) (setE Γ1 x E))
    (hnrb : E.mode ≠ .rootb)
    (hfc : ∀ D w, FrameCaps m D w → (∀ y ∈ r.vars, y ∉ D) → (w ∉ r.vars ∨ w ∈ F) →
      FrameCaps (m1.set x sl) D w) :
    Inv (m1.set x sl) (setE Γ1 x E) F (.scope x k) ∧ m.nv ≤ (m1.set x sl).nv ∧
      Keep Γ (setE Γ1 x E) (.letv x r k) (.scope x k) ∧ Frz F m (m1.set x sl) ∧
      HeldZ (m1.set x sl) (setE Γ1 x E) Z (.scope x k) := by
  have hanchS := hi.leafAnchS rfl
  have hsp : k.spine = [] := src_spine hsrc
  have hanch1 := post.rel.anchS hanchS
  refine ⟨?_, by simp [post.nv], ?_, fun v hv => ?_, ?_⟩
  rotate_right
  · -- (AGORA-937 B4: what the right-hand side yields, read from the frame, keeps
    -- the frame clause)
    refine hz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp [post.nv])
      (fun p Ep hp hmp => ?_)
      (fun v hv => by simp [Stmt.spine, hsp] at hv; subst hv; exact hx) (fun v hv => ?_) (fun p Ep w hp hmp hW hD hcw => ?_)
    · have hpx : p ≠ x := fun h => by
        rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
      simp only [setE, upd_ne _ _ hpx] at hp
      exact post.rel.rootb_back hp hmp
    · simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
      rcases hv with h | h <;> simp [h]
    · refine hfc _ _ hcw (fun y hy => hD y (by simp [Stmt.killVars, hy])) ?_
      rcases hW with hwz | ⟨d, hd, hb, -, rfl⟩
      · exact Or.inl fun h => hD _ (by simp [Stmt.killVars, h]) hwz
      rcases hi.anch p Ep hp hmp (by simp [Stmt.spine]) d hd hb with h' | ⟨_, hnk, _⟩
      · exact Or.inr h'
      · exact Or.inl fun h => hnk (by simp [Stmt.killVars, h])
  · refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine, hsp])
      (by simp [Stmt.spine, hsp, setE]) (show CatchOK _ k from catchOK_src hsrc)
      hcov
      (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
        have hpx : p ≠ x := fun h => by
          rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
        simp only [setE, upd_ne _ _ hpx] at hp
        exact ⟨Ep, post.rel.rootb_back hp hmp, hmp, rfl⟩)
        (fun v hv => by
          simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
          rw [hv]; exact hx))
      (show PinOK _ k from PinOK.of_spine_nil hsp)
      (dtorOut_fresh post.inv (fun v Ev hv hd hos hn hvs => by
        have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
        simp only [setE, upd_ne _ _ hvx] at hv
        exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
        (fun v hv => by
          simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
          rw [hv]; exact hx1))
      ⟨fun _ _ _ _ _ _ _ _ hdk => (by rw [hsp] at hdk; cases hdk), DtorPinOK.of_spine_nil hsp⟩
    · simp only [Mem.set_nv, post.nv]
      simp only [Stmt.vars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact hi.nvS _ (by simp [Stmt.vars])
      · exact hi.nvS v (by simp [Stmt.vars, hv])
    · simp only [Mem.set_nv, post.nv]; exact hi.nvF v hv
    · intro p Ep hp hmp _
      by_cases hpx : p = x
      · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
        exact absurd hmp hnrb
      · simp only [setE, upd_ne _ _ hpx] at hp
        refine ((hanch1 p Ep hp hmp).setE_none hx1 _).anti fun v hv => ?_
        simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
        first | (rcases hv with h | h <;> simp [h] <;> done) | (simp_all; done) | (rcases hv with h | h | h | h | h <;> simp_all [Expr.vars] <;> done)
  · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
      (post.rel.dkeep.mono (fun _ _ h => by cases h)).setE
        (fun _ _ _ hxs => absurd (by simp [Stmt.spine]) hxs)⟩
    · have hvx : v ≠ x := fun h => by subst h; rw [hx] at hv; cases hv
      refine ⟨by simp [Stmt.spine, hsp, hvx], ?_⟩
      have hk := post.rel.keep (s := .skip) (s' := .skip) rfl rfl
      obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 v Ev hv (by simp [Stmt.spine])
      exact ⟨E', by simp [setE, upd_ne _ _ hvx, h'], hm', ht', hrb'⟩
    · have hvx : v ≠ x := fun h => by subst h; simp [Stmt.spine] at hvs
      simp only [setE, upd_ne _ _ hvx] at hv
      obtain ⟨E0, h0, _⟩ := post.rel.mode v Ev hv
      exact ⟨by simp [Stmt.spine], E0, h0⟩
  · have hvx : v ≠ x := fun e => hxF (e ▸ hv)
    simp only [Mem.set_st, upd_ne _ _ hvx]; exact post.frz v hv

/-- The `letv` step's invariant, kept facts and frame clause, from what the
    right-hand side's run leaves (`RhsPost`), the invariant with `x` bound
    and the frame clause for its value: `pres_letv_core`'s, and
    (AGORA-1179) `letks`'s, which no `RhsT` types. -/
theorem pres_letv_gen {Γ Γ1 : Ctx} {F : List Var} {x : Var} {r : Rhs} {k : Stmt} {E : Entry}
    {m m1 : Mem} {v : Val} {o : Bool} (hsrc : k.src = true) (hx : Γ x = none) (hxF : x ∉ F)
    (hi : Inv m Γ F (.letv x r k)) (hmx : m.st x = none)
    (he : EvalR m r (.ok v o m1)) (Z : Var → List Var) (hz : HeldZ m Γ Z (.letv x r k))
    (post : RhsPost m m1 Γ Γ1 F) (hx1 : Γ1 x = none) (hm : MInv (m1.set x ⟨o, some v⟩) (setE Γ1 x E))
    (hnrb : E.mode ≠ .rootb)
    (hfc : ∀ D w, FrameCaps m D w → (∀ y ∈ r.vars, y ∉ D) → (w ∉ r.vars ∨ w ∈ F) →
      FrameCaps (m1.set x ⟨o, some v⟩) D w) :
    Inv (m1.set x ⟨o, some v⟩) (setE Γ1 x E) F (.scope x k) ∧ m.nv ≤ (m1.set x ⟨o, some v⟩).nv ∧
      Keep Γ (setE Γ1 x E) (.letv x r k) (.scope x k) ∧ Frz F m (m1.set x ⟨o, some v⟩) ∧
      HeldZ (m1.set x ⟨o, some v⟩) (setE Γ1 x E) Z (.scope x k) :=
  pres_letv_genS hsrc hx hxF hi (covers_take (covers_evalR hi.cover he) (fun T h => by
    unfold OwnedAt at h; rw [evalR_none he hmx] at h; cases h)) Z hz post hx1 hm hnrb hfc

/-- The `letv` step's invariant, kept facts and frame clause in the context
    the right-hand side's typing gives, whatever the body is typed in
    (AGORA-1173: `letk` reshapes them, `SameShape.keep`). -/
theorem pres_letv_core {Γ Γ1 : Ctx} {F : List Var} {x : Var} {r : Rhs} {k : Stmt} {E : Entry}
    {m m1 : Mem} {v : Val} {o : Bool} (hsrc : k.src = true) (hx : Γ x = none) (hxF : x ∉ F)
    (hr : RhsT Γ F r E Γ1) (hi : Inv m Γ F (.letv x r k)) (hmx : m.st x = none)
    (he : EvalR m r (.ok v o m1)) (Z : Var → List Var) (hz : HeldZ m Γ Z (.letv x r k)) :
    (r.bindE x E).mode ≠ .rootb ∧
    Inv (m1.set x ⟨o, some v⟩) (setE Γ1 x (r.bindE x E)) F (.scope x k) ∧ m.nv ≤ (m1.set x ⟨o, some v⟩).nv ∧
      Keep Γ (setE Γ1 x (r.bindE x E)) (.letv x r k) (.scope x k) ∧ Frz F m (m1.set x ⟨o, some v⟩) ∧
      HeldZ (m1.set x ⟨o, some v⟩) (setE Γ1 x (r.bindE x E)) Z (.scope x k) := by
  have hanch := hi.leafAnch rfl
  have hanchS := hi.leafAnchS rfl
  obtain ⟨post, out⟩ := rhs_pres hi.toMInv hanch hr he (fun _ hy hyF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hy]) hyF)
  have hx1 : Γ1 x = none := by
    have := post.cdom x; rw [hx] at this; cases h : Γ1 x <;> simp_all
  have hxn : x < m1.nv := by rw [post.nv]; exact hi.nvS x (by simp [Stmt.vars])
  have hm := post.inv.add hx1 hxn out (fun h => by rw [(RhsT.dtor_false hr).1] at h; cases h)
    (fun h => by rw [(RhsT.dtor_false hr).2] at h; cases h) (fun h => by rw [(RhsT.dtor_false hr).2] at h; cases h)
    (hr.freshOK hi.toMInv.fresh).2.1
  -- S2a: the binding takes a moved owner's dependencies on its old owner
  have hm := MInv.bindE hi.toMInv hr he hx1 hm
  have hnrb : (r.bindE x E).mode ≠ .rootb := by rcases out.mode with h | h <;> simp [h]
  exact ⟨hnrb, pres_letv_gen hsrc hx hxF hi hmx he Z hz post hx1 hm hnrb
    fun D w hcw hD hw => hr.frameCapsSet he hi.toMInv hcw hD hw⟩

/-- AGORA-1174: the `letd` step's invariant, kept facts and frame clause in
    the context the right-hand side's typing gives, whatever the body is
    typed in (`letdk` reshapes them, as `letk` does `pres_letv_core`'s). -/
theorem pres_letd_core {Γ Γ1 : Ctx} {F : List Var} {x : Var} {f : Nat} {r : Rhs} {k : Stmt} {E : Entry}
    {t : Ty} {H : List Dep} {τ : Ty} {m m1 : Mem} {v : Val} {o : Bool}
    (hsrc : k.src = true) (hx : Γ x = none) (hxF : x ∉ F) (hr : RhsT Γ F r E Γ1) (hmo : E.mode = .own)
    (hty : LetdTy f t E.ty τ) (hstr : t.isStruct = true) (hH : HeldUp Γ1 E H)
    (hi : Inv m Γ F (.letd x f r k)) (hmx : m.st x = none) (he : EvalR m r (.ok v o m1))
    (Z : Var → List Var) (hz : HeldZ m Γ Z (.letd x f r k)) :
    Inv (m1.set x ⟨o, some v⟩) (setE Γ1 x (Entry.arm { E with ty := τ, held := H })) F (.scopeD x f k) ∧
      m.nv ≤ (m1.set x ⟨o, some v⟩).nv ∧
      Keep Γ (setE Γ1 x (Entry.arm { E with ty := τ, held := H })) (.letd x f r k) (.scopeD x f k) ∧
      Frz F m (m1.set x ⟨o, some v⟩) ∧
      HeldZ (m1.set x ⟨o, some v⟩) (setE Γ1 x (Entry.arm { E with ty := τ, held := H })) Z (.scopeD x f k) ∧
      RootbAnchRS (setE Γ1 x (Entry.arm { E with ty := τ, held := H })) F k.killVars ∧
      DSelf (setE Γ1 x (Entry.arm { E with ty := τ, held := H })) x := by
  have hanch := hi.leafAnch rfl
  have hanchS := hi.leafAnchS rfl
  obtain ⟨post, out⟩ := rhs_pres hi.toMInv hanch hr he (fun _ hy hyF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hy]) hyF)
  -- the binding views what `letd` records it as viewing
  -- (A2-drop.3a: of the destructor type; A2-drop.3b: or a `Vec` of them)
  have out2 := (out.widen hmo hH).retypeL (E := { E with held := H }) hmo hty hstr
  generalize hE2 : ({ E with ty := τ, held := H } : Entry) = E2 at out2 ⊢
  have hmo2 : E2.mode = .own := by rw [← hE2]; exact hmo
  have hx1 : Γ1 x = none := by
    have := post.cdom x; rw [hx] at this; cases h : Γ1 x <;> simp_all
  have hxn : x < m1.nv := by rw [post.nv]; exact hi.nvS x (by simp [Stmt.vars])
  -- A2-drop.2: the binding enters armed when its type holds views
  have hm := post.inv.add hx1 hxn ((out2.setDtor E2.ty.dtorViews E2.ty.dtorViews).setHeldFresh false) (fun h => h)
    (fun h => by simp only [Ty.dtorViews, Bool.and_eq_true] at h; exact h.2) (fun h => h)
    (FreshE.of_ownSlot (by simp [hmo2, Mode.ownSlot]))
  have hnrb : E2.mode ≠ .rootb := by rcases out2.mode with h | h <;> rw [h] <;> simp
  have hanch1 := post.rel.anchS hanchS
  -- (AGORA-937 B2: the body's killable names are the statement's)
  have hanchx : RootbAnchRS (setE Γ1 x E2.arm) F k.killVars :=
    (hanch1.toRS.setE (by simp [Entry.arm, hnrb]) hx1).anti fun v hv => by simp [Stmt.killVars, hv]
  have hsp : k.spine = [] := src_spine hsrc
  -- Agora #633: what the binding views is of roots bound before it
  have hself : DSelf (setE Γ1 x E2.arm) x := by
    intro E' hE' _ _ hn d hd _ hdx
    simp only [setE, upd_same, Option.some.injEq] at hE'; subst hE'
    have hnt : E2.ty ≠ .int := by
      rcases hn with h | h
      · exact h
      · exact absurd h hnrb
    obtain ⟨Er, hEr, _⟩ := out2.wf hnt x (by rw [← hdx]; exact List.mem_map_of_mem hd)
    rw [hx1] at hEr; cases hEr
  refine ⟨?_, by simp [post.nv], ?_, fun v hv => ?_, ?_, hanchx, hself⟩
  rotate_right
  · -- (AGORA-937 B4: what the right-hand side yields keeps the frame clause)
    refine hz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp [post.nv])
      (fun p Ep hp hmp => ?_)
      (fun v hv => by simp [Stmt.spine, hsp] at hv; subst hv; exact hx) (fun v hv => ?_) (fun p Ep w hp hmp hW hD hcw => ?_)
    · have hpx : p ≠ x := fun h => by
        rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; simp [Entry.arm] at hmp; exact hnrb hmp
      simp only [setE, upd_ne _ _ hpx] at hp
      exact post.rel.rootb_back hp hmp
    · simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
      rcases hv with h | h <;> simp [h]
    · refine hr.frameCapsSet he hi.toMInv hcw (fun y hy => hD y (by simp [Stmt.killVars, hy])) ?_
      rcases hW with hwz | ⟨d, hd, hb, -, rfl⟩
      · exact Or.inl fun h => hD _ (by simp [Stmt.killVars, h]) hwz
      rcases hi.anch p Ep hp hmp (by simp [Stmt.spine]) d hd hb with h' | ⟨_, hnk, _⟩
      · exact Or.inr h'
      · exact Or.inl fun h => hnk (by simp [Stmt.killVars, h])
  · refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine, hsp])
      (by simp [Stmt.spine, hsp, setE]) (show CatchOK _ k from catchOK_src hsrc)
      (covers_take (covers_evalR hi.cover he) (fun T h => by
        unfold OwnedAt at h; rw [evalR_none he hmx] at h; cases h))
      (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
        have hpx : p ≠ x := fun h => by
          rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
        simp only [setE, upd_ne _ _ hpx] at hp
        exact ⟨Ep, post.rel.rootb_back hp hmp, hmp, rfl⟩)
        (fun v hv => by
          simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
          rw [hv]; exact hx))
      (show PinOK _ k from PinOK.of_spine_nil hsp)
      (dtorOut_fresh post.inv (fun v Ev hv hd hos hn hvs => by
        have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
        simp only [setE, upd_ne _ _ hvx] at hv
        exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
        (fun v hv => by
          simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
          rw [hv]; exact hx1))
      ⟨fun _ _ _ _ _ _ _ _ hdk => (by rw [hsp] at hdk; cases hdk), DtorPinOK.of_spine_nil hsp⟩
    · simp only [Mem.set_nv, post.nv]
      simp only [Stmt.vars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact hi.nvS _ (by simp [Stmt.vars])
      · exact hi.nvS v (by simp [Stmt.vars, hv])
    · simp only [Mem.set_nv, post.nv]; exact hi.nvF v hv
    · intro p Ep hp hmp _
      by_cases hpx : p = x
      · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
        exact absurd hmp hnrb
      · simp only [setE, upd_ne _ _ hpx] at hp
        refine ((hanch1 p Ep hp hmp).setE_none hx1 _).anti fun v hv => ?_
        simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
        first | (rcases hv with h | h <;> simp [h] <;> done) | (simp_all; done) | (rcases hv with h | h | h | h | h <;> simp_all [Expr.vars] <;> done)
  · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
      (post.rel.dkeep.mono (fun _ _ h => by cases h)).setE
        (fun _ _ _ hxs => absurd (by simp [Stmt.spine]) hxs)⟩
    · have hvx : v ≠ x := fun h => by subst h; rw [hx] at hv; cases hv
      refine ⟨by simp [Stmt.spine, hsp, hvx], ?_⟩
      have hk := post.rel.keep (s := .skip) (s' := .skip) rfl rfl
      obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 v Ev hv (by simp [Stmt.spine])
      exact ⟨E', by simp [setE, upd_ne _ _ hvx, h'], hm', ht', hrb'⟩
    · have hvx : v ≠ x := fun h => by subst h; simp [Stmt.spine] at hvs
      simp only [setE, upd_ne _ _ hvx] at hv
      obtain ⟨E0, h0, _⟩ := post.rel.mode v Ev hv
      exact ⟨by simp [Stmt.spine], E0, h0⟩
  · have hvx : v ≠ x := fun e => hxF (e ▸ hv)
    simp only [Mem.set_st, upd_ne _ _ hvx]; exact post.frz v hv

/-- AGORA-1179: taking a push's argument changes nothing the container
    holds, so it holds no view of its own tree after as before. -/
theorem PushArg.ownFree_x {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (h : PushArg Γ F y Ey t D Γ1) {x : Var} (hyx : y ≠ x) {Ex Ex1 : Entry} (hx : Γ x = some Ex)
    (hx1 : Γ1 x = some Ex1) (hof : OwnFree x Ex) : OwnFree x Ex1 := by
  cases h with
  | move =>
    simp only [setE, upd_ne _ _ (Ne.symm hyx), A2.kill, hx, Option.map_some] at hx1
    cases hx1; intro d hd; rw [killE_held] at hd; exact hof d hd
  | int => rw [hx] at hx1; cases hx1; exact hof
  | slice => rw [hx] at hx1; cases hx1; exact hof

/-- Preservation: every step of a well-typed configuration, given the call
    cases and what source typing keeps. -/
theorem preserve {P : Prog} (hcall : CallCase P) (hrec : RecCase P) (hclo : CloCase P) (hhand : HandCase P)
    (hsk : SrcCase P) (hkept : KeptCase P)
    {Γ : Ctx} {F : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) :
    ∀ {m m' : Mem} {s' : Stmt}, MemCodes P m → Inv m Γ F s → Step P m s (.ok m' s') →
      ∀ (Z : Var → List Var), HeldZ m Γ Z s →
      ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ m.nv ≤ m'.nv ∧ Keep Γ Γ' s s' ∧ Frz F m m' ∧
        ∃ Z', HeldZ m' Γ' Z' s' ∧ ZKeep Γ Z Z' ∧ CallTy P Γ' s s' := by
  -- Agora #610: `Step.reap` fires from any source statement; its case is
  -- `pres_reap`, from the typing of the whole statement (`ht0`)
  have ht0 := ht
  induction ht with
  | skip =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => exact pres_reapT ht0 hrs hcd hi hrk Z hz
  | sub hw hsub ho ih =>
    intro m m' s' hcd hi hst Z hz
    -- (a weaker context's borrowed parameters are the context's, fixed entries)
    obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ih hsub hcd (hi.weaker hw) hst Z (hz.of_rootb hw.rootb_eq)
    exact ⟨Γ', ht'.weakenOut hi'.wf hi'.names ho, hi', hnv, hk.weaker hw, hfz, Z', hz', hzk.back hw.rootb_fwd, hcty⟩
  | seq hbsrc ha hb iha ihb =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | seqSkip =>
      refine ⟨_, ?_, ?_, Nat.le_refl _, (CtxRel.refl _).keep rfl (src_spine hbsrc), fun _ _ => rfl,
        Z, hz.restmt rfl (src_spine hbsrc) (fun v hv => by simp [Stmt.killVars, hv])
          (fun c hc => by rw [Stmt.catchFrames_src hbsrc] at hc; cases hc), ZKeep.refl _ _, trivial⟩
      · rcases skip_inv ha with rfl | hw
        · exact hb
        · exact hb.weakenIn hw
      · exact hi.respine (by rw [src_spine hbsrc]; rfl) (fun v hv => by simp [Stmt.vars, hv])
          (catchOK_src hbsrc) (PinOK.of_spine_nil (src_spine hbsrc)) (DtorPinOK.of_spine_nil (src_spine hbsrc))
    | seqL hst' =>
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := iha ha hcd hi.seqIn hst' Z hz.seqIn
      refine ⟨Γ', StmtT.seq hbsrc ht' hb,
        { hi' with
          nvS := fun v hv => ?_
          anch := fun p E hp hm hps => by
            -- AGORA-937 (B2): a borrowed parameter off the spine was there
            -- before the step, with this entry (`Keep`), so held anchors at
            -- none of `b`'s variables either
            obtain ⟨h0, hps0⟩ := hk.rootb_back hp hm hps
            exact (hi'.anch p _ hp hm hps).union ((hi.anch p _ h0 hm hps0).anti fun v hv => by
              simp [Stmt.killVars, hv]) }, hnv, hk, hfz, Z', hz'.seqOut fun p E hp hm hps v hv => by
          obtain ⟨h0, hps0⟩ := hk.rootb_back hp hm hps
          rw [hzk p E h0 hm]
          exact hz.reach p E h0 hm v (by rw [Stmt.under_off (s := Stmt.seq _ _) hps0]; simp [Stmt.killVars, hv]), hzk, trivial⟩
      simp only [Stmt.vars, List.mem_append] at hv
      rcases hv with hv | hv
      · exact hi'.nvS v hv
      · exact Nat.lt_of_lt_of_le (hi.nvS v (by simp [Stmt.vars, hv])) hnv
  | @letv ξ Γ Γ1 Δ F x r k E hsrc hx hxF hr hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letv hmx he =>
      obtain ⟨hnrb, hinv, hnv, hkeep, hfz, hZ⟩ := pres_letv_core hsrc hx hxF hr hi hmx he Z hz
      exact ⟨_, StmtT.scope ⟨r.bindE x E, by simp [setE], hnrb⟩ hxF hs hpx, hinv, hnv, hkeep, hfz, Z, hZ,
        ZKeep.refl _ _, trivial⟩
    | letvU _ => cases hr
  | @letu ξ Γ Δ F x t k hsrc hx hxF hok how _ hs hpx =>
    -- AGORA-1257: an owner declared before its value: a dead entry over a
    -- slot that owns and holds nothing (`MInv.addUnset`), the store as it was
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letv _ he => cases he
    | letvU hmx =>
      have hxn : x < m.nv := hi.nvS x (by simp [Stmt.vars])
      have hm := hi.toMInv.addUnset hx hxn (E := ⟨t, .own, false, [], [], false, false, false, false⟩)
        rfl rfl rfl hok (Or.inl rfl) (fun _ => how.1) rfl rfl
      have hcov : Covers (m.set x ⟨true, none⟩) :=
        covers_set_none hi.cover (fun T h => by unfold OwnedAt at h; rw [hmx] at h; cases h)
          (fun T h => by cases h)
      obtain ⟨hinv, hnv, hkeep, hfz, hZ⟩ := pres_letv_genS (r := .undef t) hsrc hx hxF hi hcov Z hz
        (RhsPost.same hi.toMInv) hx hm (by simp) (fun D w hcw _ _ => hcw.set_none x true)
      exact ⟨_, StmtT.scope ⟨⟨t, .own, false, [], [], false, false, false, false⟩, by simp [setE], by simp⟩
        hxF hs hpx, hinv, hnv, hkeep, hfz, Z, hZ, ZKeep.refl _ _, trivial⟩
  | @letk ξ Γ Δ F x y z k Ey Ez H zs sw hsrc hx hxF hy hys hzz hzl hzk hH hsw hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letv hmx he =>
      obtain ⟨K, hr, hK⟩ := RhsT.keepPair (F := F) hy hys.d hzz hzl hzk hH hsw
      obtain ⟨_, hinv, hnv, hkeep, hfz, hZ⟩ := pres_letv_core hsrc hx hxF hr hi hmx he Z hz
      simp only [Rhs.kpair_bindE] at hinv hkeep hZ
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have hno : ∀ w ∈ (Rhs.kpair sw y z).vars, w ∉ F → NoHeld Γ w :=
        fun w hw hwF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hw]) hwF
      have hmk := MInv.keepStep hi.toMInv hanch hno hy hys.d hzz hzl hzk hH (KeepUp.refl _) hsw hx
        (hi.nvS x (by simp [Stmt.vars])) he (Or.inl rfl)
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv hanch hr he hno
      have hsh := SameShape.keep (tz := Ty.kprod sw Ey.ty Ez.ty) (H := H) (Ey := Ey) hK (hys.owners.not_mem hx)
        (fun w hw => by obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2)
        hi.rootbLive post.rel.rootb
      exact ⟨keepCtx (y :: zs) x Γ Ey (Ty.kprod sw Ey.ty Ez.ty) H, StmtT.scope ⟨keepE Ey (Ty.kprod sw Ey.ty Ez.ty) H, keepCtx_x, by simp [keepE]⟩ hxF hs hpx,
        hinv.reshape hmk hsh, hnv, hkeep.reshape hsh, hfz, Z, hZ.of_rootb hsh.rootb, ZKeep.refl _ _, trivial⟩
  | @letki ξ Γ Δ F x y k Ey a b hsrc hx hxF hy hys ha had haf hH hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    -- (`Rhs.kinj b y a` is stuck on `b`: no step of an undefined owner's
    -- binding, `Step.letvU`, is ruled out before it is named)
    generalize hrr : Rhs.kinj b y a = rr at hst
    cases hst with
    | reap hrs hrk _ =>
      subst hrr; first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letvU _ => cases b <;> cases hrr
    | letv hmx he =>
      subst hrr
      obtain ⟨K, hr, hK⟩ := RhsT.keepInj (F := F) (b := b) hy hys ha had haf
      obtain ⟨_, hinv, hnv, hkeep, hfz, hZ⟩ := pres_letv_core hsrc hx hxF hr hi hmx he Z hz
      simp only [Rhs.kinj_bindE] at hinv hkeep hZ
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have hno : ∀ w ∈ (Rhs.kinj b y a).vars, w ∉ F → NoHeld Γ w :=
        fun w hw hwF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hw]) hwF
      have hmk := MInv.keepStepInj hi.toMInv hanch hno hy hys ha had haf hH hx
        (hi.nvS x (by simp [Stmt.vars])) he
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv hanch hr he hno
      have hsh := SameShape.keep (tz := Ty.ksum b Ey.ty a) (H := []) (Ey := Ey) hK (hys.owners.not_mem hx)
        (fun w hw => by obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2)
        hi.rootbLive post.rel.rootb
      exact ⟨keepCtx [y] x Γ Ey (Ty.ksum b Ey.ty a) [], StmtT.scope ⟨keepE Ey (Ty.ksum b Ey.ty a) [], keepCtx_x, by simp [keepE]⟩ hxF hs hpx,
        hinv.reshape hmk hsh, hnv, hkeep.reshape hsh, hfz, Z, hZ.of_rootb hsh.rootb, ZKeep.refl _ _, trivial⟩
  | @letks ξ Γ Δ F x y z k Ey Ez u sw hsrc hx hxF hy hys hzz hzl hzv hH hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letv hmx he =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have hyv : y ∈ (Rhs.kpair sw y z).vars := by cases sw <;> simp [Rhs.kpair, Rhs.vars]
      have hno : ∀ w ∈ (Rhs.var y).vars, w ∉ F → NoHeld Γ w := fun w hw hwF => by
        simp only [Rhs.vars, List.mem_singleton] at hw; subst hw
        exact NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hyv]) hwF
      obtain ⟨K, T, d, vo, vl, hK, post, hT, rfl, rfl, rfl, hw, hmk⟩ :=
        MInv.keepStepSelf hi.toMInv hanch hno hy hys hH hzz hzl hzv hx (hi.nvS x (by simp [Stmt.vars])) he
      have hxy : x ∉ [y] := hys.owners.not_mem hx
      have hx1 : K x = none := by
        rcases hK.rest x hxy with ⟨_, h⟩ | ⟨E0, _, h0, _⟩
        · exact h
        · rw [hx] at h0; cases h0
      obtain ⟨hinv, hnv, hkeep, hfz, hZ⟩ := pres_letv_gen hsrc hx hxF hi hmx he Z hz post hx1 hw
        (by simp [keepEB]) (fun D w hcw hD _ => hcw.wrapSelf (hD y hyv) hT)
      have hsh := SameShape.keepB (tz := Ty.kprod sw Ey.ty (.slice u)) (H := [⟨x, .own⟩]) (Ey := Ey)
        (hf := !Ey.ty.holdsView) hK hxy
        (fun w hw => by obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2)
        hi.rootbLive post.rel.rootb
      exact ⟨selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u)),
        StmtT.scope ⟨keepEB Ey (Ty.kprod sw Ey.ty (.slice u)) [⟨x, .own⟩] _, keepCtx_xB, by simp [keepEB]⟩ hxF hs hpx,
        hinv.reshape hmk hsh, hnv, hkeep.reshape hsh, hfz, Z, hZ.of_rootb hsh.rootb, ZKeep.refl _ _, trivial⟩
  | @letak ξ Γ Δ F x y k Ey t hsrc hx hxF hy hys hty hpl hnc hng hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letv hmx he =>
      obtain ⟨K, hr, hK⟩ := RhsT.keepArc (F := F) hy hys hty hpl hnc hng
      obtain ⟨_, hinv, hnv, hkeep, hfz, hZ⟩ := pres_letv_core hsrc hx hxF hr hi hmx he Z hz
      have hbe : (Rhs.arcNew t y).bindE x (arcOwnE t) = arcOwnE t := rfl
      simp only [hbe] at hinv hkeep hZ
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have hno : ∀ w ∈ (Rhs.arcNew t y).vars, w ∉ F → NoHeld Γ w :=
        fun w hw hwF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hw]) hwF
      have hmk := MInv.arcKeepStep hi.toMInv hanch hno hy hys hty hpl hnc hng hx
        (hi.nvS x (by simp [Stmt.vars])) he
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv hanch hr he hno
      have hxy : x ≠ y := fun h => hys.owners.not_mem hx (by simp [h])
      have hsh := SameShape.arcKeep (t := t) hK hxy
        (by obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys y (by simp); exact hend.2.2)
        hi.rootbLive post.rel.rootb
      exact ⟨arcKeepCtx y x Γ t, StmtT.scope ⟨arcOwnE t, arcKeepCtx_x, by simp [arcOwnE]⟩ hxF hs hpx,
        hinv.reshape hmk hsh, hnv, hkeep.reshape hsh, hfz, Z, hZ.of_rootb hsh.rootb, ZKeep.refl _ _, trivial⟩
  | @withLock ξ Γ Δ F a x k Ea t hsrc hx hxF ha hla hta hs hpx _ _ hlive _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | @withLock _ _ _ kk t' v ha' hk hmx hnv =>
      -- the share names a lock block of the payload's type (A3.5: a cell's too)
      obtain ⟨ob, hk0⟩ := hi.lockOf_val ha hla hta ha'
      rw [hk] at hk0; cases hk0
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      obtain ⟨post, out⟩ := acquire_pres (F := F) hi.toMInv hk hnv (upd m.taken kk false)
      have hx1 : Γ x = none := hx
      have hxn : x < m.nv := hi.nvS x (by simp [Stmt.vars])
      have hm := post.inv.add hx1 hxn out
      have hnrb : (lockE t).mode ≠ .rootb := by rcases out.mode with h | h <;> rw [h] <;> simp
      have hanch1 := post.rel.anchS hanchS
      have hsp : k.spine = [] := src_spine hsrc
      have hdl : (t ≠ .int → (lockE t).mode = .own) ∧ ∃ E', Δ x = some E' ∧ E'.live = true :=
        ⟨fun hne => by simp [lockE, hne], hlive⟩
      -- Agora #803: the body keeps the bindings outside it, as a source body does
      -- (AGORA-937 B2: the body's killable names are the statement's)
      have hanchx : RootbAnchRS (setE Γ x (lockE t)) F k.killVars :=
        (hanch1.toRS.setE hnrb hx1).anti fun v hv => by simp [Stmt.killVars, hv]
      obtain ⟨hKOd, hWd, hNd, hFd, hSd⟩ := hsk hs hsrc hanchx hm.wf hm.names hm.fresh hm.noSelf.noSelfDep
      refine ⟨setE Γ x (lockE t), StmtT.scopeL ⟨lockE t, by simp [setE], hnrb, lockE_ty t, hdl⟩ hxF hs hpx
        (by rw [hsp]; exact hKOd) hWd hNd hFd hSd, ?_,
        by simp, ?_,
        fun v hv => ?_, Z, ?_, ZKeep.refl _ _, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the payload taken from the lock block holds no names, no handle)
        refine hz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp)
          (fun p Ep hp hmp => ?_)
          (fun v hv => by simp [Stmt.spine, hsp] at hv; subst hv; exact hx) (fun v hv => ?_) (fun _ _ _ _ _ _ _ hcw => ?_)
        · have hpx : p ≠ x := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
          simpa only [setE, upd_ne _ _ hpx] using hp
        · simp only [Stmt.killVars, List.mem_cons] at hv ⊢
          rcases hv with h | h <;> simp [h]
        · exact (hcw.of_st (m' := { m with blk := upd m.blk kk (some ⟨t, .lock, none⟩), taken := upd m.taken kk false })
            rfl).set (fun V e => by
              cases e
              exact ⟨fun n hn => (hi.toMInv.blkCapsInp _ kk _ v hk rfl).sub hn,
                fun c hc => (hi.toMInv.pay_no_href hk rfl hc).elim⟩)
      · -- (AGORA-963 step 3: the payload taken from the lock block holds no names)
        refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine, hsp])
          (by simp [Stmt.spine, hsp, setE]) (show CatchOK _ k from catchOK_src hsrc)
          (covers_take (covers_acquire hi.cover hk _) (fun T h => by
            unfold OwnedAt at h; simp [hmx] at h))
          (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
            have hpx : p ≠ x := fun h => by
              rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
            simp only [setE, upd_ne _ _ hpx] at hp
            exact ⟨Ep, post.rel.rootb_back hp hmp, hmp, rfl⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hx))
          (show PinOK _ k from PinOK.of_spine_nil hsp)
          (dtorOut_fresh post.inv (fun v Ev hv hd hos hn hvs => by
            have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
            simp only [setE, upd_ne _ _ hvx] at hv
            exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hx))
          ⟨fun _ _ _ _ _ _ _ _ hdk => (by rw [hsp] at hdk; cases hdk), DtorPinOK.of_spine_nil hsp⟩
        · simp only [Mem.set_nv]
          simp only [Stmt.vars, List.mem_cons] at hv
          rcases hv with rfl | hv
          · exact hi.nvS _ (by simp [Stmt.vars])
          · exact hi.nvS v (by simp [Stmt.vars, hv])
        · exact hi.nvF v hv
        · intro p Ep hp hmp _
          by_cases hpx : p = x
          · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
            exact absurd hmp hnrb
          · simp only [setE, upd_ne _ _ hpx] at hp
            refine ((hanch1 p Ep hp hmp).setE_none hx1 _).anti fun v hv => ?_
            simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
            first | (rcases hv with h | h <;> simp [h] <;> done) | (simp_all; done) | (rcases hv with h | h | h | h | h <;> simp_all [Expr.vars] <;> done)
      · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
          (post.rel.dkeep.mono (fun _ _ h => by cases h)).setE
            (fun _ _ _ hxs => absurd (by simp [Stmt.spine]) hxs)⟩
        · have hvx : v ≠ x := fun h => by subst h; rw [hx] at hv; cases hv
          refine ⟨by simp [Stmt.spine, hsp, hvx], ?_⟩
          have hk := post.rel.keep (s := .skip) (s' := .skip) rfl rfl
          obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 v Ev hv (by simp [Stmt.spine])
          exact ⟨E', by simp [setE, upd_ne _ _ hvx, h'], hm', ht', hrb'⟩
        · have hvx : v ≠ x := fun h => by subst h; simp [Stmt.spine] at hvs
          simp only [setE, upd_ne _ _ hvx] at hv
          obtain ⟨E0, h0, _⟩ := post.rel.mode v Ev hv
          exact ⟨by simp [Stmt.spine], E0, h0⟩
      · have hvx : v ≠ x := fun e => hxF (e ▸ hv)
        simp only [Mem.set_st, upd_ne _ _ hvx]
  | @letd ξ Γ Γ1 Δ F x f r k E t H τ hsrc hx hxF hr hmo hty hstr hfn hdtor hH hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letd hmx he =>
      rename_i m1 v o
      obtain ⟨hinv, hnv, hkeep, hfz, hZ, hanchx, hself⟩ :=
        pres_letd_core hsrc hx hxF hr hmo hty hstr hH hi hmx he Z hz
      generalize hE2 : ({ E with ty := τ, held := H } : Entry) = E2 at hinv hkeep hZ hanchx hself hs
      have hmo2 : E2.mode = .own := by rw [← hE2]; exact hmo
      have hty2 : E2.ty = τ := by rw [← hE2]
      have hsd2 : ScopeDTy f t E2.ty := by rw [hty2]; exact hty.scopeD
      have hfn2 : E2.ty.hasFn = false := hsd2.hasFn hfn
      have hm := hinv.toMInv
      obtain ⟨hKOd, hWd, hNd, hFd, hSd⟩ := hsk hs hsrc hanchx hm.wf hm.names hm.fresh hm.noSelf.noSelfDep
      have hsp : k.spine = [] := src_spine hsrc
      -- ... and stays `letd`'s through the body's typing
      have hΔd : ∀ E', Δ x = some E' → E'.ty.holdsView = true → E'.dbind = true := by
        intro E' hE' hv'
        have hst := StmtT.dstay hs
        rw [src_spine hsrc] at hst
        have hhv : E2.ty.holdsView = true := by
          obtain ⟨Ek, hk, _, hk2, _⟩ := (hKOd.1 x E2.arm (by simp [setE]) (by simp))
          rw [hE'] at hk; cases hk; show E2.arm.ty.holdsView = true; rw [← hk2]; exact hv'
        obtain ⟨E3, h2, hd2, _⟩ := hst x E2.arm (by simp [setE])
          (by show E2.ty.dtorViews = true; rw [hsd2.dtorViews]; exact hhv)
          (by rw [show E2.arm.mode = E2.mode from rfl, hmo2]; rfl) (by simp)
        rw [hE'] at h2; cases h2; exact hd2
      exact ⟨setE Γ1 x E2.arm, StmtT.scopeD ⟨E2.arm, t, by simp [setE], hmo2, hsd2, hfn2, hdtor.1.1, hstr⟩ hxF hs hpx
        (by rw [hsp]; exact hKOd) hWd hNd hΔd hself hFd hSd, hinv, hnv, hkeep, hfz, Z, hZ, ZKeep.refl _ _, trivial⟩
  | @letdk ξ Γ Δ F x y z f k Ey Ez H zs Hz sw hsrc hx hxF hy hys hzz hzl hzk hH hsw hfn hup hdf hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | letd hmx he =>
      rename_i m1 v o
      -- AGORA-1174: `letd`'s step in the move-and-kill context, reshaped to
      -- the one that keeps the moved owners' views (as `letk`)
      have hsub : Ey.held ++ Hz ⊆ Ey.held ++ H := fun d hd => by
        rcases List.mem_append.mp hd with h | h
        · exact List.mem_append_left _ h
        · exact List.mem_append_right _ (hup.1 h)
      obtain ⟨K, hr, hK⟩ := RhsT.keepPair (F := F) hy hys hzz hzl hzk (hH.mono hsub) hsw
      have hty : LetdTy f (Ty.kprod sw Ey.ty Ez.ty) (keepE Ey (Ty.kprod sw Ey.ty Ez.ty) Hz).ty (.dtor f (Ty.kprod sw Ey.ty Ez.ty)) :=
        Or.inl ⟨rfl, Or.inl rfl⟩
      obtain ⟨hinv, hnv', hkeep, hfz, hZ, _, _⟩ :=
        pres_letd_core hsrc hx hxF hr rfl hty (Ty.kprod_isStruct _ _ _) (hK.heldUp rfl hH hup) hi hmx he Z hz
      have harm : ∀ E0 : Entry, E0 = keepE Ey (Ty.kprod sw Ey.ty Ez.ty) Hz →
          Entry.arm { E0 with ty := Ty.dtor f (Ty.kprod sw Ey.ty Ez.ty), held := Ey.held ++ H } =
            keepE Ey (.dtor f (Ty.kprod sw Ey.ty Ez.ty)) H := by
        rintro _ rfl; simp [Entry.arm, keepE]
      rw [harm _ rfl] at hinv hkeep hZ
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have hno : ∀ w ∈ (Rhs.kpair sw y z).vars, w ∉ F → NoHeld Γ w :=
        fun w hw hwF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hw]) hwF
      have hmk := MInv.keepStep hi.toMInv hanch hno hy hys hzz hzl hzk hH hup hsw hx
        (hi.nvS x (by simp [Stmt.vars])) he (Or.inr ⟨f, rfl⟩)
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv hanch hr he hno
      have hsh := SameShape.keep (tz := .dtor f (Ty.kprod sw Ey.ty Ez.ty)) (H := H) (Ey := Ey) hK (hys.owners.not_mem hx)
        (fun w hw => by obtain ⟨_, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2)
        hi.rootbLive post.rel.rootb
      have hinv' := hinv.reshape hmk hsh
      have hm := hinv'.toMInv
      -- (AGORA-937 B2: the body's killable names are the statement's)
      have hys' : ∀ w ∈ y :: zs, ∃ Ew, Γ w = some Ew ∧ Ew.mode = .own ∧ w ∉ F ∧
          w ∈ (Stmt.letd x f (Rhs.kpair sw y z) k).killVars ∧ EndOK Γ w := fun w hw => by
        obtain ⟨Ew, h1, _, h3, _, hwF, hend, _⟩ := hys w hw
        refine ⟨Ew, h1, h3, hwF, ?_, hend⟩
        rcases List.mem_cons.mp hw with rfl | hw
        · simp [Stmt.killVars]
        · rw [hzk.mem hw]; simp [Stmt.killVars]
      have hanch1 := (CtxRel.keepPre hanchS.toRS hys' (x := x)).anchS hanchS
      have hx1 : keepPre (y :: zs) x Γ x = none := by
        simp [A2.keepPre, hx, hys.owners.not_mem hx]
      have hanchx : RootbAnchRS (keepCtx (y :: zs) x Γ Ey (.dtor f (Ty.kprod sw Ey.ty Ez.ty)) H) F k.killVars :=
        (hanch1.toRS.setE (by simp [keepE]) hx1).anti fun v hv => by simp [Stmt.killVars, hv]
      obtain ⟨hKOd, hWd, hNd, hFd, hSd⟩ := hsk hs hsrc hanchx hm.wf hm.names hm.fresh hm.noSelf.noSelfDep
      have hsp : k.spine = [] := src_spine hsrc
      have hsd : ScopeDTy f (Ty.kprod sw Ey.ty Ez.ty) (Ty.dtor f (Ty.kprod sw Ey.ty Ez.ty)) := Or.inl rfl
      -- the binding, armed if it holds views, stays so through the body's
      -- typing (as `letd`'s)
      have hΔd : ∀ E', Δ x = some E' → E'.ty.holdsView = true → E'.dbind = true := by
        intro E' hE' hv'
        have hst := StmtT.dstay hs
        rw [src_spine hsrc] at hst
        have hhv : (Ty.dtor f (Ty.kprod sw Ey.ty Ez.ty)).holdsView = true := by
          obtain ⟨Ek, hk, _, hk2, _⟩ := hKOd.1 x _ keepCtx_x (by simp)
          rw [hE'] at hk; cases hk; rw [hk2] at hv'; simpa [keepE] using hv'
        obtain ⟨E3, h2, hd2, _⟩ := hst x _ keepCtx_x
          (by show (Ty.dtor f (Ty.kprod sw Ey.ty Ez.ty)).dtorViews = true; rw [hsd.dtorViews]; exact hhv)
          (by simp [keepE, Mode.ownSlot]) (by simp)
        rw [hE'] at h2; cases h2; exact hd2
      -- what it views is of roots bound before it (`KeepH`)
      have hself : DSelf (keepCtx (y :: zs) x Γ Ey (.dtor f (Ty.kprod sw Ey.ty Ez.ty)) H) x := by
        intro E' hE' _ _ _ d hd _ hdx
        rw [keepCtx_x] at hE'; cases hE'
        rw [keepE_vdeps] at hd
        obtain ⟨Er, hEr, _⟩ := (hH.2 d hd).2
        rw [hdx, hx] at hEr; cases hEr
      exact ⟨_, StmtT.scopeD ⟨keepE Ey (.dtor f (Ty.kprod sw Ey.ty Ez.ty)) H, Ty.kprod sw Ey.ty Ez.ty, keepCtx_x, rfl, hsd,
          hsd.hasFn hfn, hdf.1, Ty.kprod_isStruct _ _ _⟩ hxF hs hpx (by rw [hsp]; exact hKOd) hWd hNd hΔd hself hFd hSd,
        hinv', hnv', hkeep.reshape hsh, hfz, Z, hZ.of_rootb hsh.rootb, ZKeep.refl _ _, trivial⟩
  | letcall hsrc hx hxF hc hs hpx _ hnrp _ =>
    intro m m' s' hcd hi hst Z hz
    rcases reap_or hst with ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ | hnr
    · exact pres_reapT ht0 hrs hcd hi hrk Z hz
    exact hcall hsrc hx hxF hc hs hpx hnrp hi hst hnr Z hz
  | letcallk hsrc hx hxF hc hkc hs hpx hnrp _ =>
    intro m m' s' hcd hi hst Z hz
    rcases reap_or hst with ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ | hnr
    · exact pres_reapT ht0 hrs hcd hi hrk Z hz
    exact hkept hsrc hx hxF hc hkc hs hpx hnrp hi hst hnr Z hz
  | assign hx hxF hmodes hr hty hxd _ hpin hds =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | assign _ he hsl hd =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have post := step_assign hi.toMInv hanch hx hxF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) (fun _ hy hyF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hy]) hyF) hmodes hr hty hxd he hsl hd hpin hds
      refine ⟨_, StmtT.skip, Inv.ofLeaf hi post.inv (by rw [post.nv]; simp) (by simp [Stmt.vars])
        (post.rel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h) rfl (covers_assign (covers_evalR hi.cover he) hsl hd) trivial,
        by rw [post.nv]; simp, post.rel.keep rfl rfl, post.frz, Z, ?_, ZKeep.refl _ _, trivial⟩
      -- (AGORA-937 B4: the value stored, read from the frame, keeps the frame clause)
      refine hz.leaf rfl rfl (by rw [post.nv]; simp) (fun p Ep hp hmp => post.rel.rootb_back hp hmp) (by simp [Stmt.spine])
        (fun v hv => by simp [Stmt.killVars] at hv) (fun p Ep w hp hmp hW hD hcw => ?_)
      refine (hr.frameCapsSet he hi.toMInv hcw (fun y hy => hD y (by simp [Stmt.killVars, hy])) ?_).of_st rfl
      rcases hW with hwz | ⟨d, hd, hb, -, rfl⟩
      · exact Or.inl fun h => hD _ (by simp [Stmt.killVars, h]) hwz
      rcases hi.anch p Ep hp hmp (by simp [Stmt.spine]) d hd hb with h' | ⟨_, hnk, _⟩
      · exact Or.inr h'
      · exact Or.inl fun h => hnk (by simp [Stmt.killVars, h])
  | @assignk ξ Γ F x y z Ex Ey Ez H zs sw hx hxl hxm hxF hxt hxd hxb hxn hend hy hys hzz hzl hzk hH hsw =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | assign _ he hsl hd =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      obtain ⟨Ey', hy', hyl, hym, _⟩ := hys y (by simp)
      rw [hy] at hy'; cases hy'
      obtain ⟨hyx, hzx, hxys, hxH⟩ := assignk_ne hx hxl hxn hy hys hzz hzl hzk
      have hno : ∀ w ∈ (Rhs.kpair sw y z).vars, w ∉ F → NoHeld Γ w :=
        fun w hw hwF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hw]) hwF
      have hnox : NoHeld Γ x := NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF
      -- the literal, typed as `letk` types it, into the context `K`
      obtain ⟨K, hr, hK⟩ := RhsT.keepPair (F := F) hy hys.d hzz hzl hzk hH hsw
      obtain ⟨post0, _⟩ := rhs_pres hi.toMInv hanch hr he hno
      have post := step_assign hi.toMInv hanch hx hxF hnox hno (Or.inl ⟨hxm, by simp [keepE]⟩) hr
        (by simp [keepE, hxt]) (by
          rw [keepE_vdeps]; intro hm; obtain ⟨d, hd, e⟩ := List.mem_map.mp hm; exact hxH d hd e)
        he hsl hd hend.1 (hK.dtorSafe hend.2.1)
      have hctx : setE (kill .replace false x K) x
          { (Rhs.kpair sw y z).bindE x (keepE Ey (Ty.kprod sw Ey.ty Ez.ty) H) with mode := Ex.mode } =
          setE K x (keepE Ey (Ty.kprod sw Ey.ty Ez.ty) H) := by
        rw [kill_unref (hK.unref hxn)]; simp [keepE, hxm]
      rw [hctx] at post
      -- `x` unbound first, its value dropped: then the literal is bound as by `letk`
      obtain ⟨ha1, hs1⟩ := he.pair_frame hyx hzx
      have hi0 := step_scopeExit hi.toMInv hanch hx (by rw [hxm]; simp) hxF hnox
        (by rw [← hs1]; exact hsl) (by rw [← ha1]; exact hd) hend
      rw [exitScope_unref hxn] at hi0
      have hmk := MInv.keepStep (m := m.unbind _ x) hi0 (fun p E hp => hanch p E (upd_none_get hp).1)
        (fun w hw hwF p E hp => hno w hw hwF p E (upd_none_get hp).1)
        (by rw [upd_ne _ _ hyx]; exact hy) (hys.unbind hxys).d (by rw [upd_ne _ _ hzx]; exact hzz) hzl hzk
        (hH.unbind hxH) (KeepUp.refl _) hsw (by simp) (hi.nvS x (by simp [Stmt.vars])) (he.pair_unbind hyx hzx _)
        (Or.inl rfl)
      rw [keepCtx_unbind, Mem.unbind_set] at hmk
      have hsh := SameShape.keep (tz := Ty.kprod sw Ey.ty Ez.ty) (H := H) (Ey := Ey) hK hxys
        (fun w hw => by obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2)
        hi.rootbLive post0.rel.rootb
      refine ⟨keepCtx (y :: zs) x Γ Ey (Ty.kprod sw Ey.ty Ez.ty) H, StmtT.skip,
        (show Inv _ _ F .skip from Inv.ofLeaf hi post.inv (by rw [post.nv]; simp) (by simp [Stmt.vars])
          (post.rel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h) rfl
          (covers_assign (covers_evalR hi.cover he) hsl hd) trivial).reshape hmk hsh,
        by rw [post.nv]; simp, (post.rel.keep rfl rfl).reshape hsh, post.frz, Z, ?_, ZKeep.refl _ _, trivial⟩
      refine (hz.leaf rfl rfl (by rw [post.nv]; simp) (fun p Ep hp hmp => post.rel.rootb_back hp hmp)
        (by simp [Stmt.spine]) (fun v hv => by simp [Stmt.killVars] at hv) (fun p Ep w hp hmp hW hD hcw => ?_)).of_rootb
        hsh.rootb
      refine (hr.frameCapsSet he hi.toMInv hcw (fun y hy => hD y (by simp [Stmt.killVars, hy])) ?_).of_st rfl
      rcases hW with hwz | ⟨d, hd, hb, -, rfl⟩
      · exact Or.inl fun h => hD _ (by simp [Stmt.killVars, h]) hwz
      rcases hi.anch p Ep hp hmp (by simp [Stmt.spine]) d hd hb with h' | ⟨_, hnk, _⟩
      · exact Or.inr h'
      · exact Or.inl fun h => hnk (by simp [Stmt.killVars, h])
  | @assignm ξ Γ F x y Ex Ey hx hxl hxm hxF hxt hxd hxb hxn hend hy hys hH =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | assign _ he hsl hd =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      obtain ⟨Ey', hy', hyl, hym, _⟩ := hys y (by simp)
      rw [hy] at hy'; cases hy'
      obtain ⟨hyx, hxys, hxH⟩ := assignm_ne hx hxl hxn hy hys
      have hH' : KeepH Γ [y] (Ey.held ++ []) := by rw [List.append_nil]; exact hH
      have hno : ∀ w ∈ (Rhs.var y).vars, w ∉ F → NoHeld Γ w :=
        fun w hw hwF => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, hw]) hwF
      have hnox : NoHeld Γ x := NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF
      -- the move, typed as `RhsT.moveOwn` types it, into the context `K`
      obtain ⟨K, hr, hK⟩ := RhsT.keepVar (F := F) hy hys
      obtain ⟨post0, _⟩ := rhs_pres hi.toMInv hanch hr he hno
      have post := step_assign hi.toMInv hanch hx hxF hnox hno (Or.inl ⟨hxm, by simp [keepE]⟩) hr
        (by simp [keepE, hxt]) (by
          rw [keepE_vdeps]; intro hm; obtain ⟨d, hd, e⟩ := List.mem_map.mp hm; exact hxH d hd e)
        he hsl hd hend.1 (hK.dtorSafe hend.2.1)
      have hctx : setE (kill .replace false x K) x
          { (Rhs.var y).bindE x (keepE Ey Ey.ty []) with mode := Ex.mode } =
          setE K x (keepE Ey Ey.ty []) := by
        rw [kill_unref (hK.unref hxn)]
        have hHy : ∀ d ∈ Ey.held ++ [], d.root ≠ y := fun d hd => ((hH'.2 d hd).1 y (by simp)).1
        have hro : (keepE Ey Ey.ty []).rootTo y x = keepE Ey Ey.ty [] := by
          simp only [Entry.rootTo, keepE]; rw [rootTo_of_not hHy]
        simp only [Rhs.bindE, Rhs.movesFrom, keepE, ↓reduceIte] at hro ⊢
        rw [hro, hxm]
      rw [hctx] at post
      -- `x` unbound first, its value dropped: then the owner is moved in as by `letk`
      obtain ⟨ha1, hs1⟩ := he.var_frame hyx
      have hi0 := step_scopeExit hi.toMInv hanch hx (by rw [hxm]; simp) hxF hnox
        (by rw [← hs1]; exact hsl) (by rw [← ha1]; exact hd) hend
      rw [exitScope_unref hxn] at hi0
      have hmk := MInv.keepStepVar (m := m.unbind _ x) hi0 (fun p E hp => hanch p E (upd_none_get hp).1)
        (fun w hw hwF p E hp => hno w hw hwF p E (upd_none_get hp).1)
        (by rw [upd_ne _ _ hyx]; exact hy) (hys.unbind hxys) (hH'.unbind hxH)
        (by simp) (hi.nvS x (by simp [Stmt.vars])) (he.var_unbind hyx _)
      rw [keepCtx_unbind, Mem.unbind_set] at hmk
      have hsh := SameShape.keep (tz := Ey.ty) (H := []) (Ey := Ey) hK hxys
        (fun w hw => by obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2)
        hi.rootbLive post0.rel.rootb
      refine ⟨keepCtx [y] x Γ Ey Ey.ty [], StmtT.skip,
        (show Inv _ _ F .skip from Inv.ofLeaf hi post.inv (by rw [post.nv]; simp) (by simp [Stmt.vars])
          (post.rel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h) rfl
          (covers_assign (covers_evalR hi.cover he) hsl hd) trivial).reshape hmk hsh,
        by rw [post.nv]; simp, (post.rel.keep rfl rfl).reshape hsh, post.frz, Z, ?_, ZKeep.refl _ _, trivial⟩
      refine (hz.leaf rfl rfl (by rw [post.nv]; simp) (fun p Ep hp hmp => post.rel.rootb_back hp hmp)
        (by simp [Stmt.spine]) (fun v hv => by simp [Stmt.killVars] at hv) (fun p Ep w hp hmp hW hD hcw => ?_)).of_rootb
        hsh.rootb
      refine (hr.frameCapsSet he hi.toMInv hcw (fun y hy => hD y (by simp [Stmt.killVars, hy])) ?_).of_st rfl
      rcases hW with hwz | ⟨d, hd, hb, -, rfl⟩
      · exact Or.inl fun h => hD _ (by simp [Stmt.killVars, h]) hwz
      rcases hi.anch p Ep hp hmp (by simp [Stmt.spine]) d hd hb with h' | ⟨_, hnk, _⟩
      · exact Or.inr h'
      · exact Or.inl fun h => hnk (by simp [Stmt.killVars, h])
  | ite hsa hsb _ ha hb _ _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | iteT _ _ =>
      exact ⟨_, ha, hi.respine (by rw [src_spine hsa]; rfl) (fun v hv => by
        simp [Stmt.vars, hv]) (catchOK_src hsa) (PinOK.of_spine_nil (src_spine hsa)) (DtorPinOK.of_spine_nil (src_spine hsa)), Nat.le_refl _, (CtxRel.refl _).keep rfl (src_spine hsa), fun _ _ => rfl,
        Z, hz.restmt rfl (src_spine hsa) (fun v hv => by simp [Stmt.killVars, hv])
          (fun c hc => by rw [Stmt.catchFrames_src hsa] at hc; cases hc), ZKeep.refl _ _, trivial⟩
    | iteF _ =>
      exact ⟨_, hb, hi.respine (by rw [src_spine hsb]; rfl) (fun v hv => by
        simp [Stmt.vars, hv]) (catchOK_src hsb) (PinOK.of_spine_nil (src_spine hsb)) (DtorPinOK.of_spine_nil (src_spine hsb)), Nat.le_refl _, (CtxRel.refl _).keep rfl (src_spine hsb), fun _ _ => rfl,
        Z, hz.restmt rfl (src_spine hsb) (fun v hv => by simp [Stmt.killVars, hv])
          (fun c hc => by rw [Stmt.catchFrames_src hsb] at hc; cases hc), ZKeep.refl _ _, trivial⟩
  | «while» hsrc hc hs _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | «while» =>
      refine ⟨_, StmtT.ite (by simp [Stmt.src, hsrc]) rfl hc
        (StmtT.seq (by simp [Stmt.src, hsrc]) hs (StmtT.while hsrc hc hs)) StmtT.skip,
        hi.respine rfl (fun v hv => ?_) (catchOK_src (by simp [Stmt.src, hsrc])) (PinOK.of_spine_nil rfl)
          (DtorPinOK.of_spine_nil rfl),
        Nat.le_refl _,
        (CtxRel.refl _).keep rfl rfl, fun _ _ => rfl,
        Z, hz.restmt rfl rfl (fun v hv => by
          simp only [Stmt.killVars, List.mem_append, List.not_mem_nil, or_false] at hv ⊢; grind)
          (fun c hc => by simp [Stmt.catchFrames] at hc), ZKeep.refl _ _, trivial⟩
      simp only [Stmt.vars, List.mem_append, List.not_mem_nil, or_false] at hv ⊢
      grind
  | @push ξ Γ Γ1 F x y Ex Ey Ex1 t D hx hl hty hcan hxF hy hly htyy hyx hpa hxD hx1 hl1 hds hdbp hofx =>
    intro m m' s' hcd hi hst Z hz
    have hanch := hi.leafAnch rfl
    have hanchS := hi.leafAnchS rfl
    have hgo : ∀ {m1 : Mem} {v : Val}, TakeVal m y v m1 →
        RhsPost m m1 Γ Γ1 F ∧ Pushed m1 Γ1 t v D := fun htk =>
      push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
    have fin : ∀ {m1 m' : Mem} {v : Val}, TakeVal m y v m1 →
        MInv m' (setE (kill .realloc t.holdsView x Γ1) x (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) →
        m'.nv = m1.nv → Covers m' → (∀ v, v ≠ x → m'.st v = m1.st v) →
        (MInv m' (setE (kill .realloc t.holdsView x Γ1) x (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) →
          ∀ D' w, x ∉ D' → y ∉ D' → FrameCaps m D' w → FrameCaps m' D' w) →
        ∃ Γ', StmtT P ξ Γ' F .skip (setE (kill .realloc t.holdsView x Γ1) x
            (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) ∧ Inv m' Γ' F .skip ∧ m.nv ≤ m'.nv ∧
          Keep Γ Γ' (.push x y) .skip ∧ Frz F m m' ∧ ∃ Z', HeldZ m' Γ' Z' .skip ∧ ZKeep Γ Z Z' ∧
          CallTy P Γ' (.push x y) .skip := by
      intro m1 m' v htk hinv hnv hcov hst1 hsc
      obtain ⟨post, _⟩ := hgo htk
      have hanch1 := post.rel.anchS hanchS
      obtain ⟨E0, h0, hm0, ht0⟩ := post.rel.mode x Ex1 hx1
      rw [hx] at h0; cases h0
      have hrel : CtxRel Γ (setE (kill .realloc t.holdsView x Γ1) x (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) :=
        post.rel.trans ((CtxRel.killH hanch1.toRH hxF .realloc t.holdsView
          (hmn_of_ne_replace _ (by decide) x)
          (RegionSpared.of_ne hx1 (by rw [hm0]; rcases hcan with h | ⟨b, h, _⟩ <;> rw [h] <;> simp) _ _)
          (HeldSpared.of_none (NoHeld.of_anchS hanch1 (by simp [Stmt.killVars]) hxF) _ _)).trans
          (CtxRel.setE (x := x) (Ex := killE .realloc t.holdsView x Ex1) (by simp [A2.kill, hx1])
            (by rw [pushE_mode, killE_mode]) (by rw [pushE_ty, killE_ty]) (by
              rw [killE_mode, hm0]; rcases hcan with h | ⟨b, h, _⟩ <;> rw [h] <;> simp)
            (fun hdb => by
              have hos1 : Ex1.mode.ownSlot = true := by
                rw [hm0]; rcases hcan with h | ⟨b, h, _⟩ <;> rw [h] <;> rfl
              -- (S2b: a container `letd` made takes nothing re-rooted, `pushE`)
              have hdb : Ex1.dbind = true := by simpa using hdb
              rw [pushE_of_dbind (by exact hdb)]
              -- (Agora #782: what is pushed into a `letd` binding, it views already)
              have hsub := hdbp hdb
              refine ⟨by rw [killE_dbind]; exact hdb, fun d hdd _ => ?_⟩
              rw [killE_vdeps]
              simp only [Entry.vdeps, hos1, ↓reduceIte, List.nil_append, List.mem_append] at hdd ⊢
              rcases hdd with hdd | hdd
              · exact hdd
              · exact hsub hdd)))
      exact ⟨_, StmtT.skip, Inv.ofLeaf hi hinv (by rw [hnv, post.nv]; exact Nat.le_refl _)
        (by simp [Stmt.vars]) (hrel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h) rfl hcov trivial,
        by rw [hnv, post.nv]; exact Nat.le_refl _,
        hrel.keep rfl rfl, fun w hw => by rw [hst1 w (fun e => hxF (e ▸ hw))]; exact post.frz w hw,
        Z, hz.leaf rfl rfl (by rw [hnv, post.nv]; exact Nat.le_refl _) (fun p Ep hp hmp => hrel.rootb_back hp hmp) (by simp [Stmt.spine])
          (fun v hv => by simp [Stmt.killVars] at hv)
          (fun _ _ _ _ _ _ hD hcw => hsc hinv _ _ (hD x (by simp [Stmt.killVars])) (hD y (by simp [Stmt.killVars])) hcw),
        ZKeep.refl _ _, trivial⟩
    have prep : ∀ {m1 : Mem} {v : Val}, TakeVal m y v m1 →
        Pushed m1 Γ1 t v D ∧ MInv m1 Γ1 ∧ canDo Ex1.mode .realloc ∧ Ex1.ty = .vec t ∧
        (RootbAnchS Γ1 F (Stmt.push x y).killVars) := by
      intro m1 v htk
      obtain ⟨post, hp⟩ := hgo htk
      obtain ⟨E0, h0, hm0, ht0⟩ := post.rel.mode x Ex1 hx1
      rw [hx] at h0; cases h0
      exact ⟨hp, post.inv, by rw [hm0]; exact hcan, by rw [ht0, hty], post.rel.anchS hanchS⟩
    -- (AGORA-937 B4: the clause after a push into `x`'s own `Vec`: the taken
    -- value was a live slot's, clean; the grown node is clean, and as an
    -- owned tree holds no handle)
    -- (AGORA-937 B4: the clause after a push into `x`'s own `Vec`: the taken
    -- value was the frame's, clean; the grown node is clean, and as an owned
    -- tree holds no handle)
    have pushOwnCaps : ∀ {m1 m0 : Mem} {v : Val} {t' : Ty} {c d c' d' : Nat} {es : List Val},
        TakeVal m y v m1 → m1.st x = some ⟨true, some (.node t' c d es)⟩ →
        MInv (m0.set x ⟨true, some (.node t' c' d' (es ++ [v]))⟩) (setE (kill .realloc t.holdsView x Γ1) x (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) →
        m0.st = m1.st → ∀ D' w, x ∉ D' → y ∉ D' → FrameCaps m D' w →
          FrameCaps (m0.set x ⟨true, some (.node t' c' d' (es ++ [v]))⟩) D' w := by
      intro m1 m0 v t' c d c' d' es htk hT hinv hst0 D' w hxD hyD hcw
      obtain ⟨_, hsy⟩ := htk.slot
      have hv : ValCapsInp v w := (hcw y _ _ hyD hsy).1
      have h1 : FrameCaps m1 D' w := htk.frameCaps hcw
      have hN : ValCapsInp (.node t' c' d' (es ++ [v])) w := (h1 x _ _ hxD hT).1.push hv
      refine (h1.of_st hst0).set (fun V e => ?_)
      cases e
      exact ⟨fun n hn => hN.sub hn, fun c hc =>
        (hinv.slot_no_href (x := x) (T := .node t' c' d' (es ++ [v])) (by simp [Mem.set, upd]) hc).elim⟩
    -- S2b: the container holds what was rooted at a moved element's old owner as rooted at itself
    have pushMove : ∀ {m1 m0 : Mem} {v : Val} {w : Slot}, TakeVal m y v m1 → m0.st = m1.st →
        MInv (m0.set x w) (setE (kill .realloc t.holdsView x Γ1) x { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView }) →
        MInv (m0.set x w) (setE (kill .realloc t.holdsView x Γ1) x
          (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) := by
      intro m1 m0 v w htk hst0 hinv
      obtain ⟨E0, h0, hm0, _⟩ := (hgo htk).1.rel.mode x Ex1 hx1
      rw [hx] at h0; cases h0
      have hos1 : Ex1.mode.ownSlot = true := by rw [hm0]; exact hcan.ownSlot
      have hpe := hinv.pushE (x := x) (y := y) (Ey := Ey) (E := { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })
        (by simp [setE]) hos1 fun ho => by
          obtain ⟨h1, Ey', h2, h3⟩ := PushArg.moveSlot hi.toMInv hy hly hpa htk (htyy ▸ ho)
          refine ⟨by rw [Mem.set_st, upd_ne _ _ hyx, hst0, h1], killE .realloc t.holdsView x Ey', ?_,
            by rw [killE_mode]; exact h3⟩
          simp [setE, upd_ne _ _ hyx, A2.kill, h2]
        (fun ho hl' hn' d hd hnm => PushArg.noRootY hi.toMInv.noSelf.noSelfDep hy hly htyy hpa (htyy ▸ ho) hx1
          (fun h => hyx h.symm) hl' hn' d
          (List.mem_append.mpr ((List.mem_append.mp hd).imp id (ownHeld_sub _ _ _ ·))) hnm)
      rwa [setE_setE_same] at hpe
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | push htk hT _ _ =>
      obtain ⟨hp, hinv1, hcan1, hty1, hanch1⟩ := prep htk
      exact fin htk (pushMove htk rfl (push_grow hinv1 hanch1.toH hx1 hl1 hcan1 hxF hty1 hT hp.ownHeld (fun h => hxD (ownHeld_roots h))
        (fun h => by simp [ownHeld, h])
        (Or.inl ⟨rfl, rfl, rfl⟩) hds (HeldSpared.of_none (NoHeld.of_anchS hanch1 (by simp [Stmt.killVars]) hxF) _ _) (hpa.ownFree_x hyx hx hx1 hofx))) rfl (covers_push (covers_takeVal hi.cover htk) hT)
        (fun w hw => by simp [upd_ne _ _ hw])
        (fun hinv D' w hxD hyD hcw => pushOwnCaps htk hT hinv rfl D' w hxD hyD hcw)
    | pushRealloc htk hT _ _ =>
      obtain ⟨hp, hinv1, hcan1, hty1, hanch1⟩ := prep htk
      exact fin htk (pushMove htk rfl (push_grow hinv1 hanch1.toH hx1 hl1 hcan1 hxF hty1 hT hp.ownHeld (fun h => hxD (ownHeld_roots h))
        (fun h => by simp [ownHeld, h])
        (Or.inr ⟨rfl, rfl, rfl⟩) hds (HeldSpared.of_none (NoHeld.of_anchS hanch1 (by simp [Stmt.killVars]) hxF) _ _) (hpa.ownFree_x hyx hx hx1 hofx))) rfl (covers_pushRealloc (covers_takeVal hi.cover htk) hT)
        (fun w hw => by simp [upd_ne _ _ hw])
        (fun hinv D' w hxD hyD hcw => pushOwnCaps htk hT hinv rfl D' w hxD hyD hcw)
  | @editB ξ Γ Γ1 F x op Ex Ex1 t D _ hx hmx hl hty hhv hxF harg hyx hx1 hl1 hthru =>
    intro m m' s' hcd hi hst Z hz
    have hanch := hi.leafAnch rfl
    have hanchS := hi.leafAnchS rfl
    have hyh : ∀ y, op.stored = some y → y ∉ F → (∀ Ey, Γ y = some Ey → Ey.mode ≠ .region) → NoHeld Γ y := fun y hy hyF _ =>
      NoHeld.of_anchS hanchS (Edit.stored_vars hy) hyF
    have hrel := CtxRel.editBH hanchS.toRH hx hmx harg hyx hx1 hl1 hthru hyh
    -- AGORA-937 (item 3): a frame binds no region, so every root the change reaches is an owner
    have hthru : ThruOK Γ1 F op Ex.ty Ex1.path := hthru.toOK fun v E h hr => by
      obtain ⟨E0, h0, hm, _⟩ := (harg.ctxRelH hanchS.toRH hyh).mode v E h
      exact hi.toMInv.noRegion v E0 h0 (hm ▸ hr)
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    rw [hE1] at hx1 hl1 hthru hrel ht0 ⊢
    -- the roots own their slots, so the change lands in one of their trees
    have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
      fun d hd => by
        obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
        exact ⟨Er, hEr, hcan.ownSlot⟩
    have fin : ∀ {m'' : Mem}, MInv m'' (setE (killThru op Ex.ty Ex.path Γ1) x Ex) → m''.nv = m.nv →
        Covers m'' → Frz F m m'' →
        (MInv m'' (setE (killThru op Ex.ty Ex.path Γ1) x Ex) → ∀ D' w, (∀ v ∈ (Stmt.edit true x op).killVars, v ∉ D') → FrameCaps m D' w →
          FrameCaps m'' D' w) →
        ∃ Γ', StmtT P ξ Γ' F .skip (setE (killThru op Ex.ty Ex.path Γ1) x Ex) ∧ Inv m'' Γ' F .skip ∧
          m.nv ≤ m''.nv ∧ Keep Γ Γ' (.edit true x op) .skip ∧ Frz F m m'' ∧
          ∃ Z', HeldZ m'' Γ' Z' .skip ∧ ZKeep Γ Z Z' ∧
          CallTy P Γ' (.edit true x op) .skip :=
      -- (AGORA-963 step 3: the tree changed through the borrow, and the value
      -- stored into it, were the store's)
      fun hinv hnv hcov hfz hsc => ⟨_, StmtT.skip, Inv.ofLeaf hi hinv (by rw [hnv]; exact Nat.le_refl _)
        (by simp [Stmt.vars]) (hrel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h) rfl hcov trivial, by rw [hnv]; exact Nat.le_refl _,
        hrel.keep rfl rfl, hfz,
        Z, hz.leaf rfl rfl (by rw [hnv]; exact Nat.le_refl _) (fun p Ep hp hmp => hrel.rootb_back hp hmp) (by simp [Stmt.spine])
          (fun v hv => by simp [Stmt.killVars] at hv) (fun _ _ _ _ _ _ hD hcw => hsc hinv _ _ hD hcw),
        ZKeep.refl _ _, trivial⟩
    have hbE : LiveBack Γ1 (setE (killThru op Ex.ty Ex.path Γ1) x Ex) :=
      (LiveBack.killThru _ _ _ _).setLive hx1 hl1 _
    cases harg with
    | @push y Ey _ _ _ hy hly htyy hpa =>
      have hyx' : y ≠ x := hyx y rfl
      cases hst with
      | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
      | editPush htk hno hr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          post.inv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editB_push post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hxF hyx' hthru hthru.spared hp
            hno hr) (by simp [post.nv]) (covers_editPush (covers_takeVal hi.cover htk) hno.2.2.1 hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))]; exact post.frz w hw)
          (fun hinv D' w hD hcw => by
            obtain ⟨_, hsy⟩ := htk.slot
            have hv : ValCapsInp _ w := (hcw _ _ _ (hD y (by simp [Stmt.killVars, Edit.vars])) hsy).1
            exact (htk.frameCaps hcw).editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => hN.push hv)
              (fun e he => by
                rcases List.mem_append.mp he with he | he
                · exact Or.inl he
                · simp at he; subst he; exact Or.inr fun z hz => hv.sub hz)
              (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc))
      | editPushRealloc htk hno hr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          post.inv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editB_pushRealloc post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hxF hyx'
            hthru hthru.spared hp hno hr) (by simp [post.nv])
          (covers_editPushRealloc (covers_takeVal hi.cover htk) hno.2.2.1 hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))]; exact post.frz w hw)
          (fun hinv D' w hD hcw => by
            obtain ⟨_, hsy⟩ := htk.slot
            have hv : ValCapsInp _ w := (hcw _ _ _ (hD y (by simp [Stmt.killVars, Edit.vars])) hsy).1
            exact (htk.frameCaps hcw).editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => hN.push hv)
              (fun e he => by
                rcases List.mem_append.mp he with he | he
                · exact Or.inl he
                · simp at he; subst he; exact Or.inr fun z hz => hv.sub hz)
              (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc))
    | trunc _ =>
      cases hst with
      | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
      | editTrunc _ hno hfr hr =>
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          hi.toMInv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editB_trunc hi.toMInv hanch hx1 hmx hl1 hty hhv hxF hthru hthru.spared hno hfr hr) (by simp)
          (covers_editTrunc hi.cover hno.2.2.1 hfr hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))])
          (fun hinv D' w _ hcw => hcw.editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => hN.node_sub fun e he => List.mem_of_mem_take he)
              (fun e he => Or.inl (List.mem_of_mem_take he)) (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc))
    | @set i y Ey _ _ _ _ hy hly htyy hpa =>
      cases hst with
      | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
      | editSet hn _ htk hno hfr hr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          post.inv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editB_set post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hthru hthru.spared hp hn hno hfr
            hr) (by simp [post.nv]) (covers_editSet (covers_takeVal hi.cover htk) hno.2.2.1 hn hfr hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))]; exact post.frz w hw)
          (fun hinv D' w hD hcw => by
            obtain ⟨_, hsy⟩ := htk.slot
            have hv : ValCapsInp _ w := (hcw _ _ _ (hD y (by simp [Stmt.killVars, Edit.vars])) hsy).1
            refine (htk.frameCaps hcw).editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => ?_)
              (fun e he => by
                rcases List.mem_or_eq_of_mem_set he with he | rfl
                · exact Or.inl he
                · exact Or.inr fun z hz => hv.sub hz)
              (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc)
            refine ValCapsInp.of_children (fun _ _ _ _ _ he => by cases he) (fun e hc => ?_)
            cases hc with
            | elem he =>
              rcases List.mem_or_eq_of_mem_set he with he | rfl
              · exact hN.child (Child.elem he)
              · exact hv)
      | editSetOOB _ htk hno _ hfr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        exact fin (MInv.editB_setOOB post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hthru hthru.spared hp hno hfr)
          (by simp [post.nv]) (covers_editSetOOB (covers_takeVal hi.cover htk) hfr) post.frz
          (fun _ D' w _ hcw => (htk.frameCaps hcw).of_st rfl)
  | @editBV ξ Γ Γ1 F x op Ex Ex1 t D bb hx hmx hl hty hhv hfn hxF harg hyx hx1 hl1 _ hthru hV =>
    intro m m' s' hcd hi hst Z hz
    have hanch := hi.leafAnch rfl
    have hanchS := hi.leafAnchS rfl
    have hyh : ∀ y, op.stored = some y → y ∉ F → (∀ Ey, Γ y = some Ey → Ey.mode ≠ .region) → NoHeld Γ y := fun y hy hyF _ =>
      NoHeld.of_anchS hanchS (Edit.stored_vars hy) hyF
    have hrel := CtxRel.editBVH hanchS.toRH hx hmx harg hyx hx1 hl1 hthru
      (hV.mono (List.subset_append_left _ _)) hyh
      (NoHeldV.of_anchS ((harg.ctxRelH hanchS.toRH hyh).anchS hanchS) hthru)
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    rw [hE1] at hx1 hl1 hthru hV hrel ht0 hfn ⊢
    -- AGORA-901: what the stored value captures by name, `x` and its owners hold
    have hvnOf : ∀ {m0 : Mem} {v : Val}, Pushed m0 Γ1 t v D → NamesHeld Γ1 Ex v := fun hp cc hcc => by
      rcases hfn with hf | hf
      · rw [hp.wf.names_nil_fn hf] at hcc; cases hcc
      · exact hf _ (hp.nin cc hcc) rfl
    -- the roots own their slots, so the change lands in one of their trees
    have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
      fun d hd => by
        obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
        exact ⟨Er, hEr, hcan.ownSlot⟩
    have fin : ∀ {m'' : Mem}, MInv m'' (setE (holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1)) x
        { Ex with held := Ex.held ++ memDeps D }) → m''.nv = m.nv → Covers m'' → Frz F m m'' →
        (MInv m'' (setE (holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1)) x
          { Ex with held := Ex.held ++ memDeps D }) → ∀ D' w, (∀ v ∈ (Stmt.edit true x op).killVars, v ∉ D') → FrameCaps m D' w →
          FrameCaps m'' D' w) →
        ∃ Γ', StmtT P ξ Γ' F .skip (setE (holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1)) x
          { Ex with held := Ex.held ++ memDeps D }) ∧ Inv m'' Γ' F .skip ∧
          m.nv ≤ m''.nv ∧ Keep Γ Γ' (.edit true x op) .skip ∧ Frz F m m'' ∧
          ∃ Z', HeldZ m'' Γ' Z' .skip ∧ ZKeep Γ Z Z' ∧
          CallTy P Γ' (.edit true x op) .skip :=
      -- (AGORA-963 step 3: the tree changed through the borrow, and the value
      -- stored into it, were the store's)
      fun hinv hnv hcov hfz hsc => ⟨_, StmtT.skip, Inv.ofLeaf hi hinv (by rw [hnv]; exact Nat.le_refl _)
        (by simp [Stmt.vars]) (hrel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h) rfl hcov trivial, by rw [hnv]; exact Nat.le_refl _,
        hrel.keep rfl rfl, hfz,
        Z, hz.leaf rfl rfl (by rw [hnv]; exact Nat.le_refl _) (fun p Ep hp hmp => hrel.rootb_back hp hmp) (by simp [Stmt.spine])
          (fun v hv => by simp [Stmt.killVars] at hv) (fun _ _ _ _ _ _ hD hcw => hsc hinv _ _ hD hcw),
        ZKeep.refl _ _, trivial⟩
    have hbE : LiveBack Γ1 (setE (holdThru (memDeps D) Ex.path (killThruV op Ex.ty Ex.path Γ1)) x
          { Ex with held := Ex.held ++ memDeps D }) := by
      refine LiveBack.setLive ((LiveBack.killThruV _ _ _ _).trans (LiveBack.holdThru _ _ _)) hx1 hl1 _
    cases harg with
    | @push y Ey _ _ _ hy hly htyy hpa =>
      have hyx' : y ≠ x := hyx y rfl
      cases hst with
      | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
      | editPush htk hno hr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          post.inv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editBV_push post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hthru (NoHeldV.of_anchS (post.rel.anchS hanchS) hthru) hV
            memDeps_noName hp.mem (hvnOf hp) hno (Or.inl ⟨rfl, rfl, rfl⟩) hr) (by simp [post.nv])
          (covers_editPush (covers_takeVal hi.cover htk) hno.2.2.1 hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))]; exact post.frz w hw)
          (fun hinv D' w hD hcw => by
            obtain ⟨_, hsy⟩ := htk.slot
            have hv : ValCapsInp _ w := (hcw _ _ _ (hD y (by simp [Stmt.killVars, Edit.vars])) hsy).1
            exact (htk.frameCaps hcw).editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => hN.push hv)
              (fun e he => by
                rcases List.mem_append.mp he with he | he
                · exact Or.inl he
                · simp at he; subst he; exact Or.inr fun z hz => hv.sub hz)
              (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc))
      | editPushRealloc htk hno hr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          post.inv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editBV_push post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hthru (NoHeldV.of_anchS (post.rel.anchS hanchS) hthru) hV
            memDeps_noName hp.mem (hvnOf hp) hno (Or.inr ⟨rfl, rfl, rfl⟩) hr) (by simp [post.nv])
          (covers_editPushRealloc (covers_takeVal hi.cover htk) hno.2.2.1 hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))]; exact post.frz w hw)
          (fun hinv D' w hD hcw => by
            obtain ⟨_, hsy⟩ := htk.slot
            have hv : ValCapsInp _ w := (hcw _ _ _ (hD y (by simp [Stmt.killVars, Edit.vars])) hsy).1
            exact (htk.frameCaps hcw).editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => hN.push hv)
              (fun e he => by
                rcases List.mem_append.mp he with he | he
                · exact Or.inl he
                · simp at he; subst he; exact Or.inr fun z hz => hv.sub hz)
              (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc))
    | trunc _ =>
      cases hst with
      | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
      | editTrunc _ hno hfr hr =>
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          hi.toMInv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editBV_trunc hi.toMInv hanch hx1 hmx hl1 hty hhv hthru (NoHeldV.of_anchS hanchS hthru) hV hno hfr hr) (by simp)
          (covers_editTrunc hi.cover hno.2.2.1 hfr hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))])
          (fun hinv D' w _ hcw => hcw.editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => hN.node_sub fun e he => List.mem_of_mem_take he)
              (fun e he => Or.inl (List.mem_of_mem_take he)) (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc))
    | @set i y Ey _ _ _ _ hy hly htyy hpa =>
      cases hst with
      | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
      | editSet hn _ htk hno hfr hr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        obtain ⟨dep, hdm, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
          post.inv.thru_owner hx1 hmx hl1 hty hro hthru.noShare
        obtain ⟨rfl, -⟩ := huniq _ _ _ _ _ _ hno
        have hoF := (hthru dep hdm).1
        exact fin (MInv.editBV_set post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hthru (NoHeldV.of_anchS (post.rel.anchS hanchS) hthru) hV
            memDeps_noName hp.mem (hvnOf hp) hn hno hfr hr) (by simp [post.nv])
          (covers_editSet (covers_takeVal hi.cover htk) hno.2.2.1 hn hfr hr)
          (fun w hw => by rw [Mem.set_st, upd_ne _ _ (show w ≠ dep.root from fun e => hoF (e ▸ hw))]; exact post.frz w hw)
          (fun hinv D' w hD hcw => by
            obtain ⟨_, hsy⟩ := htk.slot
            have hv : ValCapsInp _ w := (hcw _ _ _ (hD y (by simp [Stmt.killVars, Edit.vars])) hsy).1
            refine (htk.frameCaps hcw).editNode hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz]) (fun hN => ?_)
              (fun e he => by
                rcases List.mem_or_eq_of_mem_set he with he | rfl
                · exact Or.inl he
                · exact Or.inr fun z hz => hv.sub hz)
              (fun c hc => hinv.slot_no_href (x := dep.root) (by simp [Mem.set, upd]) hc)
            refine ValCapsInp.of_children (fun _ _ _ _ _ he => by cases he) (fun e hc => ?_)
            cases hc with
            | elem he =>
              rcases List.mem_or_eq_of_mem_set he with he | rfl
              · exact hN.child (Child.elem he)
              · exact hv)
      | editSetOOB _ htk hno _ hfr =>
        obtain ⟨post, hp⟩ := push_take hi.toMInv hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (by simp [Stmt.killVars, Edit.vars]) h) hpa htk
        exact fin (MInv.editBV_setOOB post.inv (post.rel.anchS hanchS).toH hx1 hmx hl1 hty hhv hthru (NoHeldV.of_anchS (post.rel.anchS hanchS) hthru) hV
            memDeps_noName hp.mem hno hfr)
          (by simp [post.nv]) (covers_editSetOOB (covers_takeVal hi.cover htk) hfr) post.frz
          (fun _ D' w _ hcw => (htk.frameCaps hcw).of_st rfl)
  | @withElem ξ Γ Γ1 Δ1 Δ F y x i k Ey E hsrc hx hxF _ _ _ hpin _ hr hs hpush hnix hpx _ _ _ _ =>
    -- element `n` moves out to `x`, as a pop of it moved to the end (`elem_pres`)
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | @withElem _ _ _ _ t c d n es hn hT hc hd _ hmx =>
      have hyF : y ∉ F := by cases hr; assumption
      have hxy : x ≠ y := fun e => by
        subst e; cases hr with | pop hy => simp [A2.kill, hx] at hy
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      obtain ⟨post, out, hcov⟩ := elem_pres hi.toMInv hanch hpin (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hyF) hr hn hT hc hd
      have hx1 : Γ1 x = none := by
        have := post.cdom x; rw [hx] at this; cases h : Γ1 x <;> simp_all
      have hxn : x < m.nv := hi.nvS x (by simp [Stmt.vars])
      have hm := post.inv.add hx1 (by simpa using hxn) out
        (fun h => by rw [(RhsT.dtor_false hr).1] at h; cases h)
        (fun h => by rw [(RhsT.dtor_false hr).2] at h; cases h) (fun h => by rw [(RhsT.dtor_false hr).2] at h; cases h)
        (hr.freshOK (hi.toMInv.fresh.kill _ _ _)).2.1
      have hnrb : E.mode ≠ .rootb := by rcases out.mode with h | h <;> rw [h] <;> simp
      have hanch1 := post.rel.anchS hanchS
      have hsp : k.spine = [] := src_spine hsrc
      refine ⟨setE Γ1 x E, StmtT.scope ⟨E, by simp [setE], hnrb⟩ hxF
        (StmtT.give hyF hs hpush hnix) hpx, ?_, by simp, ?_, fun v hv => ?_,
        Z, ?_, ZKeep.refl _ _, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the element and the rest of the frame's `Vec` were the `Vec`'s)
        refine hz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp)
          (fun p Ep hp hmp => ?_)
          (fun v hv => by simp [Stmt.spine, hsp] at hv; subst hv; exact hx) (fun v hv => ?_) (fun _ _ _ _ _ _ hD hcw => ?_)
        · have hpx : p ≠ x := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
          simp only [setE, upd_ne _ _ hpx] at hp
          exact post.rel.rootb_back hp hmp
        · simp only [Stmt.killVars, Expr.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv ⊢
          rcases hv with h | h | h | h <;> simp [h]
        · have hyD := hD y (by simp [Stmt.killVars])
          have hN := (hcw y _ _ hyD hT).1
          have hel : ∀ e ∈ es.take n ++ es.drop (n + 1), e ∈ es := fun e he => by
            rcases List.mem_append.mp he with he | he
            · exact List.mem_of_mem_take he
            · exact List.mem_of_mem_drop he
          refine (hcw.set (y := y) (o := true) (v := some (.node t c d (es.take n ++ es.drop (n + 1))))
            (fun V e => ?_)).set (fun V e => ?_)
          · cases e
            refine ⟨fun z hz => ?_, fun c' hc => ?_⟩
            · cases hz with
              | refl => exact hN.node_sub hel
              | child hm hz => exact hN.sub (Sub.child (hel _ hm) hz)
            · cases hc with
              | child hm hz => exact (hi.toMInv.slot_no_href hT (Sub.child (hel _ hm) hz)).elim
          · cases e
            have hsT : ∀ z, Sub z es[n] → Sub z (.node t c d es) := fun z hz => Sub.child (List.getElem_mem hn) hz
            exact ⟨fun z hz => hN.sub (hsT z hz), fun c' hc => (hi.toMInv.slot_no_href hT (hsT _ hc)).elim⟩
      · -- (AGORA-963 step 3: the element and the rest of the `Vec` were the `Vec`'s)
        refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine, hsp])
          (by simp [Stmt.spine, hsp, setE]) (show CatchOK _ k from catchOK_src hsrc)
          (covers_take (hcov hi.cover) (fun T h => by
            unfold OwnedAt at h; simp [upd_ne _ _ hxy, hmx] at h))
          (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
            have hpx : p ≠ x := fun h => by
              rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
            simp only [setE, upd_ne _ _ hpx] at hp
            exact ⟨Ep, post.rel.rootb_back hp hmp, hmp, rfl⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hx))
          (show PinOK _ k from PinOK.of_spine_nil hsp)
          (dtorOut_fresh post.inv (fun v Ev hv hd hos hn hvs => by
            have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
            simp only [setE, upd_ne _ _ hvx] at hv
            exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hx1))
          ⟨fun _ _ _ _ _ _ _ _ hdk => (by simp [Stmt.spine, hsp] at hdk),
            show DtorPinOK _ k from DtorPinOK.of_spine_nil hsp⟩
        · simp only [Mem.set_nv]
          simp only [Stmt.vars, List.mem_cons] at hv
          rcases hv with rfl | rfl | rfl | hv
          · exact hxn
          · exact hxn
          · exact hi.nvS _ (by simp [Stmt.vars])
          · exact hi.nvS v (by simp [Stmt.vars, hv])
        · simp only [Mem.set_nv]; exact hi.nvF v hv
        · intro p Ep hp hmp _
          by_cases hpx : p = x
          · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
            exact absurd hmp hnrb
          · simp only [setE, upd_ne _ _ hpx] at hp
            refine ((hanch1 p Ep hp hmp).setE_none hx1 _).anti fun v hv => ?_
            simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
            rcases hv with h | h | h | h
            · exact Or.inl (Or.inl h)
            · exact Or.inl (Or.inr (Or.inl h))
            · exact Or.inl (Or.inl h)
            · exact Or.inr h
      · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
          (post.rel.dkeep.mono (fun _ _ h => by cases h)).setE
            (fun _ _ _ hxs => absurd (by simp [Stmt.spine]) hxs)⟩
        · have hvx : v ≠ x := fun h => by subst h; rw [hx] at hv; cases hv
          refine ⟨by simp [Stmt.spine, hsp, hvx], ?_⟩
          have hk := post.rel.keep (s := .skip) (s' := .skip) rfl rfl
          obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 v Ev hv (by simp [Stmt.spine])
          exact ⟨E', by simp [setE, upd_ne _ _ hvx, h'], hm', ht', hrb'⟩
        · have hvx : v ≠ x := fun h => by subst h; simp [Stmt.spine] at hvs
          simp only [setE, upd_ne _ _ hvx] at hv
          obtain ⟨E0, h0, _⟩ := post.rel.mode v Ev hv
          exact ⟨by simp [Stmt.spine], E0, h0⟩
      · have hvx : v ≠ x := fun e => hxF (e ▸ hv)
        simp only [Mem.set_st, upd_ne _ _ hvx]; exact post.frz v hv
  | @takeB ξ Γ Δ F x y i k Ex t hsrc hy hyF hx hmx hl hty hhv _ hie hthru _ hs hend _ =>
    -- element `n` moves out to `y` through the borrow `x` (`takeB_pres`), and
    -- the body runs in `y`'s scope, as a `letv`'s does
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | @takeB _ _ o _ _ n T T' t' c d es hn _ hno hmx' hr =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      obtain ⟨Γ1, hΓ1⟩ : ∃ Γ1, Γ1 = setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex := ⟨_, rfl⟩
      obtain ⟨post, out, hcov⟩ := takeB_pres hi.toMInv hanchS hx hmx hl hty hhv hie (hthru.toOK hi.toMInv.noRegion) hn hno hr
      rw [← hΓ1] at post out hs
      have hy1 : Γ1 y = none := by
        have := post.cdom y; rw [hy] at this; cases h : Γ1 y <;> simp_all
      have hyn : y < m.nv := hi.nvS y (by simp [Stmt.vars])
      have hm := post.inv.add hy1 (by simpa using hyn) out
        (fun h => by rw [compE_dtor Ex t] at h; cases h)
        (fun h => by rw [compE_dbind Ex t] at h; cases h)
        (fun h => by rw [compE_dbind Ex t] at h; cases h)
      have hnrb : (compE Ex t).mode ≠ .rootb := by rcases out.mode with h | h <;> rw [h] <;> simp
      have hanch1 := post.rel.anchS hanchS
      have hsp : k.spine = [] := src_spine hsrc
      have hyo : y ≠ o := fun e => by subst e; rw [hno.2.2.1] at hmx'; cases hmx'
      refine ⟨setE Γ1 y (compE Ex t), StmtT.scope ⟨compE Ex t, by simp [setE], hnrb⟩ hyF hs hend, ?_,
        by simp, ?_, fun v hv => ?_, Z, ?_, ZKeep.refl _ _, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the element and the rewritten tree were the tree's; the
        -- node is reached through the frame's borrow `x`, so clean)
        refine hz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp)
          (fun p Ep hp hmp => ?_)
          (fun v hv => by simp [Stmt.spine, hsp] at hv; subst hv; exact hy) (fun v hv => ?_) (fun _ _ _ _ _ _ hD hcw => ?_)
        · have hpy : p ≠ y := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
          simp only [setE, upd_ne _ _ hpy] at hp
          exact post.rel.rootb_back hp hmp
        · simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
          rcases hv with h | h <;> simp [h]
        · have hN := hcw.nodeOf (hD x (by simp [Stmt.killVars])) hno
          have hsT : ∀ z, Sub z es[n] → Sub z T := fun z hz =>
            Sub.trans (Sub.child (List.getElem_mem hn) hz) hno.sub
          refine (hcw.editNode (m' := m.set o ⟨true, some T'⟩) hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz])
              (fun hN => hN.node_sub fun e he => List.mem_of_mem_eraseIdx he)
              (fun e he => Or.inl (List.mem_of_mem_eraseIdx he))
              (fun c' hc => hm.slot_no_href (x := o) (T := T') (by simp [Mem.set, upd, Ne.symm hyo]) hc)).set
            (fun V e => ?_)
          cases e
          exact ⟨fun z hz => hN.sub (Sub.child (List.getElem_mem hn) hz),
            fun c' hc => (hi.toMInv.slot_no_href hno.2.2.1 (hsT _ hc)).elim⟩
      · -- (AGORA-963 step 3: the element and the rewritten tree were the tree's)
        refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine, hsp])
          (by simp [Stmt.spine, hsp, setE]) (show CatchOK _ k from catchOK_src hsrc)
          (covers_take (hcov hi.cover) (fun T h => by
            unfold OwnedAt at h; simp [upd_ne _ _ hyo, hmx'] at h))
          (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
            have hpy : p ≠ y := fun h => by
              rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
            simp only [setE, upd_ne _ _ hpy] at hp
            exact ⟨Ep, post.rel.rootb_back hp hmp, hmp, rfl⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hy))
          (show PinOK _ k from PinOK.of_spine_nil hsp)
          (dtorOut_fresh post.inv (fun v Ev hv hd hos hn hvs => by
            have hvy : v ≠ y := fun h => hvs (by simp [Stmt.spine, h])
            simp only [setE, upd_ne _ _ hvy] at hv
            exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hy1))
          ⟨fun _ _ _ _ _ _ _ _ hdk => (by simp [hsp] at hdk),
            show DtorPinOK _ k from DtorPinOK.of_spine_nil hsp⟩
        · simp only [Mem.set_nv]
          simp only [Stmt.vars, List.mem_cons] at hv
          rcases hv with rfl | hv
          · exact hyn
          · exact hi.nvS v (by simp [Stmt.vars, hv])
        · simp only [Mem.set_nv]; exact hi.nvF v hv
        · intro p Ep hp hmp _
          by_cases hpy : p = y
          · subst hpy; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
            exact absurd hmp hnrb
          · simp only [setE, upd_ne _ _ hpy] at hp
            refine ((hanch1 p Ep hp hmp).setE_none hy1 _).anti fun v hv => ?_
            simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
            first | (rcases hv with h | h <;> simp [h] <;> done) | (simp_all; done) | (rcases hv with h | h | h | h | h <;> simp_all [Expr.vars] <;> done)
      · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
          (post.rel.dkeep.mono (fun _ _ h => by cases h)).setE
            (fun _ _ _ hys => absurd (by simp [Stmt.spine]) hys)⟩
        · have hvy : v ≠ y := fun h => by subst h; rw [hy] at hv; cases hv
          refine ⟨by simp [Stmt.spine, hsp, hvy], ?_⟩
          have hk := post.rel.keep (s := .skip) (s' := .skip) rfl rfl
          obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 v Ev hv (by simp [Stmt.spine])
          exact ⟨E', by simp [setE, upd_ne _ _ hvy, h'], hm', ht', hrb'⟩
        · have hvy : v ≠ y := fun h => by subst h; simp [Stmt.spine] at hvs
          simp only [setE, upd_ne _ _ hvy] at hv
          obtain ⟨E0, h0, _⟩ := post.rel.mode v Ev hv
          exact ⟨by simp [Stmt.spine], E0, h0⟩
      · have hvy : v ≠ y := fun e => hyF (e ▸ hv)
        simp only [Mem.set_st, upd_ne _ _ hvy]; exact post.frz v hv
  | @takeBV ξ Γ Δ F x y i k Ex t hsrc hy hyF hx hmx hl hty hhv _ hie _ hthru hV _ hs hend _ =>
    -- AGORA-897: element `n`, which holds views, moves out to `y` through
    -- the borrow `x` (`takeBV_pres`), and
    -- the body runs in `y`'s scope, as a `letv`'s does
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | @takeB _ _ o _ _ n T T' t' c d es hn _ hno hmx' hr =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      obtain ⟨Γ1, hΓ1⟩ : ∃ Γ1, Γ1 = setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex := ⟨_, rfl⟩
      obtain ⟨post, out, hcov⟩ := takeBV_pres hi.toMInv hanchS hx hmx hl hty hhv hie hthru hV hn hno hr
      rw [← hΓ1] at post out hs
      have hy1 : Γ1 y = none := by
        have := post.cdom y; rw [hy] at this; cases h : Γ1 y <;> simp_all
      have hyn : y < m.nv := hi.nvS y (by simp [Stmt.vars])
      have hm := post.inv.add hy1 (by simpa using hyn) out
        (fun h => by rw [compE_dtor Ex t] at h; cases h)
        (fun h => by rw [compE_dbind Ex t] at h; cases h)
        (fun h => by rw [compE_dbind Ex t] at h; cases h)
      have hnrb : (compE Ex t).mode ≠ .rootb := by rcases out.mode with h | h <;> rw [h] <;> simp
      have hanch1 := post.rel.anchS hanchS
      have hsp : k.spine = [] := src_spine hsrc
      have hyo : y ≠ o := fun e => by subst e; rw [hno.2.2.1] at hmx'; cases hmx'
      refine ⟨setE Γ1 y (compE Ex t), StmtT.scope ⟨compE Ex t, by simp [setE], hnrb⟩ hyF hs hend, ?_,
        by simp, ?_, fun v hv => ?_, Z, ?_, ZKeep.refl _ _, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the element and the rewritten tree were the tree's; the
        -- node is reached through the frame's borrow `x`, so clean)
        refine hz.leaf rfl (by simp [Stmt.catchFrames, Stmt.catchFrames_src hsrc]) (by simp)
          (fun p Ep hp hmp => ?_)
          (fun v hv => by simp [Stmt.spine, hsp] at hv; subst hv; exact hy) (fun v hv => ?_) (fun _ _ _ _ _ _ hD hcw => ?_)
        · have hpy : p ≠ y := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
          simp only [setE, upd_ne _ _ hpy] at hp
          exact post.rel.rootb_back hp hmp
        · simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
          rcases hv with h | h <;> simp [h]
        · have hN := hcw.nodeOf (hD x (by simp [Stmt.killVars])) hno
          have hsT : ∀ z, Sub z es[n] → Sub z T := fun z hz =>
            Sub.trans (Sub.child (List.getElem_mem hn) hz) hno.sub
          refine (hcw.editNode (m' := m.set o ⟨true, some T'⟩) hno hr (by simp [Mem.set, upd])
              (fun z hz => by simp [Mem.set, upd, hz])
              (fun hN => hN.node_sub fun e he => List.mem_of_mem_eraseIdx he)
              (fun e he => Or.inl (List.mem_of_mem_eraseIdx he))
              (fun c' hc => hm.slot_no_href (x := o) (T := T') (by simp [Mem.set, upd, Ne.symm hyo]) hc)).set
            (fun V e => ?_)
          cases e
          exact ⟨fun z hz => hN.sub (Sub.child (List.getElem_mem hn) hz),
            fun c' hc => (hi.toMInv.slot_no_href hno.2.2.1 (hsT _ hc)).elim⟩
      · -- (AGORA-963 step 3: the element and the rewritten tree were the tree's)
        refine Inv.mk₀ hm (fun v hv => ?_) (fun v hv => ?_) ?_ (by simp [Stmt.spine, hsp])
          (by simp [Stmt.spine, hsp, setE]) (show CatchOK _ k from catchOK_src hsrc)
          (covers_take (hcov hi.cover) (fun T h => by
            unfold OwnedAt at h; simp [upd_ne _ _ hyo, hmx'] at h))
          (pinOut_fresh hi.toMInv (fun p Ep hp hmp => by
            have hpy : p ≠ y := fun h => by
              rw [h] at hp; simp [setE] at hp; rw [← hp] at hmp; exact hnrb hmp
            simp only [setE, upd_ne _ _ hpy] at hp
            exact ⟨Ep, post.rel.rootb_back hp hmp, hmp, rfl⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hy))
          (show PinOK _ k from PinOK.of_spine_nil hsp)
          (dtorOut_fresh post.inv (fun v Ev hv hd hos hn hvs => by
            have hvy : v ≠ y := fun h => hvs (by simp [Stmt.spine, h])
            simp only [setE, upd_ne _ _ hvy] at hv
            exact ⟨Ev, hv, hd, hos, hn, List.Subset.refl _⟩)
            (fun v hv => by
              simp only [Stmt.spine, hsp, List.mem_cons, List.not_mem_nil, or_false] at hv
              rw [hv]; exact hy1))
          ⟨fun _ _ _ _ _ _ _ _ hdk => (by simp [hsp] at hdk),
            show DtorPinOK _ k from DtorPinOK.of_spine_nil hsp⟩
        · simp only [Mem.set_nv]
          simp only [Stmt.vars, List.mem_cons] at hv
          rcases hv with rfl | hv
          · exact hyn
          · exact hi.nvS v (by simp [Stmt.vars, hv])
        · simp only [Mem.set_nv]; exact hi.nvF v hv
        · intro p Ep hp hmp _
          by_cases hpy : p = y
          · subst hpy; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
            exact absurd hmp hnrb
          · simp only [setE, upd_ne _ _ hpy] at hp
            refine ((hanch1 p Ep hp hmp).setE_none hy1 _).anti fun v hv => ?_
            simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv ⊢
            first | (rcases hv with h | h <;> simp [h] <;> done) | (simp_all; done) | (rcases hv with h | h | h | h | h <;> simp_all [Expr.vars] <;> done)
      · refine ⟨fun v Ev hv _ => ?_, fun v Ev hv hvs => ?_,
          (post.rel.dkeep.mono (fun _ _ h => by cases h)).setE
            (fun _ _ _ hys => absurd (by simp [Stmt.spine]) hys)⟩
        · have hvy : v ≠ y := fun h => by subst h; rw [hy] at hv; cases hv
          refine ⟨by simp [Stmt.spine, hsp, hvy], ?_⟩
          have hk := post.rel.keep (s := .skip) (s' := .skip) rfl rfl
          obtain ⟨_, E', h', hm', ht', hrb'⟩ := hk.1 v Ev hv (by simp [Stmt.spine])
          exact ⟨E', by simp [setE, upd_ne _ _ hvy, h'], hm', ht', hrb'⟩
        · have hvy : v ≠ y := fun h => by subst h; simp [Stmt.spine] at hvs
          simp only [setE, upd_ne _ _ hvy] at hv
          obtain ⟨E0, h0, _⟩ := post.rel.mode v Ev hv
          exact ⟨by simp [Stmt.spine], E0, h0⟩
      · have hvy : v ≠ y := fun e => hyF (e ▸ hv)
        simp only [Mem.set_st, upd_ne _ _ hvy]; exact post.frz v hv
  | @insert ξ Γ Δ F x y i _ hxF hpu hnix ih =>
    -- a push, and its element moved to index `n` (`MInv.perm`)
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | @insert m1 _ _ _ n w t c d es _ htk hT hc hd =>
      have hi0 : Inv m Γ F (.push x y) :=
        hi.respine rfl (fun v hv => by
          rcases List.mem_cons.mp hv with h | h
          · simp [Stmt.vars, h]
          · simp only [List.mem_singleton] at h; simp [Stmt.vars, h]) trivial trivial trivial
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ih hpu hcd hi0 (Step.push htk hT hc hd) Z
        (hz.restmt rfl rfl (fun v hv => by
          simp only [Stmt.killVars, List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hv ⊢
          rcases hv with h | h <;> simp [h]) (fun c hc => by simp [Stmt.catchFrames] at hc))
      -- (AGORA-374: the reordering is typed in `Δ`, the push's outcome, which the
      -- rule asks to depend on `x` inside no element by its index; what the push
      -- step left is `Δ` or stronger)
      obtain ⟨hi', hk, hz'⟩ : Inv _ Δ F .skip ∧ Keep Γ Δ (.push x y) .skip ∧ HeldZ _ Δ Z' .skip := by
        rcases skip_inv ht' with rfl | hw
        · exact ⟨hi', hk, hz'⟩
        · exact ⟨hi'.weaker hw, hk.weakerOut hw, hz'.of_rootb hw.rootb_eq⟩
      have hT' : (m1.set x ⟨true, some (.node t c d (es ++ [w]))⟩).st x =
          some ⟨true, some (.node t c d (es ++ [w]))⟩ := by simp
      have hp := perm_insert es n w
      have hm := hi'.toMInv.perm (hi'.leafAnch rfl) hxF hT' hp hnix
      have hc' := hi'.cover.perm hT' hp
      rw [Mem.set_set] at hm hc'
      refine ⟨Δ, .skip, Inv.ofLeaf hi' hm (by simp) (by simp [Stmt.vars]) (hi'.leafAnchS rfl) rfl hc' trivial,
        by simpa using hnv, hk, fun v hv => ?_, Z', ?_, hzk, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the node keeps its handle, its elements reordered)
        have hno : NodeOf (m1.set x ⟨true, some (.node t c d (es ++ [w]))⟩) x x (.node t c d (es ++ [w]))
            t c d (es ++ [w]) := ⟨hc, hd, hT', Or.inl ⟨rfl, rfl⟩⟩
        refine (hz'.mapCaps (m' := (m1.set x ⟨true, some (.node t c d (es ++ [w]))⟩).set x
            ⟨true, some (.node t c d (es.take n ++ w :: es.drop n))⟩) (fun D' w' hcw => ?_) (by simp)).restmt
          rfl rfl (fun v hv => by simp [Stmt.killVars] at hv) (fun c hc => by
            simp [Stmt.catchFrames] at hc) |> fun h => by rw [Mem.set_set] at h; exact h
        exact hcw.editNode (d' := d) (es' := es.take n ++ w :: es.drop n) hno Repl.here
          (by simp [Mem.set, upd]) (fun z hz => by simp [Mem.set, upd, hz])
          (fun hN => hN.node_sub fun e he => hp.mem_iff.mpr he) (fun e he => Or.inl (hp.mem_iff.mpr he))
          (fun c' hc' => hm.slot_no_href (x := x) (by simp [Mem.set, upd]) hc')
      have hvx : v ≠ x := fun e => hxF (e ▸ hv)
      have := hfz v hv
      simp only [Mem.set_st, upd_ne _ _ hvx] at this ⊢; exact this
  | @free ξ Γ F x E t hx hl hm hty hxF hpin =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | free ht hf =>
      have hanch := hi.leafAnch rfl
      have hanchS := hi.leafAnchS rfl
      have hinv := step_free hi.toMInv hanch hx hm hxF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) ht hf hpin
      have hrel : CtxRel Γ (setE (kill .replace false x Γ) x { E with live := false, dtor := false }) :=
        (CtxRel.killH hanchS.toRH hxF .replace false
          (hpin.1.kills _ _) (RegionSpared.of_ne hx (by rw [hm]; simp) _ _)
          (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _)).trans
        (CtxRel.setE (x := x) (Ex := killE .replace false x E) (by simp [A2.kill, hx])
          (by rw [killE_mode]) (by rw [killE_ty]) (by rw [killE_mode, hm]; simp)
          (fun hdb => ⟨by rw [killE_dbind]; exact hdb, fun d hdd _ => by rw [killE_vdeps]; exact hdd⟩))
      exact ⟨_, StmtT.skip, Inv.ofLeaf hi hinv (by simp) (by simp [Stmt.vars]) (hrel.anchS hanchS |>.anti fun _ h => by simp [Stmt.killVars] at h)
        rfl (covers_free hi.cover ht hf) trivial,
        by simp, hrel.keep rfl rfl, fun w hw => by simp [upd_ne _ _ (show w ≠ x from fun e => hxF (e ▸ hw))],
        Z, hz.leaf rfl rfl (by simp) (fun p Ep hp hmp => hrel.rootb_back hp hmp) (by simp [Stmt.spine])
          (fun v hv => by simp [Stmt.killVars] at hv)
          (fun _ _ _ _ _ _ _ hcw => (hcw.of_st rfl).set_none x true), ZKeep.refl _ _, trivial⟩
  | @scope ξ Γ Δ1 F x k hxE hxF hs hpx ihs =>
    intro m m' s' hcd hi hst Z hz
    obtain ⟨Ex, hx, hnrb⟩ := hxE
    have hxsp : x ∉ k.spine := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | scopeSkip hsl hd =>
      have hanchS : RootbAnchS Γ F _ := fun p E hp hm => hi.anch p E hp hm (by
        simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false]
        intro h; subst h; rw [hx] at hp; cases hp; exact hnrb hm)
      have hanch : RootbAnch Γ F := hanchS.toH
      have hxn : EndOK Γ x := by
        rcases skip_inv hs with rfl | hw
        · exact hpx
        · exact hpx.weaker hw
      have hmn := hxn.1.kills .replace false
      have hinv := step_scopeExit hi.toMInv hanch hx hnrb hxF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) hsl hd hxn
      have hrel : ∀ v E', exitScope x Γ v = some E' → v ≠ x ∧ ∃ E, Γ v = some E ∧
          E' = killE .replace false x E := by
        intro v E' h
        have hvx : v ≠ x := fun e => by subst e; simp [exitScope] at h
        simp only [exitScope, upd_ne _ _ hvx, A2.kill] at h
        cases hE : Γ v with
        | none => rw [hE] at h; cases h
        | some E => rw [hE] at h; cases h; exact ⟨hvx, E, rfl, rfl⟩
      refine ⟨exitScope x Γ, ?_, Inv.ofLeaf hi hinv (by simp) (by simp [Stmt.vars]) ?_
        rfl (covers_remove hi.cover hsl hd) trivial, by simp, ⟨?_, ?_, (DKeep.refl Γ _).exitScope x⟩,
        fun w hw => by simp [upd_ne _ _ (show w ≠ x from fun e => hxF (e ▸ hw))],
        Z, hz.toSkip (fun p E' hp hm => by
          obtain ⟨_, E, hE, rfl⟩ := hrel p E' hp
          rw [killE_mode] at hm
          rw [killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hE hm]
          exact hE) (fun _ _ hcw => (hcw.of_st rfl).remove x) (by simp), ZKeep.refl _ _, trivial⟩
      · rcases skip_inv hs with rfl | hw
        · exact StmtT.skip
        · exact StmtT.skip.weakenOut hinv.wf hinv.names (Or.inr (hw.exitScope x hpx.2.2))
      · intro p E' hp hm
        obtain ⟨hpx, E, hE, rfl⟩ := hrel p E' hp
        rw [killE_mode] at hm
        rw [killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hE hm]
        exact ((hanchS p E hE hm).exitScope (by simp [Stmt.killVars])).anti fun _ h => by simp [Stmt.killVars] at h
      · intro v E hv hvs
        have hvx : v ≠ x := fun e => hvs (by simp [Stmt.spine, e])
        refine ⟨by simp [Stmt.spine], killE .replace false x E, ?_, killE_mode .., killE_ty .., fun hrb => ?_⟩
        · simp [exitScope, upd_ne _ _ hvx, A2.kill, hv]
        · exact killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hv hrb
      · intro v E' hv _
        obtain ⟨hvx, E, hE, _⟩ := hrel v E' hv
        exact ⟨by simp [Stmt.spine, hvx], E, hE⟩
    | scopeIn hst' =>
      have hi0 : Inv m Γ F k := hi.scopeIn hx hnrb
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ihs hs hcd hi0 hst' Z hz.scopeIn
      obtain ⟨hxsp', Ex', hx', hm', ht'', _⟩ := hk.1 x Ex hx hxsp
      refine ⟨Γ', StmtT.scope ⟨Ex', hx', by rw [hm']; exact hnrb⟩ hxF ht' hpx, ?_, hnv,
        ⟨?_, ?_, hk.2.2.mono fun v hv h => hv (List.mem_cons_of_mem _ h)⟩, hfz, Z', hz'.scopeOut (fun q E hq hmq hqk => by
          obtain ⟨h0, hqk0⟩ := hk.rootb_back hq hmq hqk
          rw [hzk q E h0 hmq]
          exact hz.reach q E h0 hmq _ (by simp [Stmt.under, hqk0, Stmt.killVars])), hzk, trivial⟩
      · exact
        { toMInv := hi'.toMInv
          nvS := fun v hv => by
            simp only [Stmt.vars, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact Nat.lt_of_lt_of_le (hi.nvS v (by simp [Stmt.vars])) hnv
            · exact hi'.nvS v hv
          nvF := hi'.nvF
          anch := fun p E hp hm hps => (anch_keepIn (V := [x]) hk
              (fun q Eq hq hmq hqs => (hi.anch q Eq hq hmq (by
                simp only [Stmt.spine, List.mem_cons, not_or]
                refine ⟨fun h => ?_, hqs⟩
                subst h; rw [hx] at hq; cases hq; exact hnrb hmq)).anti fun v hv => by
                  simp only [List.mem_singleton] at hv; simp [Stmt.killVars, hv])
              (fun q Eq hq hmq hqs => hi'.anch q Eq hq hmq hqs) p E hp hm
              (fun h => hps (by simp [Stmt.spine, h]))).anti fun v hv => by
                simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.mem_singleton] at hv ⊢
                rcases hv with h | h <;> simp [h]
          spineNd := by simp only [Stmt.spine, List.nodup_cons]; exact ⟨hxsp', hi'.spineNd⟩
          spineDom := fun v hv => by
            simp only [Stmt.spine, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact ⟨Ex', hx'⟩
            · exact hi'.spineDom v hv
          catchOK := hi'.catchOK
          cover := hi'.cover
          pinOut := pinOut_cong (b := [x]) rfl rfl hk hi'.pinOut hi.pinOut
          pinIn := hi'.pinIn
          dtorOut := dtorOut_cong (b := [x]) rfl rfl hk hi'.dtorOut hi.dtorOut
          dtorIn := ⟨fun E hE hd hos hn d hdd hnm => hi'.dtorOut x E hE hd hos hn hxsp' d hdd hnm,
            hi'.dtorIn⟩ }
      · intro v E hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.1 v E hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
      · intro v E' hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.2.1 v E' hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
  | @scopeL ξ Γ Δ1 F kk t x k hxE hxF hs hpx hKO hWd hNd hFd hSd ihs =>
    intro m m' s' hcd hi hst Z hz
    obtain ⟨Ex, hx, hnrb, hty, hdl⟩ := hxE
    have hxsp : x ∉ k.spine := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | scopeLSkip hrl _ =>
      have hanchS : RootbAnchS Γ F _ := fun p E hp hm => hi.anch p E hp hm (by
        simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false]
        intro h; subst h; rw [hx] at hp; cases hp; exact hnrb hm)
      have hanch : RootbAnch Γ F := hanchS.toH
      have hxn : EndOK Γ x := by
        rcases skip_inv hs with rfl | hw
        · exact hpx
        · exact hpx.weaker hw
      have hmn := hxn.1.kills .replace false
      -- the payload goes back into its block, or `x`'s slot is dropped as a scope's
      have key : MInv m' (exitScope x Γ) ∧ Covers m' := by
        cases hrl with
        | put hsl hg hkb _ =>
          exact ⟨step_release hi.toMInv hanch hx hnrb hxF hxn (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) hty hsl hg hkb.1, covers_release_put hi.cover hsl hkb.1⟩
        | drop _ _ hsl hd =>
          exact ⟨step_scopeExit hi.toMInv hanch hx hnrb hxF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) hsl hd hxn, covers_remove hi.cover hsl hd⟩
      obtain ⟨hinv, hcov⟩ := key
      have hrel : ∀ v E', exitScope x Γ v = some E' → v ≠ x ∧ ∃ E, Γ v = some E ∧
          E' = killE .replace false x E := by
        intro v E' h
        have hvx : v ≠ x := fun e => by subst e; simp [exitScope] at h
        simp only [exitScope, upd_ne _ _ hvx, A2.kill] at h
        cases hE : Γ v with
        | none => rw [hE] at h; cases h
        | some E => rw [hE] at h; cases h; exact ⟨hvx, E, rfl, rfl⟩
      refine ⟨exitScope x Γ, ?_, Inv.ofLeaf hi hinv (by rw [hrl.nv]; exact Nat.le_refl _) (by simp [Stmt.vars]) ?_
        rfl hcov trivial, by rw [hrl.nv]; exact Nat.le_refl _, ⟨?_, ?_, (DKeep.refl Γ _).exitScope x⟩,
        fun w hw => by rw [hrl.st]; simp [upd_ne _ _ (show w ≠ x from fun e => hxF (e ▸ hw))],
        Z, hz.toSkip (fun p E' hp hm => by
          obtain ⟨_, E, hE, rfl⟩ := hrel p E' hp
          rw [killE_mode] at hm
          rw [killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hE hm]
          exact hE) (fun _ _ hcw => (hcw.remove x).of_st hrl.st) (by rw [hrl.nv]; exact Nat.le_refl _), ZKeep.refl _ _, trivial⟩
      · rcases skip_inv hs with rfl | hw
        · exact StmtT.skip
        · exact StmtT.skip.weakenOut hinv.wf hinv.names (Or.inr (hw.exitScope x hpx.2.2))
      · intro p E' hp hm
        obtain ⟨hpx, E, hE, rfl⟩ := hrel p E' hp
        rw [killE_mode] at hm
        rw [killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hE hm]
        exact ((hanchS p E hE hm).exitScope (by simp [Stmt.killVars])).anti fun _ h => by simp [Stmt.killVars] at h
      · intro v E hv hvs
        have hvx : v ≠ x := fun e => hvs (by simp [Stmt.spine, e])
        refine ⟨by simp [Stmt.spine], killE .replace false x E, ?_, killE_mode .., killE_ty .., fun hrb => ?_⟩
        · simp [exitScope, upd_ne _ _ hvx, A2.kill, hv]
        · exact killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hv hrb
      · intro v E' hv _
        obtain ⟨hvx, E, hE, _⟩ := hrel v E' hv
        exact ⟨by simp [Stmt.spine, hvx], E, hE⟩
    | scopeLFail _ _ =>
      -- A3.5's second cut: the give-back fails its crossing check: a panic in
      -- the scope, over the same store and context
      refine ⟨Γ, StmtT.scopeL ⟨Ex, hx, hnrb, hty, hdl⟩ hxF ((StmtT.panic hi.wf hi.names (fun _ => rfl)
          (fun _ E h => ⟨E, h, rfl, rfl, fun _ => rfl⟩) (DKeep.refl _ _) (DStay.refl _ _) id id).weakenOut
          hi.wf hi.names (skip_inv hs)) hpx hKO hWd hNd hFd hSd,
        hi.respine rfl (fun v hv => by simpa [Stmt.vars] using hv) hi.catchOK trivial ⟨hi.dtorIn.1, trivial⟩,
        Nat.le_refl _, ⟨fun v E hv hvs => ⟨hvs, E, hv, rfl, rfl, fun _ => rfl⟩, fun v E' hv hvs => ⟨hvs, E', hv⟩,
          DKeep.refl _ _⟩, fun _ _ => rfl,
        Z, (hz.scopeLIn.restmt rfl rfl (fun v hv => by simp [Stmt.killVars] at hv)
          (fun c hc => by simp [Stmt.catchFrames] at hc)).scopeLOut (fun q E hq hmq _ =>
            hz.reach q E hq hmq _ (by simp [Stmt.under, Stmt.spine, Stmt.killVars])), ZKeep.refl _ _, trivial⟩
    | @scopeLPD _ _ _ _ _ sl n f u hp hck hteq hsl hng =>
      -- Agora #803: a destructor payload that fails the give-back's check:
      -- the check-out's frame becomes `x`'s destructor frame, at its end
      subst hteq
      have hiS : Inv m Γ F (.scope x k) := Inv.scopeL_iff.mp hi
      have hkn : k.spine.Nodup := by
        have := hiS.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.2
      obtain ⟨hout, -, -, -, -, -, hblk1⟩ := panic_unwind hp hiS.heap hiS.cover hkn
      -- the block, checked out still, was so before the panic
      have hk : m.blk kk = some ⟨Ty.nest n (.dtor f u), .lock, none⟩ := by
        rcases hblk1.2 kk _ hck.1 with h | ⟨_, _, h, _⟩
        · exact h
        · cases h
      obtain ⟨htok, hvf, _, _, hdk, _⟩ := hi.blocks kk _ hk
      replace hvf := hvf.noView (by simp)
      have hstr : u.isStruct = true := by
        have := Ty.ok_of_nest htok; simp [Ty.ok] at this; exact this.1
      have hfn : (Ty.nest n (.dtor f u)).hasFn = false := by
        obtain ⟨n', f', u', he, h⟩ := hdk.nest (Ty.dtorFree_of_dnest (Ty.dnest_nest n f u)) (by simp)
        obtain ⟨rfl, rfl, rfl⟩ := Ty.nest_dtor_inj (show Ty.nest n (.dtor f u) = _ from he)
        simpa [Ty.hasFn] using h
      have hdrop : DropFnOK P f u := hcd.dead.nest hk
      have hne : Ty.nest n (.dtor f u) ≠ .int := by cases n <;> simp [Ty.nest]
      have hmo : Ex.mode = .own := hdl.1 hne
      have htx : ScopeDTy f u Ex.ty := by
        rw [hty]; cases n with
        | zero => exact Or.inl rfl
        | succ n => exact Or.inr ⟨n, rfl⟩
      have hvx : Ex.ty.holdsView = false := by rw [hty]; exact hvf
      have hdb : Ex.dbind = false := hi.wf.dbind_of_noView hx hvx
      have hself : DSelf Γ x := DSelf.of_dbind fun E hE => by rw [hx] at hE; cases hE; exact hdb
      -- `x` owns its value: one, as it fails the check
      obtain ⟨v, hv⟩ : ∃ v, sl.val = some v := by
        cases h : sl.val with
        | some v => exact ⟨v, rfl⟩
        | none => exact absurd (fun w hw => by rw [h] at hw; cases hw) hng
      have hxsp : x ∉ k.spine := by
        have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
      obtain ⟨⟨o, val⟩, hsl0, _, hso, _⟩ := hi.slotS x Ex hx (hi.noDyn x Ex hx)
      rw [hmo] at hso; simp [Mode.ownSlot] at hso; subst hso
      have hsl' : m'.st x = some ⟨true, some v⟩ := by
        rw [hout x hxsp, hsl0]; rw [hout x hxsp, hsl0] at hsl; cases hsl; simp at hv; rw [hv]
      exact pres_unwindD hx hmo htx (by rw [hty]; exact hfn) hdrop hstr hxF hs hpx hKO hWd hNd hFd hSd
        (fun h => by rw [hvx] at h; cases h) hself hiS hp hsl' Z (hz.scopeLIn.scopeOut fun q E hq hmq hqk =>
          hz.reach q E hq hmq _ (by simp [Stmt.under, hqk, Stmt.killVars]))
    | scopeLIn hst' =>
      have hi0 : Inv m Γ F k := hi.scopeLIn hx hnrb
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ihs hs hcd hi0 hst' Z hz.scopeLIn
      obtain ⟨hxsp', Ex', hx', hm', ht'', _⟩ := hk.1 x Ex hx hxsp
      refine ⟨Γ', StmtT.scopeL ⟨Ex', hx', by rw [hm']; exact hnrb, by rw [ht'']; exact hty,
          ⟨fun hne => by rw [hm']; exact hdl.1 hne, hdl.2⟩⟩ hxF ht' hpx (hKO.step hk) hWd hNd hFd hSd, ?_, hnv,
        ⟨?_, ?_, hk.2.2.mono fun v hv h => hv (List.mem_cons_of_mem _ h)⟩, hfz, Z', hz'.scopeLOut (fun q E hq hmq hqk => by
          obtain ⟨h0, hqk0⟩ := hk.rootb_back hq hmq hqk
          rw [hzk q E h0 hmq]
          exact hz.reach q E h0 hmq _ (by simp [Stmt.under, hqk0, Stmt.killVars])), hzk, trivial⟩
      · exact
        { toMInv := hi'.toMInv
          nvS := fun v hv => by
            simp only [Stmt.vars, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact Nat.lt_of_lt_of_le (hi.nvS v (by simp [Stmt.vars])) hnv
            · exact hi'.nvS v hv
          nvF := hi'.nvF
          anch := fun p E hp hm hps => (anch_keepIn (V := [x]) hk
              (fun q Eq hq hmq hqs => (hi.anch q Eq hq hmq (by
                simp only [Stmt.spine, List.mem_cons, not_or]
                refine ⟨fun h => ?_, hqs⟩
                subst h; rw [hx] at hq; cases hq; exact hnrb hmq)).anti fun v hv => by
                  simp only [List.mem_singleton] at hv; simp [Stmt.killVars, hv])
              (fun q Eq hq hmq hqs => hi'.anch q Eq hq hmq hqs) p E hp hm
              (fun h => hps (by simp [Stmt.spine, h]))).anti fun v hv => by
                simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.mem_singleton] at hv ⊢
                rcases hv with h | h <;> simp [h]
          spineNd := by simp only [Stmt.spine, List.nodup_cons]; exact ⟨hxsp', hi'.spineNd⟩
          spineDom := fun v hv => by
            simp only [Stmt.spine, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact ⟨Ex', hx'⟩
            · exact hi'.spineDom v hv
          catchOK := hi'.catchOK
          cover := hi'.cover
          pinOut := pinOut_cong (b := [x]) rfl rfl hk hi'.pinOut hi.pinOut
          pinIn := hi'.pinIn
          dtorOut := dtorOut_cong (b := [x]) rfl rfl hk hi'.dtorOut hi.dtorOut
          dtorIn := ⟨fun E hE hd hos hn d hdd hnm => hi'.dtorOut x E hE hd hos hn hxsp' d hdd hnm,
            hi'.dtorIn⟩ }
      · intro v E hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.1 v E hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
      · intro v E' hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.2.1 v E' hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
  | @scopeD ξ Γ Δ1 F x f k hxE hxF hs hpx hKO hWd hNd hΔd hself hFd hSd ihs =>
    intro m m' s' hcd hi hst Z hz
    obtain ⟨Ex, tx, hx, hmo, htx, hhf, hdtor, hstr⟩ := hxE
    have hnrb : Ex.mode ≠ .rootb := by rw [hmo]; simp
    have hiS : Inv m Γ F (.scope x k) := Inv.scopeD_iff.mp hi
    have hxsp : x ∉ k.spine := by
      have := hiS.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
    have hos : Ex.mode.ownSlot = true := by rw [hmo]; rfl
    -- A2-drop.2: the binding is `letd`'s when its type holds views: so it is at
    -- the frame's end (`hΔd`), and no binding becomes `letd`'s (`DKeep`)
    have hdbv : Ex.ty.holdsView = true → Ex.dbind = true := by
      intro hv
      obtain ⟨E1, hE1, hm1, ht1, _⟩ := hKO.1 x Ex hx hxsp
      have hd1 := hΔd E1 hE1 (by rw [ht1]; exact hv)
      have hnint : E1.ty ≠ .int := by rw [ht1]; intro h; rw [h] at hv; cases hv
      obtain ⟨E0, h0, hd0, _⟩ := StmtT.dkeep hs (DtorOut.inner hiS.dtorOut hiS.dtorIn.1) hiS.dtorIn.2 x E1 hE1
        hd1 (by rw [hm1, hmo]; rfl) (Or.inl hnint) hxsp
      rw [hx] at h0; cases h0; exact hd0
    -- AGORA-1077: revived at its end, the binding reaches itself through nothing
    have hSx : k.spine = [] → ∀ d ∈ (Ex.revive x).vdeps, d.kind.isName = false → (d.kind = .own → d.root ≠ x) → NoReachX Γ x d :=
      fun hk d hd _ _ => ⟨revive_ne hiS.wf hx hos hself d hd, fun Ep hp hm hl => hiS.scope_noReach hk hx hnrb Ep hp hm hl⟩
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | scopeDIn hst' =>
      have hi0 : Inv m Γ F k := hiS.scopeIn hx hnrb
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ihs hs hcd hi0 hst' Z hz.scopeDIn
      obtain ⟨hxsp', Ex', hx', hm', ht'', _⟩ := hk.1 x Ex hx hxsp
      -- Agora #633: the binding gains no view (`DKeep`), of itself neither
      have hself' : DSelf Γ' x := by
        intro E' hE' hd hos hn d hdd hnm
        obtain ⟨E0, h0, hd0, hos0, hn0, hsub⟩ := hk.2.2 x E' hE' hd hos hn hxsp'
        exact hself E0 h0 hd0 hos0 hn0 d (hsub d hdd hnm) hnm
      refine ⟨Γ', StmtT.scopeD ⟨Ex', tx, hx', by rw [hm', hmo], by rw [ht'']; exact htx, by rw [ht'', hhf],
          hdtor, hstr⟩ hxF ht' hpx (hKO.step hk) hWd hNd hΔd hself' hFd hSd, Inv.scopeD_iff.mpr ?_, hnv,
        ⟨?_, ?_, hk.2.2.mono fun v hv h => hv (List.mem_cons_of_mem _ h)⟩, hfz, Z', hz'.scopeDOut (fun q E hq hmq hqk => by
          obtain ⟨h0, hqk0⟩ := hk.rootb_back hq hmq hqk
          rw [hzk q E h0 hmq]
          exact hz.reach q E h0 hmq _ (by simp [Stmt.under, hqk0, Stmt.killVars])), hzk, trivial⟩
      · exact
        { toMInv := hi'.toMInv
          nvS := fun v hv => by
            simp only [Stmt.vars, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact Nat.lt_of_lt_of_le (hiS.nvS v (by simp [Stmt.vars])) hnv
            · exact hi'.nvS v hv
          nvF := hi'.nvF
          anch := fun p E hp hm hps => (anch_keepIn (V := [x]) hk
              (fun q Eq hq hmq hqs => (hi.anch q Eq hq hmq (by
                simp only [Stmt.spine, List.mem_cons, not_or]
                refine ⟨fun h => ?_, hqs⟩
                subst h; rw [hx] at hq; cases hq; exact hnrb hmq)).anti fun v hv => by
                  simp only [List.mem_singleton] at hv; simp [Stmt.killVars, hv])
              (fun q Eq hq hmq hqs => hi'.anch q Eq hq hmq hqs) p E hp hm
              (fun h => hps (by simp [Stmt.spine, h]))).anti fun v hv => by
                simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.mem_singleton] at hv ⊢
                rcases hv with h | h <;> simp [h]
          spineNd := by simp only [Stmt.spine, List.nodup_cons]; exact ⟨hxsp', hi'.spineNd⟩
          spineDom := fun v hv => by
            simp only [Stmt.spine, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact ⟨Ex', hx'⟩
            · exact hi'.spineDom v hv
          catchOK := hi'.catchOK
          cover := hi'.cover
          pinOut := pinOut_cong (b := [x]) rfl rfl hk hi'.pinOut hiS.pinOut
          pinIn := hi'.pinIn
          dtorOut := dtorOut_cong (b := [x]) rfl rfl hk hi'.dtorOut hiS.dtorOut
          dtorIn := ⟨fun E hE hd hos hn d hdd hnm => hi'.dtorOut x E hE hd hos hn hxsp' d hdd hnm,
            hi'.dtorIn⟩ }
      · intro v E hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.1 v E hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
      · intro v E' hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.2.1 v E' hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
    | scopeDMoved hsl =>
      have hd : DropSlot m.alloc ⟨true, none⟩ m.alloc := DropSlot.moved
      have hanchS : RootbAnchS Γ F _ := fun p E hp hm => hiS.anch p E hp hm (by
        simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false]
        intro h; subst h; rw [hx] at hp; cases hp; exact hnrb hm)
      have hanch : RootbAnch Γ F := hanchS.toH
      have hxn : EndOK Γ x := by
        rcases skip_inv hs with rfl | hw
        · exact hpx
        · exact hpx.weaker hw
      have hmn := hxn.1.kills .replace false
      have hinv := step_scopeExit hiS.toMInv hanch hx hnrb hxF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) hsl hd hxn
      have hrel : ∀ v E', exitScope x Γ v = some E' → v ≠ x ∧ ∃ E, Γ v = some E ∧
          E' = killE .replace false x E := by
        intro v E' h
        have hvx : v ≠ x := fun e => by subst e; simp [exitScope] at h
        simp only [exitScope, upd_ne _ _ hvx, A2.kill] at h
        cases hE : Γ v with
        | none => rw [hE] at h; cases h
        | some E => rw [hE] at h; cases h; exact ⟨hvx, E, rfl, rfl⟩
      refine ⟨exitScope x Γ, ?_, Inv.ofLeaf hiS hinv (by simp) (by simp [Stmt.vars]) ?_
        rfl (covers_remove hiS.cover hsl hd) trivial, by simp, ⟨?_, ?_, (DKeep.refl Γ _).exitScope x⟩,
        fun w hw => by simp [upd_ne _ _ (show w ≠ x from fun e => hxF (e ▸ hw))],
        Z, hz.toSkip (fun p E' hp hm => by
          obtain ⟨_, E, hE, rfl⟩ := hrel p E' hp
          rw [killE_mode] at hm
          rw [killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hE hm]
          exact hE) (fun _ _ hcw => (hcw.of_st rfl).remove x) (by simp), ZKeep.refl _ _, trivial⟩
      · rcases skip_inv hs with rfl | hw
        · exact StmtT.skip
        · exact StmtT.skip.weakenOut hinv.wf hinv.names (Or.inr (hw.exitScope x hpx.2.2))
      · intro p E' hp hm
        obtain ⟨hpx, E, hE, rfl⟩ := hrel p E' hp
        rw [killE_mode] at hm
        rw [killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hE hm]
        exact ((hanchS p E hE hm).exitScope (by simp [Stmt.killVars])).anti fun _ h => by simp [Stmt.killVars] at h
      · intro v E hv hvs
        have hvx : v ≠ x := fun e => hvs (by simp [Stmt.spine, e])
        refine ⟨by simp [Stmt.spine], killE .replace false x E, ?_, killE_mode .., killE_ty .., fun hrb => ?_⟩
        · simp [exitScope, upd_ne _ _ hvx, A2.kill, hv]
        · exact killE_rootb hanch hxF _ _ hmn (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hv hrb
      · intro v E' hv _
        obtain ⟨hvx, E, hE, _⟩ := hrel v E' hv
        exact ⟨by simp [Stmt.spine, hvx], E, hE⟩
    | scopeDEnd hsl hnn =>
      -- the value is no `Vec`'s node: the binding is of the destructor type
      have htx' : Ex.ty = .dtor f tx := by
        rcases htx.shape hstr (hiS.toMInv.own_wfv hx hos hsl) with ⟨_, h⟩ | ⟨_, _, _, _, hv, _⟩
        · exact h
        · rw [hv] at hnn; cases hnn
      have hsc : StmtT P ξ (setE Γ x (Ex.revive x)) F (.scope x (.letcall m.nv f [x] .skip)) (exitScope x Γ) := by
        rcases hdtor with ⟨hdt, _⟩ | hg
        · obtain ⟨fn, hfn, hps, _, hro, _, _, _, hthr, hth⟩ : DtorOK P f Ex.ty := by rw [htx']; exact hdt
          have hm1 := hiS.toMInv.revive hx hmo hhf hdbv hsl (hSx rfl) hself
          -- the destructor's result goes to a fresh variable
          have hxn : x < m.nv := hiS.nvS x (by simp [Stmt.vars])
          have hmr : m.st m.nv = none := by
            cases h : m.st m.nv with
            | none => rfl
            | some sl => exact absurd (hiS.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
          have hne : m.nv ≠ x := Nat.ne_of_gt hxn
          have hrΓ' : setE Γ x (Ex.revive x) m.nv = none := by
            have := hiS.dom m.nv; rw [hmr] at this
            simp only [setE, upd_ne _ _ hne]
            cases h : Γ m.nv <;> simp_all
          have hrF : m.nv ∉ F := fun h => Nat.lt_irrefl _ (hiS.nvF _ h)
          have hnd : nameDeps (Ex.revive x).vdeps = [] :=
            List.filter_eq_nil_iff.mpr fun d hd => by simp [(revive_dep hos hd).2.2.1]
          have hnm : mutNames (setE Γ x (Ex.revive x)) [x] = [] := by
            simp [mutNames, argNames, argE, setE, hnd]
          have hcall : CallT P (setE Γ x (Ex.revive x)) F f [x]
              (callRes (setE Γ x (Ex.revive x)) fn [x])
              (setE Γ x (Ex.revive x)) := by
            refine ⟨fn, hfn, by simp [hps], fun i hi => ?_, fun d hd => ?_,
          CallDtorSafe.of_inp (by simp [hps]) hnm, rfl, (callPost_dtor hps hnm hth).symm,
          fun h => ?_, ThruCallOK.nil hth⟩
            · have hi0 : i = 0 := by simp [hps] at hi; omega
              subst hi0
              refine ⟨(Ex.revive x), by simp [setE], rfl, ?_, fun h => ?_, fun h => ?_⟩
              · simp [hps, paramOK, Entry.revive]
              · simp [hps, PMode.moves] at h
              · simp [hps] at h
            · rw [hnm] at hd; cases hd
            · -- (a destructor that changes elements through a borrow takes
              -- a type that holds no views, so the entry is unarmed (`dbind
              -- = false`: an armed entry's type holds views, `CtxWF.view`),
              -- so revived it holds nothing, whatever its `letd` recorded,
              -- and the call passes no views — `CallT`'s `ThruFn` premise)
              exact Or.inl (callR_regions_of_nil (callR_revive_noView hiS.toMInv.wf hx (hthr h)))
          have hNoPinΓ : EndOK Γ x := by
            rcases skip_inv hs with rfl | hw
            · exact hpx
            · exact hpx.weaker hw
          have hNoPinΓ' : EndOK (setE Γ x (Ex.revive x)) x := by
            refine ⟨fun p E hp hm d hd hb => ?_, hNoPinΓ.2.1.setE_off rfl, hNoPinΓ.2.2.setE_off rfl⟩
            by_cases hpx' : p = x
            · subst hpx'; simp [setE] at hp; subst hp; simp [Entry.revive, hmo] at hm
            · simp only [setE, upd_ne _ _ hpx'] at hp; exact hNoPinΓ.1 p E hp hm d hd hb
          have hNoPinR : NoPin (setE (setE Γ x (Ex.revive x)) m.nv
              (callRes (setE Γ x (Ex.revive x)) fn [x])) m.nv := by
            intro p E hp hm d hd _
            by_cases hpr : p = m.nv
            · subst hpr; simp [setE] at hp; subst hp; simp [callRes, resMode, hro] at hm
            · simp only [setE, upd_ne _ _ hpr] at hp
              have hlt := hm1.rootbLt p E hp hm d.root (List.mem_map_of_mem hd)
              have hpn : p < m.nv := hiS.nvSt p (by
                have := hm1.dom p; simp only [setE] at this; rw [hp] at this; exact this.symm)
              intro h; rw [h] at hlt; exact absurd hpn (Nat.lt_asymm hlt)
          have hEndR : EndOK (setE (setE Γ x (Ex.revive x)) m.nv
              (callRes (setE Γ x (Ex.revive x)) fn [x])) m.nv :=
            ⟨hNoPinR, (DtorSafe.of_fresh hm1.wf hrΓ' _ _).setE_off rfl,
              (DbindSafe.of_fresh hm1.wf hrΓ').setE_off rfl⟩
          have hlc := StmtT.letcall (P := P) (ξ := ξ.under x) (F := F) (x := m.nv) (f := f) (args := [x]) (s := .skip)
            rfl hrΓ' hrF (hcall.back fun _ h => by rw [hfn] at h; cases h; exact hth) StmtT.skip hEndR
            (fun fn' hf' ho _ => by rw [hfn] at hf'; cases hf'; rw [hro] at ho; cases ho)
          rw [exitScope_setE_fresh hm1.wf hrΓ'] at hlc
          have hsc := StmtT.scope (P := P) (F := F) (x := x) (s := .letcall m.nv f [x] .skip)
            ⟨(Ex.revive x), by simp [setE], by simp [Entry.revive, hmo]⟩ hxF hlc hNoPinΓ'
          have hex : exitScope x (setE Γ x (Ex.revive x)) = exitScope x Γ := by
            funext w
            by_cases hwx : w = x
            · subst hwx; simp [exitScope]
            · simp [exitScope, upd_ne _ _ hwx, A2.kill, setE]
          rw [hex] at hsc
          exact hsc
        · obtain ⟨fn, hfn, hps, hro, hthg⟩ := sinkOf hg
          have hmr : m.st m.nv = none := by
            cases h : m.st m.nv with
            | none => rfl
            | some sl => exact absurd (hiS.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
          have hrF : m.nv ∉ F := fun h => Nat.lt_irrefl _ (hiS.nvF _ h)
          have hNoPinΓ : EndOK Γ x := by
            rcases skip_inv hs with rfl | hw
            · exact hpx
            · exact hpx.weaker hw
          have hNoPinΓ' : EndOK (setE Γ x (Ex.revive x)) x := by
            refine ⟨fun p E hp hm d hd hb => ?_, hNoPinΓ.2.1.setE_off rfl, hNoPinΓ.2.2.setE_off rfl⟩
            by_cases hpx' : p = x
            · subst hpx'; simp [setE] at hp; subst hp; simp [Entry.revive, hmo] at hm
            · simp only [setE, upd_ne _ _ hpx'] at hp; exact hNoPinΓ.1 p E hp hm d hd hb
          -- Agora #633: the binding views nothing of its own (its scope's end asks it)
          have hsc := glueCall_typed (ξ := ξ) (hiS.toMInv.revive hx hmo hhf hdbv hsl (hSx rfl) hself) (by simp [setE])
            (by simp [Entry.revive, hmo]) rfl (fun d hd => (revive_dep hos hd).2.2.1)
            (revive_self hx hos (by rw [htx']; simp) hNoPinΓ.2.2.self) hfn
            (by rw [hps]; simp [Entry.revive, htx']) (by simp [Entry.revive, htx', Ty.owning]) hro hxF hrF hNoPinΓ'
            (fun h => by
              -- (a glue that changes elements through a borrow — one calling a
              -- through-changing impl — takes apart a type that holds no views,
              -- so the entry is unarmed (`dbind = false`, `CtxWF.view`), so
              -- revived it holds nothing, whatever its `letd` recorded, and the
              -- call passes no views, as for a destructor called lent)
              exact callR_revive_noView hiS.toMInv.wf hx
                (by rw [htx']; simpa [Ty.holdsView] using hthg h))
          have hex : exitScope x (setE Γ x (Ex.revive x)) = exitScope x Γ := by
            funext w
            by_cases hwx : w = x
            · subst hwx; simp [exitScope]
            · simp [exitScope, upd_ne _ _ hwx, A2.kill, setE]
          rw [hex] at hsc
          exact hsc
      have hm1 := hiS.toMInv.revive hx hmo hhf hdbv hsl (hSx rfl) hself
      -- the destructor's result goes to a fresh variable
      have hxn : x < m.nv := hiS.nvS x (by simp [Stmt.vars])
      have hmr : m.st m.nv = none := by
        cases h : m.st m.nv with
        | none => rfl
        | some sl => exact absurd (hiS.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
      have hne : m.nv ≠ x := Nat.ne_of_gt hxn
      have hrΓ' : setE Γ x (Ex.revive x) m.nv = none := by
        have := hiS.dom m.nv; rw [hmr] at this
        simp only [setE, upd_ne _ _ hne]
        cases h : Γ m.nv <;> simp_all
      have hrF : m.nv ∉ F := fun h => Nat.lt_irrefl _ (hiS.nvF _ h)
      have hnd : nameDeps (Ex.revive x).vdeps = [] :=
        List.filter_eq_nil_iff.mpr fun d hd => by simp [(revive_dep hos hd).2.2.1]
      have hnm : mutNames (setE Γ x (Ex.revive x)) [x] = [] := by
        simp [mutNames, argNames, argE, setE, hnd]
      have hNoPinΓ : EndOK Γ x := by
        rcases skip_inv hs with rfl | hw
        · exact hpx
        · exact hpx.weaker hw
      have hNoPinΓ' : EndOK (setE Γ x (Ex.revive x)) x := by
        refine ⟨fun p E hp hm d hd hb => ?_, hNoPinΓ.2.1.setE_off rfl, hNoPinΓ.2.2.setE_off rfl⟩
        by_cases hpx' : p = x
        · subst hpx'; simp [setE] at hp; subst hp; simp [Entry.revive, hmo] at hm
        · simp only [setE, upd_ne _ _ hpx'] at hp; exact hNoPinΓ.1 p E hp hm d hd hb
      have hex : exitScope x (setE Γ x (Ex.revive x)) = exitScope x Γ := by
        funext w
        by_cases hwx : w = x
        · subst hwx; simp [exitScope]
        · simp [exitScope, upd_ne _ _ hwx, A2.kill, setE]
      have hfin : StmtT P ξ (setE Γ x (Ex.revive x)) F
          (.scope x (.letcall m.nv f [x] .skip)) (exitScope x Δ1) := by
        rcases skip_inv hs with rfl | hw
        · exact hsc
        · exact hsc.weakenOut hm1.wf hm1.names (Or.inr (hw.exitScope x hpx.2.2))
      have hm' : MInv { m with nv := m.nv + 1 } (setE Γ x (Ex.revive x)) :=
        hm1.of_st rfl ⟨hm1.heap.nodup, hm1.heap.disj, hm1.heap.alloc, hm1.heap.blk, hm1.heap.views⟩ (Nat.le_succ _)
      refine ⟨setE Γ x (Ex.revive x), hfin, ?_, Nat.le_succ _,
        ⟨?_, ?_, (DKeep.refl Γ _).setE fun _ _ _ h => absurd (by simp [Stmt.spine]) h⟩,
        fun _ _ => rfl, Z, ?_, ZKeep.refl _ _, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the slots kept; `x` is no borrowed parameter)
        have hxnr : ∀ p E, Γ p = some E → E.mode = .rootb → p ≠ x := fun p E hp hm h => by
          subst h; rw [hx] at hp; cases hp; rw [hmo] at hm; cases hm
        refine hz.leafR (fun p E hp hm h => by simp [Stmt.spine] at h; exact hxnr p E hp hm h)
          (by simp [Stmt.catchFrames]) (Nat.le_succ _) (fun p E hp hm => ?_)
          (fun p E hp hm h => by simp [Stmt.spine] at h; exact hxnr p E hp hm h) (fun v hv => ?_)
          (fun _ _ hcw => hcw.of_st rfl)
        · have hpx : p ≠ x := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hm; simp [Entry.revive, hmo] at hm
          simpa only [setE, upd_ne _ _ hpx] using hp
        · simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv
          rcases hv with rfl | rfl | rfl
          · exact Or.inl (by simp [Stmt.killVars])
          · exact Or.inr (Nat.le_refl _)
          · exact Or.inl (by simp [Stmt.killVars])
      · exact
        { toMInv := hm'
          nvS := fun w hw => by
            simp only [Stmt.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hw
            show w < m.nv + 1
            rcases hw with h | h | h
            · rw [h]; exact Nat.lt_succ_of_lt hxn
            · rw [h]; exact Nat.lt_succ_self _
            · rw [h]; exact Nat.lt_succ_of_lt hxn
          nvF := fun w hw => Nat.lt_succ_of_lt (hiS.nvF w hw)
          anch := fun p E hp hm hps => by
            have hpx' : p ≠ x := fun h => by subst h; simp [setE] at hp; subst hp; simp [Entry.revive, hmo] at hm
            simp only [setE, upd_ne _ _ hpx'] at hp
            -- AGORA-937 (B2): the new statement names `x` and the fresh `m.nv`
            have hmz : m.st m.nv = none := by
              cases h : m.st m.nv with
              | none => rfl
              | some sl => exact absurd (hiS.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
            have hΓz : Γ m.nv = none := by
              have := hiS.dom m.nv; rw [hmz] at this; cases h : Γ m.nv <;> simp_all
            refine ((hiS.anch p E hp hm (by simp [Stmt.spine, hpx'])).extend fun v hv => ?_).of_tyV
              fun r Er hr hrV => ?_
            · simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv
              rcases hv with h | h | h
              · exact Or.inl (by simp [Stmt.killVars, h])
              · exact Or.inr (h ▸ hΓz)
              · exact Or.inl (by simp [Stmt.killVars, h])
            · have hrx : r ≠ x := fun e => hrV (by simp [Stmt.killVars, e])
              exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hr], rfl⟩
          spineNd := by simp [Stmt.spine]
          spineDom := fun w hw => by
            simp [Stmt.spine] at hw; rw [hw]; exact ⟨(Ex.revive x), by simp [setE]⟩
          catchOK := by simp [CatchOK]
          cover := hiS.cover
          pinOut := fun p E hp hm hps r hr hrs => by
            have hpx : p ≠ x := fun h => by
              rw [h] at hp; simp [setE] at hp; rw [← hp] at hm; simp [Entry.revive, hmo] at hm
            simp only [setE, upd_ne _ _ hpx] at hp
            exact hiS.pinOut p E hp hm (by simpa [Stmt.spine] using hps) r hr (by simpa [Stmt.spine] using hrs)
          pinIn := trivial
          dtorOut := fun v E hv hd hos hn hvs d hdd hnm hrs => by
            have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
            simp only [setE, upd_ne _ _ hvx] at hv
            exact hiS.dtorOut v E hv hd hos hn (by simpa [Stmt.spine] using hvs) d hdd hnm
              (by simpa [Stmt.spine] using hrs)
          dtorIn := ⟨fun _ _ _ _ _ _ _ _ => by simp [Stmt.spine], trivial⟩ }
      · intro w E hw hws
        have hwx : w ≠ x := fun h => hws (by simp [Stmt.spine, h])
        exact ⟨by simp [Stmt.spine, hwx], E, by simp [setE, upd_ne _ _ hwx, hw], rfl, rfl, fun _ => rfl⟩
      · intro w E' hw hws
        have hwx : w ≠ x := fun h => hws (by simp [Stmt.spine, h])
        simp only [setE, upd_ne _ _ hwx] at hw
        exact ⟨by simp [Stmt.spine, hwx], E', hw⟩
    | scopeDDrain hsl =>
      -- A2-drop.3b, the drain: the binding is a `Vec` of destructor values
      obtain ⟨n, hty⟩ : ∃ n, Ex.ty = .vec (Ty.nest n (.dtor f tx)) := by
        rcases htx.shape hstr (hiS.toMInv.own_wfv hx hos hsl) with ⟨h, _⟩ | ⟨n, _, _, _, _, h⟩
        · cases h
        · exact ⟨n, h⟩
      have hfnt : tx.hasFn = false := by rw [hty] at hhf; simpa [Ty.hasFn] using hhf
      have hnint : Ex.ty ≠ .int := by rw [hty]; simp
      have hdbh : Ex.dbind = true → Ex.ty.holdsView = true := fun h => hiS.wf.view x Ex hx h
      -- Agora #782: revived for the drain, and still armed if `letd`'s: the
      -- elements still to drain hold what it views
      have hm1 : MInv m (setE Γ x (Ex.reviveD x)) := by
        have := (hiS.toMInv.revive hx hmo hhf hdbv hsl (hSx rfl) hself).reviveD (x := x) (Ex := Ex) (by simp [setE]) hos hdbh
        rwa [setE_setE_eq] at this
      -- the destructor's result goes to a fresh variable
      have hxn : x < m.nv := hiS.nvS x (by simp [Stmt.vars])
      have hmr : m.st m.nv = none := by
        cases h : m.st m.nv with
        | none => rfl
        | some sl => exact absurd (hiS.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
      have hne : m.nv ≠ x := Nat.ne_of_gt hxn
      have hrΓ' : setE Γ x (Ex.reviveD x) m.nv = none := by
        have := hiS.dom m.nv; rw [hmr] at this
        simp only [setE, upd_ne _ _ hne]
        cases h : Γ m.nv <;> simp_all
      have hrF : m.nv ∉ F := fun h => Nat.lt_irrefl _ (hiS.nvF _ h)
      have hNoPinΓ : EndOK Γ x := by
        rcases skip_inv hs with rfl | hw
        · exact hpx
        · exact hpx.weaker hw
      have hEaway : ∀ d ∈ (Ex.reviveD x).vdeps, d.kind.isName = false → d.root ≠ x :=
        reviveD_away hos fun hdb => hNoPinΓ.2.2 x Ex hx hdb hos (Or.inl hnint)
      have hNoPinΓ' : EndOK (setE Γ x (Ex.reviveD x)) x := by
        refine ⟨fun p E hp hm d hd hb => ?_, hNoPinΓ.2.1.setE_away hEaway, hNoPinΓ.2.2.setE_away hEaway⟩
        by_cases hpx' : p = x
        · subst hpx'; simp [setE] at hp; subst hp; simp [Entry.reviveD, Entry.revive, hmo] at hm
        · simp only [setE, upd_ne _ _ hpx'] at hp; exact hNoPinΓ.1 p E hp hm d hd hb
      have hanchS : RootbAnchS Γ F _ := fun p E hp hm => hiS.anch p E hp hm (by
        simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false]
        intro h; subst h; rw [hx] at hp; cases hp; exact hnrb hm)
      have hanch : RootbAnch Γ F := hanchS.toH
      -- element 0 moves out to a fresh binding of the destructor type
      have hpop := RhsT.remove (Γ := setE Γ x (Ex.reviveD x)) (F := F) (y := x) (i := .lit 0)
        (E := Ex.reviveD x)
        (t := Ty.nest n (.dtor f tx)) (by simp [setE]) rfl hty (Or.inl hmo) hxF
        (fun v E hE hd hos => hitsMem_of_replace (hNoPinΓ'.2.1 v E hE hd hos)) ExprT.lit
        (fun d hd hk => hEaway d (List.mem_append_right _ hd) (by rw [hk]; rfl))
      rw [popE_nest] at hpop
      generalize hΓ1 : A2.kill .drop (Ty.nest n (.dtor f tx)).holdsView x (setE Γ x (Ex.reviveD x)) = Γ1 at hpop
      have hwf1 : CtxWF Γ1 := by rw [← hΓ1]; exact hm1.wf.kill _ _ _
      have hnm1 : NameWF Γ1 := by rw [← hΓ1]; exact hm1.names.kill _ _ _
      have hΓ1n : Γ1 m.nv = none := by rw [← hΓ1]; simp [A2.kill, hrΓ']
      have hΓ1get : ∀ w E', Γ1 w = some E' → ∃ E, setE Γ x (Ex.reviveD x) w = some E ∧
          E' = killE .drop (Ty.nest n (.dtor f tx)).holdsView x E := by
        intro w E' h
        rw [← hΓ1] at h; simp only [A2.kill] at h
        obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
        exact ⟨E, hE, rfl⟩
      have hEndN : EndOK (setE Γ1 m.nv (Entry.arm { (⟨Ty.nest n (.dtor f tx), .own, true, [], (Ex.reviveD x).held, false, false, false, false⟩ : Entry) with
          ty := Ty.nest n (.dtor f tx), held := (⟨Ty.nest n (.dtor f tx), .own, true, [], (Ex.reviveD x).held, false, false, false, false⟩ : Entry).held })) m.nv := by
        -- (Agora #782: armed with what `x` views, of roots bound before it)
        have hEl : ∀ d ∈ (Entry.arm { (⟨Ty.nest n (.dtor f tx), .own, true, [], (Ex.reviveD x).held, false, false, false, false⟩ : Entry) with
            ty := Ty.nest n (.dtor f tx), held := (⟨Ty.nest n (.dtor f tx), .own, true, [], (Ex.reviveD x).held, false, false, false, false⟩ : Entry).held }).vdeps,
            d.kind.isName = false → d.root ≠ m.nv := by
          intro d hd hnm hdr
          have hd' : d ∈ (Ex.revive x).vdeps := by
            simp only [Entry.vdeps, Entry.arm, Mode.ownSlot, ↓reduceIte, List.nil_append] at hd
            unfold Entry.vdeps; rw [show (Ex.revive x).mode = Ex.mode from rfl, hos]
            simp only [↓reduceIte, List.nil_append]; exact hd
          obtain ⟨hdb, hdh, _, _⟩ := revive_dep hos hd'
          obtain ⟨Er, hEr, _⟩ := hiS.wf.dtor x Ex hx hdb hos (Or.inl hnint) d
            (by simp [Entry.vdeps, hos, hdh]) hnm
          rw [hdr] at hEr
          have := hiS.dom m.nv; rw [hmr, hEr] at this; cases this
        refine ⟨fun p E hp hm d hd _ => ?_,
          (DtorSafe.of_fresh hwf1 hΓ1n _ _).setE_away hEl,
          (DbindSafe.of_fresh hwf1 hΓ1n).setE_away hEl⟩
        by_cases hpr : p = m.nv
        · subst hpr; simp [setE] at hp; subst hp; simp [Entry.arm] at hm
        · simp only [setE, upd_ne _ _ hpr] at hp
          obtain ⟨E0, h0, rfl⟩ := hΓ1get p E hp
          rw [killE_mode] at hm; rw [killE_vdeps] at hd
          have hlt := hm1.rootbLt p E0 h0 hm d.root (List.mem_map_of_mem hd)
          have hpn : p < m.nv := hiS.nvSt p (by
            have := hm1.dom p; rw [h0] at this; exact this.symm)
          intro h; rw [h] at hlt; exact absurd hpn (Nat.lt_asymm hlt)
      have hlet := StmtT.letd (P := P) (ξ := ξ.underD x) (F := F) (x := m.nv) (f := f) (r := .remove x (.lit 0)) (s := .skip)
        (t := tx) (H := (⟨Ty.nest n (.dtor f tx), .own, true, [], (Ex.reviveD x).held, false, false, false, false⟩ : Entry).held) (τ := Ty.nest n (.dtor f tx))
        rfl hrΓ' hrF hpop rfl LetdTy.elem hstr hfnt
        ⟨LetdFn.of hdtor (fun g hg => Ty.nest_eq_dtor hg),
          TakeOK.triv (fun y => ⟨(by intro h; cases h), (by intro h; cases h)⟩)⟩ (HeldUp.refl _ _) StmtT.skip hEndN
      rw [exitScope_setE_fresh hwf1 hΓ1n] at hlet
      -- the frame goes on, over what the move left
      have hEnd1 : EndOK Γ1 x := by
        refine ⟨fun p E hp hm d hd hb => ?_, by rw [← hΓ1]; exact hNoPinΓ'.2.1.kill _ _ _,
          fun v E hE hd hos hn d hdd hnm => ?_⟩
        · obtain ⟨E0, h0, rfl⟩ := hΓ1get p E hp
          rw [killE_mode] at hm; rw [killE_vdeps] at hd
          exact hNoPinΓ'.1 p E0 h0 hm d hd hb
        · obtain ⟨E0, h0, rfl⟩ := hΓ1get v E hE
          rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hn
          rw [killE_vdeps] at hdd
          exact hNoPinΓ'.2.2 v E0 h0 hd hos hn d hdd hnm
      have hKO1 : KeepOut (setE Γ x (Ex.reviveD x)) Γ1 (Stmt.letd m.nv f (.remove x (.lit 0)) .skip).spine := by
        refine ⟨fun v E hv _ => ?_, fun v E' hv => ?_⟩
        · refine ⟨killE .drop (Ty.nest n (.dtor f tx)).holdsView x E, by rw [← hΓ1]; simp [A2.kill, hv],
            killE_mode .., killE_ty .., fun hrb => ?_⟩
          have hvx : v ≠ x := fun h => by
            subst h; simp [setE] at hv; subst hv; simp [Entry.reviveD, Entry.revive, hmo] at hrb
          simp only [setE, upd_ne _ _ hvx] at hv
          exact killE_rootb hanch hxF _ _ (hNoPinΓ.1.kills _ _) (HeldSpared.of_none (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hxF) _ _) hv hrb
        · obtain ⟨E, hE, _⟩ := hΓ1get v E' hv
          exact ⟨by simp [Stmt.spine], E, hE⟩
      have hsc := StmtT.scopeD (P := P) (F := F) (x := x) (f := f)
        ⟨Ex.reviveD x, tx, by simp [setE], hmo, htx, hhf, hdtor, hstr⟩ hxF hlet hEnd1
        hKO1 hwf1 hnm1 (fun E hE hv => by
          obtain ⟨E0, h0, rfl⟩ := hΓ1get x E hE
          simp only [setE, upd_same, Option.some.injEq] at h0; subst h0
          rw [killE_ty] at hv; rw [killE_dbind]
          exact hdbv hv)
        (fun E hE _ _ _ d hd hnm => by
          simp only [setE, upd_same, Option.some.injEq] at hE; subst hE; exact hEaway d hd hnm)
        (by rw [← hΓ1]; exact hm1.fresh.kill _ _ _) (by rw [← hΓ1]; exact hm1.noSelf.noSelfDep.kill _ _ _)
      have hex : exitScope x (setE Γ x (Ex.reviveD x)) = exitScope x Γ := by
        funext w
        by_cases hwx : w = x
        · subst hwx; simp [exitScope]
        · simp [exitScope, upd_ne _ _ hwx, A2.kill, setE]
      rw [← hΓ1, exitScope_kill, hex] at hsc
      have hfin : StmtT P ξ (setE Γ x (Ex.reviveD x)) F
          (.scopeD x f (.letd m.nv f (.remove x (.lit 0)) .skip)) (exitScope x Δ1) := by
        rcases skip_inv hs with rfl | hw
        · exact hsc
        · exact hsc.weakenOut hm1.wf hm1.names (Or.inr (hw.exitScope x hpx.2.2))
      have hm' : MInv { m with nv := m.nv + 1 } (setE Γ x (Ex.reviveD x)) :=
        hm1.of_st rfl ⟨hm1.heap.nodup, hm1.heap.disj, hm1.heap.alloc, hm1.heap.blk, hm1.heap.views⟩ (Nat.le_succ _)
      refine ⟨setE Γ x (Ex.reviveD x), hfin, Inv.scopeD_iff.mpr ?_, Nat.le_succ _,
        ⟨?_, ?_, (DKeep.refl Γ _).setE fun _ _ _ h => absurd (by simp [Stmt.spine]) h⟩,
        fun _ _ => rfl, Z, ?_, ZKeep.refl _ _, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the slots kept; `x` is no borrowed parameter)
        have hxnr : ∀ p E, Γ p = some E → E.mode = .rootb → p ≠ x := fun p E hp hm h => by
          subst h; rw [hx] at hp; cases hp; rw [hmo] at hm; cases hm
        refine hz.leafR (fun p E hp hm h => by simp [Stmt.spine] at h; exact hxnr p E hp hm h)
          (by simp [Stmt.catchFrames]) (Nat.le_succ _) (fun p E hp hm => ?_)
          (fun p E hp hm h => by simp [Stmt.spine] at h; exact hxnr p E hp hm h) (fun v hv => ?_)
          (fun _ _ hcw => hcw.of_st rfl)
        · have hpx : p ≠ x := fun h => by
            rw [h] at hp; simp [setE] at hp; rw [← hp] at hm; simp [Entry.reviveD, Entry.revive, hmo] at hm
          simpa only [setE, upd_ne _ _ hpx] using hp
        · simp only [Stmt.killVars, Rhs.vars, Expr.vars, List.mem_cons, List.mem_append, List.not_mem_nil,
            or_false] at hv
          rcases hv with rfl | rfl | rfl
          · exact Or.inl (by simp [Stmt.killVars])
          · exact Or.inr (Nat.le_refl _)
          · exact Or.inl (by simp [Stmt.killVars])
      · exact
        { toMInv := hm'
          nvS := fun w hw => by
            simp only [Stmt.vars, Rhs.vars, Expr.vars, List.mem_cons, List.mem_append, List.not_mem_nil,
              or_false] at hw
            show w < m.nv + 1
            rcases hw with h | h | h
            · rw [h]; exact Nat.lt_succ_of_lt hxn
            · rw [h]; exact Nat.lt_succ_self _
            · rw [h]; exact Nat.lt_succ_of_lt hxn
          nvF := fun w hw => Nat.lt_succ_of_lt (hiS.nvF w hw)
          anch := fun p E hp hm hps => by
            have hpx' : p ≠ x := fun h => by subst h; simp [setE] at hp; subst hp; simp [Entry.reviveD, Entry.revive, hmo] at hm
            simp only [setE, upd_ne _ _ hpx'] at hp
            -- AGORA-937 (B2): the new statement names `x` and the fresh `m.nv`
            have hmz : m.st m.nv = none := by
              cases h : m.st m.nv with
              | none => rfl
              | some sl => exact absurd (hiS.nvSt m.nv (by rw [h]; rfl)) (Nat.lt_irrefl _)
            have hΓz : Γ m.nv = none := by
              have := hiS.dom m.nv; rw [hmz] at this; cases h : Γ m.nv <;> simp_all
            refine ((hiS.anch p E hp hm (by simp [Stmt.spine, hpx'])).extend fun v hv => ?_).of_tyV
              fun r Er hr hrV => ?_
            · simp only [Stmt.killVars, Rhs.vars, Expr.vars, List.mem_cons, List.mem_append, List.not_mem_nil,
                or_false] at hv
              rcases hv with h | h | h
              · exact Or.inl (by simp [Stmt.killVars, h])
              · exact Or.inr (h ▸ hΓz)
              · exact Or.inl (by simp [Stmt.killVars, h])
            · have hrx : r ≠ x := fun e => hrV (by simp [Stmt.killVars, e])
              exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hr], rfl⟩
          spineNd := by simp [Stmt.spine]
          spineDom := fun w hw => by
            simp [Stmt.spine] at hw; rw [hw]; exact ⟨(Ex.reviveD x), by simp [setE]⟩
          catchOK := by simp [CatchOK]
          cover := hiS.cover
          pinOut := fun p E hp hm hps r hr hrs => by
            have hpx : p ≠ x := fun h => by
              rw [h] at hp; simp [setE] at hp; rw [← hp] at hm; simp [Entry.reviveD, Entry.revive, hmo] at hm
            simp only [setE, upd_ne _ _ hpx] at hp
            exact hiS.pinOut p E hp hm (by simpa [Stmt.spine] using hps) r hr (by simpa [Stmt.spine] using hrs)
          pinIn := trivial
          dtorOut := fun v E hv hd hos hn hvs d hdd hnm hrs => by
            have hvx : v ≠ x := fun h => hvs (by simp [Stmt.spine, h])
            simp only [setE, upd_ne _ _ hvx] at hv
            exact hiS.dtorOut v E hv hd hos hn (by simpa [Stmt.spine] using hvs) d hdd hnm
              (by simpa [Stmt.spine] using hrs)
          dtorIn := ⟨fun _ _ _ _ _ _ _ _ => by simp [Stmt.spine], trivial⟩ }
      · intro w E hw hws
        have hwx : w ≠ x := fun h => hws (by simp [Stmt.spine, h])
        exact ⟨by simp [Stmt.spine, hwx], E, by simp [setE, upd_ne _ _ hwx, hw], rfl, rfl, fun _ => rfl⟩
      · intro w E' hw hws
        have hwx : w ≠ x := fun h => hws (by simp [Stmt.spine, h])
        simp only [setE, upd_ne _ _ hwx] at hw
        exact ⟨by simp [Stmt.spine, hwx], E', hw⟩
    | scopeDEmpty hsl =>
      -- A2-drop.3b: the drained `Vec` is empty: its binding ends as any other
      have hxn : EndOK Γ x := by
        rcases skip_inv hs with rfl | hw
        · exact hpx
        · exact hpx.weaker hw
      have hsc : StmtT P ξ Γ F (.scope x .skip) (exitScope x Δ1) := by
        have h0 := StmtT.scope (P := P) (ξ := ξ) (F := F) (x := x) (s := .skip) ⟨Ex, hx, hnrb⟩ hxF StmtT.skip hxn
        rcases skip_inv hs with rfl | hw
        · exact h0
        · exact h0.weakenOut hiS.wf hiS.names (Or.inr (hw.exitScope x hpx.2.2))
      refine ⟨Γ, hsc, hiS, Nat.le_refl _, ⟨?_, ?_, DKeep.refl Γ _⟩, fun _ _ => rfl,
        Z, hz.scopeDIn.scopeOut (fun q E hq hmq _ =>
          hz.reach q E hq hmq _ (by simp [Stmt.under, Stmt.spine, Stmt.killVars])), ZKeep.refl _ _, trivial⟩
      · intro w E hw hws
        exact ⟨by simpa [Stmt.spine] using hws, E, hw, rfl, rfl, fun _ => rfl⟩
      · intro w E' hw hws
        exact ⟨by simpa [Stmt.spine] using hws, E', hw⟩
    | scopeDP hp hsl _ | scopeDPDrain hp hsl =>
      -- A2-drop.3b: a panic stops at the frame (Agora #790: of any destructor
      -- value, not only a `Vec`'s): it is left at its end, then the panic goes on
      exact pres_unwindD hx hmo htx hhf hdtor hstr hxF hs hpx hKO hWd hNd hFd hSd hdbv hself hiS hp hsl Z
        (hz.scopeDIn.scopeOut fun q E hq hmq hqk => hz.reach q E hq hmq _ (by simp [Stmt.under, hqk, Stmt.killVars]))
  | @rbind ξ Γ Δ1 F p k Ep hp hm hl hroots hpF hs hrr ihs =>
    intro m m' s' hcd hi hst Z hz
    have hpsp : p ∉ k.spine := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
    have hanchk : ∀ q E, Γ q = some E → E.mode = .rootb → q ∉ k.spine →
        AnchoredS Γ E F (Stmt.rbind p k).killVars := by
      intro q E hq hmq hqs
      by_cases hqp : q = p
      · subst hqp; rw [hp] at hq; cases hq; exact hroots
      · exact hi.anch q E hq hmq (by simp [Stmt.spine, hqp, hqs])
    have hpo : ∀ Ep', Γ p = some Ep' → Ep'.mode.ownSlot = false := fun Ep' h => by
      rw [hp] at h; cases h; rw [hm]; rfl
    have hpn : ∀ q E, Γ q = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ p :=
      fun q E hq hmq => (hi.names q E hq (hi.rootbLive q E hq hmq) (Or.inr hmq)).not_root hpo
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | rbindSkip hsl =>
      have hanchS : RootbAnchS Γ F _ :=
        fun q E hq hmq => hanchk q E hq hmq (by simp [Stmt.spine])
      have hanch : RootbAnch Γ F := hanchS.toH
      have hos' : Ep.mode.ownSlot = false := by rw [hm]; rfl
      have hinv := step_rbindExit hi.toMInv hanch hp hm hpF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hpF)
      have hrel : ∀ v E', exitRoot p (Ep.path ++ Ep.held) Γ v = some E' → v ≠ p ∧ ∃ E, Γ v = some E ∧
          E' = rerootE p (Ep.path ++ Ep.held) E := by
        intro v E' h
        have hvp : v ≠ p := fun e => by subst e; simp [exitRoot] at h
        simp only [exitRoot, upd_ne _ _ hvp] at h
        cases hE : Γ v with
        | none => rw [hE] at h; cases h
        | some E => rw [hE] at h; cases h; exact ⟨hvp, E, rfl, rfl⟩
      have hos : Ep.mode.ownSlot = false := by rw [hm]; rfl
      refine ⟨exitRoot p (Ep.path ++ Ep.held) Γ, ?_, Inv.ofLeaf hi hinv (by simp) (by simp [Stmt.vars]) ?_
        rfl (covers_remove_bor hi.cover hsl) trivial, by simp,
        ⟨?_, ?_, (DKeep.refl Γ []).exitRoot _ fun v E hv hd hos hn hvp _ d hdd hnm h =>
          hi.dtorOut v E hv hd hos hn (by simp [Stmt.spine, hvp]) d hdd hnm (by simp [Stmt.spine, h])⟩,
        fun w hw => by simp [upd_ne _ _ (show w ≠ p from fun e => hpF (e ▸ hw))],
        Z, hz.toSkip (fun q E hq hmq => by
          obtain ⟨_, E0, h0, rfl⟩ := hrel q E hq
          have hmq' : E0.mode = .rootb := by simpa [rerootE] using hmq
          rw [rerootE_rootb hanch hpF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hpF) _ h0 hmq'
            (hpn q E0 h0 hmq')]
          exact h0) (fun _ _ hcw => hcw.remove p) (by simp), ZKeep.refl _ _, trivial⟩
      · rcases skip_inv hs with rfl | hw
        · exact StmtT.skip
        · refine StmtT.skip.weakenOut hinv.wf hinv.names (Or.inr (hw.exitRoot p (Ep.path ++ Ep.held)
            (fun d hd => ?_) (fun Ep' h => ?_) (fun d hd b t hk => ?_) (by
              -- AGORA-1077: the weaker context reaches no binding from
              -- itself, nor does the end of `p`'s scope in it
              obtain ⟨E1, h1, hw1⟩ := hw.get hp
              rw [hw1.fixed (Or.inl hm)] at h1
              exact NoSelf.newNoReach ((hw.noSelf hi.noSelf).exitRoot h1 hm hl))))
          rotate_left
          · obtain ⟨E1, h1, hw1⟩ := hw.get hp
            rw [h] at h1; cases h1; rw [hw1.fixed (Or.inl hm), hm]; rfl
          · -- `p` is as it was in the weaker context, which names what it holds
            obtain ⟨E1, h1, hw1⟩ := hw.get hp
            rw [hw1.fixed (Or.inl hm)] at h1
            exact hw.names p Ep h1 hl (Or.inr hm) d
              (by simp [Entry.vdeps, hos]; exact List.mem_append.mp hd) b t hk
          have hdv : d.root ∈ roots Ep.vdeps := by
            simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
            exact ⟨d, hd, rfl⟩
          refine ⟨fun h => ?_, ?_⟩
          · have := hi.rootbLt p Ep hp hm d.root hdv; rw [h] at this; exact Nat.lt_irrefl _ this
          · obtain ⟨Er, hEr, hro⟩ := hi.wf p Ep hp hl (Or.inr hm) d.root hdv
            obtain ⟨Er', hEr', hw'⟩ := hw.get hEr
            exact ⟨Er', hEr', by rw [hw'.mode]; exact hro⟩
      · intro q E' hq hmq
        obtain ⟨_, E, hE, rfl⟩ := hrel q E' hq
        have hmq' : E.mode = .rootb := hmq
        rw [rerootE_rootb hanch hpF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hpF) _ hE hmq' (hpn q E hE hmq')]
        refine ((hanchS q E hE hmq').of_tyV fun r Er hr hrV => ?_).anti fun _ h => by simp [Stmt.killVars] at h
        have hrp : r ≠ p := fun e => hrV (by simp [Stmt.killVars, e])
        exact ⟨rerootE p (Ep.path ++ Ep.held) Er, by simp [exitRoot, upd_ne _ _ hrp, hr], rfl⟩
      · intro v E hv hvs
        have hvp : v ≠ p := fun e => hvs (by simp [Stmt.spine, e])
        refine ⟨by simp [Stmt.spine], rerootE p (Ep.path ++ Ep.held) E, ?_, rfl, rfl, fun hrb => ?_⟩
        · simp [exitRoot, upd_ne _ _ hvp, hv]
        · exact rerootE_rootb hanch hpF (NoHeld.of_anchS hanchS (by simp [Stmt.killVars]) hpF) _ hv hrb (hpn v E hv hrb)
      · intro v E' hv _
        obtain ⟨hvp, E, hE, _⟩ := hrel v E' hv
        exact ⟨by simp [Stmt.spine, hvp], E, hE⟩
    | rbindIn hst' =>
      have hi0 : Inv m Γ F k := hi.rbindIn hp hroots
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ihs hs hcd hi0 hst' Z (hz.rbindIn hpsp)
      obtain ⟨hpsp', Ep', hp', _, _, hrb⟩ := hk.1 p Ep hp hpsp
      have hEp : Ep' = Ep := hrb hm
      subst hEp
      -- (a lent binding's anchors are older than it, `rootbLt`: not it)
      have hanch' : AnchoredS Γ' _ F (p :: _) := fun d hd hb =>
        (hi'.anch _ _ hp' hm hpsp' d hd hb).imp id fun ⟨hh, hv, he⟩ => ⟨hh, by
          simp only [List.mem_cons, not_or]
          exact ⟨Nat.ne_of_lt (hi'.rootbLt _ _ hp' hm d.root (List.mem_map_of_mem hd)), hv⟩, he⟩
      refine ⟨Γ', StmtT.rbind hp' hm hl hanch' hpF ht' hrr, ?_, hnv,
        ⟨?_, ?_, hk.2.2.mono fun v hv h => hv (List.mem_cons_of_mem _ h)⟩, hfz, Z', hz'.rbindOut hpsp'
          (fun q E hq hmq hqp hqk => by
            obtain ⟨h0, hqk0⟩ := hk.rootb_back hq hmq hqk
            rw [hzk q E h0 hmq]
            exact hz.reach q E h0 hmq _ (by simp [Stmt.under, Ne.symm hqp, hqk0, Stmt.killVars])), hzk, trivial⟩
      · exact
        { toMInv := hi'.toMInv
          nvS := fun v hv => by
            simp only [Stmt.vars, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact Nat.lt_of_lt_of_le (hi.nvS v (by simp [Stmt.vars])) hnv
            · exact hi'.nvS v hv
          nvF := hi'.nvF
          anch := fun q E hq hmq hqs => (anch_keepIn (V := [p]) hk
              (fun q' Eq hq' hmq' hqs' => (hanchk q' Eq hq' hmq' hqs').anti fun v hv => by
                simp only [List.mem_singleton] at hv; simp [Stmt.killVars, hv])
              (fun q' Eq hq' hmq' hqs' => hi'.anch q' Eq hq' hmq' hqs') q E hq hmq
              (fun h => hqs (by simp [Stmt.spine, h]))).anti fun v hv => by
                simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.mem_singleton] at hv ⊢
                rcases hv with h | h <;> simp [h]
          spineNd := by simp only [Stmt.spine, List.nodup_cons]; exact ⟨hpsp', hi'.spineNd⟩
          spineDom := fun v hv => by
            simp only [Stmt.spine, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact ⟨Ep', hp'⟩
            · exact hi'.spineDom v hv
          catchOK := hi'.catchOK
          cover := hi'.cover
          pinOut := pinOut_cong (b := [p]) rfl rfl hk hi'.pinOut hi.pinOut
          pinIn := ⟨fun E hE hm => hi'.pinOut p E hE hm hpsp', hi'.pinIn⟩
          dtorOut := dtorOut_cong (b := [p]) rfl rfl hk hi'.dtorOut hi.dtorOut
          dtorIn := ⟨fun E hE hd hos hn d hdd hnm => hi'.dtorOut p E hE hd hos hn hpsp' d hdd hnm,
            hi'.dtorIn⟩ }
      · intro v E hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.1 v E hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
      · intro v E' hv hvs
        simp only [Stmt.spine, List.mem_cons, not_or] at hvs
        obtain ⟨hvs', rest⟩ := hk.2.1 v E' hv hvs.2
        exact ⟨by simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hvs.1, hvs'⟩, rest⟩
  | @frozen ξ Γ Δ F z z' io k hs hz hio hioF ihs =>
    intro m m' s' hcd hi hst Z hzz
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hzz
    | frozenSkip =>
      refine ⟨Γ, ?_, hi.respine rfl (by simp [Stmt.vars]) trivial trivial trivial, Nat.le_refl _,
        (CtxRel.refl Γ).keep rfl rfl, fun _ _ => rfl,
        Z, hzz.restmt rfl rfl (fun v hv => by simp [Stmt.killVars] at hv) (fun c hc => by simp [Stmt.catchFrames] at hc),
        ZKeep.refl _ _, trivial⟩
      rcases skip_inv hs with rfl | hw
      · exact StmtT.skip
      · exact StmtT.skip.weakenOut hi.wf hi.names (Or.inr hw)
    | frozenIn hst' =>
      have hi0 : Inv m Γ (F ++ z') k := hi.frozenIn hz
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ihs hs hcd hi0 hst' Z hzz.frozenIn
      refine ⟨Γ', StmtT.frozen ht' hz hio hioF, ?_, hnv, hk, fun v hv => hfz v (List.mem_append_left _ hv),
        Z', hz'.frozenOut, hzk, trivial⟩
      exact
        { toMInv := hi'.toMInv
          nvS := fun v hv => by
            simp only [Stmt.vars, List.mem_append] at hv
            rcases hv with hv | hv
            · exact Nat.lt_of_lt_of_le (hi.nvS v (by simp [Stmt.vars, hv])) hnv
            · exact hi'.nvS v hv
          nvF := fun v hv => Nat.lt_of_lt_of_le (hi.nvF v hv) hnv
          anch := fun p E hp hm hps => by
            obtain ⟨h0, hps0⟩ := hk.rootb_back hp hm hps
            -- AGORA-937 B2 (AGORA-963): a held root is no new killable name of
            -- the inner step (`Step.held_not_killVars`, the closure-capture
            -- clause), and keeps its type outside the running scopes (`Keep`)
            intro d hd hb
            by_cases hF : d.root ∈ F
            · exact Or.inl hF
            rcases hi.anch p E h0 hm (by simpa [Stmt.spine] using hps0) d hd hb with hF' | ⟨hha, hnk, Er, hEr, hhv⟩
            · exact absurd hF' hF
            have hlt : d.root < m.nv := hi.nvSt d.root (by rw [← hi.dom, hEr]; rfl)
            have hnk' : d.root ∉ k.killVars := fun h => hnk (by simp [Stmt.killVars, h])
            have hns : d.root ∉ k.spine := fun h => hnk' (Stmt.spine_sub_killVars _ _ h)
            obtain ⟨_, Er', hEr', _, hty, _⟩ := hk.1 d.root Er hEr hns
            refine Or.inr ⟨hha, fun hin => ?_, Er', hEr', by rw [hty]; exact hhv⟩
            have := Step.held_not_killVarsZ hst' hzz.frozenIn hcd h0 hm (by simpa [Stmt.spine] using hps0) hd hb hha hnk' hlt
            exact this (by simpa [Stmt.killVars] using hin)
          spineNd := hi'.spineNd
          spineDom := hi'.spineDom
          catchOK := hi'.catchOK
          cover := hi'.cover
          pinOut := pinOut_cong (b := []) rfl rfl hk hi'.pinOut hi.pinOut
          pinIn := hi'.pinIn
          dtorOut := dtorOut_cong (b := []) rfl rfl hk hi'.dtorOut hi.dtorOut
          dtorIn := hi'.dtorIn }

  | panic =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => exact pres_reapT ht0 hrs hcd hi hrk Z hz
  | exit =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => exact pres_reapT ht0 hrs hcd hi hrk Z hz
  | @block ξ Γ Δ F k hk ih =>
    intro m m' s' hcd hi hst Z hz
    have hik : Inv m Γ F k := hi.respine rfl (fun v hv => hv) hi.catchOK hi.pinIn hi.dtorIn
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | blockIn hst' =>
      obtain ⟨Γ', ht', hi', hnv, hk', hfz, Z', hz', hzk, hcty⟩ := ih hk hcd hik hst' Z hz.blockIn
      exact ⟨Γ', StmtT.block ht', hi'.respine rfl (fun v hv => hv) hi'.catchOK hi'.pinIn hi'.dtorIn,
        hnv, hk', hfz, Z', hz'.blockOut, hzk, trivial⟩
    | blockSkip =>
      refine ⟨Γ, ?_, hik, Nat.le_refl _, (CtxRel.refl _).keep rfl rfl, fun _ _ => rfl, Z, hz.blockIn, ZKeep.refl _ _, trivial⟩
      rcases skip_inv hk with rfl | hw
      · exact StmtT.skip
      · exact StmtT.skip.weakenOut hi.wf hi.names (Or.inr hw)
    | blockExit he =>
      -- Agora #871: the exit is taken; the frames it leaves run their ends
      obtain ⟨Γp, h1, h2, -, -, -, -, -⟩ := ExitAt.typed hsk hk he hi.wf hi.names hi.toMInv.fresh hi.noSelf.noSelfDep hi.anch (fun _ E h => ⟨E, h, rfl⟩) (fun v hv => hv) ξ
      refine ⟨Γ, h1.weakenOut hi.wf hi.names (Exits.blk_up0 h2),
        hik.respine he.spine he.vars (he.catchOK hik.catchOK) (he.pinOK hik.pinIn) (he.dtorPinOK hik.dtorIn) he.killVars,
        Nat.le_refl _, ⟨fun v E hv hvs => ⟨by rw [he.spine]; exact hvs, E, hv, rfl, rfl, fun _ => rfl⟩,
        fun v E' hv hvs => ⟨by show v ∉ k.spine; rw [← he.spine]; exact hvs, E', hv⟩, DKeep.refl _ _⟩,
        fun _ _ => rfl, Z, hz.blockIn.exitAt he, ZKeep.refl _ _, trivial⟩
  | @give ξ Γ Δ1 Δ F w x n k hwF hk hpush hnix ihk _ =>
    -- AGORA-1058: an element's frame: its body steps inside it, and at the
    -- body's end the give-back runs
    intro m m' s' hcd hi hst Z hz
    have hik : Inv m Γ F k := hi.respine rfl (fun v hv => by simp [Stmt.vars, hv]) hi.catchOK hi.pinIn hi.dtorIn
    cases hst with
    | reap hrs hrk _ => exact Bool.noConfusion hrs
    | giveIn hst' =>
      obtain ⟨Γ', ht', hi', hnv, hkp, hfz, Z', hz', hzk, hcty⟩ := ihk hk hcd hik hst' Z hz.giveIn
      refine ⟨Γ', StmtT.give hwF ht' hpush hnix,
        { hi' with
          nvS := fun v hv => ?_
          anch := fun p E hp hm hps => by
            obtain ⟨h0, hps0⟩ := hkp.rootb_back hp hm hps
            have h2 := (hi.anch p _ h0 hm hps0).anti (V' := [w, x]) fun v hv => by
              simp only [List.mem_cons, List.not_mem_nil, or_false] at hv
              rcases hv with rfl | rfl <;> simp [Stmt.killVars]
            exact ((hi'.anch p _ hp hm hps).union h2).anti fun v hv => by
              simp only [Stmt.killVars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hv ⊢
              rcases hv with h | h | h
              · exact Or.inr (Or.inl h)
              · exact Or.inr (Or.inr h)
              · exact Or.inl h }, hnv, hkp, hfz, Z', hz'.giveOut fun p E hp hm hps => by
          obtain ⟨h0, hps0⟩ := hkp.rootb_back hp hm hps
          rw [hzk p E h0 hm]
          exact ⟨hz.reach p E h0 hm w (by rw [Stmt.under_off (s := Stmt.give _ _ _ _) hps0]; simp [Stmt.killVars]),
            hz.reach p E h0 hm x (by rw [Stmt.under_off (s := Stmt.give _ _ _ _) hps0]; simp [Stmt.killVars])⟩, hzk, trivial⟩
      simp only [Stmt.vars, List.mem_cons] at hv
      rcases hv with rfl | rfl | hv
      · exact Nat.lt_of_lt_of_le (hi.nvS _ (by simp [Stmt.vars])) hnv
      · exact Nat.lt_of_lt_of_le (hi.nvS _ (by simp [Stmt.vars])) hnv
      · exact hi'.nvS v hv
    | giveSkip =>
      have hins : StmtT P ξ Γ F (.insert w (.lit n) x) Δ := by
        rcases skip_inv hk with rfl | hw
        · exact StmtT.insert ExprT.lit hwF hpush hnix
        · exact StmtT.insert ExprT.lit hwF (hpush.weakenIn hw) hnix
      refine ⟨Γ, hins,
        hi.respine rfl (fun v hv => by simpa [Stmt.vars, Expr.vars, or_comm] using hv) trivial trivial trivial,
        Nat.le_refl _, (CtxRel.refl _).keep rfl rfl, fun _ _ => rfl,
        Z, hz.restmt rfl rfl (fun v hv => by simpa [Stmt.killVars, Expr.vars] using hv)
          (fun c hc => by simp [Stmt.catchFrames] at hc), ZKeep.refl _ _, trivial⟩
  | @loop ξ Γ Δ F k hsrc hb hwf hnw hdom hmode hdk hds hfΔ hsΔ _ =>
    intro m m' s' hcd hi hst Z hz
    cases hst with
    | reap hrs hrk _ => exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | loop =>
      -- Agora #871: `while T` runs its body, then itself again
      have hsk : (Stmt.seq k (.loop k)).src = true := by simp [Stmt.src, hsrc]
      refine ⟨Γ, StmtT.seq hsrc hb (StmtT.loop hsrc hb hwf hnw hdom hmode hdk hds hfΔ hsΔ),
        hi.respine (src_spine hsk) (fun v hv => by simpa [Stmt.vars] using hv) (catchOK_src hsk)
          (PinOK.of_spine_nil (src_spine hsk)) (DtorPinOK.of_spine_nil (src_spine hsk)),
        Nat.le_refl _, (CtxRel.refl _).keep rfl (src_spine hsk), fun _ _ => rfl,
        Z, hz.restmt rfl (src_spine hsk) (fun v hv => by
          simp only [Stmt.killVars, List.mem_append] at hv ⊢; rcases hv with h | h <;> exact h)
          (fun c hc => by rw [Stmt.catchFrames_src hsk] at hc; cases hc), ZKeep.refl _ _, trivial⟩
  | letrec hsrc hx hxF hf hp hty ho hc hs hpx _ =>
    intro m m' s' hcd hi hst Z hz
    rcases reap_or hst with ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ | hnr
    · exact pres_reapT ht0 hrs hcd hi hrk Z hz
    exact (hrec hsrc hx hxF hf hp hty ho hc hs hpx hi hst hnr Z hz).imp fun _ ⟨a, b, c, d, e, Z', f, g⟩ => ⟨a, b, c, d, e, Z', f, g, trivial⟩
  | callc hk hx hxF hc htc hj hσ hhd hout hcT hnz hkT hpx _ hnrz =>
    intro m m' s' hcd hi hst Z hz
    rcases reap_or hst with ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ | hnr
    · exact pres_reapT ht0 hrs hcd hi hrk Z hz
    exact (hclo hk hx hxF hc htc hj hσ hhd hout hcT hnz hkT hpx hnrz hcd hi hst hnr Z hz).imp fun _ ⟨a, b, c, d, e, Z', f, g⟩ => ⟨a, b, c, d, e, Z', f, g, trivial⟩
  | callcE hk hx hxF hc htc hcan _ hj hσ hsp hsl hsr hso hny hdc hcT hkT hpx _ _ hnrE hofc =>
    intro m m' s' hcd hi hst Z hz
    rcases reap_or hst with ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ | hnr
    · exact pres_reapT ht0 hrs hcd hi hrk Z hz
    exact (hhand hk hx hxF hc htc hcan hj hσ hsp hsl hsr hso hny hdc hofc hcT hkT hpx hnrE hcd hi hst hnr Z hz).imp fun _ ⟨a, b, c, d, e, Z', f, g⟩ => ⟨a, b, c, d, e, Z', f, g, trivial⟩
  | @catchR ξ Γ Δ F x m0 s hxF hs hM hanchΔ hKO hds ih =>
    intro m m' s' hcd hi hst Z hz
    obtain ⟨hfr, hxs, hnv0, hb0, hck⟩ := hi.catchOK
    have hlo : ∀ v, v ≠ x → v ∉ F ++ (List.range m0.nv).filter (· ≠ x) → m0.st v = none := by
      intro v hvx hvF
      cases h0 : m0.st v with
      | none => rfl
      | some _ =>
        have := hM.nvSt v (by simp [upd_ne _ _ hvx, h0])
        exact absurd (List.mem_append_right _ (List.mem_filter.mpr
          ⟨List.mem_range.mpr this, by simpa using hvx⟩)) hvF
    obtain ⟨Ex, hEx⟩ : ∃ Ex, Δ x = some Ex := by
      have := hM.dom x; simp at this; exact Option.isSome_iff_exists.mp this
    cases hst with
    | reap hrs hrk _ => first | exact Bool.noConfusion hrs | exact pres_reapT ht0 hrs hcd hi hrk Z hz
    | catchIn hst' =>
      rename_i s'
      obtain ⟨Γ', ht', hi', hnv, hk, hfz, Z', hz', hzk, hcty⟩ := ih hs hcd hi.catchIn hst' Z hz.catchRIn
      have hKO' : KeepOut Γ' Δ s'.spine := by
        refine ⟨fun v E' hv hvs => ?_, fun v E' hv => ?_⟩
        · obtain ⟨hvs0, E0, h0⟩ := hk.2.1 v E' hv hvs
          obtain ⟨_, E1, h1, hm1, ht1, hrb1⟩ := hk.1 v E0 h0 hvs0
          rw [hv] at h1; cases h1
          obtain ⟨E'', h'', hm'', ht'', hrb''⟩ := hKO.1 v E0 h0 hvs0
          refine ⟨E'', h'', hm''.trans hm1.symm, ht''.trans ht1.symm, fun hr => ?_⟩
          have hr0 : E0.mode = .rootb := hm1 ▸ hr
          rw [hrb'' hr0, hrb1 hr0]
        · obtain ⟨hvs0, E0, h0⟩ := hKO.2 v E' hv
          obtain ⟨hvs', E1, h1, _⟩ := hk.1 v E0 h0 hvs0
          exact ⟨hvs', E1, h1⟩
      have hxs' : x ∉ s'.spine := (hKO'.2 x Ex hEx).1
      -- A2-drop.2: a `letd` binding after the step was one before (`DKeep`)
      have hds' : DStay Γ' Δ s'.spine := by
        intro v E' hv hd hos hvs
        obtain ⟨hvs0, _⟩ := hk.2.1 v E' hv hvs
        have hnint : E'.ty ≠ .int := fun h => by have := hi'.wf.view v E' hv hd; rw [h] at this; cases this
        obtain ⟨E0, h0, hd0, hos0, _⟩ := hk.2.2 v E' hv hd hos (Or.inl hnint) hvs
        exact hds v E0 h0 hd0 hos0 hvs0
      refine ⟨Γ', StmtT.catchR hxF ht' hM hanchΔ hKO' hds', ?_, hnv, hk,
        fun v hv => hfz v (List.mem_append_left _ hv), Z', hz'.catchROut
          (fun q E hq hmq hqs => by
            obtain ⟨h0, hqs0⟩ := hk.rootb_back hq hmq hqs
            rw [hzk q E h0 hmq]
            exact hz.reach q E h0 hmq _ (by simp [Stmt.under, hqs0, Stmt.killVars]))
          (fun q E hq hmq hqs hlt w hW => by
            obtain ⟨h0, hqs0⟩ := hk.rootb_back hq hmq hqs
            rw [hzk q E h0 hmq] at hW ⊢
            exact hz.frames x m0 s (by simp [Stmt.catchFrames]) q E h0 hmq hqs0 hlt w hW), hzk, trivial⟩
      exact
        { toMInv := hi'.toMInv
          nvS := fun v hv => by
            simp only [Stmt.vars, List.mem_cons] at hv
            rcases hv with rfl | hv
            · exact Nat.lt_of_lt_of_le (hi.nvS v (by simp [Stmt.vars])) hnv
            · exact hi'.nvS v hv
          nvF := fun v hv => Nat.lt_of_lt_of_le (hi.nvF v hv) hnv
          anch := fun p E hp hm hps => by
            obtain ⟨h0, hps0⟩ := hk.rootb_back hp hm hps
            -- AGORA-937 B2 (AGORA-963): a held root is no new killable name of
            -- the inner step (`Step.held_not_killVars`, the closure-capture
            -- clause), and keeps its type outside the running scopes (`Keep`)
            intro d hd hb
            by_cases hF : d.root ∈ F
            · exact Or.inl hF
            rcases hi.anch p E h0 hm (by simpa [Stmt.spine] using hps0) d hd hb with hF' | ⟨hha, hnk, Er, hEr, hhv⟩
            · exact absurd hF' hF
            have hlt : d.root < m.nv := hi.nvSt d.root (by rw [← hi.dom, hEr]; rfl)
            have hnk' : d.root ∉ s.killVars := fun h => hnk (by simp [Stmt.killVars, h])
            have hns : d.root ∉ s.spine := fun h => hnk' (Stmt.spine_sub_killVars _ _ h)
            obtain ⟨_, Er', hEr', _, hty, _⟩ := hk.1 d.root Er hEr hns
            refine Or.inr ⟨hha, fun hin => ?_, Er', hEr', by rw [hty]; exact hhv⟩
            have := Step.held_not_killVarsZ hst' hz.catchRIn hcd h0 hm (by simpa [Stmt.spine] using hps0) hd hb hha hnk' hlt
            rcases (by simpa [Stmt.killVars] using hin : d.root = x ∨ d.root ∈ _) with h | h
            · exact hnk (by simp [Stmt.killVars, h])
            · exact this h
          spineNd := hi'.spineNd
          spineDom := hi'.spineDom
          catchOK := by
            refine ⟨fun v hv hvx => ?_, hxs', Nat.le_trans hnv0 hnv, fun k bl hk hr =>
              (hb0 k bl hk (hr.of_roots fun w ⟨y, sl, hy, hyx, h0, hro⟩ _ _ => ⟨y, sl, (fun hys => by
                rw [hlo y hyx (hs.spine_F y hys)] at h0; cases h0), hyx, h0, hro⟩)).elim fun bl' ⟨h1', h2'⟩ =>
                (Step.blk hst' k bl' h1').elim fun bl'' ⟨h3', h4'⟩ => ⟨bl'', h3', h2'.trans h4'⟩, hi'.catchOK⟩
            by_cases hvs : v ∈ s.spine
            · rw [step_gone hst' hck v hvs hv, hlo v hvx (hs.spine_F v hvs)]
            · by_cases hvF : v ∈ F ++ (List.range m0.nv).filter (· ≠ x)
              · rw [hfz v hvF]; exact hfr v hvs hvx
              · have h0 := hlo v hvx hvF
                have hm : m.st v = none := (hfr v hvs hvx).trans h0
                rw [h0]
                cases h' : m'.st v with
                | none => rfl
                | some _ => exact absurd (step_new hst' v hm (by simp [h'])) hv
          cover := hi'.cover
          pinOut := pinOut_cong (b := []) rfl rfl hk hi'.pinOut hi.pinOut
          pinIn := hi'.pinIn
          dtorOut := dtorOut_cong (b := []) rfl rfl hk hi'.dtorOut hi.dtorOut
          dtorIn := hi'.dtorIn }
    | catchSkip =>
      refine ⟨Γ, ?_, hi.respine rfl (by simp [Stmt.vars]) trivial trivial trivial, Nat.le_refl _,
        (CtxRel.refl Γ).keep rfl rfl, fun _ _ => rfl,
        Z, hz.catchRIn.restmt rfl rfl (fun v hv => by simp [Stmt.killVars] at hv)
          (fun c hc => by simp [Stmt.catchFrames] at hc), ZKeep.refl _ _, trivial⟩
      rcases skip_inv hs with rfl | hw
      · exact StmtT.skip
      · exact StmtT.skip.weakenOut hi.wf hi.names (Or.inr hw)
    | catchP hp hx1 =>
      rename_i m1
      obtain ⟨hout, hin, hh1, hc1, hnv1, _, hblk1⟩ := panic_unwind hp hi.heap hi.cover hi.spineNd
      have hsteq : (m1.set x ⟨false, some (.int 1)⟩).st = (m0.set x ⟨false, some (.int 1)⟩).st := by
        funext v
        by_cases hvx : v = x
        · subst hvx; simp
        · simp only [Mem.set_st, upd_ne _ _ hvx]
          by_cases hvs : v ∈ s.spine
          · rw [hin v hvs, hlo v hvx (hs.spine_F v hvs)]
          · rw [hout v hvs]; exact hfr v hvs hvx
      -- A3.1: the blocks the caller's store reaches outside the frame are kept
      have hbl : ∀ k bl, (m0.set x ⟨false, some (.int 1)⟩).blk k = some bl →
          Reached (m0.set x ⟨false, some (.int 1)⟩).vals (rdBlk (m0.set x ⟨false, some (.int 1)⟩).blk) k →
          ∃ bl', (m1.set x ⟨false, some (.int 1)⟩).blk k = some bl' ∧ BlkKeep bl bl' := by
        intro k bl hk0 hr
        show ∃ bl', m1.blk k = some bl' ∧ BlkKeep bl bl'
        -- A3.3: and then as the unwinding gave lock payloads back
        suffices h : ∃ bl', m.blk k = some bl' ∧ BlkKeep bl bl' by
          obtain ⟨bl', h1, h2⟩ := h
          obtain ⟨bl'', h3, h4⟩ := hblk1.1 k bl' h1
          exact ⟨bl'', h3, h2.trans h4⟩
        refine hb0 k bl hk0 (hr.of_roots fun w ⟨y, sl, hy, hro⟩ k' hrf => ?_)
        by_cases hyx : y = x
        · -- the result `x` holds an integer: no root
          subst hyx; simp at hy; subst hy
          rcases hro with h | ⟨w', d, o', l, h, rfl, hs⟩
          · cases h
          · cases h; cases hs.int_eq
        · simp only [Mem.set_st, upd_ne _ _ hyx] at hy
          have hd := hM.dom y
          simp only [Mem.set_st, upd_ne _ _ hyx, hy, Option.isSome_some] at hd
          obtain ⟨Ey, hEy⟩ := Option.isSome_iff_exists.mp hd
          exact ⟨y, sl, (hKO.2 y Ey hEy).1, hyx, hy, hro⟩
      have hM' : MInv (m1.set x ⟨false, some (.int 1)⟩) Δ :=
        hM.regrow hsteq (hh1.set_bor x _) (by simp [hnv1, hnv0]) hbl
          (hi.toMInv.blocks_back (m' := m1.set x ⟨false, some (.int 1)⟩) hblk1)
      obtain ⟨E0, h0⟩ := (hKO.2 x Ex hEx).2
      have hxown : ∀ T, ¬ OwnedAt m1 x T := by
        intro T hT
        unfold OwnedAt at hT
        rw [hout x hxs] at hT
        obtain ⟨E'', h'', hm'', _⟩ := hKO.1 x E0 h0 hxs
        obtain ⟨sl, hsl, _, hsok, _⟩ := hM.slotS x E'' h'' (hM.noDyn x E'' h'')
        obtain ⟨sl0, hsl0, _, hsok0, _⟩ := hi.slotS x E0 h0 (hi.noDyn x E0 h0)
        simp at hsl; subst hsl
        rw [hT] at hsl0; cases hsl0
        simp only at hsok hsok0
        rw [hm''] at hsok; rw [← hsok] at hsok0; cases hsok0
      -- Agora #790: the frame stays, at its end, for a reap of what the
      -- unwinding orphaned to run inside it
      have hcatch : CatchOK (m1.set x ⟨false, some (.int 1)⟩) (.catchR x m0 .skip) := by
        refine ⟨fun v _ hvx => ?_, by simp [Stmt.spine], by simp [hnv1, hnv0], fun k bl hk hr => ?_, trivial⟩
        · have := congrFun hsteq v; simpa [Mem.set_st, upd_ne _ _ hvx] using this
        · obtain ⟨bl', h1', h2'⟩ := hb0 k bl hk (hr.of_roots fun w ⟨y, sl, _, hyx, h0, hro⟩ _ _ =>
            ⟨y, sl, (fun hys => by rw [hlo y hyx (hs.spine_F y hys)] at h0; cases h0), hyx, h0, hro⟩)
          obtain ⟨bl'', h3', h4'⟩ := hblk1.1 k bl' h1'
          exact ⟨bl'', h3', h2'.trans h4'⟩
      have hKOd : KeepOut Δ Δ (Stmt.skip).spine :=
        ⟨fun v E hv _ => ⟨E, hv, rfl, rfl, fun _ => rfl⟩, fun v E' hv => ⟨by simp [Stmt.spine], E', hv⟩⟩
      refine ⟨Δ, StmtT.catchR hxF StmtT.skip hM hanchΔ hKOd (DStay.refl _ _),
        -- (AGORA-963 step 3: the panicking body keeps the clause at a held root,
        -- none of its killable names, `Step.slotsCaps`; `x` says so, an integer)
        -- the frame's end restores its start's slots (`hsteq`), whose clause the
        -- frame's typing carries
        Inv.ofLeaf hi hM' (by simp [hnv1]) (by simp [Stmt.vars, hnv1]; exact hi.nvS x (by simp [Stmt.vars]))
        (hanchΔ.anti fun v hv => by simpa [Stmt.killVars] using hv) (by simp [Stmt.spine]) (covers_set_none hc1 hxown (fun _ h => by cases h)) hcatch,
        by simp [hnv1], ⟨fun v E hv hvs => ⟨by simp [Stmt.spine], hKO.1 v E hv hvs⟩,
          fun v E' hv _ => hKO.2 v E' hv,
          -- the body gave no `letd` binding outside it a new view
          fun v E hv hd hos hn _ => StmtT.dkeep hs hi.dtorOut hi.dtorIn v E hv hd hos hn (hKO.2 v E hv).1⟩,
        fun v hv => ?_, Z, ?_, fun q E hq hmq => rfl, trivial⟩
      rotate_right
      · -- (AGORA-937 B4: the frame's end restores its start's slots, `hsteq`, which
        -- the frame's record covers)
        have hrbΔ : ∀ q E, Δ q = some E → E.mode = .rootb → Γ q = some E ∧ q ∉ s.spine ∧ q < m0.nv := by
          intro q E hq hmq
          obtain ⟨hqs, E0, h0⟩ := hKO.2 q E hq
          obtain ⟨E', h', hm', _, hrb⟩ := hKO.1 q E0 h0 hqs
          rw [hq] at h'; cases h'
          have hm0 : E0.mode = .rootb := by rw [← hm']; exact hmq
          refine ⟨by rw [hrb hm0]; exact h0, hqs, ?_⟩
          have := hM.nvSt q (by rw [← hM.dom, hq]; rfl)
          simpa using this
        refine
          { caps := fun q E hq hmq w hW => ?_
            reach := fun q E hq hmq v hv => ?_
            bound := fun q E hq hmq v hv => ?_
            frames := fun x0 m00 b0 h q E hq hmq _ hlt w hW => ?_ }
        · obtain ⟨h0, hqs, hlt⟩ := hrbΔ q E hq hmq
          exact (hz.frames x m0 s (by simp [Stmt.catchFrames]) q E h0 hmq hqs hlt w hW).of_st hsteq
        · obtain ⟨h0, hqs, _⟩ := hrbΔ q E hq hmq
          have hvx : v = x := by simpa [Stmt.under, Stmt.spine, Stmt.killVars] using hv
          rw [hvx]
          exact hz.reach q E h0 hmq _ (by simp [Stmt.under, hqs, Stmt.killVars])
        · obtain ⟨h0, _, _⟩ := hrbΔ q E hq hmq
          exact Nat.lt_of_lt_of_le (hz.bound q E h0 hmq v hv) (by simp [hnv1])
        · simp [Stmt.catchFrames] at h
          obtain ⟨rfl, rfl, rfl⟩ := h
          obtain ⟨h0, hqs, _⟩ := hrbΔ q E hq hmq
          exact hz.frames x0 m00 s (by simp [Stmt.catchFrames]) q E h0 hmq hqs hlt w hW
      have hvx : v ≠ x := fun e => hxF (e ▸ hv)
      have hvs : v ∉ s.spine := fun h => hs.spine_F v h (List.mem_append_left _ hv)
      simp only [Mem.set_st, upd_ne _ _ hvx]; exact hout v hvs

  | unpair hsrc hy hl hm hty hyF hx hz hxz hxF hzF hs hny hdy hpz hpx _ _ hof _ =>
    intro m m' s' hcd hi hst Z hzz
    rcases reap_or hst with ⟨_, _, _, _, _, hrs, hrk, rfl, rfl⟩ | hnr
    · exact pres_reapT ht0 hrs hcd hi hrk Z hzz
    exact (pres_unpair hsrc hy hl hm (hty.imp id fun ⟨f, h, _⟩ => ⟨f, h⟩) hyF hx hz hxz hxF hzF hs hny hdy hpz hpx hof hi hst hnr Z hzz).imp fun _ ⟨a, b, c, d, e, Z', f, g⟩ => ⟨a, b, c, d, e, Z', f, g,
      trivial⟩

end A2
