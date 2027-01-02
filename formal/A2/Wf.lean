module

public import A2.Progress

@[expose] public section

/-! A2 — the rules keep contexts well-formed: live entries depend only on
roots the context has. -/

namespace A2

theorem CtxWF.setE {Γ : Ctx} (h : CtxWF Γ) {x : Var} {E : Entry} (hx : ∃ Ex, Γ x = some Ex ∧
    (Ex.mode.isRoot = true → E.mode.isRoot = true))
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      (r = x ∧ E.mode.isRoot = true) ∨ (r ≠ x ∧ ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true))
    (hD : E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.vdeps, d.kind.isName = false →
        (d.root = x ∧ E.mode.isRoot = true) ∨ (d.root ≠ x ∧ ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true) := by
      intro h; simp_all)
    (hA : E.dtor = true → E.dbind = true := by intro h; simp_all)
    (hV : E.dbind = true → E.ty.holdsView = true := by intro h; simp_all) :
    CtxWF (A2.setE Γ x E) := by
  obtain ⟨Ex, hEx, hrt⟩ := hx
  have hroot : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.setE Γ x E r = some Er ∧ Er.mode.isRoot = true := by
    intro r ⟨Er, hEr, hro⟩
    by_cases hrx : r = x
    · subst hrx; rw [hEx] at hEr; cases hEr; exact ⟨E, by simp [A2.setE], hrt hro⟩
    · exact ⟨Er, by simp [A2.setE, upd_ne _ _ hrx, hEr], hro⟩
  refine ⟨fun v E' hv hl hn r hr => ?_, fun v E' hv hd hos hn d hdd hnm => ?_, fun v E' hv ha => ?_,
    fun v E' hv hd => ?_⟩
  · by_cases hvx : v = x
    · subst hvx
      simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      rcases hE hl hn r hr with ⟨rfl, hro⟩ | ⟨_, hex⟩
      · exact ⟨_, by simp [A2.setE], hro⟩
      · exact hroot r hex
    · simp only [A2.setE, upd_ne _ _ hvx] at hv
      exact hroot r (h v E' hv hl hn r hr)
  · by_cases hvx : v = x
    · subst hvx
      simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      rcases hD hd hos hn d hdd hnm with ⟨hrx, hro⟩ | ⟨_, hex⟩
      · exact ⟨_, by rw [hrx]; simp [A2.setE], hro⟩
      · exact hroot d.root hex
    · simp only [A2.setE, upd_ne _ _ hvx] at hv
      exact hroot d.root (h.dtor v E' hv hd hos hn d hdd hnm)
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv; exact hA ha
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact h.arm v E' hv ha
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv; exact hV hd
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact h.view v E' hv hd

/-- A fresh binding. -/
theorem CtxWF.add {Γ : Ctx} (h : CtxWF Γ) {x : Var} (hx : Γ x = none) {E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true)
    (hD : E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.vdeps, d.kind.isName = false → ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := by
      intro h; simp_all)
    (hA : E.dtor = true → E.dbind = true := by intro h; simp_all)
    (hV : E.dbind = true → E.ty.holdsView = true := by intro h; simp_all) : CtxWF (A2.setE Γ x E) := by
  have hroot : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.setE Γ x E r = some Er ∧ Er.mode.isRoot = true := by
    intro r ⟨Er, hEr, hro⟩
    have hrx : r ≠ x := fun h => by subst h; rw [hx] at hEr; cases hEr
    exact ⟨Er, by simp [A2.setE, upd_ne _ _ hrx, hEr], hro⟩
  refine ⟨fun v E' hv hl hn r hr => ?_, fun v E' hv hd hos hn d hdd hnm => ?_, fun v E' hv ha => ?_,
    fun v E' hv hd => ?_⟩
  · by_cases hvx : v = x
    · subst hvx
      simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      exact hroot r (hE hl hn r hr)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv
      exact hroot r (h v E' hv hl hn r hr)
  · by_cases hvx : v = x
    · subst hvx
      simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      exact hroot d.root (hD hd hos hn d hdd hnm)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv
      exact hroot d.root (h.dtor v E' hv hd hos hn d hdd hnm)
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv; exact hA ha
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact h.arm v E' hv ha
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv; exact hV hd
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact h.view v E' hv hd

/-- A2-drop.2: ending `x` asks that no binding `letd` made views it in memory
    (`DbindSafe`, part of `EndOK`). -/
theorem CtxWF.exitScope {Γ : Ctx} (h : CtxWF Γ) (x : Var) (hdb : DbindSafe Γ x) :
    CtxWF (exitScope x Γ) := by
  refine ⟨fun v E hv' hl hn r hr => ?_, fun v E hv' hd hos hn d hdd hnm => ?_, fun v E hv' ha => ?_,
    fun v E hv' hd => ?_⟩
  · have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hv'
    obtain ⟨Er, hEr, hro⟩ := (h.kill .replace false x) v E hv' hl hn r hr
    have hrx : r ≠ x := by
      intro hrx; subst hrx
      obtain ⟨E0, hE0, _, _⟩ := kill_cmode hv'
      simp only [A2.kill, hE0, Option.map_some, Option.some.injEq] at hv'
      subst hv'
      rw [killE_live] at hl
      simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hl
      rw [killE_ty, killE_mode] at hn
      rw [killE_vdeps] at hr
      obtain ⟨dep, hd, hdr⟩ := List.mem_map.mp hr
      have : hits .replace false r E0 = true := by
        unfold hits
        simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, List.any_eq_true, beq_iff_eq]
        refine ⟨?_, dep, hd, hdr, by cases dep.kind <;> rfl⟩
        rcases hn with h | h
        · exact Or.inl h
        · exact Or.inr (by rw [h])
      rw [this] at hl; cases hl.2
    exact ⟨Er, by simp [A2.exitScope, upd_ne _ _ hrx, hEr], hro⟩
  · have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx, A2.kill] at hv'
    obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp hv'
    rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hn
    rw [killE_vdeps] at hdd
    have hrx : d.root ≠ x := hdb v E0 hE0 hd hos hn d hdd hnm
    obtain ⟨Er, hEr, hro⟩ := h.dtor v E0 hE0 hd hos hn d hdd hnm
    exact ⟨killE .replace false x Er, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, hEr],
      by rw [killE_mode]; exact hro⟩
  · have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx, A2.kill] at hv'
    obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp hv'
    rw [killE_dbind]; exact h.arm v E0 hE0 (by rwa [killE_dtor] at ha)
  · have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx, A2.kill] at hv'
    obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp hv'
    rw [killE_ty]; exact h.view v E0 hE0 (by rwa [killE_dbind] at hd)

/-- Moving `y` out: its entry stays, dead and disarmed, viewing what it did. -/
theorem CtxWF.moveOut {Γ : Ctx} (h : CtxWF Γ) {y : Var} {Ey : Entry} (hy : Γ y = some Ey) (e : Eff)
    (hv : Bool) : CtxWF (A2.setE (A2.kill e hv y Γ) y { Ey with live := false, dtor := false }) := by
  have hk := h.kill e hv y
  have hky : A2.kill e hv y Γ y = some (killE e hv y Ey) := by simp [A2.kill, hy]
  refine hk.setE ⟨killE e hv y Ey, hky, fun hr => by rw [killE_mode] at hr; exact hr⟩
    (fun hl' => by simp at hl') (fun hd hos hn d hdd hnm => ?_) (fun ha => by simp at ha)
    (fun hd => h.view y Ey hy hd)
  obtain ⟨Er, hEr, hro⟩ := hk.dtor y (killE e hv y Ey) hky (by rw [killE_dbind]; exact hd)
    (by rw [killE_mode]; exact hos) (by rw [killE_ty, killE_mode]; exact hn) d
    (by rw [killE_vdeps]; exact hdd) hnm
  by_cases hdy : d.root = y
  · refine Or.inl ⟨hdy, ?_⟩
    rw [hdy, hky] at hEr; cases hEr; rw [killE_mode] at hro; exact hro
  · exact Or.inr ⟨hdy, Er, hEr, hro⟩

/-- A call's result is a value no binding has made its own yet. -/
theorem CallT.dtor_false {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    (h : CallT P Γ F f args E Γ1) : E.dtor = false ∧ E.dbind = false := by
  obtain ⟨fn, _, _, _, _, _, rfl, _⟩ := h
  simp

theorem CallBT.dtor_false {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    (h : CallBT P Γ F f args E Γ1) : E.dtor = false ∧ E.dbind = false := by
  obtain ⟨_, _, _, hc, _⟩ := h; exact hc.dtor_false

theorem derive_roots {Γ : Ctx} (h : CtxWF Γ) {y : Var} {Ey : Entry} (hy : Γ y = some Ey)
    (hl : Ey.live = true) (hn : Ey.ty ≠ .int ∨ Ey.mode = .rootb) (k : Kind) :
    ∀ r ∈ roots (derive y Ey k), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  intro r hr
  rcases roots_derive hr with ⟨hrt, rfl⟩ | ⟨hos, hrp⟩
  · exact ⟨Ey, hy, hrt⟩
  · exact h y Ey hy hl hn r (by
      simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.map_append,
        List.mem_append]
      exact Or.inl hrp)

/-- What `vec_push` or a struct literal takes from `y`, and what the value
    then holds, depend on roots the context has. -/
theorem PushArg.wf {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (hpa : PushArg Γ F y Ey t D Γ1) (h : CtxWF Γ) (hy : Γ y = some Ey) (hl : Ey.live = true)
    (hty : Ey.ty = t) : CtxWF Γ1 ∧ (∀ x, (Γ1 x).isSome = (Γ x).isSome) ∧
      (∀ x E1, Γ1 x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode) ∧
      ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
  have same : ∀ x E1, Γ x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode :=
    fun x E1 h => ⟨E1, h, rfl⟩
  cases hpa with
  | move ho hm _ _ =>
    have hn : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (fun h' => by rw [hty] at h'; rw [h'] at ho; cases ho)
    refine ⟨h.moveOut hy .replace false, fun x => ?_,
      fun x E1 h1 => ?_, fun r hr => ?_⟩
    · by_cases hxy : x = y
      · subst hxy; simp [A2.setE, hy]
      · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
    · by_cases hxy : x = y
      · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
      · simp only [A2.setE, upd_ne _ _ hxy] at h1
        obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · obtain ⟨Er, hEr, hro⟩ := h y Ey hy hl hn r (by
        simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at hr ⊢; exact Or.inr hr)
      by_cases hry : r = y
      · subst hry; exact ⟨{ Ey with live := false, dtor := false }, by simp [A2.setE], by rw [hm]; rfl⟩
      · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
        exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩
  | int => exact ⟨h, fun _ => rfl, same, fun r hr => by simp [roots] at hr⟩
  | slice hm =>
    refine ⟨h, fun _ => rfl, same, ?_⟩
    have hn : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [hty]; simp)
    refine wf_append (derive_roots h hy hl hn _) ?_
    intro r hr
    exact h y Ey hy hl hn r (by
      simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at hr ⊢; exact Or.inr hr)

/-- AGORA-1054: `RhsT.wf`'s `takeS` case (on its own: the case `take`'s
    context and `taker`'s payload, past what one declaration may cost). -/
theorem RhsT.wf_takeS {Γ : Ctx} {y : Var} {Ey : Entry} {b : Ty} (h : CtxWF Γ) (hy : Γ y = some Ey)
    (hl : Ey.live = true) (hty : Ey.ty = .sum .int b) (hcan : canDo Ey.mode .replace) :
    CtxWF (A2.setE (kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩) ∧
      (∀ x, (A2.setE (kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩ x).isSome = (Γ x).isSome) ∧
      (∀ x E1, A2.setE (kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩ x = some E1 →
        ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode) ∧
      ((compE Ey b).live = true → ((compE Ey b).ty ≠ .int ∨ (compE Ey b).mode = .rootb) → ∀ r ∈ roots (compE Ey b).vdeps,
        ∃ Er, A2.setE (kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩ r = some Er ∧
          Er.mode.isRoot = true) := by
  -- AGORA-1054: `y` keeps `none`, live, holding nothing (`take`'s); the
  -- payload is `taker`'s
  have hos := hcan.ownSlot
  have hky : A2.kill .replace false y Γ y = some (killE .replace false y Ey) := by simp [A2.kill, hy]
  have hwf : CtxWF (A2.setE (kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩) :=
    (h.kill .replace false y).setE ⟨killE .replace false y Ey, hky, fun _ => Mode.isRoot_of_ownSlot hos⟩
      (fun _ _ r hr => by simp [roots, Entry.vdeps, hos] at hr)
  refine ⟨hwf, fun x => ?_, fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
  · by_cases hxy : x = y
    · subst hxy; simp [A2.setE, hy]
    · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
  · by_cases hxy : x = y
    · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
    · simp only [A2.setE, upd_ne _ _ hxy] at h1
      obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
  · have hr' : r ∈ roots Ey.held := by
      cases b with
      | int => simp [compE, intE] at hn
      | slice s =>
        simp only [compE, roots, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte,
          List.map_append, List.mem_append] at hr
        rcases hr with hr | hr <;> exact hr
      | vec s => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | prod c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | sum c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | fn c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | arc c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | rguard c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | lk c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | cell c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | dtor c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | mus _ _ => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | mup _ _ => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      | rv => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
    obtain ⟨Er, hEr, hro⟩ : ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true :=
      h y Ey hy hl (Or.inl (by rw [hty]; simp)) r (by
        simp only [roots, Entry.vdeps, List.map_append, List.mem_append]; exact Or.inr hr')
    by_cases hry : r = y
    · subst hry; exact ⟨⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩, by simp [A2.setE], Mode.isRoot_of_ownSlot hos⟩
    · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
      exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩

/-- What a move out of an owner `y` leaves (`RhsT.moveOwn`, and AGORA-1187's
    `RhsT.fold`, which types the value at a recursive type `τ` that unfolds
    to `y`'s): the context stays well formed, and what the value holds is
    rooted where the context has roots. -/
theorem RhsT.wf_move {Γ : Ctx} {y : Var} {Ey : Entry} {τ : Ty} (h : CtxWF Γ)
    (hy : Γ y = some Ey) (_hl : Ey.live = true) (hm : canDo Ey.mode .replace)
    (hτ : τ ≠ .int → Ey.ty ≠ .int)
    (hheld : (Ey.ty ≠ .int ∨ Ey.mode = .rootb) → ∀ r ∈ roots Ey.held, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) :
    CtxWF (A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) ∧
    (∀ x, (A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false } x).isSome = (Γ x).isSome) ∧
    (∀ x E1, A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false } x = some E1 →
      ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode) ∧
    ((⟨τ, .own, true, [], Ey.held, false, false, false, false⟩ : Entry).live = true →
      (τ ≠ .int ∨ Mode.own = .rootb) → ∀ r ∈ roots (⟨τ, .own, true, [], Ey.held, false, false, false, false⟩ : Entry).vdeps,
      ∃ Er, A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false } r = some Er ∧
        Er.mode.isRoot = true) := by
  have hwf : CtxWF (A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) :=
    h.moveOut hy .replace false
  refine ⟨hwf, fun x => ?_, fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
  · by_cases hxy : x = y
    · subst hxy; simp [A2.setE, hy]
    · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
  · by_cases hxy : x = y
    · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
    · simp only [A2.setE, upd_ne _ _ hxy] at h1
      obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
  · have hr' : r ∈ roots Ey.held := by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := by
      rcases hn with h' | h'
      · exact Or.inl (hτ h')
      · cases h'
    obtain ⟨Er, hEr, hro⟩ := hheld hn' r hr'
    by_cases hry : r = y
    · subst hry; exact ⟨{ Ey with live := false, dtor := false }, by simp [A2.setE], Mode.isRoot_of_ownSlot hm.ownSlot⟩
    · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
      exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩

/-- What a right-hand side produces depends on roots the context has. -/
theorem RhsT.wf {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (hr : RhsT Γ F r E Γ1)
    (h : CtxWF Γ) : CtxWF Γ1 ∧ (∀ x, (Γ1 x).isSome = (Γ x).isSome) ∧
      (∀ x E1, Γ1 x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode) ∧
      (E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
        ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true) := by
  have same : ∀ x E1, Γ x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode :=
    fun x E1 h => ⟨E1, h, rfl⟩
  have hderive : ∀ y Ey k, Γ y = some Ey → Ey.live = true → (Ey.ty ≠ .int ∨ Ey.mode = .rootb) →
      ∀ r ∈ roots (derive y Ey k), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro y Ey k hy hl hn r hr
    rcases roots_derive hr with ⟨hrt, rfl⟩ | ⟨hos, hrp⟩
    · exact ⟨Ey, hy, hrt⟩
    · exact h y Ey hy hl hn r (by
        simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.map_append,
          List.mem_append]
        exact Or.inl hrp)
  have hheld : ∀ y Ey, Γ y = some Ey → Ey.live = true → (Ey.ty ≠ .int ∨ Ey.mode = .rootb) →
      ∀ r ∈ roots Ey.held, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro y Ey hy hl hn r hr
    have hr' : r ∈ roots Ey.vdeps := by
      simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at hr ⊢
      exact Or.inr hr
    exact h y Ey hy hl hn r hr'
  have hpath : ∀ y Ey, Γ y = some Ey → Ey.live = true → (Ey.ty ≠ .int ∨ Ey.mode = .rootb) →
      Ey.mode.ownSlot = false → ∀ r ∈ roots Ey.path, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro y Ey hy hl hn hos r hr
    have hr' : r ∈ roots Ey.vdeps := by
      simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.map_append,
        List.mem_append] at hr ⊢
      exact Or.inl hr
    exact h y Ey hy hl hn r hr'
  have app : ∀ a b : List Dep, (∀ r ∈ roots a, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      (∀ r ∈ roots b, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∀ r ∈ roots (a ++ b), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := fun a b => wf_append
  cases hr with
  | expr _ => exact ⟨h, fun _ => rfl, same, fun _ hn => by simp [intE] at hn⟩
  | new _ => exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | slit => exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | @moveOwn y Ey hy hl hm _ _ =>
    exact RhsT.wf_move h hy hl hm id fun hn => hheld y Ey hy hl hn
  | @fold y Ey σ hy hl hm _ _ _ hmu _ hu =>
    exact RhsT.wf_move h hy hl hm (fun _ => hu ▸ Ty.undtor_ne_int_of_isMu hmu) fun hn => hheld y Ey hy hl hn
  | @take y Ey t hy hl hty _ hcan _ _ _ _ =>
    -- Agora #826: `y` replaced, live again, holding nothing
    have hos := hcan.ownSlot
    have hky : A2.kill .replace false y Γ y = some (killE .replace false y Ey) := by simp [A2.kill, hy]
    have hwf : CtxWF (A2.setE (kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩) :=
      (h.kill .replace false y).setE ⟨killE .replace false y Ey, hky, fun _ => Mode.isRoot_of_ownSlot hos⟩
        (fun _ _ r hr => by simp [roots, Entry.vdeps, hos] at hr)
    refine ⟨hwf, fun x => ?_, fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
    · by_cases hxy : x = y
      · subst hxy; simp [A2.setE, hy]
      · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
    · by_cases hxy : x = y
      · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
      · simp only [A2.setE, upd_ne _ _ hxy] at h1
        obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hr' : r ∈ roots Ey.held := by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr
      obtain ⟨Er, hEr, hro⟩ := hheld y Ey hy hl (Or.inl (by rw [hty]; simp)) r hr'
      by_cases hry : r = y
      · subst hry; exact ⟨⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩, by simp [A2.setE], Mode.isRoot_of_ownSlot hos⟩
      · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
        exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩
  | takeS hy hl hty _ hcan => exact RhsT.wf_takeS h hy hl hty hcan
  | @copyRoot y Ey hy hl hm =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inr hm
    rw [bor_vdeps _ rfl]
    exact app _ _ (hderive y Ey .self hy hl hn') (hheld y Ey hy hl hn')
  | @copyBor y Ey hy hl hm =>
    exact ⟨h, fun _ => rfl, same, fun _ hn r hr => h y _ hy hl hn r hr⟩
  | @lent k y z Ey Ez hy hly hmy hz hlz hmz _ _ =>
    refine ⟨h, fun _ => rfl, same, fun _ _ r hr => ?_⟩
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    rcases mem_lentE_vdeps hmy hmz hd with ⟨hn, hd⟩ | ⟨hn, hd⟩
    · exact h y _ hy hly (Or.inl hn) _ (List.mem_map_of_mem hd)
    · exact h z _ hz hlz (Or.inl hn) _ (List.mem_map_of_mem hd)
  | @moveUp y Ey ms q q' hy hl hm _ _ _ hty _ =>
    have hwf : CtxWF (A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) :=
      h.moveOut hy .replace false
    refine ⟨hwf, fun x => ?_, fun x E1 h1 => ?_, fun _ _ r hr => ?_⟩
    · by_cases hxy : x = y
      · subst hxy; simp [A2.setE, hy]
      · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
    · by_cases hxy : x = y
      · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
      · simp only [A2.setE, upd_ne _ _ hxy] at h1
        obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hr' : r ∈ roots Ey.held := by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr
      have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [hty]; simp)
      obtain ⟨Er, hEr, hro⟩ := hheld y Ey hy hl hn' r hr'
      by_cases hry : r = y
      · subst hry; exact ⟨{ Ey with live := false, dtor := false }, by simp [A2.setE], by rw [hm]; rfl⟩
      · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
        exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩
  | @copyUp y Ey ms q q' hy hl hm hty _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => h y _ hy hl (Or.inl (by rw [hty]; simp)) r hr⟩
  | @borrow y Ey _ hy hl ht =>
    refine ⟨h, fun _ => rfl, same, fun _ _ => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl fun h' => by rw [h'] at ht; cases ht
    rw [bor_vdeps _ rfl]
    exact app _ _ (hderive y Ey .self hy hl hn') (hheld y Ey hy hl hn')
  | @«at» y i Ey t _ hy hl ht _ =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [ht]; simp)
    rw [Entry.fresh_vdeps, bor_vdeps _ (elemE_mode ..)]
    cases t with
    | int => simp [elemE, intE] at hn
    | slice s => exact app _ _ (hheld y Ey hy hl hn') (hheld y Ey hy hl hn')
    | vec s => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | prod a b => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | sum a b => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | fn ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | arc ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | rguard ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | lk ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | cell ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | dtor f a => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | mus _ _ => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | mup _ _ => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | rv => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
  | @atIdx y n Ey s hy hl ht hmo =>
    refine ⟨h, fun _ => rfl, same, fun _ _ => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [ht]; simp)
    rw [bor_vdeps _ rfl, ← derive_own_vec hmo ht (.innerAt n)]
    exact app _ _ (hderive y Ey (.innerAt n) hy hl hn') (hheld y Ey hy hl hn')
  | @view y Ey t _ _ hy hl ht _ _ _ =>
    refine ⟨h, fun _ => rfl, same, fun _ _ => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [ht]; simp)
    rw [bor_vdeps _ rfl]
    exact app _ _ (hderive y Ey .view hy hl hn') (hheld y Ey hy hl hn')
  | @sat y i Ey t _ hy hl ht _ =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [ht]; simp)
    rw [Entry.fresh_vdeps, bor_vdeps _ (elemE_mode ..)]
    cases t with
    | int => simp [elemE, intE] at hn
    | slice s => exact app _ _ (hheld y Ey hy hl hn') (hheld y Ey hy hl hn')
    | vec s => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | prod a b => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | sum a b => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | fn ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | arc ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | rguard ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | lk ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | cell ms => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | dtor f a => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | mus _ _ => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | mup _ _ => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
    | rv => exact app _ _ (hderive y Ey .inner hy hl hn') (hheld y Ey hy hl hn')
  | @pop y Ey t hy hl ht _ _ =>
    have hwf := h.kill .drop t.holdsView y
    refine ⟨hwf, fun x => kill_dom .., fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
    · obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [ht]; simp)
      have hr' : r ∈ roots Ey.held := by
        cases t with
        | int => simp [popE, elemE, intE] at hn
        | slice s => simpa [popE, elemE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | vec s => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | prod a b => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | sum a b => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | fn ms => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | arc ms => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | rguard ms => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | lk => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | cell => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | dtor f a => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | mus _ _ => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | mup _ _ => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | rv => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
      obtain ⟨Er, hEr, hro⟩ := hheld y Ey hy hl hn' r hr'
      exact kill_root hEr hro
  | @remove y _ Ey t hy hl ht _ _ =>
    have hwf := h.kill .drop t.holdsView y
    refine ⟨hwf, fun x => kill_dom .., fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
    · obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [ht]; simp)
      have hr' : r ∈ roots Ey.held := by
        cases t with
        | int => simp [popE, elemE, intE] at hn
        | slice s => simpa [popE, elemE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | vec s => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | prod a b => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | sum a b => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | fn ms => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | arc ms => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | rguard ms => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | lk => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | cell => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | dtor f a => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | mus _ _ => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | mup _ _ => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
        | rv => simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
      obtain ⟨Er, hEr, hro⟩ := hheld y Ey hy hl hn' r hr'
      exact kill_root hEr hro
  | @splitOff y i E t hy hl ht hcan hyF hds hi_expr hof =>
    have hwf := h.kill .drop t.holdsView y
    refine ⟨hwf, fun x => kill_dom .., fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
    · obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hn' : E.ty ≠ .int ∨ E.mode = .rootb := Or.inl (by rw [ht]; simp)
      have hr' : r ∈ roots E.held := by
        simpa [popE, roots, Entry.vdeps, Mode.ownSlot] using hr
      obtain ⟨Er, hEr, hro⟩ := hheld y E hy hl hn' r hr'
      exact kill_root hEr hro
  | @pair y z Ey Ez Γ1 Γ2 Dy Dz hy hly hpa1 hz hlz hpa2 _ =>
    obtain ⟨hw1, hd1, hm1, hr1⟩ := hpa1.wf h hy hly rfl
    obtain ⟨hw2, hd2, hm2, hr2⟩ := hpa2.wf hw1 hz hlz rfl
    refine ⟨hw2, fun x => (hd2 x).trans (hd1 x), fun x E1 h1 => ?_, fun _ _ r hr => ?_⟩
    · obtain ⟨E2, h2', hm2'⟩ := hm2 x E1 h1
      obtain ⟨E0, h0, hm0⟩ := hm1 x E2 h2'
      exact ⟨E0, h0, hm2'.trans hm0⟩
    · simp only [roots, Entry.vdeps, Mode.ownSlot, ↓reduceIte, List.nil_append, List.map_append,
        List.mem_append] at hr
      rcases hr with hr | hr
      · obtain ⟨Er, hEr, hro⟩ := hr1 r hr
        have hdr := hd2 r; rw [hEr] at hdr
        obtain ⟨E2, h2'⟩ := Option.isSome_iff_exists.mp hdr
        obtain ⟨E0, h0, hm0⟩ := hm2 r E2 h2'
        rw [hEr] at h0; cases h0
        exact ⟨E2, h2', by rw [hm0]; exact hro⟩
      · exact hr2 r hr
  | @fst y Ey a b _ _ hy hl ht =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    simp only [] at hn ⊢
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (Ty.undtor_ne_int_of ht)
    have hpe : projE y Ey a = ⟨a, .bor, true, projDeps y Ey ++ projHeld a Ey.held, Ey.held, false, false, false, false⟩ := by
      cases a with
      | int => simp [projE, intE] at hn
      | _ => rfl
    rw [hpe]
    show ∀ r ∈ roots ((projDeps y Ey ++ projHeld a Ey.held) ++ Ey.held), _
    refine app _ _ (app _ _ ?_ (fun r hr => hheld y Ey hy hl hn' r (by
      simp only [roots, List.mem_map] at hr ⊢
      obtain ⟨d, hd, rfl⟩ := hr; exact ⟨d, projHeld_sub _ _ hd, rfl⟩))) (hheld y Ey hy hl hn')
    unfold projDeps; split
    · rename_i hos; intro r hr; simp [roots] at hr; subst hr
      exact ⟨Ey, hy, Mode.isRoot_of_ownSlot hos⟩
    · split
      · rename_i hrb; intro r hr; simp [roots] at hr; subst hr
        exact ⟨Ey, hy, by simp_all [Mode.isRoot]⟩
      · rename_i hos _; exact hpath y Ey hy hl hn' (by simpa using hos)
  | @snd y Ey a b _ _ hy hl ht =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    simp only [] at hn ⊢
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (Ty.undtor_ne_int_of ht)
    have hpe : projE y Ey b = ⟨b, .bor, true, projDeps y Ey ++ projHeld b Ey.held, Ey.held, false, false, false, false⟩ := by
      cases b with
      | int => simp [projE, intE] at hn
      | _ => rfl
    rw [hpe]
    show ∀ r ∈ roots ((projDeps y Ey ++ projHeld b Ey.held) ++ Ey.held), _
    refine app _ _ (app _ _ ?_ (fun r hr => hheld y Ey hy hl hn' r (by
      simp only [roots, List.mem_map] at hr ⊢
      obtain ⟨d, hd, rfl⟩ := hr; exact ⟨d, projHeld_sub _ _ hd, rfl⟩))) (hheld y Ey hy hl hn')
    unfold projDeps; split
    · rename_i hos; intro r hr; simp [roots] at hr; subst hr
      exact ⟨Ey, hy, Mode.isRoot_of_ownSlot hos⟩
    · split
      · rename_i hrb; intro r hr; simp [roots] at hr; subst hr
        exact ⟨Ey, hy, by simp_all [Mode.isRoot]⟩
      · rename_i hos _; exact hpath y Ey hy hl hn' (by simpa using hos)
  | @field p y Ey b _ _ hy hl hp ht =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    simp only [] at hn ⊢
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (Ty.fieldAt_ne_int hp ht)
    have hpe : projE y Ey b (.fld p) = ⟨b, .bor, true, projDeps y Ey (.fld p) ++ projHeld b Ey.held, Ey.held, false, false, false, false⟩ := by
      cases b with
      | int => simp [projE, intE] at hn
      | _ => rfl
    rw [hpe]
    show ∀ r ∈ roots ((projDeps y Ey (.fld p) ++ projHeld b Ey.held) ++ Ey.held), _
    refine app _ _ (app _ _ ?_ (fun r hr => hheld y Ey hy hl hn' r (by
      simp only [roots, List.mem_map] at hr ⊢
      obtain ⟨d, hd, rfl⟩ := hr; exact ⟨d, projHeld_sub _ _ hd, rfl⟩))) (hheld y Ey hy hl hn')
    unfold projDeps; split
    · rename_i hos; intro r hr; simp [roots] at hr; subst hr
      exact ⟨Ey, hy, Mode.isRoot_of_ownSlot hos⟩
    · split
      · rename_i hrb; intro r hr; simp [roots] at hr; subst hr
        exact ⟨Ey, hy, by simp_all [Mode.isRoot]⟩
      · rename_i hos _; exact hpath y Ey hy hl hn' (by simpa using hos)

  | @inl y b Ey Γ1 D hy hly hpa _ =>
    obtain ⟨hw1, hd1, hm1, hr1⟩ := hpa.wf h hy hly rfl
    exact ⟨hw1, hd1, hm1, fun _ _ r hr => hr1 r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)⟩
  | @inr a y Ey Γ1 D hy hly hpa _ =>
    obtain ⟨hw1, hd1, hm1, hr1⟩ := hpa.wf h hy hly rfl
    exact ⟨hw1, hd1, hm1, fun _ _ r hr => hr1 r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)⟩
  | @pack fs te ms q y cs Ey Γ1 D hy hly hte hpa hcaps hq =>
    obtain ⟨hw1, hd1, hm1, hr1⟩ := hpa.wf h hy hly hte
    refine ⟨hw1, hd1, hm1, fun _ _ r hr => ?_⟩
    have : r ∈ roots D ∨ r ∈ roots (capDeps cs) := by
      simpa [roots, Entry.vdeps, Mode.ownSlot, List.map_append] using hr
    rcases this with hr | hr
    · exact hr1 r hr
    · obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      obtain ⟨c, hc, rfl⟩ := capDeps_mem hd
      obtain ⟨Ev, hEv, _, _, ho, _⟩ := hcaps.2 c hc
      exact ⟨Ev, hEv, by cases hm : Ev.mode <;> simp_all [Mode.ownSlot, Mode.isRoot]⟩
  | @getl y Ey a b _ _ hy hl ht =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    simp only [] at hn ⊢
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (Ty.undtor_ne_int_of_sum ht)
    have hpe : projE y Ey a = ⟨a, .bor, true, projDeps y Ey ++ projHeld a Ey.held, Ey.held, false, false, false, false⟩ := by
      cases a with
      | int => simp [projE, intE] at hn
      | _ => rfl
    rw [hpe]
    show ∀ r ∈ roots ((projDeps y Ey ++ projHeld a Ey.held) ++ Ey.held), _
    refine app _ _ (app _ _ ?_ (fun r hr => hheld y Ey hy hl hn' r (by
      simp only [roots, List.mem_map] at hr ⊢
      obtain ⟨d, hd, rfl⟩ := hr; exact ⟨d, projHeld_sub _ _ hd, rfl⟩))) (hheld y Ey hy hl hn')
    unfold projDeps; split
    · rename_i hos; intro r hr; simp [roots] at hr; subst hr
      exact ⟨Ey, hy, Mode.isRoot_of_ownSlot hos⟩
    · split
      · rename_i hrb; intro r hr; simp [roots] at hr; subst hr
        exact ⟨Ey, hy, by simp_all [Mode.isRoot]⟩
      · rename_i hos _; exact hpath y Ey hy hl hn' (by simpa using hos)
  | @getr y Ey a b _ _ hy hl ht =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    simp only [] at hn ⊢
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (Ty.undtor_ne_int_of_sum ht)
    have hpe : projE y Ey b = ⟨b, .bor, true, projDeps y Ey ++ projHeld b Ey.held, Ey.held, false, false, false, false⟩ := by
      cases b with
      | int => simp [projE, intE] at hn
      | _ => rfl
    rw [hpe]
    show ∀ r ∈ roots ((projDeps y Ey ++ projHeld b Ey.held) ++ Ey.held), _
    refine app _ _ (app _ _ ?_ (fun r hr => hheld y Ey hy hl hn' r (by
      simp only [roots, List.mem_map] at hr ⊢
      obtain ⟨d, hd, rfl⟩ := hr; exact ⟨d, projHeld_sub _ _ hd, rfl⟩))) (hheld y Ey hy hl hn')
    unfold projDeps; split
    · rename_i hos; intro r hr; simp [roots] at hr; subst hr
      exact ⟨Ey, hy, Mode.isRoot_of_ownSlot hos⟩
    · split
      · rename_i hrb; intro r hr; simp [roots] at hr; subst hr
        exact ⟨Ey, hy, by simp_all [Mode.isRoot]⟩
      · rename_i hos _; exact hpath y Ey hy hl hn' (by simpa using hos)
  | @takel y Ey a b hy hl hm hty _ _ =>
    have hwf : CtxWF (A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) :=
      h.moveOut hy .replace false
    refine ⟨hwf, fun x => ?_, fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
    · by_cases hxy : x = y
      · subst hxy; simp [A2.setE, hy]
      · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
    · by_cases hxy : x = y
      · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
      · simp only [A2.setE, upd_ne _ _ hxy] at h1
        obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hr' : r ∈ roots Ey.held := by
        cases a with
        | int => simp [compE, intE] at hn
        | slice s =>
          simp only [compE, roots, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte,
            List.map_append, List.mem_append] at hr
          rcases hr with hr | hr <;> exact hr
        | vec s => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | prod c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | sum c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | fn c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | arc c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | rguard c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | lk c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | cell c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | dtor c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | mus _ _ => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | mup _ _ => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | rv => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (take_ne_int hty)
      obtain ⟨Er, hEr, hro⟩ := hheld y Ey hy hl hn' r hr'
      by_cases hry : r = y
      · subst hry; exact ⟨{ Ey with live := false, dtor := false }, by simp [A2.setE], by rw [hm]; rfl⟩
      · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
        exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩
  | @taker y Ey a b hy hl hm hty _ _ =>
    have hwf : CtxWF (A2.setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) :=
      h.moveOut hy .replace false
    refine ⟨hwf, fun x => ?_, fun x E1 h1 => ?_, fun _ hn r hr => ?_⟩
    · by_cases hxy : x = y
      · subst hxy; simp [A2.setE, hy]
      · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
    · by_cases hxy : x = y
      · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
      · simp only [A2.setE, upd_ne _ _ hxy] at h1
        obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
    · have hr' : r ∈ roots Ey.held := by
        cases b with
        | int => simp [compE, intE] at hn
        | slice s =>
          simp only [compE, roots, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte,
            List.map_append, List.mem_append] at hr
          rcases hr with hr | hr <;> exact hr
        | vec s => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | prod c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | sum c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | fn c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | arc c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | rguard c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | lk c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | cell c => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | dtor c d => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | mus _ _ => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | mup _ _ => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
        | rv => exact ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr)
      have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (take_ne_int hty)
      obtain ⟨Er, hEr, hro⟩ := hheld y Ey hy hl hn' r hr'
      by_cases hry : r = y
      · subst hry; exact ⟨{ Ey with live := false, dtor := false }, by simp [A2.setE], by rw [hm]; rfl⟩
      · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
        exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩
  | @arcNew t y Ey Γ1 D hy hly hty _ _ _ _ hpa =>
    obtain ⟨hw1, hd1, hm1, _⟩ := hpa.wf h hy hly hty
    exact ⟨hw1, hd1, hm1, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | @arcNewS t y Ey hy =>
    refine ⟨h.moveOut hy .replace false, fun x => ?_, fun x E1 h1 => ?_,
      fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
    · by_cases hxy : x = y
      · subst hxy; simp [A2.setE, hy]
      · simp only [A2.setE, upd_ne _ _ hxy]; exact kill_dom ..
    · by_cases hxy : x = y
      · subst hxy; simp only [A2.setE, upd_same, Option.some.injEq] at h1; subst h1; exact ⟨Ey, hy, rfl⟩
      · simp only [A2.setE, upd_ne _ _ hxy] at h1
        obtain ⟨E0, h0, hm0, _⟩ := kill_cmode h1; exact ⟨E0, h0, hm0⟩
  | @lockNew t y Ey Γ1 D hy hly hty _ _ _ hpa =>
    obtain ⟨hw1, hd1, hm1, _⟩ := hpa.wf h hy hly hty
    exact ⟨hw1, hd1, hm1, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | arcClone _ _ _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | @dup y Ey ms hy hl hty _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => hheld y Ey hy hl (Or.inl (by rw [hty]; simp)) r
      (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)⟩
  | lockClone _ _ _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | @cellNew t y Ey Γ1 D hy hly hty _ _ _ hpa =>
    obtain ⟨hw1, hd1, hm1, _⟩ := hpa.wf h hy hly hty
    exact ⟨hw1, hd1, hm1, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | cellClone _ _ _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | glob _ _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | rwRead _ _ _ | rwTryRead _ _ _ | rwTryWrite _ _ _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | atomic _ _ _ _ _ => exact ⟨h, fun _ => rfl, same, fun _ hn => by simp [intE] at hn⟩
  | chanSend _ _ _ hy hly htyy hpa =>
    obtain ⟨hw1, hd1, hm1, _⟩ := hpa.wf h hy hly htyy
    exact ⟨hw1, hd1, hm1, fun _ hn => by simp [intE] at hn⟩
  | chanRecv _ _ _ =>
    exact ⟨h, fun _ => rfl, same, fun _ _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr⟩
  | chanClose _ _ _ => exact ⟨h, fun _ => rfl, same, fun _ hn => by simp [intE] at hn⟩
  | lockTake _ _ _ =>
    refine ⟨h, fun _ => rfl, same, fun _ _ r hr => ?_⟩
    unfold lockE at hr
    split at hr <;> simp [roots, Entry.vdeps, Mode.ownSlot, intE] at hr
  | lockRestore _ _ _ hy hly htyy hpa =>
    obtain ⟨hw1, hd1, hm1, _⟩ := hpa.wf h hy hly htyy
    exact ⟨hw1, hd1, hm1, fun _ hn => by simp [intE] at hn⟩
  | @arcGet y Ey a hy hl ht _ _ =>
    refine ⟨h, fun _ => rfl, same, fun _ hn => ?_⟩
    have hn' : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl ht.ne_int
    have hpe : getE y Ey a = ⟨a, .bor, true, derive y Ey .share, Ey.held, false, false, false, false⟩ := by
      cases a with
      | int => simp [getE, intE] at hn
      | _ => rfl
    rw [hpe]
    show ∀ r ∈ roots (derive y Ey .share ++ Ey.held), _
    exact app _ _ (hderive y Ey .share hy hl hn') (hheld y Ey hy hl hn')

end A2

namespace A2

/-- Bindings keep their domain and their mode. -/
def DomMode (Γ0 Γ : Ctx) : Prop :=
  (∀ x, (Γ x).isSome = (Γ0 x).isSome) ∧ ∀ x E, Γ x = some E → ∃ E0, Γ0 x = some E0 ∧ E.mode = E0.mode

theorem DomMode.root {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) {r : Var}
    (hr : ∃ Er, Γ0 r = some Er ∧ Er.mode.isRoot = true) : ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  obtain ⟨Er, hEr, hro⟩ := hr
  have := h.1 r; rw [hEr] at this
  cases hE : Γ r with
  | none => rw [hE] at this; cases this
  | some E => obtain ⟨E0, h0, hm⟩ := h.2 r E hE; rw [hEr] at h0; cases h0; exact ⟨E, rfl, hm ▸ hro⟩

theorem DomMode.kill {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) (e : Eff) (hv : Bool) (x : Var) :
    DomMode Γ0 (A2.kill e hv x Γ) := by
  refine ⟨fun y => by rw [kill_dom]; exact h.1 y, fun y E hy => ?_⟩
  obtain ⟨E1, h1, hm1, _⟩ := kill_cmode hy
  obtain ⟨E0, h0, hm0⟩ := h.2 y E1 h1
  exact ⟨E0, h0, hm1.trans hm0⟩

theorem DomMode.setE {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) {x : Var} {E : Entry}
    (hx : ∃ E0, Γ0 x = some E0 ∧ E.mode = E0.mode) : DomMode Γ0 (A2.setE Γ x E) := by
  obtain ⟨E0, h0, hm⟩ := hx
  refine ⟨fun y => ?_, fun y E' hy => ?_⟩
  · by_cases hyx : y = x
    · subst hyx; simp [A2.setE, h0]
    · simp only [A2.setE, upd_ne _ _ hyx]; exact h.1 y
  · by_cases hyx : y = x
    · subst hyx; simp only [A2.setE, upd_same, Option.some.injEq] at hy; subst hy; exact ⟨E0, h0, hm⟩
    · simp only [A2.setE, upd_ne _ _ hyx] at hy; exact h.2 y E' hy

theorem DomMode.refl (Γ : Ctx) : DomMode Γ Γ := ⟨fun _ => rfl, fun _ E h => ⟨E, h, rfl⟩⟩

theorem CtxWF.killNames {Γ : Ctx} (h : CtxWF Γ) : ∀ ds, CtxWF (killNames ds Γ)
  | [] => h
  | _ :: ds => show CtxWF (A2.kill _ _ _ (A2.killNames ds Γ)) from (CtxWF.killNames h ds).kill _ _ _

theorem DomMode.killNames {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) : ∀ ds, DomMode Γ0 (killNames ds Γ)
  | [] => h
  | _ :: ds => show DomMode Γ0 (A2.kill _ _ _ (A2.killNames ds Γ)) from (DomMode.killNames h ds).kill _ _ _

theorem CtxWF.killHv {Γ : Ctx} (h : CtxWF Γ) : ∀ ks, CtxWF (killHv ks Γ)
  | [] => h
  | (_, _, _) :: ks => show CtxWF (A2.kill _ _ _ (A2.killHv ks Γ)) from (CtxWF.killHv h ks).kill _ _ _

theorem DomMode.killHv {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) : ∀ ks, DomMode Γ0 (killHv ks Γ)
  | [] => h
  | (_, _, _) :: ks => show DomMode Γ0 (A2.kill _ _ _ (A2.killHv ks Γ)) from (DomMode.killHv h ks).kill _ _ _

theorem DomMode.holdOn {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) (rs : List Var) (D : List Dep) :
    DomMode Γ0 (holdOn rs D Γ) := by
  refine ⟨fun x => by rw [holdOn_isSome]; exact h.1 x, fun x E' hE' => ?_⟩
  obtain ⟨E, hE, rfl⟩ := holdOn_get hE'
  obtain ⟨E0, h0, hm⟩ := h.2 x E hE
  exact ⟨E0, h0, by split <;> exact hm⟩

theorem callPostAux_wf {Γ0 : Ctx} {fn : Fn} {args : List Var}
    (harm : ∀ v E, Γ0 v = some E → E.dtor = true → E.dbind = true)
    (hview : ∀ v E, Γ0 v = some E → E.dbind = true → E.ty.holdsView = true)
    (hroots : ∀ r ∈ roots (heldOfArgs Γ0 args), ∃ Er, Γ0 r = some Er ∧ Er.mode.isRoot = true)
    (hout : ∀ i, ∀ r ∈ roots (outHeld Γ0 fn args i), ∃ Er, Γ0 r = some Er ∧ Er.mode.isRoot = true) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ a ∈ as, ∃ E0, Γ0 a = some E0 ∧ ((E0.ty ≠ .int ∨ E0.mode = .rootb) → ∀ r ∈ roots E0.vdeps,
        ∃ Er, Γ0 r = some Er ∧ Er.mode.isRoot = true)) →
      (∀ (j : Nat) (b : Eff) (t : Ty) (a : Var), ps[j]? = some (PMode.inout b, t) → as[j]? = some a →
        (argE Γ0 a).mode.isRoot = true) →
      CtxWF Γ → DomMode Γ0 Γ →
      CtxWF (callPostAux Γ0 fn args ps as i Γ) ∧ DomMode Γ0 (callPostAux Γ0 fn args ps as i Γ) := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ _ hw hd; cases as <;> exact ⟨hw, hd⟩
  | cons p ps ih =>
    intro as i Γ has hio hw hd
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact ⟨hw, hd⟩
    | cons a as =>
      obtain ⟨E0, h0, hheld⟩ := has a (by simp)
      have has' : ∀ a' ∈ as, _ := fun a' h' => has a' (by simp [h'])
      have hio' : ∀ (j : Nat) (b : Eff) (t : Ty) (a' : Var), ps[j]? = some (PMode.inout b, t) →
          as[j]? = some a' → (argE Γ0 a').mode.isRoot = true :=
        fun j b t a' h1 h2 => hio (j + 1) b t a' (by simpa using h1) (by simpa using h2)
      have hargE : argE Γ0 a = E0 := by unfold argE; rw [h0]; rfl
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ has' hio' (hw.kill _ _ _) (hd.kill _ _ _)
        · exact ih as (i + 1) Γ has' hio' hw hd
      | sink =>
        refine ih as (i + 1) _ has' hio' ?_ ?_
        · have hdk := hd.kill .replace false a
          have hsome : ((A2.kill .replace false a Γ) a).isSome := by rw [hdk.1 a, h0]; rfl
          obtain ⟨Ex, hEx⟩ := Option.isSome_iff_exists.mp hsome
          obtain ⟨E0', h0', hm'⟩ := hdk.2 a Ex hEx
          rw [h0] at h0'; cases h0'
          refine (hw.kill .replace false a).setE ⟨Ex, hEx, fun h => ?_⟩ (fun hl => by simp at hl)
            (fun _ _ hn d hdd _ => ?_) (fun ha => by simp at ha)
            (fun hd => by
              show (argE Γ0 a).ty.holdsView = true
              rw [hargE]; exact hview a E0 h0 (by simpa [hargE] using hd))
          · show (argE Γ0 a).mode.isRoot = true
            rw [hargE, ← hm']; exact h
          · -- what a moved argument views in memory stays bound
            have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := by simpa [hargE] using hn
            have hdd0 : d ∈ E0.vdeps := by simpa [hargE, Entry.vdeps] using hdd
            obtain ⟨Er, hEr, hro⟩ := hheld hn0 d.root (List.mem_map_of_mem hdd0)
            by_cases hra : d.root = a
            · refine Or.inl ⟨hra, ?_⟩
              rw [hra, h0] at hEr; cases hEr
              show (argE Γ0 a).mode.isRoot = true
              rw [hargE]; exact hro
            · exact Or.inr ⟨hra, hdk.root ⟨Er, hEr, hro⟩⟩
        · exact (hd.kill .replace false a).setE ⟨E0, h0, by rw [hargE]⟩
      | inout b =>
        have hroot : E0.mode.isRoot = true := by
          have := hio 0 b t a (by simp) (by simp); rwa [hargE] at this
        refine ih as (i + 1) _ has' hio' ?_ ?_
        · have hdk := hd.kill b t.elem.holdsView a
          obtain ⟨Ea, hEa, hra⟩ := hdk.root ⟨E0, h0, hroot⟩
          refine (hw.kill b t.elem.holdsView a).setE ⟨Ea, hEa, fun _ => by rw [hargE]; exact hroot⟩
            ?_ ?_ ?_ (fun hd => by
              show (argE Γ0 a).ty.holdsView = true
              rw [hargE]; exact hview a E0 h0 (by simpa [hargE] using hd))
          · intro hl hn r hr
            by_cases hra' : r = a
            · exact Or.inl ⟨hra', by rw [hargE]; exact hroot⟩
            · refine Or.inr ⟨hra', hdk.root ?_⟩
              rw [hargE] at hr hn
              have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := hn
              have key : r ∈ roots E0.vdeps ∨ r ∈ roots (outHeld Γ0 fn args i) ∨
                  r ∈ roots (heldOfArgs Γ0 args) := by
                simp only [Entry.vdeps, roots, List.map_append, List.mem_append] at hr ⊢
                grind
              rcases key with h | h | h
              · exact hheld hn0 r h
              · exact hout i r h
              · exact hroots r h
          · -- ... and so for what it views in memory, live or not
            intro _ _ hn d hdd _
            have hr := List.mem_map_of_mem (f := Dep.root) hdd
            by_cases hra' : d.root = a
            · exact Or.inl ⟨hra', by rw [hargE]; exact hroot⟩
            · refine Or.inr ⟨hra', hdk.root ?_⟩
              rw [hargE] at hr hn
              have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := hn
              have key : d.root ∈ roots E0.vdeps ∨ d.root ∈ roots (outHeld Γ0 fn args i) ∨
                  d.root ∈ roots (heldOfArgs Γ0 args) := by
                simp only [Entry.vdeps, roots, List.map_append, List.mem_append] at hr ⊢
                grind
              rcases key with h | h | h
              · exact hheld hn0 d.root h
              · exact hout i d.root h
              · exact hroots d.root h
          · intro ha
            show (argE Γ0 a).dbind = true
            rw [hargE]; exact harm a E0 h0 (by simpa [hargE] using ha)
        · exact (hd.kill b t.elem.holdsView a).setE ⟨E0, h0, by rw [hargE]⟩

end A2

namespace A2

theorem roots_allKinds {rs : List Var} {r : Var} (h : r ∈ roots (allKinds rs)) : r ∈ rs := by
  simp only [roots, allKinds, List.mem_map, List.mem_flatMap, List.mem_cons,
    List.not_mem_nil, or_false] at h
  obtain ⟨d, ⟨r', hr', hd⟩, rfl⟩ := h
  rcases hd with rfl | rfl | rfl | rfl | rfl <;> exact hr'

theorem mem_args {args : List Var} {a : Var} (h : a ∈ args) : ∃ i < args.length, args.getD i 0 = a := by
  obtain ⟨i, hi, he⟩ := List.getElem_of_mem h
  exact ⟨i, hi, by simp [List.getD, hi, he]⟩

theorem roots_memDeps {ds : List Dep} {r : Var} (h : r ∈ roots (memDeps ds)) : r ∈ roots ds := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp h
  exact List.mem_map_of_mem (List.mem_filter.mp hd).1

/-- What a call checked against a summary produces is well-formed. -/
theorem CallT.wf {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var}
    {E : Entry} (hc : CallT P Γ F f args E Γ1) (h : CtxWF Γ) :
    CtxWF Γ1 ∧ DomMode Γ Γ1 ∧ (∀ r ∈ roots E.vdeps, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true) := by
  obtain ⟨fn, hf, hlen, hargs, _, _, rfl, rfl, _⟩ := hc
  have hfn : FnOK P fn := hP fn (List.mem_of_getElem? hf)
  obtain ⟨_, _, _, _, _, _, _, hlends, hrholds, houts, _⟩ := hfn
  have hent : ∀ j < fn.params.length, ∃ Ea, Γ (args.getD j 0) = some Ea ∧ Ea.live = true := by
    intro j hj; obtain ⟨Ea, h1, h2, _⟩ := hargs j hj; exact ⟨Ea, h1, h2⟩
  have hargDeps : ∀ jk : Nat × Kind, jk.1 < fn.params.length →
      ∀ r ∈ roots (argDeps Γ args jk), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro jk hj r hr
    obtain ⟨Ea, hEa, hl⟩ := hent jk.1 hj
    unfold argDeps at hr
    have hae : argE Γ (args.getD jk.1 0) = Ea := by unfold argE; rw [hEa]; rfl
    rw [hae] at hr
    split at hr
    · simp [roots] at hr
    · rename_i hn; rw [roots_map_coarse] at hr; exact derive_roots h hEa hl (Or.inl hn) _ r hr
  have hheld : ∀ r ∈ roots (heldOfArgs Γ args), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro r hr
    simp only [heldOfArgs, roots, List.map_append, List.mem_append] at hr
    rcases hr with hr | hr
    · obtain ⟨d, hd, rfl⟩ := List.mem_map.mp (roots_compAll hr)
      simp only [argMem, coarseMem, List.mem_flatMap] at hd
      obtain ⟨a, ha, hda⟩ := hd
      obtain ⟨i, hi, rfl⟩ := mem_args ha
      obtain ⟨Ea, hEa, hl⟩ := hent i (hlen ▸ hi)
      have hae : argE Γ (args.getD i 0) = Ea := by unfold argE; rw [hEa]; rfl
      rw [hae] at hda
      split at hda
      · simp at hda
      · rename_i hn
        exact h _ Ea hEa hl (Or.inl hn) d.root (by
          simp only [roots, Entry.vdeps, List.map_append, List.mem_append]
          obtain ⟨d0, hd0, hr0, _⟩ := coarseMem_root hda
          exact Or.inr (hr0 ▸ List.mem_map_of_mem hd0))
    · obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      simp only [argNames, List.mem_flatMap] at hd
      obtain ⟨a, ha, hda⟩ := hd
      obtain ⟨i, hi, rfl⟩ := mem_args ha
      obtain ⟨Ea, hEa, hl⟩ := hent i (hlen ▸ hi)
      have hae : argE Γ (args.getD i 0) = Ea := by unfold argE; rw [hEa]; rfl
      rw [hae] at hda
      split at hda
      · simp at hda
      · rename_i hn
        exact h _ Ea hEa hl (Or.inl hn) d.root (List.mem_map_of_mem (List.mem_filter.mp hda).1)
  have hout : ∀ i, ∀ r ∈ roots (outHeld Γ fn args i), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro i r hr
    simp only [outHeld, roots, List.mem_map, List.mem_flatMap, List.mem_filter] at hr
    obtain ⟨d, ⟨o, ⟨ho, _⟩, hd⟩, rfl⟩ := hr
    obtain ⟨⟨hj, _⟩, _⟩ := houts o ho
    exact hargDeps _ hj d.root (List.mem_map_of_mem hd)
  have hpost := callPostAux_wf (fn := fn) (args := args) h.arm h.view hheld hout fn.params args 0 Γ
    (fun a ha => by
      obtain ⟨i, hi, rfl⟩ := mem_args ha
      obtain ⟨Ea, hEa, hl⟩ := hent i (hlen ▸ hi)
      exact ⟨Ea, hEa, fun hn => h _ Ea hEa hl hn⟩)
    (fun j b t a hp ha => by
      have hj : j < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
      obtain ⟨Ea, hEa, _, hok, _⟩ := hargs j hj
      have hgd : args.getD j 0 = a := by simp [List.getD, ha]
      have hpj : fn.params[j] = (.inout b, t) := (List.getElem?_eq_some_iff.mp hp).2
      rw [hgd] at hEa
      have hae : argE Γ a = Ea := by unfold argE; rw [hEa]; rfl
      rw [hae]
      simp only [hpj] at hok
      obtain ⟨_, hcan, _⟩ := hok
      rcases hcan with h' | ⟨b', h', _⟩ <;> rw [h'] <;> rfl)
    h (DomMode.refl Γ)
  refine ⟨hpost.1.killNames _, hpost.2.killNames _, fun r hr => (hpost.2.killNames _).root ?_⟩
  have hlist : ∀ (l : List (Nat × Kind)), (∀ jk ∈ l, lendable fn jk.1) →
      ∀ r ∈ roots (l.flatMap (argDeps Γ args)), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
    intro l hl r hr
    simp only [roots, List.mem_map, List.mem_flatMap] at hr
    obtain ⟨d, ⟨jk, hjk, hd⟩, rfl⟩ := hr
    exact hargDeps jk (hl jk hjk).1 d.root (List.mem_map_of_mem hd)
  have hsub : ∀ d ∈ (callRes Γ fn args).vdeps, d ∈ fn.lends.flatMap (argDeps Γ args) ∨
      d ∈ heldOfArgs Γ args ∨ d ∈ fn.rholds.flatMap (argDeps Γ args) := by
    intro d hd
    unfold Entry.vdeps at hd
    rcases List.mem_append.mp hd with hd | hd
    · split at hd
      · cases hd
      · simp only [callRes] at hd
        rcases List.mem_append.mp hd with hd | hd
        · exact Or.inl hd
        · exact Or.inr (Or.inl (heldOfRes_sub hd))
    · simp only [callRes] at hd
      rcases List.mem_append.mp (ownHeld_sub _ _ _ hd) with hd | hd
      · exact Or.inr (Or.inr hd)
      · exact Or.inr (Or.inl (heldOfRes_sub hd))
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  rcases hsub d hd with h' | h' | h'
  · exact hlist _ (fun jk h => (hlends jk h).1) _ (List.mem_map_of_mem h')
  · exact hheld _ (List.mem_map_of_mem h')
  · exact hlist _ (fun jk h => (hrholds jk h).1) _ (List.mem_map_of_mem h')

end A2

namespace A2

theorem exitScope_none {Γ : Ctx} {x : Var} : exitScope x Γ x = none := by simp [exitScope]

theorem DomMode.trans {Γ1 Γ2 Γ3 : Ctx} (h1 : DomMode Γ1 Γ2) (h2 : DomMode Γ2 Γ3) : DomMode Γ1 Γ3 := by
  refine ⟨fun x => (h2.1 x).trans (h1.1 x), fun x E h => ?_⟩
  obtain ⟨E2, h2', hm2⟩ := h2.2 x E h
  obtain ⟨E1, h1', hm1⟩ := h1.2 x E2 h2'
  exact ⟨E1, h1', hm2.trans hm1⟩

theorem DomMode.get {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) {r : Var} {E : Entry} (hr : Γ0 r = some E) :
    ∃ E', Γ r = some E' ∧ E'.mode = E.mode := by
  have := h.1 r; rw [hr] at this
  cases hE : Γ r with
  | none => rw [hE] at this; cases this
  | some E' => obtain ⟨E0, h0, hm⟩ := h.2 r E' hE; rw [hr] at h0; cases h0; exact ⟨E', rfl, hm⟩

theorem callPostAux_domMode {Γ0 : Ctx} {fn : Fn} {args : List Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ a ∈ as, ∃ E0, Γ0 a = some E0) → DomMode Γ0 Γ →
      DomMode Γ0 (callPostAux Γ0 fn args ps as i Γ) := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ hd; cases as <;> exact hd
  | cons p ps ih =>
    intro as i Γ has hd
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact hd
    | cons a as =>
      obtain ⟨E0, h0⟩ := has a (by simp)
      have has' : ∀ a' ∈ as, ∃ E0, Γ0 a' = some E0 := fun a' h' => has a' (by simp [h'])
      have hargE : argE Γ0 a = E0 := by unfold argE; rw [h0]; rfl
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ has' (hd.kill _ _ _)
        · exact ih as (i + 1) Γ has' hd
      | sink => exact ih as (i + 1) _ has' ((hd.kill _ _ _).setE ⟨E0, h0, by rw [hargE]⟩)
      | inout b => exact ih as (i + 1) _ has' ((hd.kill _ _ _).setE ⟨E0, h0, by rw [hargE]⟩)

theorem CallT.domMode {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var}
    {E : Entry} (hc : CallT P Γ F f args E Γ1) : DomMode Γ Γ1 := by
  obtain ⟨fn, _, hlen, hargs, _, _, _, rfl, _⟩ := hc
  refine DomMode.killNames (callPostAux_domMode _ _ _ _ (fun a ha => ?_) (DomMode.refl Γ)) _
  obtain ⟨i, hi, rfl⟩ := mem_args ha
  obtain ⟨Ea, hEa, _⟩ := hargs i (hlen ▸ hi)
  exact ⟨Ea, hEa⟩

theorem CallBT.domMode {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var}
    {E : Entry} (h : CallBT P Γ F f args E Γ1) : DomMode Γ Γ1 := by
  obtain ⟨fn, Γ2, hf, hc, hb, rfl⟩ := h
  refine backC_ind (Q := DomMode Γ) hc.domMode fun a ha _ h2 => h2.setE ?_
  obtain ⟨_, _, Ea, _, _, _, _, _, _, hEa, _, hm, _⟩ := hc.bk hf hb ha
  exact ⟨Ea, hEa, hm.symm⟩

/-- A direct call's context is well-formed: an argument written back reaches
    its root, and by name what the arguments do. -/
theorem CallBT.wf {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var}
    {E : Entry} (h : CallBT P Γ F f args E Γ1) (hw : CtxWF Γ) :
    CtxWF Γ1 ∧ DomMode Γ Γ1 ∧ ∀ r ∈ roots E.vdeps, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
  have hdm := h.domMode
  obtain ⟨fn, Γ2, hf, hc, hb, rfl⟩ := h
  obtain ⟨hw1, hd1, hE⟩ := hc.wf hP hw
  refine ⟨(backC_ind (Q := fun Γ2 => CtxWF Γ2 ∧ DomMode Γ Γ2) ⟨hw1, hd1⟩ fun a ha Γ2 ⟨h1, h2⟩ => ?_).1, hdm,
    fun r hr => ?_⟩
  · obtain ⟨_, _, Ea, Er, _, _, _, _, _, hEa, _, hm, _, _, _, _, hEr, hrt, hne⟩ := hc.bk hf hb ha
    obtain ⟨Ex, hEx, hmx⟩ := h2.get hEa
    refine ⟨h1.setE ⟨Ex, hEx, fun hr => by rw [hmx, hm] at hr; cases hr⟩ (fun _ _ r hr => Or.inr ?_)
      (fun hd => by cases hd) (fun hd => by cases hd) (fun hd => by cases hd), h2.setE ⟨Ea, hEa, hm.symm⟩⟩
    have key : ∀ r, r ≠ a → (∃ E0, Γ r = some E0 ∧ E0.mode.isRoot = true) →
        r ≠ a ∧ ∃ Er, Γ2 r = some Er ∧ Er.mode.isRoot = true := fun r hra ⟨E0, h0, hrt0⟩ => by
      obtain ⟨E2, hE2, hm2⟩ := h2.get h0; exact ⟨hra, E2, hE2, by rw [hm2]; exact hrt0⟩
    have hnm : ∀ d ∈ argNames Γ args, d.root ≠ a ∧ ∃ Er, Γ2 d.root = some Er ∧ Er.mode.isRoot = true := by
      intro d hd
      obtain ⟨b, hba, hni, hdv, _⟩ := argNames_mem hd
      obtain ⟨fn', hf', hlen, hargs, _⟩ := hc
      obtain ⟨i, hi, rfl⟩ := mem_args hba
      obtain ⟨Eb, hEb, hlb, _⟩ := hargs i (hlen ▸ hi)
      simp only [argE, hEb, Option.getD_some] at hni hdv
      have hrd := List.mem_map_of_mem (f := Dep.root) hdv
      obtain ⟨E0, h0, hrt0⟩ := hw _ Eb hEb hlb (Or.inl hni) _ hrd
      exact key _ (fun he => by rw [he, hEa] at h0; cases h0; rw [hm] at hrt0; cases hrt0) ⟨E0, h0, hrt0⟩
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    simp only [backE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.cons_append, List.mem_cons,
      List.mem_append, or_self] at hd
    rcases hd with rfl | hd
    · exact key _ hne ⟨Er, hEr, hrt⟩
    · exact hnm d hd
  · obtain ⟨E1, h1, hr1⟩ := hE r hr
    obtain ⟨E0, h0, hm0⟩ := hd1.2 r E1 h1
    obtain ⟨E2, h2, hm2⟩ := hdm.get h0
    exact ⟨E2, h2, by rw [hm2, ← hm0]; exact hr1⟩

theorem PushArg.domMode {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (hy : Γ y = some Ey) (hp : PushArg Γ F y Ey t D Γ1) : DomMode Γ Γ1 := by
  cases hp with
  | move _ _ _ => exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | int => exact DomMode.refl Γ
  | slice _ => exact DomMode.refl Γ

theorem RhsT.domMode {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (hr : RhsT Γ F r E Γ1) :
    DomMode Γ Γ1 := by
  cases hr with
  | @moveOwn y Ey hy _ _ _ _ =>
    exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | @moveUp y Ey _ _ _ hy =>
    exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | pop _ _ _ _ _ => exact (DomMode.refl Γ).kill _ _ _
  | remove _ _ _ _ _ _ _ => exact (DomMode.refl Γ).kill _ _ _
  | @splitOff y i E t hy hl ht hcan hyF hds hi_expr hof => exact (DomMode.refl Γ).kill .drop t.holdsView y
  | pair hy _ hpa1 hz _ hpa2 _ => exact (hpa1.domMode hy).trans (hpa2.domMode hz)
  | inl hy _ hpa _ => exact PushArg.domMode hy hpa
  | inr hy _ hpa _ => exact PushArg.domMode hy hpa
  | pack hy _ _ hpa => exact PushArg.domMode hy hpa
  | arcNew hy _ _ _ _ _ _ hpa => exact PushArg.domMode hy hpa
  | @arcNewS _ y Ey hy => exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | lockNew hy _ _ _ _ _ hpa => exact PushArg.domMode hy hpa
  | cellNew hy _ _ _ _ _ hpa => exact PushArg.domMode hy hpa
  | chanSend _ _ _ hy _ _ hpa => exact PushArg.domMode hy hpa
  | lockRestore _ _ _ hy _ _ hpa => exact PushArg.domMode hy hpa
  | @takel y Ey _ _ hy _ _ _ _ _ => exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | @take y Ey _ hy => exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | @takeS y Ey _ hy => exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | @taker y Ey _ _ hy _ _ _ _ _ => exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | @fold y Ey _ hy _ _ _ _ _ _ _ =>
    exact (DomMode.refl Γ |>.kill .replace false y).setE ⟨Ey, hy, rfl⟩
  | _ => exact DomMode.refl Γ

theorem EditArg.domMode {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) : DomMode Γ Γ1 := by
  cases h with
  | push hy _ _ hpa => exact hpa.domMode hy
  | trunc _ => exact DomMode.refl Γ
  | set _ hy _ _ hpa => exact hpa.domMode hy

theorem EditArg.wf {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) (hw : CtxWF Γ) : CtxWF Γ1 := by
  cases h with
  | push hy hly hty hpa => exact (hpa.wf hw hy hly hty).1
  | trunc _ => exact hw
  | set _ hy hly hty hpa => exact (hpa.wf hw hy hly hty).1

/-- What a change of elements stores depends on bound roots. -/
theorem EditArg.roots {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) (hw : CtxWF Γ) :
    ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
  cases h with
  | push hy hly hty hpa => exact (hpa.wf hw hy hly hty).2.2.2
  | trunc _ => intro r hr; cases hr
  | set _ hy hly hty hpa => exact (hpa.wf hw hy hly hty).2.2.2

theorem DomMode.exitScope {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) {x : Var} {r : Var} (hrx : r ≠ x)
    {E : Entry} (hr : Γ0 r = some E) : ∃ E', exitScope x Γ r = some E' ∧ E'.mode = E.mode := by
  obtain ⟨E', h', hm⟩ := h.get hr
  exact ⟨killE .replace false x E', by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h'],
    by rw [killE_mode, hm]⟩

/-- Taking a struct apart keeps the context well-formed. -/
theorem CtxWF.unpair {Γ : Ctx} (h : CtxWF Γ) {y x z : Var} {E : Entry} {a b : Ty} (hy : Γ y = some E)
    (hl : E.live = true) (hm : E.mode.ownSlot = true) (hty : E.ty ≠ .int) (hx : Γ x = none) (hz : Γ z = none)
    (hxz : x ≠ z) :
    CtxWF (A2.setE (A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x (compE E a))
      z (compE E b)) := by
  have hxy : x ≠ y := fun e => by rw [e, hy] at hx; cases hx
  have hzy : z ≠ y := fun e => by rw [e, hy] at hz; cases hz
  have hw1 : CtxWF (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) :=
    h.moveOut hy .replace false
  have hheld : ∀ r ∈ roots E.held, ∃ Er, A2.setE (A2.kill .replace false y Γ) y
      { E with live := false, dtor := false } r = some Er ∧ Er.mode.isRoot = true := by
    intro r hr
    have hn : E.ty ≠ .int ∨ E.mode = .rootb := Or.inl hty
    obtain ⟨Er, hEr, hro⟩ := h y E hy hl hn r (by
      simpa [roots, Entry.vdeps, hm] using hr)
    by_cases hry : r = y
    · subst hry; exact ⟨{ E with live := false, dtor := false }, by simp [A2.setE], Mode.isRoot_of_ownSlot hm⟩
    · obtain ⟨E', h', hro'⟩ := kill_root (e := .replace) (hv := false) (y := y) hEr hro
      exact ⟨E', by simp only [A2.setE, upd_ne _ _ hry]; exact h', hro'⟩
  have hcomp : ∀ (Γ' : Ctx) (t : Ty), (∀ r ∈ roots E.held, ∃ Er, Γ' r = some Er ∧ Er.mode.isRoot = true) →
      (compE E t).live = true → ((compE E t).ty ≠ .int ∨ (compE E t).mode = .rootb) →
      ∀ r ∈ roots (compE E t).vdeps, ∃ Er, Γ' r = some Er ∧ Er.mode.isRoot = true := by
    intro Γ' t hH _ hn r hr
    cases t with
    | int => simp [compE, intE] at hn
    | slice s =>
      simp only [compE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, roots,
        List.map_append, List.mem_append] at hr
      rcases hr with hr | hr <;> exact hH r hr
    | vec s => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | prod a b => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | sum a b => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | fn a => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | arc a => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | rguard a => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | lk a => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | cell a => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | dtor f a => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | mus _ _ => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | mup _ _ => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
    | rv => exact hH r (ownHeld_roots (by simpa [compE, Entry.vdeps, Mode.ownSlot] using hr))
  have hx1 : A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false } x = none := by
    simp [A2.setE, upd_ne _ _ hxy, A2.kill, hx]
  have hw2 := hw1.add hx1 (hcomp _ a hheld)
  have hz2 : A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x (compE E a) z
      = none := by simp [A2.setE, upd_ne _ _ (Ne.symm hxz), upd_ne _ _ hzy, A2.kill, hz]
  have hheld2 : ∀ r ∈ roots E.held, ∃ Er, A2.setE (A2.setE (A2.kill .replace false y Γ) y
      { E with live := false, dtor := false }) x (compE E a) r = some Er ∧ Er.mode.isRoot = true := by
    intro r hr
    obtain ⟨Er, hEr, hro⟩ := hheld r hr
    have hrx : r ≠ x := fun e => by rw [e, hx1] at hEr; cases hEr
    exact ⟨Er, by simp [A2.setE, upd_ne _ _ hrx]; exact hEr, hro⟩
  have hw3 := hw2.add hz2 (hcomp _ b hheld2)
  exact hw3

theorem held_vdeps' {E : Entry} {r : Var} (h : r ∈ roots E.held) : r ∈ roots E.vdeps := by
  simp only [roots, Entry.vdeps, List.map_append, List.mem_append]; exact Or.inr h

theorem allKinds_root {rs : List Var} {d : Dep} (h : d ∈ allKinds rs) : d.root ∈ rs := by
  simp only [allKinds, List.mem_flatMap, List.mem_cons, List.not_mem_nil, or_false] at h
  obtain ⟨r, hr, hd⟩ := h
  rcases hd with rfl | rfl | rfl | rfl | rfl <;> exact hr

/-- What a call through a package returns depends only on roots the
    context after it has. -/
theorem recvRes_roots {Γ Γ1 : Ctx} (h : CtxWF Γ) (hdm : DomMode Γ Γ1) {c : Var} {Ec E : Entry}
    (hc : Γ c = some Ec) (hlc : Ec.live = true) (htc : Ec.ty ≠ .int)
    (hE : ∀ r ∈ roots E.vdeps, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true) :
    ∀ r ∈ roots (recvRes c Ec E).vdeps, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
  have hA : ∀ d ∈ recvDeps c Ec, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.isRoot = true := by
    intro d hd
    have hr := (recvDeps_root hd).1
    rcases List.mem_append.mp hr with hr | hr
    · exact hdm.root (derive_roots h hc hlc (Or.inl htc) .self _ (roots_memDeps hr))
    · exact hdm.root (h c Ec hc hlc (Or.inl htc) _ (held_vdeps' (roots_memDeps hr)))
  intro r hr
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  unfold Entry.vdeps at hd
  rcases List.mem_append.mp hd with hd | hd
  · split at hd
    · simp at hd
    · rename_i hos
      have hos' : E.mode.ownSlot = false := by simpa [recvRes] using hos
      simp only [recvRes] at hd
      rcases List.mem_append.mp hd with hd | hd
      · exact hE _ (List.mem_map_of_mem (f := Dep.root) (by
          simp only [Entry.vdeps, hos', Bool.false_eq_true, ↓reduceIte]
          exact List.mem_append_left _ hd))
      · exact hA d hd
  · simp only [recvRes] at hd
    rcases List.mem_append.mp (ownHeld_sub _ _ _ hd) with hd | hd
    · exact hE _ (List.mem_map_of_mem (f := Dep.root) (by unfold Entry.vdeps; exact List.mem_append_right _ hd))
    · exact hA d hd

/-- AGORA-1174 (item 3): the context a kept call's continuation starts in
    binds what the plain call's does, in the same modes: the kept view is
    a borrow before and after. -/
theorem keptCtx_mode {Γ1 : Ctx} {x sv : Var} {E : Entry} {u : Ty} {G : Entry} (hsvx : sv ≠ x)
    (hG : Γ1 sv = some G) (hGm : G.mode = .bor) {r : Var} {E1 : Entry} (h1 : A2.setE Γ1 x E r = some E1) :
    ∃ E1', upd (A2.setE Γ1 x E) sv (some (ghostE u x)) r = some E1' ∧ E1'.mode = E1.mode := by
  by_cases hrs : r = sv
  · subst hrs; simp only [A2.setE, upd_ne _ _ hsvx, hG, Option.some.injEq] at h1; subst h1
    exact ⟨ghostE u x, by simp, by simp [ghostE, hGm]⟩
  · exact ⟨E1, by simp only [upd_ne _ _ hrs]; exact h1, rfl⟩

/-- ... and it is well formed where the plain call's is: the view is of
    the result, an owner. -/
theorem CtxWF.kept {Γ1 : Ctx} {x sv : Var} {E : Entry} {u : Ty} {G : Entry} (hw : CtxWF (A2.setE Γ1 x E))
    (hsvx : sv ≠ x) (hG : Γ1 sv = some G) (hGm : G.mode = .bor) (hEm : E.mode = .own) :
    CtxWF (upd (A2.setE Γ1 x E) sv (some (ghostE u x))) :=
  hw.setE (x := sv) ⟨G, by simp [A2.setE, upd_ne _ _ hsvx, hG], fun hr => by rw [hGm] at hr; cases hr⟩
    (fun _ _ r hr => by
      simp [ghostE, Entry.vdeps, roots, Mode.ownSlot] at hr; subst hr
      exact Or.inr ⟨Ne.symm hsvx, E, by simp [A2.setE], by simp [hEm, Mode.isRoot]⟩)
    (fun hd => by simp [ghostE] at hd) (fun hd => by simp [ghostE] at hd) (fun hd => by simp [ghostE] at hd)

/-- A frozen binding stays bound, with its mode, through any derivation. -/
theorem StmtT.keepF {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : ∀ r ∈ F, ∀ E, Γ r = some E → ∃ E', Δ r = some E' ∧ E'.mode = E.mode := by
  induction ht with
  | skip => exact fun r _ E h => ⟨E, h, rfl⟩
  | seq _ _ _ iha ihb =>
    intro r hr E h
    obtain ⟨E1, h1, hm1⟩ := iha r hr E h
    obtain ⟨E2, h2, hm2⟩ := ihb r hr E1 h1
    exact ⟨E2, h2, hm2.trans hm1⟩
  | give _ _ _ _ iha ihb =>
    intro r hr E h
    obtain ⟨E1, h1, hm1⟩ := iha r hr E h
    obtain ⟨E2, h2, hm2⟩ := ihb r hr E1 h1
    exact ⟨E2, h2, hm2.trans hm1⟩
  | @letu _ Γ Δ F x t k _ hx hxF _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E2, h2, hm2⟩ := ih r hr E (by simp [A2.setE, upd_ne _ _ hrx, h])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2]⟩
  | @letv _ Γ Γ1 Δ F x r0 k E0 _ hx hxF hrh _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw _ hx hxF hy _ _ _ _ _ hsw _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (ys := y :: zs) (Ey := Ey) (tz := Ty.kprod sw Ey.ty Ez.ty) (H := H) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letki _ Γ Δ F x y k Ey a b _ hx hxF hy _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (ys := [y]) (Ey := Ey) (tz := Ty.ksum b Ey.ty a) (H := []) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letks _ Γ Δ F x y z k Ey Ez u sw _ hx hxF hy _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := keepCtx_rootB (ys := [y]) (Ey := Ey) (tz := Ty.kprod sw Ey.ty (.slice u)) (H := [⟨x, .own⟩]) (hf := !Ey.ty.holdsView) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letak _ Γ Δ F x y k Ey t _ hx hxF _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := arcKeepCtx_root (y := y) (t := t) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw _ hx hxF hy _ _ _ _ _ hsw _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (ys := y :: zs) (Ey := Ey) (tz := .dtor f (Ty.kprod sw Ey.ty Ez.ty)) (H := H) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letcall _ Γ Γ1 Δ F x f args k E0 _ hx hxF hc _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hc.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letcallk _ Γ Γ1 Δ F x f args k E0 j u sv _ hx hxF hc hk _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    obtain ⟨E1, h1, hm1⟩ := hc.domMode.get h
    obtain ⟨E1', h1', hm1'⟩ := keptCtx_mode (u := u) (E := E0) hk.get.2.1 hl (by simp [ghostE])
      (show A2.setE Γ1 x E0 r = some E1 by simp [A2.setE, upd_ne _ _ hrx, h1])
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1' h1'
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1', hm1]⟩
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey E0 _ hx hxF _ _ _ _ _ hrh _ _ _ _ _ _ ihs ihp =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get (show A2.kill .replace false y Γ r =
      some (killE .replace false y E) by simp [A2.kill, h])
    obtain ⟨E2, h2, hm2⟩ := ihs r hr E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    obtain ⟨E3, h3, hm3⟩ := ihp r hr E2 h2
    exact ⟨killE .replace false x E3, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h3],
      by rw [killE_mode, hm3, hm2, hm1, killE_mode]⟩
  | @withLock _ Γ Δ F a x k Ea t _ hx hxF _ _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E2, h2, hm2⟩ := ih r hr E (by simp [A2.setE, upd_ne _ _ hrx, h])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2]⟩
  | @scope _ Γ Δ F x k _ hxF _ _ ih | @scopeD _ Γ Δ F x _ k _ hxF _ _ _ _ _ _ _ _ _ ih
    | @scopeL _ Γ Δ F _ _ x k _ hxF _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E2, h2, hm2⟩ := ih r hr E h
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2]⟩
  | @letd _ Γ Γ1 Δ F x _ r0 k E0 _ _ _ _ hx hxF hrh _ _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @callc _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig _ hx hxF _ _ _ _ _ _ hcT _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hcT.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @callcE _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig b _ hx hxF _ _ _ _ _ _ _ _ _ _ _ _ hcT _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    have hk : (A2.kill .replace false c Γ) r = some (killE .replace false c E) := by simp [A2.kill, h]
    obtain ⟨E1, h1, hm1⟩ := hcT.domMode.get hk
    obtain ⟨E2, h2, hm2⟩ := ih r hr (killE .replace false c E1)
      (by simp [A2.kill, A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, killE_mode, hm1, killE_mode]⟩
  | @rbind _ Γ Δ F p k Ep _ _ _ _ hpF _ _ ih =>
    intro r hr E h
    have hrp : r ≠ p := fun e => hpF (e ▸ hr)
    obtain ⟨E2, h2, hm2⟩ := ih r hr E h
    exact ⟨rerootE p (Ep.path ++ Ep.held) E2, by simp [A2.exitRoot, upd_ne _ _ hrp, h2], by simp [rerootE, hm2]⟩
  | frozen _ _ _ _ ih => exact fun r hr E h => ih r (List.mem_append_left _ hr) E h
  | @assign _ Γ Γ1 F x r0 Ex E0 _ hxF _ hrh _ _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get h
    exact ⟨killE .replace false x E1, by simp [A2.setE, upd_ne _ _ hrx, A2.kill, h1],
      by rw [killE_mode, hm1]⟩
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx _ _ hxF =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (Γ := upd Γ x none) (ys := y :: zs) (Ey := Ey)
      (tz := Ty.kprod sw Ey.ty Ez.ty) (H := H) (upd_same _ _ _) (by rw [upd_ne _ _ hrx]; exact h)
    rw [keepCtx_unbind] at h1
    exact ⟨E1, h1, hm1⟩
  | @assignm _ Γ F x y Ex Ey hx _ _ hxF =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (Γ := upd Γ x none) (ys := [y]) (Ey := Ey)
      (tz := Ey.ty) (H := []) (upd_same _ _ _) (by rw [upd_ne _ _ hrx]; exact h)
    rw [keepCtx_unbind] at h1
    exact ⟨E1, h1, hm1⟩
  | ite _ _ _ _ _ iha _ => exact iha
  | «while» _ _ _ _ => exact fun r _ E h => ⟨E, h, rfl⟩
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D _ _ _ _ hxF hy _ _ _ hpa _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := (hpa.domMode hy).get h
    exact ⟨killE .realloc t.holdsView x E1, by simp [A2.setE, upd_ne _ _ hrx, A2.kill, h1],
      by rw [killE_mode, hm1]⟩
  | insert _ _ _ _ ih => exact ih
  | @free _ Γ F x E0 t _ _ _ _ hxF _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    exact ⟨killE .replace false x E, by simp [A2.setE, upd_ne _ _ hrx, A2.kill, h], by rw [killE_mode]⟩
  | @panic _ Γ Δ F _ _ hdom hmode =>
    intro r _ E h
    have hs := hdom r; rw [h] at hs
    obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hs.symm
    obtain ⟨E0, h0, hm, _⟩ := hmode r E' hE'
    rw [h] at h0; cases h0
    exact ⟨E', hE', hm⟩
  | @letrec _ Γ Γ1 Δ F x f k E0 fn _ hx hxF _ _ _ _ hc _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := hc.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r hr E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | catchR _ hs _ _ hKO _ =>
    intro r hr E h
    obtain ⟨E', h', hm', _⟩ := hKO.1 r E h (fun hsp => hs.spine_F r hsp (List.mem_append_left _ hr))
    exact ⟨E', h', hm'⟩
  | @unpair _ Γ Δ F y x z k E0 a b _ hy _ _ _ hyF _ _ _ hxF hzF _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hry : r ≠ y := fun e => hyF (e ▸ hr)
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    have hrz : r ≠ z := fun e => hzF (e ▸ hr)
    obtain ⟨E2, h2, hm2⟩ := ih r hr (killE .replace false y E)
      (by simp [A2.setE, upd_ne _ _ hrz, upd_ne _ _ hrx, upd_ne _ _ hry, A2.kill, h])
    exact ⟨killE .replace false x (killE .replace false z E2),
      by simp [A2.exitScope, upd_ne _ _ hrx, upd_ne _ _ hrz, A2.kill, h2],
      by rw [killE_mode, killE_mode, hm2, killE_mode]⟩
  | sub hw _ ho ih =>
    intro r hr E h
    obtain ⟨E0, h0, hw0⟩ := hw.get h
    obtain ⟨E1, h1, hm1⟩ := ih r hr E0 h0
    rcases ho with rfl | ho
    · exact ⟨E1, h1, hm1.trans hw0.mode⟩
    · obtain ⟨E2, h2, hw2⟩ := ho.get h1
      exact ⟨E2, h2, hw2.mode.trans (hm1.trans hw0.mode)⟩
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ _ _ _ _ _ hxF harg _ _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := harg.domMode.get h
    obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex1.path) h1
    exact ⟨E2, by simp only [A2.setE, upd_ne _ _ hrx]; exact h2,
      by rcases hE2 with rfl | rfl <;> exact hm1⟩
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ _ _ _ _ _ _ hxF harg _ _ _ _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    obtain ⟨E1, h1, hm1⟩ := harg.domMode.get h
    obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex1.path) h1
    exact ⟨_, by simp only [A2.setE, upd_ne _ _ hrx]; exact holdOn_some h2,
      by split <;> (rcases hE2 with rfl | rfl <;> exact hm1)⟩
  | @takeB _ Γ Δ F x y i k Ex t _ _ hyF _ _ _ _ _ hxF _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    have hry : r ≠ y := fun e => hyF (e ▸ hr)
    obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) h
    obtain ⟨E3, h3, hm3⟩ := ih r hr E2 (by
      simp only [A2.setE, upd_ne _ _ hry, upd_ne _ _ hrx, killThru]; exact h2)
    exact ⟨killE .replace false y E3, by simp [A2.exitScope, upd_ne _ _ hry, A2.kill, h3],
      by rw [killE_mode, hm3]; rcases hE2 with rfl | rfl <;> rfl⟩
  | @takeBV _ Γ Δ F x y i k Ex t _ _ hyF _ _ _ _ _ hxF _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hxF (e ▸ hr)
    have hry : r ≠ y := fun e => hyF (e ▸ hr)
    obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills (.trunc i) Γ Ex.ty Ex.path) h
    obtain ⟨E3, h3, hm3⟩ := ih r hr _ (by
      simp only [A2.setE, upd_ne _ _ hry, upd_ne _ _ hrx, killThruV]; exact holdOn_some h2)
    exact ⟨killE .replace false y E3, by simp [A2.exitScope, upd_ne _ _ hry, A2.kill, h3],
      by rw [killE_mode, hm3]; split <;> (rcases hE2 with rfl | rfl <;> rfl)⟩

  | @exit _ Γ Δ F _ _ _ _ hdom hmode =>
    intro r _ E h
    have hs := hdom r; rw [h] at hs
    obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hs.symm
    obtain ⟨E0, h0, hm, _⟩ := hmode r E' hE'
    rw [h] at h0; cases h0
    exact ⟨E', hE', hm⟩
  | @loop _ Γ Δ F _ _ _ _ _ hdom hmode =>
    intro r _ E h
    have hs := hdom r; rw [h] at hs
    obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hs.symm
    obtain ⟨E0, h0, hm, _⟩ := hmode r E' hE'
    rw [h] at h0; cases h0
    exact ⟨E', hE', hm⟩
  | block _ ih => exact ih
/-- AGORA-937 (B4): a binding none of the statement's killable names stays
    bound, with its mode, through any derivation (`keepF`'s twin: a held
    anchor's root, `AnchoredS`). -/
theorem StmtT.keepKV {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : ∀ r, r ∉ s.killVars → ∀ E, Γ r = some E → ∃ E', Δ r = some E' ∧ E'.mode = E.mode := by
  induction ht with
  | skip => exact fun r _ E h => ⟨E, h, rfl⟩
  | seq _ _ _ iha ihb =>
    intro r hr E h
    obtain ⟨E1, h1, hm1⟩ := iha r (fun h' => hr (by simp [Stmt.killVars, h'])) E h
    obtain ⟨E2, h2, hm2⟩ := ihb r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 h1
    exact ⟨E2, h2, hm2.trans hm1⟩
  | give _ _ _ _ iha ihb =>
    intro r hr E h
    obtain ⟨E1, h1, hm1⟩ := iha r (fun h' => hr (by simp [Stmt.killVars, h'])) E h
    obtain ⟨E2, h2, hm2⟩ := ihb r (fun h' => hr (by
      simp only [Stmt.killVars, List.mem_cons, List.not_mem_nil, or_false] at h'
      rcases h' with rfl | rfl <;> simp [Stmt.killVars])) E1 h1
    exact ⟨E2, h2, hm2.trans hm1⟩
  | @letu _ Γ Δ F x t k _ hx hxF _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E (by simp [A2.setE, upd_ne _ _ hrx, h])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2]⟩
  | @letv _ Γ Γ1 Δ F x r0 k E0 _ hx hxF hrh _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw _ hx hxF hy _ _ _ _ _ hsw _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (ys := y :: zs) (Ey := Ey) (tz := Ty.kprod sw Ey.ty Ez.ty) (H := H) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letki _ Γ Δ F x y k Ey a b _ hx hxF hy _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (ys := [y]) (Ey := Ey) (tz := Ty.ksum b Ey.ty a) (H := []) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letks _ Γ Δ F x y z k Ey Ez u sw _ hx hxF hy _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := keepCtx_rootB (ys := [y]) (Ey := Ey) (tz := Ty.kprod sw Ey.ty (.slice u)) (H := [⟨x, .own⟩]) (hf := !Ey.ty.holdsView) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letak _ Γ Δ F x y k Ey t _ hx hxF _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := arcKeepCtx_root (y := y) (t := t) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw _ hx hxF hy _ _ _ _ _ hsw _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (ys := y :: zs) (Ey := Ey) (tz := .dtor f (Ty.kprod sw Ey.ty Ez.ty)) (H := H) hx h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 h1
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letcall _ Γ Γ1 Δ F x f args k E0 _ hx hxF hc _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hc.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @letcallk _ Γ Γ1 Δ F x f args k E0 j u sv _ hx hxF hc hk _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    obtain ⟨E1, h1, hm1⟩ := hc.domMode.get h
    obtain ⟨E1', h1', hm1'⟩ := keptCtx_mode (u := u) (E := E0) hk.get.2.1 hl (by simp [ghostE])
      (show A2.setE Γ1 x E0 r = some E1 by simp [A2.setE, upd_ne _ _ hrx, h1])
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1' h1'
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1', hm1]⟩
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey E0 _ hx hxF _ _ _ _ _ hrh _ _ _ _ _ _ ihs ihp =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get (show A2.kill .replace false y Γ r =
      some (killE .replace false y E) by simp [A2.kill, h])
    obtain ⟨E2, h2, hm2⟩ := ihs r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    obtain ⟨E3, h3, hm3⟩ := ihp r (fun h' => hr (by
      simp only [Stmt.killVars, List.mem_cons, List.not_mem_nil, or_false] at h'
      rcases h' with rfl | rfl <;> simp [Stmt.killVars])) E2 h2
    exact ⟨killE .replace false x E3, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h3],
      by rw [killE_mode, hm3, hm2, hm1, killE_mode]⟩
  | @withLock _ Γ Δ F a x k Ea t _ hx hxF _ _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E (by simp [A2.setE, upd_ne _ _ hrx, h])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2]⟩
  | @scope _ Γ Δ F x k _ hxF _ _ ih | @scopeD _ Γ Δ F x _ k _ hxF _ _ _ _ _ _ _ _ _ ih
    | @scopeL _ Γ Δ F _ _ x k _ hxF _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E h
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2]⟩
  | @letd _ Γ Γ1 Δ F x _ r0 k E0 _ _ _ _ hx hxF hrh _ _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @callc _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig _ hx hxF _ _ _ _ _ _ hcT _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hcT.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | @callcE _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig b _ hx hxF _ _ _ _ _ _ _ _ _ _ _ _ hcT _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    have hk : (A2.kill .replace false c Γ) r = some (killE .replace false c E) := by simp [A2.kill, h]
    obtain ⟨E1, h1, hm1⟩ := hcT.domMode.get hk
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) (killE .replace false c E1)
      (by simp [A2.kill, A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, killE_mode, hm1, killE_mode]⟩
  | @rbind _ Γ Δ F p k Ep _ _ _ _ hpF _ _ ih =>
    intro r hr E h
    have hrp : r ≠ p := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E h
    exact ⟨rerootE p (Ep.path ++ Ep.held) E2, by simp [A2.exitRoot, upd_ne _ _ hrp, h2], by simp [rerootE, hm2]⟩
  | frozen _ _ _ _ ih => exact ih
  | @assign _ Γ Γ1 F x r0 Ex E0 _ hxF _ hrh _ _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hrh.domMode.get h
    exact ⟨killE .replace false x E1, by simp [A2.setE, upd_ne _ _ hrx, A2.kill, h1],
      by rw [killE_mode, hm1]⟩
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx _ _ hxF =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (Γ := upd Γ x none) (ys := y :: zs) (Ey := Ey)
      (tz := Ty.kprod sw Ey.ty Ez.ty) (H := H) (upd_same _ _ _) (by rw [upd_ne _ _ hrx]; exact h)
    rw [keepCtx_unbind] at h1
    exact ⟨E1, h1, hm1⟩
  | @assignm _ Γ F x y Ex Ey hx _ _ hxF =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := keepCtx_root (Γ := upd Γ x none) (ys := [y]) (Ey := Ey)
      (tz := Ey.ty) (H := []) (upd_same _ _ _) (by rw [upd_ne _ _ hrx]; exact h)
    rw [keepCtx_unbind] at h1
    exact ⟨E1, h1, hm1⟩
  | ite _ _ _ _ _ iha _ => exact fun r hr => iha r (fun h' => hr (by simp [Stmt.killVars, h']))
  | «while» _ _ _ _ => exact fun r _ E h => ⟨E, h, rfl⟩
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D _ _ _ _ hxF hy _ _ _ hpa _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := (hpa.domMode hy).get h
    exact ⟨killE .realloc t.holdsView x E1, by simp [A2.setE, upd_ne _ _ hrx, A2.kill, h1],
      by rw [killE_mode, hm1]⟩
  | insert _ _ _ _ ih => exact fun r hr => ih r (fun h' => hr (by
      simp only [Stmt.killVars, List.mem_cons, List.not_mem_nil, or_false] at h'
      rcases h' with rfl | rfl <;> simp [Stmt.killVars]))
  | @free _ Γ F x E0 t _ _ _ _ hxF _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    exact ⟨killE .replace false x E, by simp [A2.setE, upd_ne _ _ hrx, A2.kill, h], by rw [killE_mode]⟩
  | @panic _ Γ Δ F _ _ hdom hmode =>
    intro r _ E h
    have hs := hdom r; rw [h] at hs
    obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hs.symm
    obtain ⟨E0, h0, hm, _⟩ := hmode r E' hE'
    rw [h] at h0; cases h0
    exact ⟨E', hE', hm⟩
  | @letrec _ Γ Γ1 Δ F x f k E0 fn _ hx hxF _ _ _ _ hc _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := hc.domMode.get h
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E1 (by simp [A2.setE, upd_ne _ _ hrx, h1])
    exact ⟨killE .replace false x E2, by simp [A2.exitScope, upd_ne _ _ hrx, A2.kill, h2],
      by rw [killE_mode, hm2, hm1]⟩
  | catchR _ hs _ _ hKO _ =>
    intro r hr E h
    obtain ⟨E', h', hm', _⟩ := hKO.1 r E h (fun hsp => hr (by
      simp only [Stmt.killVars, List.mem_cons]; exact Or.inr (Stmt.spine_sub_killVars _ _ hsp)))
    exact ⟨E', h', hm'⟩
  | @unpair _ Γ Δ F y x z k E0 a b _ hy _ _ _ hyF _ _ _ hxF hzF _ _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hry : r ≠ y := fun e => hr (by simp [Stmt.killVars, e])
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    have hrz : r ≠ z := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hm2⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) (killE .replace false y E)
      (by simp [A2.setE, upd_ne _ _ hrz, upd_ne _ _ hrx, upd_ne _ _ hry, A2.kill, h])
    exact ⟨killE .replace false x (killE .replace false z E2),
      by simp [A2.exitScope, upd_ne _ _ hrx, upd_ne _ _ hrz, A2.kill, h2],
      by rw [killE_mode, killE_mode, hm2, killE_mode]⟩
  | sub hw _ ho ih =>
    intro r hr E h
    obtain ⟨E0, h0, hw0⟩ := hw.get h
    obtain ⟨E1, h1, hm1⟩ := ih r hr E0 h0
    rcases ho with rfl | ho
    · exact ⟨E1, h1, hm1.trans hw0.mode⟩
    · obtain ⟨E2, h2, hw2⟩ := ho.get h1
      exact ⟨E2, h2, hw2.mode.trans (hm1.trans hw0.mode)⟩
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ _ _ _ _ _ hxF harg _ _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := harg.domMode.get h
    obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex1.path) h1
    exact ⟨E2, by simp only [A2.setE, upd_ne _ _ hrx]; exact h2,
      by rcases hE2 with rfl | rfl <;> exact hm1⟩
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ _ _ _ _ _ _ hxF harg _ _ _ _ _ _ =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E1, h1, hm1⟩ := harg.domMode.get h
    obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex1.path) h1
    exact ⟨_, by simp only [A2.setE, upd_ne _ _ hrx]; exact holdOn_some h2,
      by split <;> (rcases hE2 with rfl | rfl <;> exact hm1)⟩
  | @takeB _ Γ Δ F x y i k Ex t _ _ hyF _ _ _ _ _ hxF _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    have hry : r ≠ y := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) h
    obtain ⟨E3, h3, hm3⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) E2 (by
      simp only [A2.setE, upd_ne _ _ hry, upd_ne _ _ hrx, killThru]; exact h2)
    exact ⟨killE .replace false y E3, by simp [A2.exitScope, upd_ne _ _ hry, A2.kill, h3],
      by rw [killE_mode, hm3]; rcases hE2 with rfl | rfl <;> rfl⟩
  | @takeBV _ Γ Δ F x y i k Ex t _ _ hyF _ _ _ _ _ hxF _ _ _ _ _ _ _ ih =>
    intro r hr E h
    have hrx : r ≠ x := fun e => hr (by simp [Stmt.killVars, e])
    have hry : r ≠ y := fun e => hr (by simp [Stmt.killVars, e])
    obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills (.trunc i) Γ Ex.ty Ex.path) h
    obtain ⟨E3, h3, hm3⟩ := ih r (fun h' => hr (by simp [Stmt.killVars, h'])) _ (by
      simp only [A2.setE, upd_ne _ _ hry, upd_ne _ _ hrx, killThruV]; exact holdOn_some h2)
    exact ⟨killE .replace false y E3, by simp [A2.exitScope, upd_ne _ _ hry, A2.kill, h3],
      by rw [killE_mode, hm3]; split <;> (rcases hE2 with rfl | rfl <;> rfl)⟩

  | @exit _ Γ Δ F _ _ _ _ hdom hmode =>
    intro r _ E h
    have hs := hdom r; rw [h] at hs
    obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hs.symm
    obtain ⟨E0, h0, hm, _⟩ := hmode r E' hE'
    rw [h] at h0; cases h0
    exact ⟨E', hE', hm⟩
  | @loop _ Γ Δ F _ _ _ _ _ hdom hmode =>
    intro r _ E h
    have hs := hdom r; rw [h] at hs
    obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hs.symm
    obtain ⟨E0, h0, hm, _⟩ := hmode r E' hE'
    rw [h] at h0; cases h0
    exact ⟨E', hE', hm⟩
  | block _ ih => exact ih
/-- `takeB`'s truncation alone, before `y` is bound (AGORA-937, item 3). -/
theorem takeB_ctxWF0 {Γ : Ctx} (h : CtxWF Γ) {x : Var} {i : Expr} {Ex : Entry}
    (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) :
    CtxWF (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) := by
    have hk := h.killNames (thruDeps (.trunc i) Γ Ex.ty Ex.path)
    obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) hx
    have hroot : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
        r ≠ x ∧ ∃ E2, killNames (thruDeps (.trunc i) Γ Ex.ty Ex.path) Γ r = some E2 ∧ E2.mode.isRoot = true := by
      rintro r ⟨Er, hEr, hro⟩
      have hrx : r ≠ x := fun e => by subst e; rw [hx] at hEr; cases hEr; rw [hmx] at hro; cases hro
      obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) hEr
      exact ⟨hrx, E2, h2, by rcases hE2 with rfl | rfl <;> exact hro⟩
    exact hk.setE ⟨E', hE', fun hro => by rcases hE'c with rfl | rfl <;> exact hro⟩
      (fun _ hn r hr => Or.inr (hroot r (h x Ex hx hl hn r hr)))
      (fun _ hos => by rw [hmx] at hos; cases hos)
      (fun ha => h.arm x Ex hx ha) (fun hd => h.view x Ex hx hd)

/-- AGORA-889: the context a move-out through a borrow gives its body:
    `editB`'s truncation, then `y` bound to what moved out. -/
theorem takeB_ctxWF {Γ : Ctx} (h : CtxWF Γ) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty}
    (hy : Γ y = none) (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true)
    (hty : Ex.ty = .vec t) :
    CtxWF (A2.setE (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) y (compE Ex t)) := by
    have hk := h.killNames (thruDeps (.trunc i) Γ Ex.ty Ex.path)
    obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) hx
    have hroot : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
        r ≠ x ∧ ∃ E2, killNames (thruDeps (.trunc i) Γ Ex.ty Ex.path) Γ r = some E2 ∧ E2.mode.isRoot = true := by
      rintro r ⟨Er, hEr, hro⟩
      have hrx : r ≠ x := fun e => by subst e; rw [hx] at hEr; cases hEr; rw [hmx] at hro; cases hro
      obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) hEr
      exact ⟨hrx, E2, h2, by rcases hE2 with rfl | rfl <;> exact hro⟩
    have h1 : CtxWF (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) :=
      hk.setE ⟨E', hE', fun hro => by rcases hE'c with rfl | rfl <;> exact hro⟩
        (fun _ hn r hr => Or.inr (hroot r (h x Ex hx hl hn r hr)))
        (fun _ hos => by rw [hmx] at hos; cases hos)
        (fun ha => h.arm x Ex hx ha) (fun hd => h.view x Ex hx hd)
    have hy1 : (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) y = none := by
      have hyx : y ≠ x := fun e => by rw [e, hx] at hy; cases hy
      simp only [A2.setE, upd_ne _ _ hyx, killThru]
      exact killNames_none hy _
    have hnint : Ex.ty ≠ .int := by rw [hty]; simp
    have hE : (compE Ex t).live = true → ((compE Ex t).ty ≠ .int ∨ (compE Ex t).mode = .rootb) →
        ∀ r ∈ roots (compE Ex t).vdeps, ∃ Er, (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) r = some Er ∧
          Er.mode.isRoot = true := by
      intro _ _ r hr
      obtain ⟨dd, hdd, rfl⟩ := List.mem_map.mp hr
      have hd' := compE_vdeps_sub Ex t dd hdd
      obtain ⟨hrx, E2, h2, hro⟩ := hroot dd.root (h x Ex hx hl (Or.inl hnint) dd.root
        (List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ hd')))
      exact ⟨E2, by simp only [A2.setE, upd_ne _ _ hrx, killThru]; exact h2, hro⟩
    exact h1.add hy1 hE

/-- AGORA-897: the same for an element type that holds views: `editBV`'s
    truncation, then `y` bound to what moved out. -/
theorem takeBV_ctxWF {Γ : Ctx} (h : CtxWF Γ) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty}
    (hy : Γ y = none) (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true)
    (hty : Ex.ty = .vec t) :
    CtxWF (A2.setE (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) y (compE Ex t)) := by
    have hk : CtxWF (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) :=
      (h.killHv (thruKills (.trunc i) Γ Ex.ty Ex.path)).holdOn fun r hr => by simp [roots] at hr
    obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills (.trunc i) Γ Ex.ty Ex.path) hx
    have hroot : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
        r ≠ x ∧ ∃ E2, holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ) r = some E2 ∧
          E2.mode.isRoot = true := by
      rintro r ⟨Er, hEr, hro⟩
      have hrx : r ≠ x := fun e => by subst e; rw [hx] at hEr; cases hEr; rw [hmx] at hro; cases hro
      obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills (.trunc i) Γ Ex.ty Ex.path) hEr
      exact ⟨hrx, _, holdOn_some h2, by split <;> (rcases hE2 with rfl | rfl <;> exact hro)⟩
    have h1 : CtxWF (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) :=
      hk.setE ⟨_, holdOn_some hE', fun hro => by
          revert hro; split <;> (rcases hE'c with rfl | rfl <;> exact id)⟩
        (fun _ hn r hr => Or.inr (hroot r (h x Ex hx hl hn r hr)))
        (fun _ hos => by rw [hmx] at hos; cases hos)
        (fun ha => h.arm x Ex hx ha) (fun hd => h.view x Ex hx hd)
    have hy1 : (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) y = none := by
      have hyx : y ≠ x := fun e => by rw [e, hx] at hy; cases hy
      simp only [A2.setE, upd_ne _ _ hyx]
      exact holdOn_none (killHv_none hy _)
    have hnint : Ex.ty ≠ .int := by rw [hty]; simp
    have hE : (compE Ex t).live = true → ((compE Ex t).ty ≠ .int ∨ (compE Ex t).mode = .rootb) →
        ∀ r ∈ roots (compE Ex t).vdeps, ∃ Er, (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) r = some Er ∧
          Er.mode.isRoot = true := by
      intro _ _ r hr
      obtain ⟨dd, hdd, rfl⟩ := List.mem_map.mp hr
      have hd' := compE_vdeps_sub Ex t dd hdd
      obtain ⟨hrx, E2, h2, hro⟩ := hroot dd.root (h x Ex hx hl (Or.inl hnint) dd.root
        (List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ hd')))
      exact ⟨E2, by simp only [A2.setE, upd_ne _ _ hrx]; exact h2, hro⟩
    exact h1.add hy1 hE

/-- Every rule keeps a well-formed context well-formed. -/
theorem StmtT.wf {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : CtxWF Γ → CtxWF Δ := by
  induction ht with
  | skip => exact id
  | seq _ _ _ iha ihb => exact fun h => ihb (iha h)
  | give _ _ _ _ iha ihb => exact fun h => ihb (iha h)
  | @letu _ Γ Δ F x t k _ hx _ _ _ _ _ hpx ih =>
    intro h
    exact (ih (h.add hx (fun hl => by simp at hl))).exitScope x hpx.2.2
  | @letv _ Γ Γ1 Δ F x r k E _ hx _ hr _ hpx _ ih =>
    intro h
    obtain ⟨hw1, hdom, _, hE⟩ := hr.wf h
    have hx1 : Γ1 x = none := by have := hdom x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact (ih ((hw1.add hx1 hE (fun hd => absurd hd (by simp [hr.dtor_false.2]))
      (fun ha => absurd ha (by simp [hr.dtor_false.1])) (fun hd => absurd hd (by simp [hr.dtor_false.2]))).bindE r)).exitScope
      x hpx.2.2
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw _ hx _ _ _ _ _ _ hH hsw _ hpx ih =>
    intro h
    exact (ih (h.keep hx hH)).exitScope x hpx.2.2
  | @letki _ Γ Δ F x y k Ey a b _ hx _ _ _ _ _ _ hH _ hpx ih =>
    intro h
    exact (ih (h.keep hx (by simpa using hH))).exitScope x hpx.2.2
  | @letks _ Γ Δ F x y z k Ey Ez u sw _ hx _ _ _ _ _ _ hH _ hpx ih =>
    intro h
    exact (ih (h.keepSelf hx hH)).exitScope x hpx.2.2
  | @letak _ Γ Δ F x y k Ey t _ hx _ _ _ _ _ _ _ _ hpx ih =>
    intro h
    exact (ih (h.arcKeep hx)).exitScope x hpx.2.2
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw _ hx _ _ _ _ _ _ hH hsw _ _ _ _ hpx _ ih =>
    intro h
    exact (ih (h.keep hx hH)).exitScope x hpx.2.2
  | @letcall _ Γ Γ1 Δ F x f args k E _ hx _ hc _ hpx _ _ ih =>
    intro h
    obtain ⟨hw1, hdm, hE⟩ := hc.wf hP h
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact (ih (hw1.add hx1 (fun _ _ => hE) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
      (fun ha => absurd ha (by simp [hc.dtor_false.1])) (fun hd => absurd hd (by simp [hc.dtor_false.2])))).exitScope
      x hpx.2.2
  | @letcallk _ Γ Γ1 Δ F x f args k E j u sv _ hx _ hc hk _ hpx _ ih =>
    intro h
    obtain ⟨hw1, hdm, hE⟩ := hc.wf hP h
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    exact (ih ((hw1.add hx1 (fun _ _ => hE) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
      (fun ha => absurd ha (by simp [hc.dtor_false.1])) (fun hd => absurd hd (by simp [hc.dtor_false.2]))).kept
      hk.get.2.1 hl (by simp [ghostE]) (hc.kept_res hk))).exitScope x hpx.2.2
  | scope _ _ _ hpx ih => exact fun h => (ih h).exitScope _ hpx.2.2
  | scopeL _ _ _ hpx _ _ _ _ _ ih => exact fun h => (ih h).exitScope _ hpx.2.2
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey E _ hx _ _ _ _ _ _ hr _ _ _ hpx _ _ ihs ihp =>
    intro h
    obtain ⟨hw1, hdom, _, hE⟩ := hr.wf (h.kill .replace false y)
    have hx1 : Γ1 x = none := by
      have := hdom x; simp only [A2.kill, hx, Option.map_none] at this; cases h' : Γ1 x <;> simp_all
    exact (ihp (ihs (hw1.add hx1 hE (fun hd => absurd hd (by simp [hr.dtor_false.2]))
      (fun ha => absurd ha (by simp [hr.dtor_false.1])) (fun hd => absurd hd (by simp [hr.dtor_false.2]))))).exitScope
      x hpx.2.2
  | @withLock _ Γ Δ F a x k Ea t _ hx _ _ _ _ _ hpx _ _ _ _ ih =>
    intro h
    exact (ih (h.add hx (fun _ _ r hr => by simp [roots] at hr) (fun hd => absurd hd (by simp))
      (fun ha => absurd ha (by simp)) (fun hd => absurd hd (by simp)))).exitScope x hpx.2.2
  | scopeD _ _ _ hpx _ _ _ _ _ _ _ ih => exact fun h => (ih h).exitScope _ hpx.2.2
  | @letd _ Γ Γ1 Δ F x f r k E t H τ _ hx _ hr hmo hty hstr _ _ hH _ hpx _ ih =>
    intro h
    obtain ⟨hw1, hdom, _, hE⟩ := hr.wf h
    have hx1 : Γ1 x = none := by have := hdom x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    -- the armed binding views what `letd` records: bound roots
    have hos : E.mode.ownSlot = true := by rw [hmo]; rfl
    have hv1 : (Entry.arm { E with ty := τ, held := H }).vdeps = H := by
      simp [Entry.vdeps, Entry.arm, hos]
    -- (A2-drop.3a: a struct or an enum, or its destructor type: no integer)
    have hne : E.ty ≠ .int := hty.ne_int hstr
    have hroot := hH.root hmo (hE hr.out.2 (Or.inl hne))
    exact (ih (hw1.add hx1 (E := Entry.arm { E with ty := τ, held := H })
      (fun _ _ r hr' => by
        rw [hv1] at hr'; obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr'; exact hroot d hd)
      (fun _ _ _ d hd _ => by rw [hv1] at hd; exact hroot d hd)
      (fun h => h) (fun h => by simp only [Entry.arm, Ty.dtorViews, Bool.and_eq_true] at h; exact h.2)
      )).exitScope x hpx.2.2
  | @callc _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig _ hx _ hc htc _ _ _ _ hcT _ _ hpx _ _ ih =>
    intro h
    obtain ⟨hw1, hdm, hE⟩ := hcT.wf hP h
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hlc : Ec.live = true := by
      obtain ⟨fn, _, hlen, hargs, _⟩ := hcT
      obtain ⟨Ea, hEa, hl, _⟩ := hargs 0 (by rw [← hlen]; simp)
      simp only [List.getD_cons_zero] at hEa; rw [hc] at hEa; cases hEa; exact hl
    exact (ih (hw1.add hx1 (fun _ _ => recvRes_roots h hdm hc hlc (fun h => by rw [h] at htc; cases htc) hE)
      (fun hd => absurd hd (by simp [hcT.dtor_false.2]))
      (fun ha => absurd ha (by simp [hcT.dtor_false.1])) (fun hd => absurd hd (by simp [hcT.dtor_false.2])))).exitScope
      x hpx.2.2
  | @callcE _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig b _ hx _ _ _ _ _ _ _ _ _ _ _ _ _ hcT _ hpx _ _ _ _ ih =>
    intro h
    obtain ⟨hw1, hdm, hE⟩ := hcT.wf hP (h.kill _ _ _)
    have hx1 : Γ1 x = none := by
      have := hdm.1 x; simp only [A2.kill, hx, Option.map_none, Option.isSome_none] at this
      cases h' : Γ1 x <;> simp_all
    exact (ih ((hw1.add hx1 (fun _ _ => hE)
      (fun hd => absurd hd (by simp [hcT.dtor_false.2]))
      (fun ha => absurd ha (by simp [hcT.dtor_false.1])) (fun hd => absurd hd (by simp [hcT.dtor_false.2]))).kill
        _ _ _)).exitScope x hpx.2.2
  | @rbind _ Γ Δ F p k E hp hm hl hroots hpF hk hrr ih =>
    intro h
    have hos : E.mode.ownSlot = false := by rw [hm]; rfl
    refine (ih h).exitRoot p (E.path ++ E.held) fun d hd => ?_
    have hdv : d.root ∈ roots E.vdeps := by
      simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
      exact ⟨d, hd, rfl⟩
    have hdv' : d ∈ E.vdeps := by simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]; exact hd
    by_cases hb : d.kind.bound = .none
    · rcases hroots d hdv' hb with hF | _
      · refine ⟨fun e => hpF (e ▸ hF), ?_⟩
        obtain ⟨Er, hEr, hro⟩ := h p E hp hl (Or.inr hm) d.root hdv
        obtain ⟨E', h', hm'⟩ := hk.keepF d.root hF Er hEr
        exact ⟨E', h', by rw [hm']; exact hro⟩
      · -- a held anchor's root is none of the body's killable names, so it
        -- stays bound (`keepKV`), and is not `p`
        rename_i hH
        obtain ⟨_, hv, _⟩ := hH
        refine ⟨fun e => hv (by rw [e]; exact List.mem_cons_self), ?_⟩
        obtain ⟨Er, hEr, hro⟩ := h p E hp hl (Or.inr hm) d.root hdv
        obtain ⟨E', h', hm'⟩ := hk.keepKV d.root (fun h' => hv (List.mem_cons_of_mem _ h')) Er hEr
        exact ⟨E', h', by rw [hm']; exact hro⟩
    · exact hrr d hdv' hb
  | frozen _ _ _ _ ih => exact ih
  | @assign _ Γ Γ1 F x r Ex E hx _ hmodes hr _ hxd _ _ =>
    intro h
    obtain ⟨hw1, hdom, hmode, hE⟩ := hr.wf h
    have hos : Ex.mode.ownSlot = E.mode.ownSlot := by
      rcases hmodes with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> rw [h1, h2] <;> rfl
    have hsome : (A2.kill .replace false x Γ1 x).isSome := by rw [kill_dom, hdom, hx]; rfl
    obtain ⟨Ex1, hEx1⟩ := Option.isSome_iff_exists.mp hsome
    -- S2b: an owner moved in holds what was rooted at its old owner as rooted at `x`
    refine CtxWF.bindEM ?_ (fun hmo => by
      rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h2⟩
      · simp [h1, Mode.ownSlot]
      · simp [h1, Mode.ownSlot]
      · rw [hmo] at h2; cases h2) r
    refine (hw1.kill .replace false x).setE ⟨Ex1, hEx1, fun hro => ?_⟩ (fun hl hn r hr' => Or.inr ?_)
      (fun hd => absurd hd (by simp [hr.dtor_false.2])) (fun ha => absurd ha (by simp [hr.dtor_false.1]))
      (fun hd => absurd hd (by simp [hr.dtor_false.2]))
    · obtain ⟨E1, h1, hm1, _⟩ := kill_cmode hEx1
      obtain ⟨E0, h0, hm0⟩ := hmode x E1 h1
      rw [hx] at h0; cases h0
      show Ex.mode.isRoot = true
      rw [← hm0, ← hm1]; exact hro
    · have hvd : ({ E with mode := Ex.mode } : Entry).vdeps = E.vdeps := by simp [Entry.vdeps, hos]
      rw [hvd] at hr'
      have hn' : E.ty ≠ .int ∨ E.mode = .rootb := by
        rcases hn with h' | h'
        · exact Or.inl h'
        · simp at h'; rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ <;> rw [h1] at h' <;> cases h'
      obtain ⟨Er, hEr, hro⟩ := hE hl hn' r hr'
      exact ⟨fun h => hxd (h ▸ hr'), kill_root hEr hro⟩
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx hxl _ _ _ _ _ hxn hxe hy hys hz hzl hzk hH =>
    intro h
    obtain ⟨_, _, _, hxH⟩ := assignk_ne hx hxl hxn hy hys hz hzl hzk
    have h0 : CtxWF (upd Γ x none) := unbind_of_exit hxn (h.exitScope x hxe.2.2)
    have := h0.keep (ys := y :: zs) (tz := Ty.kprod sw Ey.ty Ez.ty) (upd_same _ _ _) (hH.unbind hxH)
    rwa [keepCtx_unbind] at this
  | @assignm _ Γ F x y Ex Ey hx hxl _ _ _ _ _ hxn hxe hy hys hH =>
    intro h
    obtain ⟨_, _, hxH⟩ := assignm_ne hx hxl hxn hy hys
    have h0 : CtxWF (upd Γ x none) := unbind_of_exit hxn (h.exitScope x hxe.2.2)
    have := h0.keep (ys := [y]) (tz := Ey.ty) (upd_same _ _ _) (((show KeepH Γ [y] (Ey.held ++ []) by rw [List.append_nil]; exact hH).unbind hxH))
    rwa [keepCtx_unbind] at this
  | ite _ _ _ _ _ iha _ => exact iha
  | «while» _ _ _ _ => exact id
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D hx hl hty hcan hxF hy hly htyy hyx hpa hxD hx1 hl1 _ hdb =>
    intro h
    have hdm := hpa.domMode hy
    -- the context after taking the value, the entry of `x` in it, and what `D` depends on
    have pre : CtxWF Γ1 ∧ Ex1.ty = Ex.ty ∧ (∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true) ∧
        Ex1.dbind = Ex.dbind := by
      cases hpa with
      | @move s ho hm hyF _ =>
        have hxy : x ≠ y := fun e => hyx e.symm
        simp only [A2.setE, upd_ne _ _ hxy, A2.kill, hx, Option.map_some, Option.some.injEq] at hx1
        subst hx1
        refine ⟨h.moveOut hy .replace false, killE_ty .., ?_, killE_dbind ..⟩
        intro r hr
        have hn : Ey.ty ≠ .int ∨ Ey.mode = .rootb :=
          Or.inl (fun h' => by rw [htyy] at h'; rw [h'] at ho; cases ho)
        exact hdm.root (h y Ey hy hly hn r (by
          simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at hr ⊢; exact Or.inr hr))
      | int => exact ⟨h, by rw [hx] at hx1; cases hx1; rfl, fun r hr => by simp [roots] at hr,
          by rw [hx] at hx1; cases hx1; rfl⟩
      | @slice s hm =>
        refine ⟨h, by rw [hx] at hx1; cases hx1; rfl, ?_, by rw [hx] at hx1; cases hx1; rfl⟩
        have hn : Ey.ty ≠ .int ∨ Ey.mode = .rootb := Or.inl (by rw [htyy]; simp)
        refine wf_append (derive_roots h hy hly hn _) ?_
        intro r hr
        exact h y Ey hy hly hn r (by
          simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at hr ⊢; exact Or.inr hr)
    obtain ⟨hw1, hty1, hD, hdb1⟩ := pre
    have hroot : Ex1.mode.isRoot = true := by
      obtain ⟨E0, h0, hm0⟩ := hdm.2 x Ex1 hx1
      rw [hx] at h0; cases h0
      rw [hm0]; rcases hcan with h' | ⟨b, h', _⟩ <;> rw [h'] <;> rfl
    have hos : Ex1.mode.ownSlot = true := by
      obtain ⟨E0, h0, hm0⟩ := hdm.2 x Ex1 hx1
      rw [hx] at h0; cases h0
      rw [hm0]; rcases hcan with h' | ⟨b, h', _⟩ <;> rw [h'] <;> rfl
    have hnint : Ex1.ty ≠ .int := by rw [hty1, hty]; simp
    -- S2b: a moved element's dependencies on `y` re-rooted at the container
    refine CtxWF.pushE (E := { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView }) ?_ hos y Ey
    refine (hw1.kill .realloc t.holdsView x).setE ⟨killE .realloc t.holdsView x Ex1,
      by simp [A2.kill, hx1], fun _ => hroot⟩ (fun hl' hn r hr => ?_) (fun hd _ _ d hdd hnm => ?_)
      (fun ha => hw1.arm x Ex1 hx1 ha) (fun hd => hw1.view x Ex1 hx1 hd)
    · by_cases hrx : r = x
      · exact Or.inl ⟨hrx, hroot⟩
      · refine Or.inr ⟨hrx, ?_⟩
        simp only [roots, Entry.vdeps, hos, ↓reduceIte, List.nil_append, List.map_append,
          List.mem_append] at hr
        rcases hr with hr | hr
        · obtain ⟨Er, hEr, hro⟩ := hw1 x Ex1 hx1 hl1 (Or.inl hnint) r (by
            simp [roots, Entry.vdeps, hos, hr])
          exact kill_root hEr hro
        · obtain ⟨Er, hEr, hro⟩ := hD r (ownHeld_roots hr)
          exact kill_root hEr hro
    · -- A2-drop.2: a binding `letd` made takes only values whose views it holds
      -- already (Agora #782)
      by_cases hrx : d.root = x
      · exact Or.inl ⟨hrx, hroot⟩
      · refine Or.inr ⟨hrx, ?_⟩
        -- (Agora #782: what it gains is of roots it views already)
        have hdd1 : d ∈ Ex1.vdeps := by
          have hdd' : d ∈ Ex1.vdeps ++ ownHeld true t D := by
            simpa [Entry.vdeps, List.append_assoc] using hdd
          rcases List.mem_append.mp hdd' with h' | h'
          · exact h'
          · simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append]; exact hdb hd h'
        obtain ⟨Er, hEr, hro⟩ := hw1.dtor x Ex1 hx1 hd hos (Or.inl hnint) d hdd1 hnm
        exact kill_root hEr hro
  | insert _ _ _ _ ih => exact ih
  | @free _ Γ F x E t hx hl hm hty hxF _ =>
    intro h
    exact h.moveOut hx .replace false
  | panic hwf _ _ _ _ => exact fun _ => hwf
  | @letrec _ Γ Γ1 Δ F x f k E fn _ hx _ _ _ _ _ hc _ hpx ih =>
    intro h
    obtain ⟨hw1, hdm, hE⟩ := hc.wf hP h
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact (ih (hw1.add hx1 (fun _ _ => hE) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
      (fun ha => absurd ha (by simp [hc.dtor_false.1])) (fun hd => absurd hd (by simp [hc.dtor_false.2])))).exitScope
      x hpx.2.2
  | catchR _ _ hM _ _ _ => exact fun _ => hM.wf
  | @unpair _ Γ Δ F y x z k E a b _ hy hl hm hty _ hx hz hxz _ _ _ _ _ hpz hpx _ _ _ ih =>
    exact fun h => ((ih ((h.unpair hy hl hm.ownSlot (unpair_ne_int hty) hx hz hxz).bindE2 hxz y)).exitScope z hpz.2.2).exitScope x hpx.2.2
  | sub hw _ ho _ =>
    intro _
    rcases ho with rfl | ho
    · exact ‹CtxWF _ → CtxWF _› hw.wf
    · exact ho.wf
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ harg hyx hx1 hl1 _ =>
    intro h
    have hw1 := harg.wf h
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    have hm1 : Ex1.mode = .bor := by rw [hE1, hmx]
    have hk := hw1.killNames (thruDeps op Γ1 Ex.ty Ex1.path)
    obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex1.path) hx1
    refine hk.setE ⟨E', hE', fun hro => by rcases hE'c with rfl | rfl <;> exact hro⟩
      (fun _ hn r hr => Or.inr ?_) (fun _ hos => by rw [hm1] at hos; cases hos)
      (fun ha => hw1.arm x Ex1 hx1 ha) (fun hd => hw1.view x Ex1 hx1 hd)
    obtain ⟨Er, hEr, hro⟩ := hw1 x Ex1 hx1 hl1 hn r hr
    have hrx : r ≠ x := fun e => by subst e; rw [hx1] at hEr; cases hEr; rw [hm1] at hro; cases hro
    obtain ⟨E2, h2, hE2⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex1.path) hEr
    exact ⟨hrx, E2, h2, by rcases hE2 with rfl | rfl <;> exact hro⟩
  | @takeB _ Γ Δ F x y i k Ex t _ hy _ hx hmx hl hty _ _ _ _ _ _ hpx ih =>
    -- AGORA-889: `editB`'s truncation, then `y` bound as `letv` binds
    exact fun h => (ih (takeB_ctxWF h hy hx hmx hl hty)).exitScope y hpx.2.2
  | @takeBV _ Γ Δ F x y i k Ex t _ hy _ hx hmx hl hty _ _ _ _ _ _ _ _ hpx ih =>
    -- AGORA-897: `editBV`'s truncation, then `y` bound as `letv` binds
    exact fun h => (ih (takeBV_ctxWF h hy hx hmx hl hty)).exitScope y hpx.2.2
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ _ harg hyx hx1 hl1 _ hthru _ =>
    intro h
    have hw1 := harg.wf h
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    have hm1 : Ex1.mode = .bor := by rw [hE1, hmx]
    -- what is bound and a root stays so
    have hbr : ∀ r, (∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true) →
        ∃ Er, holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1) r = some Er ∧
          Er.mode.isRoot = true := by
      rintro r ⟨Er, hEr, hro⟩
      obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex1.path) hEr
      exact ⟨_, holdOn_some h2, by split <;> (rcases hE2 with rfl | rfl <;> exact hro)⟩
    have hD : ∀ r ∈ roots (memDeps D), ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true :=
      fun r hr => harg.roots h r (roots_memDeps hr)
    have hk : CtxWF (holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1)) :=
      (hw1.killHv _).holdOn fun r hr => by
        obtain ⟨Er, hEr, hro⟩ := hD r hr
        obtain ⟨E2, h2, hE2⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex1.path) hEr
        exact ⟨E2, h2, by rcases hE2 with rfl | rfl <;> exact hro⟩
    obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex1.path) hx1
    have hxr := hthru.not_root hx1 (by rw [hm1]; rfl)
    have hxE : holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1) x = some E' := by
      show holdOn _ _ (killHv _ Γ1) x = some E'; rw [holdOn_some hE', ite_eq_right hxr]
    refine hk.setE ⟨E', hxE, fun hro => by rcases hE'c with rfl | rfl <;> exact hro⟩
      (fun hl hn r hr => Or.inr ?_)
      (fun _ hos => by exact absurd hos (by show ¬ (Ex1.mode.ownSlot = true); rw [hm1]; decide))
      (fun ha => hw1.arm x Ex1 hx1 ha) (fun hd => hw1.view x Ex1 hx1 hd)
    have hos : Ex1.mode.ownSlot = false := by rw [hm1]; rfl
    have hr' : r ∈ roots Ex1.vdeps ∨ r ∈ roots (memDeps D) := by
      simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, roots, List.map_append,
        List.mem_append] at hr ⊢
      rcases hr with hr | hr | hr
      · exact Or.inl (Or.inl hr)
      · exact Or.inl (Or.inr hr)
      · exact Or.inr hr
    obtain ⟨Er, hEr, hro⟩ : ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
      rcases hr' with hr' | hr'
      · exact hw1 x Ex1 hx1 hl1 hn r hr'
      · exact hD r hr'
    have hrx : r ≠ x := fun e => by subst e; rw [hx1] at hEr; cases hEr; rw [hm1] at hro; cases hro
    exact ⟨hrx, hbr r ⟨Er, hEr, hro⟩⟩

  | exit _ hwf _ _ _ _ => exact fun _ => hwf
  | loop _ _ hwf _ _ _ _ => exact fun _ => hwf
  | block _ ih => exact ih
end A2
