module

public import A2.Basic
public import A2.FreshBase

@[expose] public section

/-! A2 — facts about contexts and about validity. -/

namespace A2

theorem EntryWeaker.refl (E : Entry) : EntryWeaker E E := by
  refine ⟨rfl, rfl, fun _ => rfl, fun h => ⟨h, fun _ => List.Subset.refl _, List.Subset.refl _⟩,
    fun h => ⟨h, List.Subset.refl _⟩, (by simp_all), (fun _ => by simp_all), fun _ _ _ _ _ => Iff.rfl,
    fun _ _ _ h => ⟨h, List.Subset.refl _⟩,
      fun _ _ hhf => by heldfresh_ew⟩

theorem EntryWeaker.trans {E1 E2 E3 : Entry} (h1 : EntryWeaker E1 E2) (h2 : EntryWeaker E2 E3) :
    EntryWeaker E1 E3 := by
  obtain ⟨t1, m1, r1, l1, d1, b1, a1, k1, f1, g1⟩ := h1
  obtain ⟨t2, m2, r2, l2, d2, b2, a2, k2, f2, g2⟩ := h2
  refine ⟨t2.trans t1, m2.trans m1, fun h => ?_, fun h => ?_, fun h => ?_, b2.trans b1, fun h => ?_,
    fun h hos hn d hnm => (k2 (by rw [b1]; exact h) (by rw [m1]; exact hos) (by rw [t1, m1]; exact hn) d hnm).trans
      (k1 h hos hn d hnm),
    fun hl hn hb h => by
      have hl2 := (l2 hl).1
      have hn2 : E2.ty ≠ .int := by rw [← t2]; exact hn
      have hb2 : E2.mode = .bor := by rw [← m2]; exact hb
      obtain ⟨h2, p2⟩ := f2 hl hn hb h
      obtain ⟨h1, p1⟩ := f1 hl2 hn2 hb2 h2
      exact ⟨h1, p2.trans p1⟩,
    fun hn hb hhf => g1 (by rw [← t2]; exact hn) (by rw [← m2, ← b2, ← t2]; exact hb) (g2 hn hb hhf)⟩
  rotate_right
  · rcases a2 h with h2 | h2
    · exact a1 h2
    · exact Or.inr (b1 ▸ h2)
  · have e12 := r1 h; subst e12; exact r2 h
  · obtain ⟨a2, p2, h2'⟩ := l2 h
    obtain ⟨a1, p1, h1'⟩ := l1 a2
    refine ⟨a1, fun ho => ?_, h1'.trans h2'⟩
    have ho2 : E2.mode.ownSlot = false := by rw [m1]; exact ho
    exact (p1 ho).trans (p2 ho2)
  · obtain ⟨h2d, h12⟩ := d1 h
    obtain ⟨h3d, h23⟩ := d2 h2d
    exact ⟨h3d, h12.trans h23⟩

theorem Weaker.refl {Γ : Ctx} (h : CtxWF Γ) (hn : NameWF Γ) : Weaker Γ Γ := by
  refine ⟨fun v => ⟨Iff.rfl, fun E E' h1 h2 => ?_⟩, h, hn,
    fun v E hv _ _ d hd _ _ => Or.inl ⟨E, hv, hd⟩⟩
  rw [h1] at h2; cases h2; exact EntryWeaker.refl E

theorem Weaker.trans {Γ1 Γ2 Γ3 : Ctx} (h1 : Weaker Γ1 Γ2) (h2 : Weaker Γ2 Γ3) : Weaker Γ1 Γ3 := by
  refine ⟨fun v => ⟨(h1.1 v).1.trans (h2.1 v).1, fun E E' e1 e3 => ?_⟩, h2.2.1, h2.2.2.1,
    fun v E3 h3 hl hn d hd hnm ho => ?_⟩
  · cases e2 : Γ2 v with
    | none => exact absurd e2 (by rw [← (h1.1 v).1, e1]; simp)
    | some E2 => exact ((h1.1 v).2 E E2 e1 e2).trans ((h2.1 v).2 E2 E' e2 e3)
  · -- AGORA-1077: what the middle context held is the first's, or reaches
    -- nothing back there, and so in the last (the same borrowed parameters)
    have hfix : ∀ p Ep, Γ3 p = some Ep → Ep.mode = .rootb → Γ2 p = some Ep := fun p Ep hp hm => by
      cases e2 : Γ2 p with
      | none => exact absurd ((h2.1 p).1.mp e2) (by rw [hp]; simp)
      | some E2 =>
        have hwe := (h2.1 p).2 E2 Ep e2 hp
        rw [hwe.fixed (Or.inl (by rw [← hwe.mode]; exact hm))]
    rcases h2.2.2.2 v E3 h3 hl hn d hd hnm ho with ⟨E2, e2, hd2⟩ | hX
    · have hwe := (h2.1 v).2 E2 E3 e2 h3
      have hn2 : E2.ty ≠ .int ∨ E2.mode = .rootb := by rw [← hwe.ty, ← hwe.mode]; exact hn
      rcases h1.2.2.2 v E2 e2 (hwe.live hl).1 hn2 d hd2 hnm ho with h | hX
      · exact Or.inl h
      · exact Or.inr (hX.of_rootb hfix)
    · exact Or.inr hX

theorem Weaker.wf {Γ Γ' : Ctx} (h : Weaker Γ Γ') : CtxWF Γ' := h.2.1

theorem Weaker.names {Γ Γ' : Ctx} (h : Weaker Γ Γ') : NameWF Γ' := h.2.2.1

/-- A weaker context's borrowed parameters are the stronger's. -/
theorem Weaker.rootb_same {Γ Γ' : Ctx} (h : Weaker Γ Γ') :
    ∀ p Ep, Γ' p = some Ep → Ep.mode = .rootb → Γ p = some Ep := fun p Ep hp hm => by
  cases e : Γ p with
  | none => exact absurd ((h.1 p).1.mp e) (by rw [hp]; simp)
  | some E =>
    have hwe := (h.1 p).2 E Ep e hp
    rw [hwe.fixed (Or.inl (by rw [← hwe.mode]; exact hm))]

/-- AGORA-1077: a weaker context reaches no binding from itself where the
    stronger one reaches none (`NoSelf.of_new`). -/
theorem Weaker.noSelf {Γ Γ' : Ctx} (h : Weaker Γ Γ') (hs : NoSelf Γ) : NoSelf Γ' :=
  hs.of_new h.rootb_same (fun v E' hv hl => by
    cases e : Γ v with
    | none => exact absurd ((h.1 v).1.mp e) (by rw [hv]; simp)
    | some E =>
      have hwe := (h.1 v).2 E E' e hv
      exact ⟨E, rfl, (hwe.live hl).1, hwe.ty.symm, hwe.mode.symm⟩) h.2.2.2

/-- AGORA-1159: ... and holds no dependency rooted at itself where the
    stronger holds none. -/
theorem Weaker.noSelfDep {Γ Γ' : Ctx} (h : Weaker Γ Γ') (hs : NoSelfDep Γ) : NoSelfDep Γ' := by
  intro v E' hv hl hn d hd hnm ho
  rcases h.2.2.2 v E' hv hl hn d hd hnm (fun hk => absurd hk ho) with ⟨E, hE, hdE⟩ | hX
  · have hwe := (h.1 v).2 E E' hE hv
    exact hs v E hE (hwe.live hl).1 (by rw [← hwe.ty, ← hwe.mode]; exact hn) d hdE hnm ho
  · exact hX.1

theorem Weaker.get {Γ Γ' : Ctx} (h : Weaker Γ Γ') {v : Var} {E : Entry} (hv : Γ v = some E) :
    ∃ E', Γ' v = some E' ∧ EntryWeaker E E' := by
  cases e : Γ' v with
  | none => exact absurd ((h.1 v).1.mpr e) (by rw [hv]; simp)
  | some E' => exact ⟨E', rfl, (h.1 v).2 E E' hv e⟩

theorem Weaker.get' {Γ Γ' : Ctx} (h : Weaker Γ Γ') {v : Var} {E' : Entry} (hv : Γ' v = some E') :
    ∃ E, Γ v = some E ∧ EntryWeaker E E' := by
  cases e : Γ v with
  | none => exact absurd ((h.1 v).1.mp e) (by rw [hv]; simp)
  | some E => exact ⟨E, rfl, (h.1 v).2 E E' e hv⟩

theorem Weaker.isSome {Γ Γ' : Ctx} (h : Weaker Γ Γ') (v : Var) : (Γ v).isSome = (Γ' v).isSome := by
  have := (h.1 v).1
  cases e : Γ v <;> cases e' : Γ' v <;> simp_all

/-! ### Validity is monotone in what a value may depend on. -/

/-- A value lands through a dependency on memory, never through a name. -/
theorem Landed.notName {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) :
    dep.kind.isName = false := by
  rcases h with ⟨_, _, hk⟩ | ⟨hk, _⟩
  · rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl
  · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl

theorem Landed.bound {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) :
    dep.kind.bound = .none := by
  rcases h with ⟨_, _, hk⟩ | ⟨hk, _⟩
  · rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl
  · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl

theorem ArcLanded.notName {m : Mem} {dep : Dep} {n : Val} (h : ArcLanded m dep n) :
    dep.kind.isName = false := by
  rcases h with ⟨_, _, hk⟩ | ⟨hk, _⟩
  · rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl
  · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl

theorem ArcLanded.bound {m : Mem} {dep : Dep} {n : Val} (h : ArcLanded m dep n) :
    dep.kind.bound = .none := by
  rcases h with ⟨_, _, hk⟩ | ⟨hk, _⟩
  · rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl
  · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl

theorem ViewsOK.mono {m : Mem} {τ : Ty} {T : Val} {H H' : List Dep} (hs : H ⊆ H')
    (h : ViewsOK m τ T H) : ViewsOK m τ T H' := by
  intro s v hv
  obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := h s v hv
  · exact ⟨d, o, l, rfl, .inl ⟨dep, hs hd, ha⟩⟩
  · exact ⟨d, o, l, rfl, .inr hsv⟩

/-- A view is valid through a dependency on memory. -/
theorem ViewsOK.memDeps {m : Mem} {τ : Ty} {T : Val} {H : List Dep} (h : ViewsOK m τ T H) :
    ViewsOK m τ T (A2.memDeps H) := by
  intro s v hv
  obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := h s v hv
  · refine ⟨d, o, l, rfl, .inl ⟨dep, List.mem_filter.mpr ⟨hd, ?_⟩, ha⟩⟩
    obtain ⟨_, _, _, hla, _⟩ := ha
    simp [hla.notName]
  · exact ⟨d, o, l, rfl, .inr hsv⟩

/-- A view is valid only through a dependency that ends views, never through
    a name: what a value's views need, it needs of `readers`. -/
theorem ViewsOK.readers {m : Mem} {τ : Ty} {T : Val} {H : List Dep} (h : ViewsOK m τ T H) :
    ViewsOK m τ T (readers H) := by
  intro s v hv
  obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := h s v hv
  · refine ⟨d, o, l, rfl, .inl ⟨dep, mem_readers.mpr ⟨hd, ?_⟩, ha⟩⟩
    obtain ⟨_, _, _, hla, _⟩ := ha
    exact hla.bound
  · exact ⟨d, o, l, rfl, .inr hsv⟩

theorem NamesIn.mono {T : Val} {H H' : List Dep} (h : NamesIn T H) (hs : H ⊆ H') : NamesIn T H' :=
  fun c hc => hs (h c hc)

theorem HrefAt.mono {m : Mem} {dep : Dep} {c : Nat} {t : Ty} {H H' : List Dep} (hs : H ⊆ H')
    (h : HrefAt m dep c t H) : HrefAt m dep c t H' := by
  obtain ⟨d, es, hla, hw, hv, hn, hsh⟩ := h
  exact ⟨d, es, hla, hw, hv.mono hs, hn.mono hs, hsh⟩

/-- AGORA-1408: what a slice depends on and holds may grow, its elements'
    views still valid. -/
theorem ElemViews.mono {m : Mem} {P P' : List Dep} {d : Nat} {t : Ty} {H H' : List Dep} (hp : P ⊆ P')
    (hs : H ⊆ H') (h : ElemViews m P d t H) : ElemViews m P' d t H' := fun hv => by
  obtain ⟨dep, hd, c, es, hla, hwn, hvs⟩ := h hv
  exact ⟨dep, hp hd, c, es, hla, hwn, hvs.mono hs⟩

theorem ValOK.mono' {m : Mem} {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H) :
    ∀ {P' H' : List Dep}, P ⊆ P' → H ⊆ H' → ValOK m τ v P' H' := by
  have app : ∀ {P H P' H' : List Dep}, P ⊆ P' → H ⊆ H' → P ++ H ⊆ P' ++ H' := fun hp hs =>
    List.append_subset.mpr ⟨fun _ h => List.mem_append_left _ (hp h), fun _ h => List.mem_append_right _ (hs h)⟩
  induction h with
  | int => intro _ _ _ _; exact .int
  | href h =>
    intro P' H' hp hs; obtain ⟨dep, hd, ha⟩ := h; exact .href ⟨dep, hp hd, ha.mono hs⟩
  | view h he =>
    intro P' H' hp hs; obtain ⟨dep, hd, ha⟩ := h; exact .view ⟨dep, hp hd, ha⟩ (he.mono hp hs)
  | sview h => intro _ _ _ _; exact .sview h
  | pair _ _ ihx ihy =>
    intro P' H' hp hs
    exact .pair (ihx (app hp (projHeld_mono _ hs)) hs) (ihy (app hp (projHeld_mono _ hs)) hs)
  | inl _ ih => intro P' H' hp hs; exact .inl (ih (app hp (projHeld_mono _ hs)) hs)
  | inr _ ih => intro P' H' hp hs; exact .inr (ih (app hp (projHeld_mono _ hs)) hs)
  | pkg _ hq ih =>
    intro P' H' hp hs; exact .pkg (ih (app hp (envDeps_mono hs)) (envDeps_mono hs)) hq
  | arc h hw hv hl =>
    intro P' H' hp _; obtain ⟨dep, hd, hla⟩ := hl; exact .arc h hw hv ⟨dep, hp hd, hla⟩
  | rguard h hw hv hl =>
    intro P' H' hp _; obtain ⟨dep, hd, hla⟩ := hl; exact .rguard h hw hv ⟨dep, hp hd, hla⟩
  | lk h hl => intro P' H' hp _; obtain ⟨dep, hd, hla⟩ := hl; exact .lk h ⟨dep, hp hd, hla⟩
  | cell h hl => intro P' H' hp _; obtain ⟨dep, hd, hla⟩ := hl; exact .cell h ⟨dep, hp hd, hla⟩
  | dtor _ ih => intro P' H' hp hs; exact .dtor (ih hp hs)
  | mus _ ih => mu_ih; intro P' H' hp hs; exact .mus (ih hp hs)
  | mup _ ih => mu_ih; intro P' H' hp hs; exact .mup (ih hp hs)

theorem ValOK.mono {m : Mem} {τ : Ty} {v : Val} {P P' H H' : List Dep} (hp : P ⊆ P')
    (hs : H ⊆ H') (h : ValOK m τ v P H) : ValOK m τ v P' H' := h.mono' hp hs

/-! ### AGORA-374: forgetting an index keeps what a dependency lands

A dependency inside element `i` (`BelowAt i`) lies strictly inside its
root's node (`Below`): so its coarse image (`Kind.coarse`, `.inner`) lands
whatever it does. This is what a call's boundary relies on: it speaks of
its arguments in the four memory ways. -/

theorem Lands.coarse {k : Kind} {n n0 : Val} (h : Lands k n n0) : Lands k.coarse n n0 := by
  rcases h with ⟨rfl, h⟩ | ⟨rfl, h⟩ | ⟨rfl, h⟩ | ⟨i, rfl, h⟩ | ⟨rfl, h⟩ | ⟨p, v, rfl, hp, h, hs⟩
  · exact Or.inl ⟨rfl, h⟩
  · exact Or.inr (Or.inl ⟨rfl, h⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨rfl, h⟩))
  · exact Or.inr (Or.inr (Or.inl ⟨rfl, h.below⟩))
  · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, h⟩))))
  · exact Or.inr (Or.inr (Or.inl ⟨rfl, fieldAt_below hp h hs⟩))

theorem Kind.coarse_ne_fld (k : Kind) (p : List Bool) : k.coarse ≠ .fld p := by cases k <;> simp [Kind.coarse]

theorem RootAt.coarse {m : Mem} {dep : Dep} {n0 : Val} (h : RootAt m dep n0) : RootAt m dep.coarse n0 :=
  .of_ne h.node (Kind.coarse_ne_fld dep.kind)

theorem Landed.coarse {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) : Landed m dep.coarse n := by
  rcases h with ⟨n0, hr, hl⟩ | ⟨hk, hr, hp⟩
  · exact Or.inl ⟨n0, hr.coarse, hl.coarse⟩
  · exact Or.inr ⟨by rcases Kind.viaPay_cases hk with hk | hk <;> simp [hk, Kind.coarse, Kind.viaPay], hr, hp⟩

theorem ArcLanded.coarse {m : Mem} {dep : Dep} {n : Val} (h : ArcLanded m dep n) : ArcLanded m dep.coarse n := by
  rcases h with ⟨n0, hr, hl⟩ | ⟨hk, hr⟩
  · exact Or.inl ⟨n0, hr.coarse, hl.coarse⟩
  · exact Or.inr ⟨by rcases Kind.viaPay_cases hk with hk | hk <;> simp [hk, Kind.coarse, Kind.viaPay], hr⟩

theorem CellLanded.coarse {m : Mem} {dep : Dep} {k : Nat} (h : CellLanded m dep k) : CellLanded m dep.coarse k := by
  obtain ⟨n0, hr, hl⟩ := h; exact ⟨n0, hr.coarse, hl.coarse⟩

theorem Kind.coarse_ne_self {k : Kind} (h : k ≠ .self) : k.coarse ≠ .self := by
  cases k <;> simp_all [Kind.coarse]

theorem ViewAt.coarse {m : Mem} {dep : Dep} {d o l : Nat} {t : Ty} (h : ViewAt m dep d o l t) :
    ViewAt m dep.coarse d o l t := by
  obtain ⟨c, es, hk, hl, ho, hw⟩ := h
  exact ⟨c, es, Kind.coarse_ne_self hk, hl.coarse, ho, hw⟩

theorem ViewsOK.coarse {m : Mem} {τ : Ty} {T : Val} {H : List Dep} (h : ViewsOK m τ T H) :
    ViewsOK m τ T (H.map Dep.coarse) := by
  intro s v hv
  obtain ⟨d, o, l, rfl, hd | hs⟩ := h s v hv
  · obtain ⟨dep, hdep, ha⟩ := hd
    exact ⟨d, o, l, rfl, Or.inl ⟨dep.coarse, List.mem_map_of_mem hdep, ha.coarse⟩⟩
  · exact ⟨d, o, l, rfl, Or.inr hs⟩

theorem NamesIn.coarse {T : Val} {H : List Dep} (h : NamesIn T H) : NamesIn T (H.map Dep.coarse) :=
  fun c hc => List.mem_map.mpr ⟨_, h c hc, rfl⟩

theorem HrefAt.coarse {m : Mem} {dep : Dep} {c : Nat} {t : Ty} {H : List Dep} (h : HrefAt m dep c t H) :
    HrefAt m dep.coarse c t (H.map Dep.coarse) := by
  obtain ⟨d, es, hl, hw, hv, hn, hs⟩ := h
  exact ⟨d, es, hl.coarse, hw, hv.coarse, hn.coarse, hs⟩

theorem envDeps_map_coarse (cs : List (Var × PMode × Ty)) (H : List Dep) :
    envDeps cs (H.map Dep.coarse) = (envDeps cs H).map Dep.coarse := by
  unfold envDeps
  rw [List.filter_map]
  congr 1
  apply List.filter_congr
  intro d _
  simp only [ownWriter, Dep.coarse_kind, Dep.coarse_root, Kind.coarse_bound, Function.comp_apply]

theorem ValOK.coarse {m : Mem} {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H) :
    ValOK m τ v (P.map Dep.coarse) (H.map Dep.coarse) := by
  induction h with
  | int => exact .int
  | href h => obtain ⟨dep, hd, ha⟩ := h; exact .href ⟨dep.coarse, List.mem_map_of_mem hd, ha.coarse⟩
  | view h he =>
    obtain ⟨dep, hd, ha⟩ := h
    refine .view ⟨dep.coarse, List.mem_map_of_mem hd, ha.coarse⟩ (fun hv => ?_)
    obtain ⟨dep', hd', c, es, hla, hwn, hvs⟩ := he hv
    exact ⟨dep'.coarse, List.mem_map_of_mem hd', c, es, hla.coarse, hwn, hvs.coarse⟩
  | sview h => exact .sview h
  | pair _ _ ihx ihy => rw [List.map_append, ← projHeld_map] at ihx ihy; exact .pair ihx ihy
  | inl _ ih => rw [List.map_append, ← projHeld_map] at ih; exact .inl ih
  | inr _ ih => rw [List.map_append, ← projHeld_map] at ih; exact .inr ih
  | pkg _ hq ih =>
    rw [List.map_append, ← envDeps_map_coarse] at ih
    exact .pkg ih hq
  | arc h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl; exact .arc h hw hv ⟨dep.coarse, List.mem_map_of_mem hd, hla.coarse⟩
  | rguard h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl; exact .rguard h hw hv ⟨dep.coarse, List.mem_map_of_mem hd, hla.coarse⟩
  | lk h hl => obtain ⟨dep, hd, hla⟩ := hl; exact .lk h ⟨dep.coarse, List.mem_map_of_mem hd, hla.coarse⟩
  | cell h hl => obtain ⟨dep, hd, hla⟩ := hl; exact .cell h ⟨dep.coarse, List.mem_map_of_mem hd, hla.coarse⟩
  | dtor _ ih => exact .dtor ih
  | mus _ ih => mu_ih; exact .mus ih
  | mup _ ih => mu_ih; exact .mup ih

/-- What a value's handles need of what it depends on is views, never names:
    keeping only what changes nothing by name keeps it valid. -/
theorem ValOK.onlyReaders {m : Mem} {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H) :
    ∀ {P' : List Dep}, (∀ d ∈ P, d.kind.bound = .none → d ∈ P') → ValOK m τ v P' H := by
  have app : ∀ {P P' X : List Dep}, (∀ d ∈ P, d.kind.bound = .none → d ∈ P') →
      ∀ d ∈ P ++ X, d.kind.bound = .none → d ∈ P' ++ X := fun hp d hd hb => by
    rcases List.mem_append.mp hd with hd | hd
    · exact List.mem_append_left _ (hp d hd hb)
    · exact List.mem_append_right _ hd
  induction h with
  | int => intro _ _; exact .int
  | href h =>
    intro P' hp
    obtain ⟨dep, hd, d, es, hla, hrest⟩ := h
    exact .href ⟨dep, hp dep hd hla.bound, d, es, hla, hrest⟩
  | view h he =>
    intro P' hp
    obtain ⟨dep, hd, ha⟩ := h
    obtain ⟨c, es, hks, hla, hrest⟩ := ha
    refine .view ⟨dep, hp dep hd hla.bound, c, es, hks, hla, hrest⟩ (fun hv => ?_)
    obtain ⟨dep', hd', c', es', hla', hwn, hvs⟩ := he hv
    exact ⟨dep', hp dep' hd' hla'.bound, c', es', hla', hwn, hvs⟩
  | sview h => intro _ _; exact .sview h
  | pair _ _ ihx ihy => intro P' hp; exact .pair (ihx (app hp)) (ihy (app hp))
  | inl _ ih => intro P' hp; exact .inl (ih (app hp))
  | inr _ ih => intro P' hp; exact .inr (ih (app hp))
  | pkg _ hq ih => intro P' hp; exact .pkg (ih (app hp)) hq
  | arc h hw hv hl =>
    intro P' hp; obtain ⟨dep, hd, hla⟩ := hl; exact .arc h hw hv ⟨dep, hp dep hd hla.bound, hla⟩
  | rguard h hw hv hl =>
    intro P' hp; obtain ⟨dep, hd, hla⟩ := hl; exact .rguard h hw hv ⟨dep, hp dep hd hla.bound, hla⟩
  | lk h hl => intro P' hp; obtain ⟨dep, hd, hla⟩ := hl; exact .lk h ⟨dep, hp dep hd hla.bound, hla⟩
  | cell h hl => intro P' hp; obtain ⟨dep, hd, hla⟩ := hl; exact .cell h ⟨dep, hp dep hd hla.bound, hla⟩
  | dtor _ ih => intro P' hp; exact .dtor (ih hp)
  | mus _ ih => mu_ih; intro P' hp; exact .mus (ih hp)
  | mup _ ih => mu_ih; intro P' hp; exact .mup (ih hp)

theorem SlotOK.weaker' {m : Mem} {E E' : Entry} {sl : Slot} (ht : E'.ty = E.ty) (hm : E'.mode = E.mode)
    (hl : E'.live = true → E.live = true ∧ (E.mode.ownSlot = false → E.path ⊆ E'.path) ∧ E.held ⊆ E'.held)
    (h : SlotOK m E sl) : SlotOK m E' sl := by
  obtain ⟨ho, hown, hbor⟩ := h
  refine ⟨fun hd => by rw [hm] at hd ⊢; exact ho hd, fun hos => ?_, fun hos => ?_⟩
  · obtain ⟨hvec, hwf, hlive⟩ := hown hos
    refine ⟨by rw [ht]; exact hvec, fun T hT => by rw [ht]; exact hwf T hT, fun hl' => ?_⟩
    obtain ⟨a, _, hh⟩ := hl hl'
    obtain ⟨T, hT, hv⟩ := hlive a
    exact ⟨T, hT, by rw [ht]; exact hv.mono hh⟩
  · intro hl'
    obtain ⟨a, hp, hh⟩ := hl hl'
    obtain ⟨v, hv, hok⟩ := hbor hos a
    exact ⟨v, hv, by rw [ht]; exact hok.mono (hp (SlotOK.ownSlot_false ho hos)) hh⟩


theorem SlotOK.weaker {m : Mem} {E E' : Entry} {sl : Slot} (hw : EntryWeaker E E')
    (h : SlotOK m E sl) : SlotOK m E' sl := h.weaker' hw.1 hw.mode hw.live

theorem ArmOK.of_none {m : Mem} {E : Entry} {sl : Slot} (h : sl.val = none) : ArmOK m E sl :=
  fun _ _ T hT => by rw [h] at hT; cases hT

theorem ArmOK.of_dbind {m : Mem} {E : Entry} {sl : Slot} (h : E.dbind = false) : ArmOK m E sl :=
  fun hd => by rw [h] at hd; cases hd

/-- An entry that is the same binding, of the same type and mode, armed when
    the other is and viewing at least what it views in memory, keeps it. -/
theorem ArmOK.entry {m : Mem} {E E' : Entry} {sl : Slot} (hdb : E'.dbind = E.dbind) (ht : E'.ty = E.ty)
    (hm : E'.mode = E.mode) (hdt : E.dtor = true → E'.dtor = true) (hh : A2.memDeps E.held ⊆ E'.held)
    (h : ArmOK m E sl) : ArmOK m E' sl := by
  intro hd hos T hT
  obtain ⟨h1, h2⟩ := h (by rw [← hdb]; exact hd) (by rw [← hm]; exact hos) T hT
  exact ⟨hdt h1, by rw [ht]; exact h2.memDeps.mono hh⟩

theorem ArmOK.weaker {m : Mem} {E E' : Entry} {sl : Slot} (hw : EntryWeaker E E') (h : ArmOK m E sl) :
    ArmOK m E' sl := by
  intro hd hos T hT
  obtain ⟨hdt, hv⟩ := h (by rw [← hw.dbind]; exact hd) (by rw [← hw.mode]; exact hos) T hT
  obtain ⟨hdt', hsub⟩ := hw.dtor hdt
  exact ⟨hdt', by rw [hw.ty]; exact hv.mono hsub⟩

/-- A clean root stays one in a weaker context's place: modes are kept and
    a borrowed parameter's entry is fixed. -/
theorem CleanLe.weaker {Γ Γ' : Ctx} (hw : Weaker Γ Γ') : CleanLe Γ' Γ :=
  CleanLe.of_entries fun _ _ hv => by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    exact ⟨E, hE, hwe.mode, fun hm => by rw [hwe.fixed (Or.inl hm)]; exact ⟨rfl, rfl⟩⟩

theorem MInv.weaker {m : Mem} {Γ Γ' : Ctx} (hi : MInv m Γ) (hw : Weaker Γ Γ') : MInv m Γ' where
  dom v := by rw [← hw.isSome v]; exact hi.dom v
  slot v E' hv := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    obtain ⟨sl, hsl, hok, hslot⟩ := hi.slot v E hE
    exact ⟨sl, hsl, by rw [hwe.1]; exact hok, hslot.weaker hwe⟩
  heap := hi.heap
  nvSt := hi.nvSt
  noInout v E' b hv := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    rw [hwe.mode]; exact hi.noInout v E b hE
  noRegion v E' hv := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    rw [hwe.mode]; exact hi.noRegion v E hE
  noDyn v E' hv := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    rw [hwe.mode]; exact hi.noDyn v E hE
  wf := hw.wf
  noSelf := hw.noSelf hi.noSelf
  fresh := hi.fresh.weaker hw
  rootbLive p E' hp hm := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hp
    have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
    rw [hwe.fixed (Or.inl hm')]; exact hi.rootbLive p E hE hm'
  rootbLt p E' hp hm := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hp
    have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
    rw [hwe.fixed (Or.inl hm')]; exact hi.rootbLt p E hE hm'
  names := hw.names
  held v E' sl T hv hl hsl hT := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    obtain ⟨hl0, _, hh⟩ := hwe.live hl
    exact (hi.held v E sl T hE hl0 hsl hT).mono hh
  pkgs := hi.pkgs
  noPkg v E' sl T hv hsl hT hfn := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    exact hi.noPkg v E sl T hE hsl hT (by rw [← hwe.1]; exact hfn)
  armed v E' sl hv hsl := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    exact (hi.armed v E sl hE hsl).weaker hwe
  shares v E' sl T hv hsl hown hT := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    rw [hwe.ty]; exact hi.shares v E sl T hE hsl hown hT
  blocks := hi.blocks
  selfOwn v E' T hv hT ho := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    refine hi.selfOwn v E T hE hT ?_
    rcases ho with ⟨hl, hof⟩ | hdb
    · obtain ⟨hl0, _, hh⟩ := hwe.live hl
      exact Or.inl ⟨hl0, fun d hd => hof d (hh hd)⟩
    · exact Or.inr (by rw [← hwe.dbind]; exact hdb)
  pkgFree x E' o v hx hl hs i hn := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hx
    have hn' := hn.mono (CleanLe.weaker hw)
    rcases hl with hl | ⟨hdb, hos⟩
    · obtain ⟨hl0, hp, hh⟩ := hwe.live hl
      refine hi.pkgFree x E o v hE (Or.inl hl0) hs i ?_
      refine hn'.weaken hwe.mode (fun hos => ?_) (fun d hd => hh (List.mem_filter.mp hd).1)
      by_cases hrb : E.mode = .rootb
      · rw [hwe.fixed (Or.inl hrb)]; exact fun _ h => h
      · exact hp hos
    · -- an owner made by `letd`, live or not: it views what it viewed
      have hdb0 : E.dbind = true := by rw [← hwe.dbind]; exact hdb
      have hos0 : E.mode.ownSlot = true := by rw [← hwe.mode]; exact hos
      have hnint : E.ty ≠ .int := fun ht => by have := hi.wf.view x E hE hdb0; rw [ht] at this; cases this
      refine hi.pkgFree x E o v hE (Or.inr ⟨hdb0, hos0⟩) hs i ?_
      refine hn'.weaken hwe.mode (fun h => by rw [hos0] at h; cases h) (fun d hd => ?_)
      exact (hwe.dheld hdb0 hos0 (Or.inl hnint) d (by simpa using (List.mem_filter.mp hd).2)).mpr
        (List.mem_filter.mp hd).1

theorem Inv.weaker {m : Mem} {Γ Γ' : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s)
    (hw : Weaker Γ Γ') : Inv m Γ' F s where
  toMInv := hi.toMInv.weaker hw
  nvS := hi.nvS
  nvF := hi.nvF
  anch p E' hp hm := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hp
    have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
    rw [hwe.fixed (Or.inl hm')]
    exact fun hps => (hi.anch p E hE hm' hps).of_ty fun r Er hr => by
      obtain ⟨Er', h', hw'⟩ := hw.get hr; exact ⟨Er', h', hw'.ty⟩
  spineNd := hi.spineNd
  spineDom v hv := by
    obtain ⟨E, hE⟩ := hi.spineDom v hv
    obtain ⟨E', hE', _⟩ := hw.get hE
    exact ⟨E', hE'⟩
  catchOK := hi.catchOK
  cover := hi.cover
  pinOut p E' hp hm hps := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hp
    have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
    rw [hwe.fixed (Or.inl hm')]; exact hi.pinOut p E hE hm' hps
  pinIn := hi.pinIn.of_rootb fun p E' hp hm => by
    obtain ⟨E, hE, hwe⟩ := hw.get' hp
    have hm' : E.mode = .rootb := by rw [← hwe.mode]; exact hm
    rw [hwe.fixed (Or.inl hm')]; exact hE
  dtorOut v E' hv hd hos hn hvs d hdd hnm := by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    have hd0 : E.dbind = true := by rw [← hwe.dbind]; exact hd
    have hos0 : E.mode.ownSlot = true := by rw [← hwe.mode]; exact hos
    have hn0 : E.ty ≠ .int ∨ E.mode = .rootb := by rw [← hwe.ty, ← hwe.mode]; exact hn
    refine hi.dtorOut v E hE hd0 hos0 hn0 hvs d ?_ hnm
    simp only [Entry.vdeps, hos, hos0, ↓reduceIte, List.nil_append] at hdd ⊢
    exact (hwe.dheld hd0 hos0 hn0 d hnm).mp hdd
  dtorIn := hi.dtorIn.of_dbind fun v E' hv hd hos hn => by
    obtain ⟨E, hE, hwe⟩ := hw.get' hv
    have hd0 : E.dbind = true := by rw [← hwe.dbind]; exact hd
    have hos0 : E.mode.ownSlot = true := by rw [← hwe.mode]; exact hos
    have hn0 : E.ty ≠ .int ∨ E.mode = .rootb := by rw [← hwe.ty, ← hwe.mode]; exact hn
    refine ⟨E, hE, hd0, hos0, hn0, fun d hdd hnm => ?_⟩
    simp only [Entry.vdeps, hos, hos0, ↓reduceIte, List.nil_append] at hdd ⊢
    exact (hwe.dheld hd0 hos0 hn0 d hnm).mp hdd
theorem Inv.weaker_iff_wf {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s) :
    Weaker Γ Γ := Weaker.refl hi.wf hi.names

end A2
