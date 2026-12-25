module

public import A2.SrcKeep

@[expose] public section

/-!
  A2 — two arms of a condition have a join (AGORA-1670).

  `StmtT.ite` asks that both arms end in one context. Where they end in two,
  `StmtT.sub` lets each weaken to a third, and the certificate's checker looks
  for one and checks it (`C/A2Weaker.lean`, `joinE`), program by program. Here
  it is proved that there always is one, and what it says: `joinCtx`.

  - `joinCtx_weaker`: each arm's context weakens to it;
  - `ite_join`: so a condition whose arms are typed is typed, and a binding
    that is live after both arms is live after it, unless it holds a closure
    by name whose binding one arm ended; it depends on what it does after
    either arm, and on nothing else.
-/

namespace A2.Join

/-- A binding both arms leave live and holding nothing: one a closure may
    name still. -/
def namable (Δa Δb : Ctx) (r : Var) : Bool :=
  match Δa r, Δb r with
  | some Ea, some Eb => Ea.live && Eb.live && Ea.held.isEmpty && Eb.held.isEmpty
  | _, _ => false

/-- What two arms leave of one binding, joined. -/
def joinE (Δa Δb : Ctx) (Ea Eb : Entry) : Entry :=
  { Ea with
    live := Ea.live && Eb.live && (Ea.vdeps ++ Eb.vdeps).all (fun d => !d.kind.isName || namable Δa Δb d.root)
    path := Ea.path ++ Eb.path
    held := Ea.held ++ Eb.held
    dtor := Ea.dtor || Eb.dtor
    fresh := false
    heldFresh := false }

/-- The join of two arms' contexts. -/
def joinCtx (Δa Δb : Ctx) : Ctx := fun v =>
  match Δa v, Δb v with
  | some Ea, some Eb => if Ea = Eb then some Ea else some (joinE Δa Δb Ea Eb)
  | _, _ => none

/-- What two arms of one context have in common: the same bindings, of the
    same modes and types, made by `letd` or not, each fixed one the same and
    each `letd` made with the same views. -/
structure Arms (Δa Δb : Ctx) : Prop where
  dom : ∀ v, Δa v = none ↔ Δb v = none
  same : ∀ v Ea Eb, Δa v = some Ea → Δb v = some Eb →
    Eb.mode = Ea.mode ∧ Eb.ty = Ea.ty ∧ Eb.dbind = Ea.dbind ∧ (Ea.fixed → Eb = Ea) ∧
      (Ea.dbind = true → Ea.mode.ownSlot = true → (Ea.ty ≠ .int ∨ Ea.mode = .rootb) →
        ∀ d, d.kind.isName = false → (d ∈ Eb.held ↔ d ∈ Ea.held))

theorem Arms.symm {Δa Δb : Ctx} (h : Arms Δa Δb) : Arms Δb Δa :=
  ⟨fun v => (h.dom v).symm, fun v Eb Ea hb ha => by
    obtain ⟨h1, h2, h3, h4, h5⟩ := h.same v Ea Eb ha hb
    refine ⟨h1.symm, h2.symm, h3.symm, fun hf => ?_, fun hd ho hn d hk => ?_⟩
    · exact (h4 (by simpa only [Entry.fixed_def, h1, h2] using hf)).symm
    · exact (h5 (h3 ▸ hd) (h1 ▸ ho) (by rw [← h1, ← h2]; exact hn) d hk).symm⟩

/-- What the join says of a binding, alike of either arm. -/
structure JoinOf (Δa Δb : Ctx) (E Ea Eb : Entry) : Prop where
  ty : E.ty = Ea.ty
  mode : E.mode = Ea.mode
  dbind : E.dbind = Ea.dbind
  live : E.live = true → Ea.live = true ∧ Eb.live = true
  names : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.vdeps, d.kind.isName = true → namable Δa Δb d.root = true
  path : ∀ d, d ∈ E.path ↔ d ∈ Ea.path ∨ d ∈ Eb.path
  held : ∀ d, d ∈ E.held ↔ d ∈ Ea.held ∨ d ∈ Eb.held
  dtor : E.dtor = true ↔ Ea.dtor = true ∨ Eb.dtor = true
  /-- it is either arm's where they agree, and not fresh where they do not -/
  same : Ea = Eb ∧ E = Ea ∨ Ea ≠ Eb ∧ E.fresh = false ∧ E.heldFresh = false

theorem namable_comm (Δa Δb : Ctx) (r : Var) : namable Δa Δb r = namable Δb Δa r := by
  unfold namable
  cases Δa r <;> cases Δb r <;> simp only []
  rename_i Ea Eb
  cases Ea.live <;> cases Eb.live <;> cases Ea.held.isEmpty <;> cases Eb.held.isEmpty <;> rfl

theorem JoinOf.symm {Δa Δb : Ctx} {E Ea Eb : Entry} (h : JoinOf Δa Δb E Ea Eb) (hm : Eb.mode = Ea.mode)
    (ht : Eb.ty = Ea.ty) (hd : Eb.dbind = Ea.dbind) : JoinOf Δb Δa E Eb Ea where
  ty := h.ty.trans ht.symm
  mode := h.mode.trans hm.symm
  dbind := h.dbind.trans hd.symm
  live hl := (h.live hl).symm
  names hl hn d hdd hk := by rw [namable_comm]; exact h.names hl hn d hdd hk
  path d := (h.path d).trans Or.comm
  held d := (h.held d).trans Or.comm
  dtor := h.dtor.trans Or.comm
  same := by
    rcases h.same with ⟨h1, h2⟩ | ⟨h1, h2⟩
    · exact Or.inl ⟨h1.symm, h2.trans h1⟩
    · exact Or.inr ⟨fun e => h1 e.symm, h2⟩

variable {Δa Δb : Ctx}

/-- A live binding that is the same after both arms names what is there after
    both. -/
theorem names_same {v : Var} {E : Entry} (ha : Δa v = some E) (hb : Δb v = some E) (na : NameWF Δa) (nb : NameWF Δb)
    (hl : E.live = true) (hn : E.ty ≠ .int ∨ E.mode = .rootb) :
    ∀ d ∈ E.vdeps, d.kind.isName = true → namable Δa Δb d.root = true := by
  intro d hd hk
  obtain ⟨b, t, hbt⟩ : ∃ b t, d.kind = .name b t := by cases h : d.kind <;> simp_all [Kind.isName]
  obtain ⟨Ea, h1, h2, h3, _⟩ := na v E ha hl hn d hd b t hbt
  obtain ⟨Eb, k1, k2, k3, _⟩ := nb v E hb hl hn d hd b t hbt
  simp [namable, h1, k1, h2, k2, h3, k3]

/-- A binding of the join is the join of the two arms'. -/
theorem joinCtx_of {v : Var} {E : Entry} (h : joinCtx Δa Δb v = some E) :
    ∃ Ea Eb, Δa v = some Ea ∧ Δb v = some Eb ∧ (Ea = Eb ∧ E = Ea ∨ Ea ≠ Eb ∧ E = joinE Δa Δb Ea Eb) := by
  unfold joinCtx at h
  cases ha : Δa v with
  | none => rw [ha] at h; cases h
  | some Ea =>
    cases hb : Δb v with
    | none => rw [ha, hb] at h; cases h
    | some Eb =>
      rw [ha, hb] at h
      simp only at h
      refine ⟨Ea, Eb, rfl, rfl, ?_⟩
      split at h <;> rename_i he
      · exact Or.inl ⟨he, (Option.some.inj h).symm⟩
      · exact Or.inr ⟨he, (Option.some.inj h).symm⟩

theorem joinCtx_some {v : Var} {Ea Eb : Entry} (ha : Δa v = some Ea) (hb : Δb v = some Eb) :
    ∃ E, joinCtx Δa Δb v = some E := by
  unfold joinCtx; rw [ha, hb]; simp only; split <;> exact ⟨_, rfl⟩

theorem joinE_vdeps {Ea Eb : Entry} (hm : Eb.mode = Ea.mode) {d : Dep} (hd : d ∈ (joinE Δa Δb Ea Eb).vdeps) :
    d ∈ Ea.vdeps ++ Eb.vdeps := by
  by_cases ho : Ea.mode.ownSlot = true
  · simp only [Entry.vdeps, joinE, hm, ho, ite_true, List.nil_append] at hd ⊢; exact hd
  · simp only [Entry.vdeps, joinE, hm, ho, Bool.false_eq_true, ite_false, List.mem_append] at hd ⊢
    rcases hd with (h | h) | h | h <;> simp [h]

theorem joinE_of {Ea Eb : Entry} (hne : Ea ≠ Eb) (hm : Eb.mode = Ea.mode) :
    JoinOf Δa Δb (joinE Δa Δb Ea Eb) Ea Eb where
  ty := rfl
  mode := rfl
  dbind := rfl
  live hl := by
    simp only [joinE, Bool.and_eq_true] at hl
    exact hl.1
  names hl _ d hd hk := by
    simp only [joinE, Bool.and_eq_true, List.all_eq_true] at hl
    have := hl.2 d (joinE_vdeps hm hd)
    simpa [hk] using this
  path d := by simp [joinE]
  held d := by simp [joinE]
  dtor := by simp [joinE]
  same := Or.inr ⟨hne, rfl, rfl⟩

/-! ### Each arm weakens to the join -/

theorem JoinOf.vdeps {E Ea Eb : Entry} (h : JoinOf Δa Δb E Ea Eb) (hm : Eb.mode = Ea.mode) {d : Dep}
    (hd : d ∈ E.vdeps) : d ∈ Ea.vdeps ∨ d ∈ Eb.vdeps := by
  by_cases ho : Ea.mode.ownSlot = true
  · simp only [Entry.vdeps, h.mode, hm, ho, ite_true, List.nil_append, h.held] at hd ⊢; exact hd
  · simp only [Entry.vdeps, h.mode, hm, ho, Bool.false_eq_true, ite_false, List.mem_append, h.held, h.path] at hd ⊢
    rcases hd with (h | h) | h | h <;> simp [h]

/-- `J` joins the two arms' contexts. -/
structure IsJoin (Δa Δb J : Ctx) : Prop where
  dom : ∀ v, J v = none ↔ Δa v = none
  of : ∀ v E, J v = some E → ∃ Ea Eb, Δa v = some Ea ∧ Δb v = some Eb ∧ JoinOf Δa Δb E Ea Eb
  /-- what a closure may name after both arms is live -/
  namable : ∀ r Ea, Δa r = some Ea → Ea.mode.ownSlot = true → namable Δa Δb r = true →
    ∃ E, J r = some E ∧ E.live = true

theorem IsJoin.symm {J : Ctx} (hA : Arms Δa Δb) (h : IsJoin Δa Δb J) : IsJoin Δb Δa J where
  dom v := (h.dom v).trans (hA.dom v)
  of v E hE := by
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := h.of v E hE
    obtain ⟨h1, h2, h3, _⟩ := hA.same v Ea Eb ha hb
    exact ⟨Eb, Ea, hb, ha, hj.symm h1 h2 h3⟩
  namable r Eb hb ho hn := by
    cases ha : Δa r with
    | none => rw [(hA.dom r).mp ha] at hb; cases hb
    | some Ea =>
      exact h.namable r Ea ha (by rw [← (hA.same r Ea Eb ha hb).1]; exact ho) (by rw [namable_comm]; exact hn)

/-- An arm's context weakens to the join of both. -/
theorem IsJoin.weaker {J : Ctx} (hJ : IsJoin Δa Δb J) (hA : Arms Δa Δb) (wa : CtxWF Δa) (wb : CtxWF Δb)
    (na : NameWF Δa) (nb : NameWF Δb) (sb : NoSelf Δb) : Weaker Δa J := by
  have hdom := hJ.dom
  -- a root an arm has is one the join has
  have hroot : ∀ {r Er}, Δa r = some Er ∨ Δb r = some Er → Er.mode.isRoot = true →
      ∃ E, J r = some E ∧ E.mode.isRoot = true := by
    intro r Er hr hi
    have hn : J r ≠ none := by
      intro h
      have h1 := (hdom r).mp h
      rcases hr with hr | hr
      · rw [h1] at hr; cases hr
      · rw [(hA.dom r).mp h1] at hr; cases hr
    obtain ⟨E, hE⟩ := Option.ne_none_iff_exists'.mp hn
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of r E hE
    refine ⟨E, hE, ?_⟩
    rcases hr with hr | hr
    · rw [ha] at hr; cases hr; rw [hj.mode]; exact hi
    · rw [hb] at hr; cases hr; rw [hj.mode, ← (hA.same r Ea _ ha hb).1]; exact hi
  have hrb : ∀ p Ep, J p = some Ep → Ep.mode = .rootb → Δb p = some Ep := by
    intro p Ep hp hm
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of p Ep hp
    have he := (hA.same p Ea Eb ha hb).2.2.2.1 (Or.inl (hj.mode ▸ hm))
    rcases hj.same with ⟨_, rfl⟩ | ⟨hne, _⟩
    · rw [hb, he]
    · exact absurd he.symm hne
  refine ⟨fun v => ⟨(hdom v).symm, fun E0 E h0 hE => ?_⟩, ⟨?_, ?_, ?_, ?_⟩, ?_, ?_⟩
  · -- the entry
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of v E hE
    rw [h0] at ha; cases ha
    obtain ⟨m1, t1, d1, f1, dh⟩ := hA.same v E0 Eb h0 hb
    rcases hj.same with ⟨_, rfl⟩ | ⟨hne, hfr, hhf⟩
    · exact EntryWeaker.refl _
    · exact {
        ty := hj.ty, mode := hj.mode, dbind := hj.dbind
        fixed := fun hf => absurd (f1 hf).symm hne
        live := fun h => ⟨(hj.live h).1, fun _ d hd => (hj.path d).mpr (Or.inl hd), fun d hd => (hj.held d).mpr (Or.inl hd)⟩
        dtor := fun h => ⟨hj.dtor.mpr (Or.inl h), fun d hd => (hj.held d).mpr (Or.inl hd)⟩
        raise := fun h => (hj.dtor.mp h).imp id (fun h => d1 ▸ wb.arm v Eb hb h)
        dheld := fun h1 h2 h3 d hk => by rw [hj.held, dh h1 h2 h3 d hk, or_self]
        fresh := fun _ _ _ h => by rw [hfr] at h; cases h
        heldFresh := fun _ _ h => by rw [hhf] at h; cases h }
  · -- well formed: what is live depends on roots
    intro v E hE hl hn r hr
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of v E hE
    obtain ⟨m1, t1, _⟩ := hA.same v Ea Eb ha hb
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    rw [hj.ty, hj.mode] at hn
    rcases hj.vdeps m1 hd with h | h
    · obtain ⟨Er, h1, h2⟩ := wa.live v Ea ha (hj.live hl).1 hn _ (List.mem_map_of_mem h)
      exact hroot (Or.inl h1) h2
    · obtain ⟨Er, h1, h2⟩ := wb.live v Eb hb (hj.live hl).2 (by rw [t1, m1]; exact hn) _ (List.mem_map_of_mem h)
      exact hroot (Or.inr h1) h2
  · intro v E hE hdb ho hn d hd hk
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of v E hE
    obtain ⟨m1, t1, d1, _⟩ := hA.same v Ea Eb ha hb
    rw [hj.ty, hj.mode] at hn
    rw [hj.mode] at ho
    rcases hj.vdeps m1 hd with h | h
    · obtain ⟨Er, h1, h2⟩ := wa.dtor v Ea ha (hj.dbind ▸ hdb) ho hn d h hk
      exact hroot (Or.inl h1) h2
    · obtain ⟨Er, h1, h2⟩ := wb.dtor v Eb hb (by rw [d1, ← hj.dbind]; exact hdb) (by rw [m1]; exact ho)
        (by rw [t1, m1]; exact hn) d h hk
      exact hroot (Or.inr h1) h2
  · intro v E hE h
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of v E hE
    rw [hj.dbind]
    rcases hj.dtor.mp h with h | h
    · exact wa.arm v Ea ha h
    · rw [← (hA.same v Ea Eb ha hb).2.2.1]; exact wb.arm v Eb hb h
  · intro v E hE h
    obtain ⟨Ea, Eb, ha, _, hj⟩ := hJ.of v E hE
    rw [hj.ty]; exact wa.view v Ea ha (hj.dbind ▸ h)
  · -- what is held by name is there, live and holding nothing
    intro v E hE hl hn d hd b t hk
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of v E hE
    obtain ⟨m1, t1, _⟩ := hA.same v Ea Eb ha hb
    have hnr := hj.names hl hn d hd (by rw [hk]; rfl)
    rw [hj.ty, hj.mode] at hn
    -- the binding named: an arm says of what type it is, and that it may be named
    have key : ∀ R, (Δa d.root = some R ∨ Δb d.root = some R) → R.ty = t → R.mode.ownSlot = true →
        (b = .none ∨ canDo R.mode b) → t.holdsView = false → ∃ Er, J d.root = some Er ∧ Er.live = true ∧ Er.held = [] ∧
          Er.ty = t ∧ Er.mode.ownSlot = true ∧ (b = .none ∨ canDo Er.mode b) ∧ t.holdsView = false := by
      intro R hR h4 h5 h6 h7
      obtain ⟨Ra, Rb, ra, rb, hee⟩ : ∃ Ra Rb, Δa d.root = some Ra ∧ Δb d.root = some Rb ∧ Ra.held = [] ∧ Rb.held = [] := by
        unfold A2.Join.namable at hnr
        cases ra : Δa d.root with
        | none => rw [ra] at hnr; cases hnr
        | some Ra =>
          cases rb : Δb d.root with
          | none => rw [ra, rb] at hnr; cases hnr
          | some Rb =>
            rw [ra, rb] at hnr
            simp only [Bool.and_eq_true, List.isEmpty_iff] at hnr
            exact ⟨Ra, Rb, rfl, rfl, hnr.1.2, hnr.2⟩
      obtain ⟨m2, t2, _⟩ := hA.same d.root Ra Rb ra rb
      obtain ⟨hRt, hRm⟩ : R.ty = Ra.ty ∧ R.mode = Ra.mode := by
        rcases hR with h | h
        · rw [ra] at h; cases h; exact ⟨rfl, rfl⟩
        · rw [rb] at h; cases h; exact ⟨t2, m2⟩
      obtain ⟨Er, hEr, hEl⟩ := hJ.namable d.root Ra ra (hRm ▸ h5) hnr
      obtain ⟨Ra', Rb', ra', rb', hr⟩ := hJ.of d.root Er hEr
      rw [ra] at ra'; cases ra'
      rw [rb] at rb'; cases rb'
      refine ⟨Er, hEr, hEl, List.eq_nil_iff_forall_not_mem.mpr (fun x hx => ?_), by rw [hr.ty, ← hRt]; exact h4,
        by rw [hr.mode, ← hRm]; exact h5, by rw [hr.mode, ← hRm]; exact h6, h7⟩
      rcases (hr.held x).mp hx with h | h
      · rw [hee.1] at h; cases h
      · rw [hee.2] at h; cases h
    rcases hj.vdeps m1 hd with h | h
    · obtain ⟨R, h1, _, _, h4, h5, h6, h7⟩ := na v Ea ha (hj.live hl).1 hn d h b t hk
      exact key R (Or.inl h1) h4 h5 h6 h7
    · obtain ⟨R, h1, _, _, h4, h5, h6, h7⟩ := nb v Eb hb (hj.live hl).2 (by rw [t1, m1]; exact hn) d h b t hk
      exact key R (Or.inr h1) h4 h5 h6 h7
  · -- what the other arm added reaches nothing back
    intro v E hE hl hn d hd hk ho
    obtain ⟨Ea, Eb, ha, hb, hj⟩ := hJ.of v E hE
    obtain ⟨m1, t1, _⟩ := hA.same v Ea Eb ha hb
    rcases hj.vdeps m1 hd with h | h
    · exact Or.inl ⟨Ea, ha, h⟩
    · rw [hj.ty, hj.mode] at hn
      rcases sb.newNoReach (Γ := fun _ => none) v Eb hb (hj.live hl).2 (by rw [t1, m1]; exact hn) d h hk ho with
        ⟨_, h0, _⟩ | h0
      · cases h0
      · exact Or.inr (h0.of_rootb hrb)

theorem joinCtx_joinOf (hA : Arms Δa Δb) (na : NameWF Δa) (nb : NameWF Δb) {v : Var} {E : Entry}
    (hE : joinCtx Δa Δb v = some E) : ∃ Ea Eb, Δa v = some Ea ∧ Δb v = some Eb ∧ JoinOf Δa Δb E Ea Eb := by
  obtain ⟨Ea, Eb, ha, hb, h⟩ := joinCtx_of hE
  refine ⟨Ea, Eb, ha, hb, ?_⟩
  rcases h with ⟨rfl, rfl⟩ | ⟨hne, rfl⟩
  · exact ⟨rfl, rfl, rfl, fun h => ⟨h, h⟩, fun hl hn => names_same ha hb na nb hl hn, fun _ => (or_self_iff).symm,
      fun _ => (or_self_iff).symm, (or_self_iff).symm, Or.inl ⟨rfl, rfl⟩⟩
  · exact joinE_of hne (hA.same v Ea Eb ha hb).1

theorem joinCtx_none (hA : Arms Δa Δb) (v : Var) : joinCtx Δa Δb v = none ↔ Δa v = none := by
  constructor
  · intro h
    cases ha : Δa v with
    | none => rfl
    | some Ea =>
      cases hb : Δb v with
      | none => rw [(hA.dom v).mpr hb] at ha; cases ha
      | some Eb => obtain ⟨E, hE⟩ := joinCtx_some ha hb; rw [h] at hE; cases hE
  · intro h; unfold joinCtx; rw [h]

/-- A binding a closure may name after both arms is live in the join. -/
theorem joinCtx_namable (hA : Arms Δa Δb) (r : Var) (h : namable Δa Δb r = true)
    (hos : ∀ Ea, Δa r = some Ea → Ea.mode.ownSlot = true) :
    ∃ E, joinCtx Δa Δb r = some E ∧ E.live = true := by
  unfold namable at h
  cases ha : Δa r with
  | none => rw [ha] at h; cases h
  | some Ea =>
    cases hb : Δb r with
    | none => rw [ha, hb] at h; cases h
    | some Eb =>
      rw [ha, hb] at h
      simp only [Bool.and_eq_true, List.isEmpty_iff] at h
      obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := h
      have hoa := hos Ea ha
      have hob : Eb.mode.ownSlot = true := by rw [(hA.same r Ea Eb ha hb).1]; exact hoa
      unfold joinCtx
      rw [ha, hb]
      simp only
      split
      · exact ⟨_, rfl, h1⟩
      · exact ⟨_, rfl, by simp [joinE, h1, h2, Entry.vdeps, hoa, hob, h3, h4]⟩

theorem joinCtx_isJoin (hA : Arms Δa Δb) (na : NameWF Δa) (nb : NameWF Δb) : IsJoin Δa Δb (joinCtx Δa Δb) where
  dom := joinCtx_none hA
  of _ _ hE := joinCtx_joinOf hA na nb hE
  namable r Ea ha ho h := joinCtx_namable hA r h (fun E hE => by rw [ha] at hE; cases hE; exact ho)

/-- **Two arms' contexts have a join**: both weaken to it. -/
theorem joinCtx_weaker (hA : Arms Δa Δb) (wa : CtxWF Δa) (wb : CtxWF Δb) (na : NameWF Δa) (nb : NameWF Δb)
    (sa : NoSelf Δa) (sb : NoSelf Δb) : Weaker Δa (joinCtx Δa Δb) ∧ Weaker Δb (joinCtx Δa Δb) :=
  have h := joinCtx_isJoin hA na nb
  ⟨h.weaker hA wa wb na nb sb, (h.symm hA).weaker hA.symm wb wa nb na sa⟩

/-- A binding live after both arms is live in the join, if it holds no closure
    by name. -/
theorem joinCtx_live {v : Var} {Ea Eb : Entry} (ha : Δa v = some Ea) (hb : Δb v = some Eb) (la : Ea.live = true)
    (lb : Eb.live = true) (hn : ∀ d ∈ Ea.vdeps ++ Eb.vdeps, d.kind.isName = false) :
    ∃ E, joinCtx Δa Δb v = some E ∧ E.live = true := by
  unfold joinCtx
  rw [ha, hb]
  simp only
  split
  · exact ⟨_, rfl, la⟩
  · refine ⟨_, rfl, ?_⟩
    simp only [joinE, la, lb, Bool.and_self, Bool.true_and, List.all_eq_true]
    intro d hd
    simp [hn d hd]

/-- What both arms leave alike is so in the join. -/
theorem joinCtx_same {v : Var} {E : Entry} (ha : Δa v = some E) (hb : Δb v = some E) :
    joinCtx Δa Δb v = some E := by
  unfold joinCtx; rw [ha, hb]; simp

end A2.Join
