module

public import A2.Wf

@[expose] public section

/-! A2 — the rules keep what contexts hold by name valid (`NameWF`): a
binding a live entry holds by name is still bound, with the type its closure
expects, owns its slot and allows the change.  The source rules are what a
callee's body is checked with; `Rename` places that check at a call. -/

namespace A2

/-- A binding something may hold by name: live, owning its slot, of a type
    that holds no views, holding nothing. -/
def Entry.named (E : Entry) : Prop :=
  E.live = true ∧ E.held = [] ∧ E.mode.ownSlot = true ∧ E.ty.holdsView = false

theorem Entry.named.vdeps {E : Entry} (h : E.named) : E.vdeps = [] := root_vdeps h.2.2.1 h.2.1

/-- Every binding of `Γ0` is still bound in `Γ`, with its type and mode, and
    one that may be held by name still may be, but for those of `X` (moved
    or replaced: what held them by name has ended). -/
def Keeps (Γ0 Γ : Ctx) (X : List Var) : Prop :=
  ∀ x E0, Γ0 x = some E0 → ∃ E, Γ x = some E ∧ E.ty = E0.ty ∧ E.mode = E0.mode ∧
    (x ∉ X → E0.named → E.named)

theorem Keeps.refl (Γ : Ctx) (X : List Var) : Keeps Γ Γ X := fun _ E h => ⟨E, h, rfl, rfl, fun _ h => h⟩

theorem Keeps.mono {Γ0 Γ : Ctx} {X Y : List Var} (h : Keeps Γ0 Γ X) (hXY : X ⊆ Y) : Keeps Γ0 Γ Y := by
  intro x E0 hx
  obtain ⟨E, hE, ht, hm, hn⟩ := h x E0 hx
  exact ⟨E, hE, ht, hm, fun hxY => hn (fun hX => hxY (hXY hX))⟩

theorem Keeps.trans {Γ1 Γ2 Γ3 : Ctx} {X Y : List Var} (h1 : Keeps Γ1 Γ2 X) (h2 : Keeps Γ2 Γ3 Y) :
    Keeps Γ1 Γ3 (X ++ Y) := by
  intro x E1 hx
  obtain ⟨E2, hx2, ht2, hm2, hn2⟩ := h1 x E1 hx
  obtain ⟨E3, hx3, ht3, hm3, hn3⟩ := h2 x E2 hx2
  exact ⟨E3, hx3, ht3.trans ht2, hm3.trans hm2, fun hX hn =>
    hn3 (fun h => hX (List.mem_append_right _ h)) (hn2 (fun h => hX (List.mem_append_left _ h)) hn)⟩

theorem killE_named {E : Entry} (h : E.named) (e : Eff) (hv : Bool) (x : Var) : killE e hv x E = E :=
  killE_nil h.vdeps e hv x

theorem Keeps.kill {Γ0 Γ : Ctx} {X : List Var} (h : Keeps Γ0 Γ X) (e : Eff) (hv : Bool) (x : Var) :
    Keeps Γ0 (kill e hv x Γ) X := by
  intro y E0 hy
  obtain ⟨E, hE, ht, hm, hn⟩ := h y E0 hy
  refine ⟨killE e hv x E, by simp [A2.kill, hE], by rw [killE_ty, ht], by rw [killE_mode, hm],
    fun hX h0 => ?_⟩
  have := hn hX h0
  rw [killE_named this]; exact this

theorem Keeps.setE {Γ0 Γ : Ctx} {X : List Var} (h : Keeps Γ0 Γ X) {x : Var} {E : Entry}
    (hx : ∀ E0, Γ0 x = some E0 → E.ty = E0.ty ∧ E.mode = E0.mode ∧ (x ∉ X → E0.named → E.named)) :
    Keeps Γ0 (setE Γ x E) X := by
  intro y E0 hy
  by_cases hyx : y = x
  · subst hyx; exact ⟨E, by simp [A2.setE], (hx E0 hy).1, (hx E0 hy).2.1, (hx E0 hy).2.2⟩
  · obtain ⟨E1, h1, ht, hm, hn⟩ := h y E0 hy
    exact ⟨E1, by simp [A2.setE, upd_ne _ _ hyx, h1], ht, hm, hn⟩

/-- A binding moved or replaced: exempt. -/
theorem Keeps.setX {Γ0 Γ : Ctx} {X : List Var} (h : Keeps Γ0 Γ X) {x : Var} {E : Entry}
    (hx : ∀ E0, Γ0 x = some E0 → E.ty = E0.ty ∧ E.mode = E0.mode) :
    Keeps Γ0 (A2.setE Γ x E) (x :: X) :=
  (h.mono (fun _ h => List.mem_cons_of_mem _ h)).setE fun E0 h0 =>
    ⟨(hx E0 h0).1, (hx E0 h0).2, fun hX => absurd List.mem_cons_self hX⟩

theorem Keeps.killNames {Γ0 Γ : Ctx} {X : List Var} (h : Keeps Γ0 Γ X) : ∀ ds, Keeps Γ0 (killNames ds Γ) X
  | [] => h
  | _ :: ds => show Keeps Γ0 (A2.kill _ _ _ (A2.killNames ds Γ)) X from (Keeps.killNames h ds).kill _ _ _

theorem Keeps.killHv {Γ0 Γ : Ctx} {X : List Var} (h : Keeps Γ0 Γ X) : ∀ ks, Keeps Γ0 (killHv ks Γ) X
  | [] => h
  | (_, _, _) :: ks => show Keeps Γ0 (A2.kill _ _ _ (A2.killHv ks Γ)) X from (Keeps.killHv h ks).kill _ _ _

/-- Holding more keeps a binding that may be held by name one: its type
    holds no views, so it holds nothing more. -/
theorem Keeps.holdOn {Γ0 Γ : Ctx} {X : List Var} (h : Keeps Γ0 Γ X) (rs : List Var) (D : List Dep) :
    Keeps Γ0 (holdOn rs D Γ) X := by
  intro y E0 hy
  obtain ⟨E, hE, ht, hm, hn⟩ := h y E0 hy
  refine ⟨_, holdOn_some hE, by split <;> exact ht, by split <;> exact hm, fun hX h0 => ?_⟩
  have hnE := hn hX h0
  rw [E.hold_noView hnE.2.2.2, ite_self]; exact hnE

/-- What a binding of a type that holds no views is held by name as, it is. -/
theorem DepsNamed.root {Γ : Ctx} {D : List Dep} (h : DepsNamed Γ D) {d : Dep} (hd : d ∈ D)
    (hk : d.kind.isName = true) : ∃ Er, Γ d.root = some Er ∧ Er.named := by
  obtain ⟨b, t, hkd⟩ : ∃ b t, d.kind = .name b t := by
    cases hdk : d.kind <;> simp_all [Kind.isName]
  obtain ⟨Er, hEr, hl, hh, ht, ho, _, hv⟩ := h d hd b t hkd
  exact ⟨Er, hEr, hl, hh, ho, by rw [ht]; exact hv⟩

theorem DepsNamed.keeps {Γ0 Γ : Ctx} {D : List Dep} {X : List Var} (h : DepsNamed Γ0 D) (hk : Keeps Γ0 Γ X)
    (hX : ∀ d ∈ D, d.kind.isName = true → d.root ∉ X) : DepsNamed Γ D := by
  intro d hd b t hkd
  have hkn : d.kind.isName = true := by rw [hkd]; rfl
  obtain ⟨Er, hEr, hl, hh, ht, ho, hc, hv⟩ := h d hd b t hkd
  obtain ⟨E, hE, ht', hm', hn⟩ := hk _ _ hEr
  obtain ⟨hl', hh', _, _⟩ := hn (hX d hd hkn) ⟨hl, hh, ho, by rw [ht]; exact hv⟩
  exact ⟨E, hE, hl', hh', by rw [ht', ht], by rw [hm']; exact ho, by rw [hm']; exact hc, hv⟩

theorem NameOK.keeps {Γ0 Γ : Ctx} {E : Entry} {X : List Var} (h : NameOK Γ0 E) (hk : Keeps Γ0 Γ X)
    (hX : ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ∉ X) : NameOK Γ E :=
  DepsNamed.keeps h hk hX

/-- With nothing exempt. -/
theorem DepsNamed.keeps' {Γ0 Γ : Ctx} {D : List Dep} (h : DepsNamed Γ0 D) (hk : Keeps Γ0 Γ []) :
    DepsNamed Γ D := h.keeps hk (fun _ _ _ h => by cases h)

/-- `x` takes the entry `E` of its type and mode (or a fresh one is bound):
    what is held by name stays valid, if the new entry's is, and `x`, if it
    may be held by name, still may be, or nothing holds it by name. -/
theorem NameWF.setE {Γ : Ctx} (h : NameWF Γ) {x : Var} {E : Entry}
    (hx : ∀ Ex, Γ x = some Ex → E.ty = Ex.ty ∧ E.mode = Ex.mode)
    (hkx : ∀ Ex, Γ x = some Ex → Ex.named → E.named ∨
      ((∀ v Ev, v ≠ x → Γ v = some Ev → Ev.live = true → (Ev.ty ≠ .int ∨ Ev.mode = .rootb) →
        ∀ d ∈ Ev.vdeps, d.kind.isName = true → d.root ≠ x) ∧
       (E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ x)))
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ E) : NameWF (A2.setE Γ x E) := by
  -- whether `x` stays held by name
  by_cases hstay : ∀ Ex, Γ x = some Ex → Ex.named → E.named
  · have hk : Keeps Γ (A2.setE Γ x E) [] := (Keeps.refl Γ []).setE fun E0 h0 =>
      ⟨(hx E0 h0).1, (hx E0 h0).2, fun _ => hstay E0 h0⟩
    intro v Ev hv hl hn
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      exact (hE hl hn).keeps hk (fun _ _ _ h => by cases h)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv
      exact (h v Ev hv hl hn).keeps hk (fun _ _ _ h => by cases h)
  · obtain ⟨Ex, hEx, hxn⟩ : ∃ Ex, Γ x = some Ex ∧ Ex.named ∧ ¬ E.named :=
      Classical.byContradiction fun hc => hstay fun Ex h1 h2 =>
        Classical.byContradiction fun h3 => hc ⟨Ex, h1, h2, h3⟩
    obtain ⟨hother, hself⟩ := (hkx Ex hEx hxn.1).resolve_left hxn.2
    have hk : Keeps Γ (A2.setE Γ x E) [x] := (Keeps.refl Γ []).setX fun E0 h0 => hx E0 h0
    intro v Ev hv hl hn
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      exact (hE hl hn).keeps hk (fun d hd hk' h => by
        simp only [List.mem_singleton] at h; exact hself hl hn d hd hk' h)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv
      exact (h v Ev hv hl hn).keeps hk (fun d hd hk' h => by
        simp only [List.mem_singleton] at h; exact hother v Ev hvx hv hl hn d hd hk' h)

theorem NameWF.killNames {Γ : Ctx} (h : NameWF Γ) : ∀ ds, NameWF (killNames ds Γ)
  | [] => h
  | _ :: ds => show NameWF (A2.kill _ _ _ (A2.killNames ds Γ)) from (NameWF.killNames h ds).kill _ _ _

theorem NameWF.killHv {Γ : Ctx} (h : NameWF Γ) : ∀ ks, NameWF (killHv ks Γ)
  | [] => h
  | (_, _, _) :: ks => show NameWF (A2.kill _ _ _ (A2.killHv ks Γ)) from (NameWF.killHv h ks).kill _ _ _

theorem DepsNamed.of_held {Γ : Ctx} {E : Entry} (h : NameOK Γ E) : DepsNamed Γ E.held := h.held

/-- What a value moved out of `y` holds by name, in the context after. -/
theorem moved_named {Γ : Ctx} (hn : NameWF Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hnint : E.ty ≠ .int) :
    DepsNamed (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) E.held := by
  have hN := (hn y E hy hl (Or.inl hnint)).held
  refine hN.keeps (((Keeps.refl Γ []).kill _ _ _).setX fun E0 h0 => by rw [hy] at h0; cases h0; exact ⟨rfl, rfl⟩)
    fun d hd hk h => ?_
  -- what holds nothing is held by nothing it holds
  simp only [List.mem_singleton] at h
  obtain ⟨Er, hEr, hn'⟩ := hN.root hd hk
  rw [h, hy] at hEr; cases hEr
  rw [hn'.2.1] at hd; cases hd

/-- After `.replace` of `y`, nothing live depends on `y`. -/
theorem kill_ends {Γ : Ctx} {y v : Var} {Ev : Entry} (h : A2.kill .replace false y Γ v = some Ev)
    (hl : Ev.live = true) (hn : Ev.ty ≠ .int ∨ Ev.mode = .rootb) : ∀ d ∈ Ev.vdeps, d.root ≠ y := by
  simp only [A2.kill] at h
  obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
  rw [killE_ty, killE_mode] at hn
  obtain ⟨_, hk⟩ := killE_live_dep hl hn
  intro d hd hdy
  rw [killE_vdeps] at hd
  have := hk d hd hdy
  cases hdk : d.kind <;> rw [hdk] at this <;> simp [Eff.kills] at this

/-- `y`, replaced: what held it by name has ended. -/
theorem NameWF.replaced {Γ : Ctx} (hn : NameWF Γ) {y : Var} {E : Entry}
    (hx : ∀ Ex, Γ y = some Ex → E.ty = Ex.ty ∧ E.mode = Ex.mode)
    (hself : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ y)
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK (A2.kill .replace false y Γ) E) :
    NameWF (A2.setE (A2.kill .replace false y Γ) y E) :=
  NameWF.setE (hn.kill .replace false y) (fun Ex h0 => by
      cases hy : Γ y with
      | none => simp [A2.kill, hy] at h0
      | some E0 =>
        simp only [A2.kill, hy, Option.map_some, Option.some.injEq] at h0; subst h0
        rw [killE_ty, killE_mode]; exact hx E0 hy)
    (fun _ _ _ => Or.inr ⟨fun _ _ _ hv hl hn' d hd _ => kill_ends hv hl hn' d hd, hself⟩) hE

theorem NameWF.moved {Γ : Ctx} (hn : NameWF Γ) {y : Var} {E : Entry} (hy : Γ y = some E) :
    NameWF (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) :=
  hn.replaced (fun Ex h => by rw [hy] at h; cases h; exact ⟨rfl, rfl⟩) (fun hl => by simp at hl)
    (fun hl => by simp at hl)

theorem Keeps.moved (Γ : Ctx) {y : Var} {E : Entry} (hy : Γ y = some E) :
    Keeps Γ (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) [y] :=
  ((Keeps.refl Γ []).kill _ _ _).setX fun E0 h0 => by rw [hy] at h0; cases h0; exact ⟨rfl, rfl⟩

theorem PushArg.names {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (hp : PushArg Γ F y Ey t D Γ1) (hy : Γ y = some Ey) (hly : Ey.live = true) (hty : Ey.ty = t)
    (hn : NameWF Γ) : NameWF Γ1 ∧ DepsNamed Γ1 D ∧ Keeps Γ Γ1 [y] := by
  cases hp with
  | move ho _ _ _ =>
    have hnint : Ey.ty ≠ .int := fun h => by rw [hty] at h; rw [h] at ho; cases ho
    exact ⟨hn.moved hy, moved_named hn hy hly hnint, Keeps.moved Γ hy⟩
  | int => exact ⟨hn, DepsNamed.nil _, Keeps.refl Γ _⟩
  | slice _ =>
    have hN := hn y Ey hy hly (Or.inl (by rw [hty]; simp))
    exact ⟨hn, (derive_named hN rfl).append hN.held, Keeps.refl Γ _⟩

theorem EditArg.names {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) (hn : NameWF Γ) : NameWF Γ1 := by
  cases h with
  | push hy hly hty hpa => exact (hpa.names hy hly hty hn).1
  | trunc _ => exact hn
  | set _ hy hly hty hpa => exact (hpa.names hy hly hty hn).1

theorem popE_named {Γ : Ctx} {y : Var} {E : Entry} (h : DepsNamed Γ E.held) (t : Ty) :
    NameOK Γ (popE y E t) := by
  cases t <;> first
    | (show DepsNamed Γ ([] ++ []); exact DepsNamed.nil _)
    | (show DepsNamed Γ (E.held ++ E.held); exact h.append h)
    | exact own_named h

theorem projE_named {Γ : Ctx} {y : Var} {E : Entry} (hN : NameOK Γ E) (t : Ty)
    {k : Kind} (hk : k.isName = false := by rfl) : NameOK Γ (projE y E t k) := by
  cases t <;> first
    | (show DepsNamed Γ ([] ++ []); exact DepsNamed.nil _)
    | (show DepsNamed Γ ((projDeps y E k ++ projHeld _ E.held) ++ E.held)
       exact ((projDeps_named hN hk).append (fun d hd => hN.held d (projHeld_sub _ _ hd))).append hN.held)

theorem getE_named {Γ : Ctx} {y : Var} {E : Entry} (hN : NameOK Γ E) (t : Ty) :
    NameOK Γ (getE y E t) := by
  cases t <;> first
    | (show DepsNamed Γ ([] ++ []); exact DepsNamed.nil _)
    | (show DepsNamed Γ (derive y E .share ++ E.held)
       exact (derive_named hN rfl).append hN.held)

/-- A right-hand side keeps what contexts hold by name valid, and so is what
    it hands over. -/
theorem RhsT.names {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (hr : RhsT Γ F r E Γ1)
    (hn : NameWF Γ) :
    NameWF Γ1 ∧ (E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ1 E) ∧ ∃ X, Keeps Γ Γ1 X := by
  have nonint : ∀ {E : Entry}, (E.ty ≠ .int ∨ E.mode = .rootb) → E.mode = .bor ∨ E.mode = .own →
      E.ty ≠ .int := fun h hm => by
    rcases h with h | h
    · exact h
    · rcases hm with hm | hm <;> rw [hm] at h <;> cases h
  cases hr with
  | expr _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | new _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | slit => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | moveOwn hy hl _ _ _ =>
    refine ⟨hn.moved hy, fun _ h => own_named (moved_named hn hy hl (h.resolve_right (by intro e; cases e))),
      ⟨_, Keeps.moved Γ hy⟩⟩
  | fold hy hl _ _ _ _ hmu _ hu =>
    refine ⟨hn.moved hy, fun _ _ => own_named (moved_named hn hy hl (hu ▸ Ty.undtor_ne_int_of_isMu hmu)),
      ⟨_, Keeps.moved Γ hy⟩⟩
  | @take y Ey t hy hl hty hhv hcan _ _ _ _ =>
    -- Agora #826: `y` replaced by a fresh empty `Vec`: it holds nothing, so it
    -- may be held by name as before
    have hos := hcan.ownSlot
    have hk : Keeps Γ (A2.setE (A2.kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩) [] :=
      ((Keeps.refl Γ []).kill _ _ _).setE fun E0 h0 => by
        rw [hy] at h0; cases h0
        exact ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl, hos, by rw [hty]; simpa [Ty.holdsView] using hhv⟩⟩
    have hN := (hn y Ey hy hl (Or.inl (by rw [hty]; simp))).held
    refine ⟨hn.replaced (fun Ex h => by rw [hy] at h; cases h; exact ⟨rfl, rfl⟩)
      (fun _ _ d hd => by simp [Entry.vdeps, hos] at hd)
      (fun _ _ d hd => by simp [Entry.vdeps, hos] at hd),
      fun _ _ => own_named (hN.keeps' hk), ⟨[], hk⟩⟩
  | @takeS y Ey b hy hl hty hhv hcan _ _ _ _ =>
    -- AGORA-1054: `y` keeps `none`, which holds nothing (`take`'s); the
    -- payload holds what `y` held (`taker`'s)
    have hos := hcan.ownSlot
    have hk : Keeps Γ (A2.setE (A2.kill .replace false y Γ) y ⟨Ey.ty, Ey.mode, true, [], [], false, false, false, false⟩) [] :=
      ((Keeps.refl Γ []).kill _ _ _).setE fun E0 h0 => by
        rw [hy] at h0; cases h0
        exact ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl, hos, by rw [hty]; simpa [Ty.holdsView] using hhv⟩⟩
    have hH := (hn y Ey hy hl (Or.inl (by rw [hty]; simp))).held.keeps' hk
    refine ⟨hn.replaced (fun Ex h => by rw [hy] at h; cases h; exact ⟨rfl, rfl⟩)
      (fun _ _ d hd => by simp [Entry.vdeps, hos] at hd)
      (fun _ _ d hd => by simp [Entry.vdeps, hos] at hd), fun _ _ => ?_, ⟨[], hk⟩⟩
    cases b <;> first
      | exact fun _ h => by cases h
      | exact own_named hH
      | exact own_named (hH.sub (ownHeld_sub _ _ _))
      | (show DepsNamed _ (Ey.held ++ Ey.held); exact hH.append hH)
  | copyRoot hy hl hm =>
    have hN := hn _ _ hy hl (Or.inr hm)
    exact ⟨hn, fun _ _ => by
      show DepsNamed Γ (derive _ _ .self ++ _); exact (derive_named hN rfl).append hN.held,
      ⟨[], Keeps.refl Γ []⟩⟩
  | copyBor hy hl hm =>
    exact ⟨hn, fun _ h => (hn _ _ hy hl (Or.inl (nonint h (Or.inl hm))) :), ⟨[], Keeps.refl Γ []⟩⟩
  | lent hy hly hmy hz hlz hmz _ _ =>
    refine ⟨hn, fun _ _ d hd b t hk => ?_, ⟨[], Keeps.refl Γ []⟩⟩
    rcases mem_lentE_vdeps hmy hmz hd with ⟨h, hd⟩ | ⟨h, hd⟩
    · exact hn _ _ hy hly (Or.inl h) d hd b t hk
    · exact hn _ _ hz hlz (Or.inl h) d hd b t hk
  | moveUp hy hl _ _ _ _ hty _ =>
    refine ⟨hn.moved hy, fun _ _ => own_named (moved_named hn hy hl (by rw [hty]; simp)),
      ⟨_, Keeps.moved Γ hy⟩⟩
  | copyUp hy hl _ hty _ =>
    exact ⟨hn, fun _ _ => (hn _ _ hy hl (Or.inl (by rw [hty]; simp)) :), ⟨[], Keeps.refl Γ []⟩⟩
  | borrow hy hl ht =>
    have hN := hn _ _ hy hl (Or.inl fun h => by rw [h] at ht; cases ht)
    exact ⟨hn, fun _ _ => by
      show DepsNamed Γ (derive _ _ .self ++ _); exact (derive_named hN rfl).append hN.held,
      ⟨[], Keeps.refl Γ []⟩⟩
  | «at» hy hl ht _ =>
    exact ⟨hn, fun _ _ => elemE_named (hn _ _ hy hl (Or.inl (by rw [ht]; simp))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | @atIdx y n E s hy hl ht hmo =>
    have hN := hn _ _ hy hl (Or.inl (by rw [ht]; simp))
    exact ⟨hn, fun _ _ => by
      show DepsNamed Γ ([⟨y, .innerAt n⟩] ++ _)
      rw [← derive_own_vec hmo ht (.innerAt n)]; exact (derive_named hN rfl).append hN.held,
      ⟨[], Keeps.refl Γ []⟩⟩
  | view hy hl ht _ =>
    have hN := hn _ _ hy hl (Or.inl (by rw [ht]; simp))
    exact ⟨hn, fun _ _ => by
      show DepsNamed Γ (derive _ _ .view ++ _); exact (derive_named hN rfl).append hN.held,
      ⟨[], Keeps.refl Γ []⟩⟩
  | sat hy hl ht _ =>
    exact ⟨hn, fun _ _ => elemE_named (hn _ _ hy hl (Or.inl (by rw [ht]; simp))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | @pop y E t hy hl ht _ _ =>
    have hN := hn _ _ hy hl (Or.inl (by rw [ht]; simp))
    have hk : Keeps Γ (kill .drop t.holdsView y Γ) [] := (Keeps.refl Γ []).kill _ _ _
    refine ⟨hn.kill _ _ _, fun _ _ => ?_, ⟨_, hk⟩⟩
    have hH : DepsNamed (kill .drop t.holdsView y Γ) E.held := hN.held.keeps' hk
    exact popE_named hH t
  | @remove y _ E t hy hl ht _ _ =>
    have hN := hn _ _ hy hl (Or.inl (by rw [ht]; simp))
    have hk : Keeps Γ (kill .drop t.holdsView y Γ) [] := (Keeps.refl Γ []).kill _ _ _
    refine ⟨hn.kill _ _ _, fun _ _ => ?_, ⟨_, hk⟩⟩
    have hH : DepsNamed (kill .drop t.holdsView y Γ) E.held := hN.held.keeps' hk
    exact popE_named hH t
  | @splitOff y i E t hy hl ht hcan hyF hds hi_expr hof =>
    have hN := hn _ _ hy hl (Or.inl (by rw [ht]; simp))
    have hk : Keeps Γ (kill .drop t.holdsView y Γ) [] := (Keeps.refl Γ []).kill _ _ _
    refine ⟨hn.kill _ _ _, fun _ _ => ?_, ⟨_, hk⟩⟩
    have hH : DepsNamed (kill .drop t.holdsView y Γ) E.held := hN.held.keeps' hk
    exact popE_named hH (.vec t)
  | @pair y z Ey Ez Γ1 Γ2 Dy Dz hy hly hpa1 hz hlz hpa2 hzd =>
    obtain ⟨hn1, hD1, hk1⟩ := hpa1.names hy hly rfl hn
    obtain ⟨hn2, hD2, hk2⟩ := hpa2.names hz hlz rfl hn1
    -- what the first field holds by name is not the second, if it moves
    have hX : ∀ d ∈ Dy, d.kind.isName = true → d.root ∉ [z] := by
      intro d hd hk h
      simp only [List.mem_singleton] at h
      obtain ⟨Er, hEr, hnm⟩ := hD1.root hd hk
      rw [h, hz] at hEr; cases hEr
      exact hzd hnm.2.2.1 (h ▸ List.mem_map_of_mem hd)
    exact ⟨hn2, fun _ _ => own_named ((hD1.keeps hk2 hX).append hD2), ⟨_, hk1.trans hk2⟩⟩
  | fst hy hl ht =>
    exact ⟨hn, fun _ _ => projE_named (hn _ _ hy hl (Or.inl (Ty.undtor_ne_int_of ht))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | snd hy hl ht =>
    exact ⟨hn, fun _ _ => projE_named (hn _ _ hy hl (Or.inl (Ty.undtor_ne_int_of ht))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | field hy hl hp ht =>
    exact ⟨hn, fun _ _ => projE_named (hn _ _ hy hl (Or.inl (Ty.fieldAt_ne_int hp ht))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | getl hy hl ht =>
    exact ⟨hn, fun _ _ => projE_named (hn _ _ hy hl (Or.inl (Ty.undtor_ne_int_of_sum ht))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | getr hy hl ht =>
    exact ⟨hn, fun _ _ => projE_named (hn _ _ hy hl (Or.inl (Ty.undtor_ne_int_of_sum ht))) _, ⟨[], Keeps.refl Γ []⟩⟩
  | inl hy hly hpa _ =>
    obtain ⟨hn1, hD, hk⟩ := hpa.names hy hly rfl hn
    exact ⟨hn1, fun _ _ => own_named hD, ⟨_, hk⟩⟩
  | inr hy hly hpa _ =>
    obtain ⟨hn1, hD, hk⟩ := hpa.names hy hly rfl hn
    exact ⟨hn1, fun _ _ => own_named hD, ⟨_, hk⟩⟩
  | @takel y E a b hy hl _ hty _ _ =>
    have hH := moved_named hn hy hl (take_ne_int hty)
    refine ⟨hn.moved hy, fun _ _ => ?_,
      ⟨_, Keeps.moved Γ hy⟩⟩
    cases a <;> first
      | exact fun _ h => by cases h
      | exact own_named hH
      | exact own_named (hH.sub (ownHeld_sub _ _ _))
      | (show DepsNamed _ (E.held ++ E.held); exact hH.append hH)
  | @taker y E a b hy hl _ hty _ _ =>
    have hH := moved_named hn hy hl (take_ne_int hty)
    refine ⟨hn.moved hy, fun _ _ => ?_,
      ⟨_, Keeps.moved Γ hy⟩⟩
    cases b <;> first
      | exact fun _ h => by cases h
      | exact own_named hH
      | exact own_named (hH.sub (ownHeld_sub _ _ _))
      | (show DepsNamed _ (E.held ++ E.held); exact hH.append hH)
  | pack hy hly hte hpa hcaps =>
    obtain ⟨hn1, hD, hk⟩ := hpa.names hy hly hte hn
    exact ⟨hn1, fun _ _ => own_named (hD.append hcaps.named), ⟨_, hk⟩⟩
  | arcNew hy hly hty _ _ _ _ hpa =>
    obtain ⟨hn1, _, hk⟩ := hpa.names hy hly hty hn
    exact ⟨hn1, fun _ _ => DepsNamed.nil _, ⟨_, hk⟩⟩
  | arcNewS hy =>
    exact ⟨hn.moved hy, fun _ _ => DepsNamed.nil _, ⟨_, Keeps.moved Γ hy⟩⟩
  | lockNew hy hly hty _ _ _ hpa =>
    obtain ⟨hn1, _, hk⟩ := hpa.names hy hly hty hn
    exact ⟨hn1, fun _ _ => DepsNamed.nil _, ⟨_, hk⟩⟩
  | arcClone _ _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | dup hy hl hty hm =>
    have hN := hn _ _ hy hl (Or.inl (by rw [hty]; simp))
    exact ⟨hn, fun _ _ => by
      unfold NameOK at hN ⊢; simpa [Entry.vdeps, hm, Mode.ownSlot] using hN, ⟨[], Keeps.refl Γ []⟩⟩
  | lockClone _ _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | cellNew hy hly hty _ _ _ hpa =>
    obtain ⟨hn1, _, hk⟩ := hpa.names hy hly hty hn
    exact ⟨hn1, fun _ _ => DepsNamed.nil _, ⟨_, hk⟩⟩
  | cellClone _ _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | glob _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | rwRead _ _ _ | rwTryRead _ _ _ | rwTryWrite _ _ _ =>
    exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | atomic _ _ _ _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | chanSend _ _ _ hy hly htyy hpa =>
    obtain ⟨hn1, _, hk⟩ := hpa.names hy hly htyy hn
    exact ⟨hn1, fun _ _ => DepsNamed.nil _, ⟨_, hk⟩⟩
  | chanRecv _ _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | chanClose _ _ _ => exact ⟨hn, fun _ _ => DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | lockTake _ _ _ =>
    exact ⟨hn, fun _ _ => by unfold lockE; split <;> exact DepsNamed.nil _, ⟨[], Keeps.refl Γ []⟩⟩
  | lockRestore _ _ _ hy hly htyy hpa =>
    obtain ⟨hn1, _, hk⟩ := hpa.names hy hly htyy hn
    exact ⟨hn1, fun _ _ => DepsNamed.nil _, ⟨_, hk⟩⟩
  | arcGet hy hl ht _ _ =>
    exact ⟨hn, fun _ _ => getE_named (hn _ _ hy hl (Or.inl ht.ne_int)) _, ⟨[], Keeps.refl Γ []⟩⟩

/-! ### Calls -/

theorem allKinds_named (Γ : Ctx) (rs : List Var) : DepsNamed Γ (allKinds rs) := by
  intro d hd b t hk
  simp only [allKinds, List.mem_flatMap, List.mem_cons, List.not_mem_nil, or_false] at hd
  obtain ⟨r, _, hd⟩ := hd
  rcases hd with rfl | rfl | rfl | rfl | rfl <;> cases hk

/-- AGORA-937 (3d): what a package's environment reaches is in memory: no names. -/
theorem recvDeps_named (Γ : Ctx) (c : Var) (Ec : Entry) : DepsNamed Γ (recvDeps c Ec) := by
  intro d hd b t hk
  have := (recvDeps_root hd).2; rw [hk] at this; cases this

theorem DepsNamed.flatMap {Γ : Ctx} {α : Type} {l : List α} {f : α → List Dep}
    (h : ∀ a ∈ l, DepsNamed Γ (f a)) : DepsNamed Γ (l.flatMap f) := by
  intro d hd
  obtain ⟨a, ha, hd'⟩ := List.mem_flatMap.mp hd
  exact h a ha d hd'

theorem mem_movedArgs {ps : List (PMode × Ty)} {args : List Var} {a : Var} (h : a ∈ movedArgs ps args) :
    ∃ i p, ps[i]? = some p ∧ p.1 ≠ .inp ∧ a = args.getD i 0 := by
  unfold movedArgs at h
  obtain ⟨i, hi, rfl⟩ := List.mem_map.mp h
  obtain ⟨hir, hm⟩ := List.mem_filter.mp hi
  have hil := List.mem_range.mp hir
  refine ⟨i, ps[i], List.getElem?_eq_getElem hil, fun he => ?_, rfl⟩
  rw [List.getElem?_eq_getElem hil] at hm
  revert hm he
  generalize ps[i] = p
  obtain ⟨pm, t⟩ := p
  intro hm he
  simp only at he; subst he; simp at hm

/-- The arguments a call ends (its `sink` ones): a binding handed over
    `inout` is live again after the call, so a name on it stays valid. -/
def sunkArgs (ps : List (PMode × Ty)) (args : List Var) : List Var :=
  ((List.range ps.length).filter (fun i => match ps[i]? with
      | some (.sink, _) => true
      | _ => false)).map (fun i => args.getD i 0)

theorem mem_sunkArgs {ps : List (PMode × Ty)} {args : List Var} {a : Var} (h : a ∈ sunkArgs ps args) :
    ∃ i p, ps[i]? = some p ∧ p.1 = .sink ∧ a = args.getD i 0 := by
  unfold sunkArgs at h
  obtain ⟨i, hi, rfl⟩ := List.mem_map.mp h
  obtain ⟨hir, hm⟩ := List.mem_filter.mp hi
  have hil := List.mem_range.mp hir
  refine ⟨i, ps[i], List.getElem?_eq_getElem hil, ?_, rfl⟩
  rw [List.getElem?_eq_getElem hil] at hm
  revert hm
  generalize ps[i] = p
  obtain ⟨pm, t⟩ := p
  intro hm
  cases pm <;> simp_all

theorem mem_sunkArgs_of {ps : List (PMode × Ty)} {args : List Var} {i : Nat} {p : PMode × Ty}
    (hp : ps[i]? = some p) (hm : p.1 = .sink) : args.getD i 0 ∈ sunkArgs ps args := by
  unfold sunkArgs
  have hil := (List.getElem?_eq_some_iff.mp hp).1
  refine List.mem_map.mpr ⟨i, List.mem_filter.mpr ⟨List.mem_range.mpr hil, ?_⟩, rfl⟩
  rw [hp]
  obtain ⟨pm, t⟩ := p
  simp only at hm; subst hm; rfl

theorem mem_movedArgs_of {ps : List (PMode × Ty)} {args : List Var} {i : Nat} {p : PMode × Ty}
    (hp : ps[i]? = some p) (hm : p.1 ≠ .inp) : args.getD i 0 ∈ movedArgs ps args := by
  unfold movedArgs
  have hil := (List.getElem?_eq_some_iff.mp hp).1
  refine List.mem_map.mpr ⟨i, List.mem_filter.mpr ⟨List.mem_range.mpr hil, ?_⟩, rfl⟩
  rw [hp]
  obtain ⟨pm, t⟩ := p
  cases pm with
  | inp => exact absurd rfl hm
  | _ => rfl

theorem mem_zip_idx {α β : Type} {ps : List α} {as : List β} {p : α} {a : β} (h : (p, a) ∈ ps.zip as) :
    ∃ k, ∃ (h1 : k < ps.length) (h2 : k < as.length), ps[k] = p ∧ as[k] = a := by
  obtain ⟨k, hk, he⟩ := List.getElem_of_mem h
  simp only [List.getElem_zip, Prod.mk.injEq, List.length_zip] at he hk
  exact ⟨k, by omega, by omega, he.1, he.2⟩

theorem rootKind_isName (t : Ty) (k : Kind) : (rootKind t k).isName = k.isName := by
  cases t <;> cases k <;> rfl

/-- What a summary pair of a kind other than by name lends by name, the
    argument depends on. -/
theorem argDeps_name {Γ : Ctx} {args : List Var} {jk : Nat × Kind} (hk : jk.2.isName = false)
    {d : Dep} (hd : d ∈ argDeps Γ args jk) (hn : d.kind.isName = true) :
    d.root ∈ roots (argE Γ (args.getD jk.1 0)).vdeps := by
  unfold argDeps at hd
  split at hd
  · cases hd
  obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp hd
  have hn1 : d1.kind.isName = true := by simpa using hn
  show d1.root ∈ _
  rcases mem_derive hd1 with ⟨_, rfl⟩ | ⟨ho, d', hd', rfl⟩
  · simp only [rootKind_isName] at hn1; rw [hk] at hn1; cases hn1
  · exact List.mem_map_of_mem (f := Dep.root) (a := d')
      (by unfold Entry.vdeps; rw [ho]; exact List.mem_append_left _ hd')

/-- What the arguments hold by name, an argument depends on. -/
theorem heldOfArgs_name {Γ : Ctx} {args : List Var} {d : Dep} (hd : d ∈ heldOfArgs Γ args)
    (hn : d.kind.isName = true) : ∃ a ∈ args, d.root ∈ roots (argE Γ a).vdeps := by
  unfold heldOfArgs at hd
  rcases List.mem_append.mp hd with hd | hd
  · rw [compAll_argMem_notName hd] at hn; cases hn
  · obtain ⟨a, ha, hd⟩ := List.mem_flatMap.mp hd
    split at hd
    · cases hd
    · exact ⟨a, ha, List.mem_map_of_mem (List.mem_filter.mp hd).1⟩

theorem killNames_some {Γ : Ctx} {v : Var} {E : Entry} :
    ∀ {ds : List Dep}, killNames ds Γ v = some E → ∃ E1, Γ v = some E1 ∧ E.vdeps = E1.vdeps ∧
      (E.live = true → E1.live = true) ∧ E.ty = E1.ty ∧ E.mode = E1.mode
  | [], h => ⟨E, h, rfl, id, rfl, rfl⟩
  | d :: ds, h => by
    simp only [killNames, List.foldr_cons] at h
    change A2.kill _ _ _ (killNames ds Γ) v = some E at h
    simp only [A2.kill] at h
    obtain ⟨E2, h2, rfl⟩ := Option.map_eq_some_iff.mp h
    obtain ⟨E1, h1, hv, hl, ht, hm⟩ := killNames_some h2
    exact ⟨E1, h1, by rw [killE_vdeps, hv], fun h' => hl (by rw [killE_live] at h'; simp at h'; exact h'.1),
      by rw [killE_ty, ht], by rw [killE_mode, hm]⟩

/-- What the call leaves of each binding.  Every live entry depends, by
    name, only on what it did before the call (`Γ0`), and on no binding
    `X` the call moved; bindings that may be held by name still may be,
    but for those moved. -/
theorem callPostAux_names {Γ0 : Ctx} {fn : Fn} {args : List Var} (S : List Var)
    (hD : ∀ i, DepsNamed Γ0 (outHeld Γ0 fn args i)) (hH : DepsNamed Γ0 (heldOfArgs Γ0 args))
    (hDS : ∀ i, ∀ d ∈ outHeld Γ0 fn args i, d.kind.isName = true → d.root ∉ S)
    (hHS : ∀ d ∈ heldOfArgs Γ0 args, d.kind.isName = true → d.root ∉ S) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx) (X : List Var),
      (∀ p a, (p, a) ∈ ps.zip as → ∃ E0, Γ0 a = some E0 ∧ E0.ty = p.2 ∧
        (E0.live = true → (E0.ty ≠ .int ∨ E0.mode = .rootb) →
          NameOK Γ0 E0 ∧ ∀ d ∈ E0.vdeps, d.kind.isName = true → d.root ∉ S) ∧
        (p.1 = .sink → a ∈ S)) →
      X ⊆ S → Keeps Γ0 Γ X →
      (∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
        DepsNamed Γ0 E.vdeps ∧ ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ∉ X) →
      ∃ Y, Y ⊆ S ∧ Keeps Γ0 (callPostAux Γ0 fn args ps as i Γ) Y ∧
        ∀ v E, callPostAux Γ0 fn args ps as i Γ v = some E → E.live = true →
          (E.ty ≠ .int ∨ E.mode = .rootb) →
          DepsNamed Γ0 E.vdeps ∧ ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ∉ Y := by
  intro ps
  induction ps with
  | nil => intro as i Γ X _ hX hk hI; cases as <;> exact ⟨X, hX, hk, hI⟩
  | cons p ps ih =>
    intro as i Γ X has hX hk hI
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact ⟨X, hX, hk, hI⟩
    | cons a as =>
      obtain ⟨E0, h0, hty0, hN0, hsink⟩ := has (pm, t) a (by simp)
      have has' : ∀ p a', (p, a') ∈ ps.zip as → _ := fun p a' h' => has p a' (by simp [h'])
      have hargE : argE Γ0 a = E0 := by unfold argE; rw [h0]; rfl
      -- killing keeps the invariant
      have hIk : ∀ e hv x, ∀ v E, A2.kill e hv x Γ v = some E → E.live = true →
          (E.ty ≠ .int ∨ E.mode = .rootb) →
          DepsNamed Γ0 E.vdeps ∧ ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ∉ X := by
        intro e hv x v E hv' hl hn
        simp only [A2.kill] at hv'
        obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hv'
        rw [killE_ty, killE_mode] at hn
        rw [killE_vdeps]; exact hI v E1 h1 (killE_live_dep hl hn).1 hn
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ X has' hX (hk.kill _ _ _) (hIk _ _ _)
        · exact ih as (i + 1) Γ X has' hX hk hI
      | sink =>
        simp only [callPostAux]
        refine ih as (i + 1) _ (a :: X) has'
          (fun v hv => (List.mem_cons.mp hv).elim (fun h => h ▸ hsink rfl) (fun h => hX h))
          ((hk.kill _ _ _).setX fun E0' h0' => by rw [h0] at h0'; cases h0'; rw [hargE]; exact ⟨rfl, rfl⟩)
          (fun v E hv hl hn => ?_)
        by_cases hva : v = a
        · subst hva; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv; simp at hl
        · simp only [A2.setE, upd_ne _ _ hva] at hv
          obtain ⟨hd, hnX⟩ := hIk _ _ _ v E hv hl hn
          refine ⟨hd, fun d hd' hk' hm => ?_⟩
          rcases List.mem_cons.mp hm with h | h
          · exact kill_ends hv hl hn d hd' h
          · exact hnX d hd' hk' h
      | inout b =>
        simp only [callPostAux]
        refine ih as (i + 1) _ X has' hX
          ((hk.kill _ _ _).setE fun E0' h0' => ?_) (fun v E hv hl hn => ?_)
        · rw [h0] at h0'; cases h0'; rw [hargE]
          refine ⟨rfl, rfl, fun _ hnm => ⟨hnm.1, ?_, hnm.2.2.1, hnm.2.2.2⟩⟩
          have : t.holdsView = false := by have h' := hnm.2.2.2; rw [hty0] at h'; exact h'
          simp only [this, Bool.false_eq_true, ↓reduceIte]; exact hnm.2.1
        · by_cases hva : v = a
          · subst hva; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
            rw [hargE] at hl hn ⊢
            obtain ⟨hN, hNS⟩ := hN0 hl hn
            refine ⟨fun d hd => ?_, fun d hd hk' hm => ?_⟩
            · simp only [Entry.vdeps, List.mem_append] at hd
              rcases hd with hd | hd
              · exact hN d (List.mem_append_left _ hd)
              · split at hd
                · simp only [List.mem_append] at hd
                  rcases hd with (hd | hd) | hd
                  · exact hN d (List.mem_append_right _ hd)
                  · exact hD i d hd
                  · exact hH d hd
                · exact hN d (List.mem_append_right _ hd)
            · have hS : d.root ∉ S := by
                simp only [Entry.vdeps, List.mem_append] at hd
                rcases hd with hd | hd
                · exact hNS d (List.mem_append_left _ hd) hk'
                · split at hd
                  · simp only [List.mem_append] at hd
                    rcases hd with (hd | hd) | hd
                    · exact hNS d (List.mem_append_right _ hd) hk'
                    · exact hDS i d hd hk'
                    · exact hHS d hd hk'
                  · exact hNS d (List.mem_append_right _ hd) hk'
              exact hS (hX hm)
          · simp only [A2.setE, upd_ne _ _ hva] at hv
            exact hIk _ _ _ v E hv hl hn

/-- A call keeps what contexts hold by name valid, and so is its result. -/
theorem CallT.names {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} (hc : CallT P Γ F f args E Γ1) (hn : NameWF Γ) :
    NameWF Γ1 ∧ (E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ1 E) ∧
      (∃ X, Keeps Γ Γ1 X) ∧ DepsNamed Γ1 (argNames Γ args) := by
  obtain ⟨fn, hf, hlen, hargs, _, _, rfl, rfl, _⟩ := hc
  have hfn : FnOK P fn := hP fn (List.mem_of_getElem? hf)
  obtain ⟨_, _, _, _, _, _, _, hlends, hrholds, houts, _⟩ := hfn
  have hargN : ∀ j < fn.params.length, (argE Γ (args.getD j 0)).ty ≠ .int →
      NameOK Γ (argE Γ (args.getD j 0)) := by
    intro j hj hni
    obtain ⟨Ea, hEa, hl, _⟩ := hargs j hj
    have hae : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
    rw [hae] at hni ⊢; exact hn _ Ea hEa hl (Or.inl hni)
  have hdeps : ∀ jk : Nat × Kind, jk.1 < fn.params.length → jk.2.isName = false →
      DepsNamed Γ (argDeps Γ args jk) := by
    intro jk hj hk
    unfold argDeps
    split
    · exact DepsNamed.nil _
    · rename_i hni; exact (derive_named (hargN jk.1 hj hni) hk).map_coarse
  have hheld : DepsNamed Γ (heldOfArgs Γ args) := by
    unfold heldOfArgs
    have hc : DepsNamed Γ (compAll (argMem Γ args)) := fun d hd b t hk => by
      have := compAll_argMem_notName hd; rw [hk] at this; cases this
    refine hc.append (DepsNamed.flatMap fun a ha => ?_)
    obtain ⟨j, hj, rfl⟩ := mem_args ha
    split
    · exact DepsNamed.nil _
    · rename_i hni
      exact DepsNamed.sub (hargN j (hlen ▸ hj) hni) (fun d hd => (List.mem_filter.mp hd).1)
  have hout : ∀ i, DepsNamed Γ (outHeld Γ fn args i) := by
    intro i
    refine DepsNamed.flatMap fun o ho => ?_
    obtain ⟨⟨hj, _⟩, hk, _⟩ := houts o (List.mem_filter.mp ho).1
    exact hdeps _ hj hk
  -- what the call ends, no argument depends on
  let S := sunkArgs fn.params args
  have hfree : ∀ j < fn.params.length, ∀ r ∈ roots (argE Γ (args.getD j 0)).vdeps, r ∉ S := by
    intro j hj r hr hS
    obtain ⟨i, p, hp, hpm, rfl⟩ := mem_sunkArgs hS
    have hil := (List.getElem?_eq_some_iff.mp hp).1
    have hget := (List.getElem?_eq_some_iff.mp hp).2
    obtain ⟨Ea, hEa, _, _, hmv, _⟩ := hargs i hil
    have hsink : fn.params[i].1 = .sink := by rw [hget]; exact hpm
    have hmoves : fn.params[i].1.moves = true := by rw [hsink]; rfl
    obtain ⟨_, _, hns, _, hdist⟩ := hmv hmoves
    by_cases hji : j = i
    · subst hji; unfold argE at hr; rw [hEa] at hr; exact hns hsink hr
    · exact (hdist j hj hji).2.2.1 hsink hr
  have hfreeA : ∀ a ∈ args, ∀ r ∈ roots (argE Γ a).vdeps, r ∉ S := by
    intro a ha r hr
    obtain ⟨j, hj, rfl⟩ := mem_args ha
    exact hfree j (hlen ▸ hj) r hr
  have hdS : ∀ jk : Nat × Kind, jk.1 < fn.params.length → jk.2.isName = false →
      ∀ d ∈ argDeps Γ args jk, d.kind.isName = true → d.root ∉ S :=
    fun jk hj hk d hd hn => hfree jk.1 hj _ (argDeps_name hk hd hn)
  have hHS : ∀ d ∈ heldOfArgs Γ args, d.kind.isName = true → d.root ∉ S := by
    intro d hd hn
    obtain ⟨a, ha, hr⟩ := heldOfArgs_name hd hn
    exact hfreeA a ha _ hr
  have hDS : ∀ i, ∀ d ∈ outHeld Γ fn args i, d.kind.isName = true → d.root ∉ S := by
    intro i d hd hn
    obtain ⟨o, ho, hdo⟩ := List.mem_flatMap.mp hd
    obtain ⟨⟨hj, _⟩, hk, _⟩ := houts o (List.mem_filter.mp ho).1
    exact hdS _ hj hk d hdo hn
  obtain ⟨Y, hYS, hkY, hIY⟩ := callPostAux_names (fn := fn) (args := args) S hout hheld hDS hHS
    fn.params args 0 Γ []
    (fun p a hpa => by
      obtain ⟨k, hk1, hk2, hpk, hak⟩ := mem_zip_idx hpa
      have hak' : args.getD k 0 = a := by simp [List.getD, hk2, hak]
      obtain ⟨Ea, hEa, hl, hok, _⟩ := hargs k hk1
      rw [hak'] at hEa
      have hae : argE Γ a = Ea := by unfold argE; rw [hEa]; rfl
      refine ⟨Ea, hEa, ?_, fun hl' hn' => ⟨hn _ Ea hEa hl' hn', fun d hd _ hS =>
        hfreeA a (hak ▸ List.getElem_mem hk2) d.root (hae ▸ List.mem_map_of_mem hd) hS⟩, fun hs => ?_⟩
      · rw [← hpk]; revert hok; generalize fn.params[k] = q; obtain ⟨pm, t⟩ := q
        cases pm <;> simp only [paramOK] <;> intro h
        · exact h
        · exact h.1
        · exact h.1
      · rw [← hak']
        exact mem_sunkArgs_of (List.getElem?_eq_getElem hk1) (by rw [hpk, hs]))
    (fun _ h => by cases h) (Keeps.refl Γ [])
    (fun v E hv hl hn' => ⟨hn v E hv hl hn', fun _ _ _ h => by cases h⟩)
  have hk : Keeps Γ (callPost Γ fn args) Y := hkY.killNames _
  refine ⟨fun v E hv hl hn' => ?_, fun _ _ => ?_, ⟨Y, hk⟩, ?_⟩
  rotate_left 2
  · -- (AGORA-1528) what the arguments hold by name stays valid too
    have hsub : ∀ d ∈ argNames Γ args, d ∈ heldOfArgs Γ args := fun d hd => List.mem_append_right _ hd
    exact DepsNamed.keeps (fun d hd => hheld d (hsub d hd)) hk (fun d hd hn' hY => hHS d (hsub d hd) hn' (hYS hY))
  · -- what the closures handed over change ends nothing held by name
    obtain ⟨E1, h1, hvd, hl1, ht1, hm1⟩ := killNames_some hv
    rw [ht1, hm1] at hn'
    obtain ⟨hD1, hY1⟩ := hIY v E1 h1 (hl1 hl) hn'
    show DepsNamed _ E.vdeps
    rw [hvd]; exact hD1.keeps hk hY1
  · have hl : DepsNamed Γ (fn.lends.flatMap (argDeps Γ args)) :=
      DepsNamed.flatMap fun jk hjk => by
        obtain ⟨⟨hj, _⟩, hk⟩ := hlends jk hjk; exact hdeps jk hj hk
    have hr : DepsNamed Γ (fn.rholds.flatMap (argDeps Γ args)) :=
      DepsNamed.flatMap fun jk hjk => by
        obtain ⟨⟨hj, _⟩, hk⟩ := hrholds jk hjk; exact hdeps jk hj hk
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
    refine NameOK.keeps (Γ0 := Γ) (fun d hd => ?_) hk (fun d hd hn' hY => ?_)
    · rcases hsub d hd with hd | hd | hd
      · exact hl d hd
      · exact hheld d hd
      · exact hr d hd
    · have : d.root ∉ S := by
        rcases hsub d hd with hd | hd | hd
        · obtain ⟨jk, hjk, hdj⟩ := List.mem_flatMap.mp hd
          obtain ⟨⟨hj, _⟩, hk⟩ := hlends jk hjk
          exact hdS jk hj hk d hdj hn'
        · exact hHS d hd hn'
        · obtain ⟨jk, hjk, hdj⟩ := List.mem_flatMap.mp hd
          obtain ⟨⟨hj, _⟩, hk⟩ := hrholds jk hjk
          exact hdS jk hj hk d hdj hn'
      exact this (hYS hY)

theorem CallBT.names {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} (h : CallBT P Γ F f args E Γ1) (hn : NameWF Γ) :
    NameWF Γ1 ∧ (E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ1 E) := by
  obtain ⟨fn, Γ2, hf, hc, hb, rfl⟩ := h
  obtain ⟨hn1, hE, ⟨_, hk⟩, hA⟩ := hc.names hP hn
  have hD : ∀ a ∈ fn.bkArgs args, ∃ Ex, Γ2 a = some Ex ∧ Ex.mode = .bor ∧ Ex.ty = (argE Γ a).ty := fun a ha => by
    obtain ⟨_, _, Ea, Er, _, _, _, _, _, hEa, _, hm, _⟩ := hc.bk hf hb ha
    obtain ⟨Ex, hEx, ht, hm', _⟩ := hk a Ea hEa
    exact ⟨Ex, hEx, by rw [hm', hm], by rw [ht]; simp [argE, hEa]⟩
  -- (what is held by name owns its slot: no argument written back)
  have keep : ∀ {D : List Dep} {Γ2 : Ctx} {a : Var}, (∀ Ex, Γ2 a = some Ex → Ex.mode = .bor) → DepsNamed Γ2 D →
      DepsNamed (setE Γ2 a (backE Γ args a)) D := by
    intro D Γ2 a hma hD d hd b t hk
    obtain ⟨Er, hEr, h1, h2, h3, h4, h5⟩ := hD d hd b t hk
    refine ⟨Er, ?_, h1, h2, h3, h4, h5⟩
    have : d.root ≠ a := fun he => by rw [hma Er (he ▸ hEr)] at h4; cases h4
    simp [setE, upd_ne _ _ this, hEr]
  have := backC_ind (Γ := Γ) (args := args) (l := fn.bkArgs args)
    (Q := fun Γ2 => NameWF Γ2 ∧ (E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ2 E) ∧
      DepsNamed Γ2 (argNames Γ args) ∧
      ∀ a ∈ fn.bkArgs args, ∃ Ex, Γ2 a = some Ex ∧ Ex.mode = .bor ∧ Ex.ty = (argE Γ a).ty) ⟨hn1, hE, hA, hD⟩ (fun a ha Γ2 ⟨h1, h2, h3, h4⟩ => by
    obtain ⟨_, _, Ea, Er, _, _, _, _, _, hEa, _, hm, _⟩ := hc.bk hf hb ha
    have hma : ∀ Ex, Γ2 a = some Ex → Ex.mode = .bor ∧ Ex.ty = (argE Γ a).ty := fun Ex hEx => by
      obtain ⟨E0, h0, h⟩ := h4 a ha
      rw [hEx] at h0; cases h0; exact h
    have hma' := fun Ex hEx => (hma Ex hEx).1
    refine ⟨h1.setE (fun Ex hEx => ⟨(hma Ex hEx).2.symm, (hma Ex hEx).1.symm⟩)
      (fun Ex hEx hnm => ?_) (fun _ _ => ?_), fun hl hni => keep hma' (h2 hl hni), keep hma' h3,
      fun b hb' => ?_⟩
    rotate_left 2
    · by_cases hba : b = a
      · subst hba; exact ⟨backE Γ args b, by simp [setE], rfl, rfl⟩
      · simp only [setE, upd_ne _ _ hba]; exact h4 b hb'
    · exfalso; simp [Entry.named, (hma Ex hEx).1, Mode.ownSlot] at hnm
    · intro d hd b t hk
      simp only [backE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.cons_append, List.mem_cons,
        List.mem_append, or_self] at hd
      rcases hd with rfl | hd
      · exfalso
        have hkc : (argKindOf Γ a).coarse.isName = false := by
          rcases argRootOf_cases Γ a with ⟨_, h⟩ | ⟨_, h⟩
          · rw [h]; rfl
          · have : (⟨argRootOf Γ a, argKindOf Γ a⟩ : Dep) ∈ memDeps (argE Γ a).path := by rw [h]; exact List.mem_singleton_self _
            simpa using (List.mem_filter.mp this).2
        rw [show (argKindOf Γ a).coarse = .name b t from hk] at hkc; cases hkc
      · exact h3 d hd b t hk)
  exact ⟨this.1, this.2.1⟩

theorem recvRes_named {Γ : Ctx} {c : Var} {Ec E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ E) :
    (recvRes c Ec E).live = true → ((recvRes c Ec E).ty ≠ .int ∨ (recvRes c Ec E).mode = .rootb) →
      NameOK Γ (recvRes c Ec E) := by
  intro hl hni
  have hE' := hE hl hni
  intro d hd
  unfold Entry.vdeps at hd
  rcases List.mem_append.mp hd with hd | hd
  · split at hd
    · cases hd
    · rename_i hos
      have hos' : E.mode.ownSlot = false := by simpa [recvRes] using hos
      simp only [recvRes] at hd
      rcases List.mem_append.mp hd with hd | hd
      · exact hE' d (by simp only [Entry.vdeps, hos']; exact List.mem_append_left _ hd)
      · exact recvDeps_named _ _ _ d hd
  · simp only [recvRes] at hd
    rcases List.mem_append.mp (ownHeld_sub _ _ _ hd) with hd | hd
    · exact hE' d (by unfold Entry.vdeps; exact List.mem_append_right _ hd)
    · exact recvDeps_named _ _ _ d hd

/-! ### Statements -/

/-- What `unpair` binds holds by name only what the pair did. -/
theorem NameWF.unpair {Γ : Ctx} (hn : NameWF Γ) {y x z : Var} {E : Entry} {a b : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty ≠ .int) (hx : Γ x = none)
    (hz : Γ z = none) (hxz : x ≠ z) :
    NameWF (A2.setE (A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x
      (compE E a)) z (compE E b)) := by
    have hn1 := hn.moved hy
    have hH := moved_named hn hy hl hty
    have hxy : x ≠ y := fun e => by rw [e, hy] at hx; cases hx
    have hzy : z ≠ y := fun e => by rw [e, hy] at hz; cases hz
    have hcomp : ∀ (Γ' : Ctx) (t : Ty), DepsNamed Γ' E.held → NameOK Γ' (compE E t) := by
      intro Γ' t h
      cases t <;> first
        | (show DepsNamed Γ' ([] ++ []); exact DepsNamed.nil _)
        | (show DepsNamed Γ' (E.held ++ E.held); exact h.append h)
        | exact own_named h
        | exact own_named (h.sub (ownHeld_sub _ _ _))
    have hx1 : A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false } x = none := by
      simp [A2.setE, upd_ne _ _ hxy, A2.kill, hx]
    have hn2 := NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h) (fun _ _ => hcomp _ a hH)
    have hz2 : A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x (compE E a) z
        = none := by
      simp [A2.setE, upd_ne _ _ (Ne.symm hxz), upd_ne _ _ hzy, A2.kill, hz]
    have hk2 : Keeps (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false })
        (A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x (compE E a)) [] :=
      (Keeps.refl _ []).setE fun E0 h => by rw [hx1] at h; cases h
    have hn3 := NameWF.setE hn2 (fun Ex h => by rw [hz2] at h; cases h) (fun Ex h => by rw [hz2] at h; cases h)
      (fun _ _ => hcomp _ b (hH.keeps' hk2))
    exact hn3


/-- `takeB`'s truncation alone, before `y` is bound (AGORA-937, item 3). -/
theorem takeB_nameWF0 {Γ : Ctx} (hn : NameWF Γ) {x : Var} {i : Expr} {Ex : Entry}
    (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) :
    NameWF (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) := by
    obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) hx
    refine NameWF.setE (hn.killNames _) (fun Ex' h => ?_) (fun Ex' h hnm => ?_) (fun hl' hni => ?_)
    · obtain rfl : E' = Ex' := Option.some.inj (hE'.symm.trans h)
      rcases hE'c with rfl | rfl <;> exact ⟨rfl, rfl⟩
    · obtain rfl : E' = Ex' := Option.some.inj (hE'.symm.trans h)
      have hos := hnm.2.2.1
      rcases hE'c with rfl | rfl <;> (rw [hmx] at hos; cases hos)
    · exact (hn x Ex hx hl hni).keeps ((Keeps.refl Γ []).killNames (thruDeps (.trunc i) Γ Ex.ty Ex.path))
        (fun _ _ _ h => by cases h)

/-- AGORA-889: the context a move-out through a borrow gives its body keeps
    what it holds by name valid. -/
theorem takeB_nameWF {Γ : Ctx} (hn : NameWF Γ) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty}
    (hy : Γ y = none) (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true)
    (hty : Ex.ty = .vec t) :
    NameWF (A2.setE (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) y (compE Ex t)) := by
    obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps (.trunc i) Γ Ex.ty Ex.path) hx
    have hn2 : NameWF (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) := by
      refine NameWF.setE (hn.killNames _) (fun Ex' h => ?_) (fun Ex' h hnm => ?_) (fun hl' hni => ?_)
      · obtain rfl : E' = Ex' := Option.some.inj (hE'.symm.trans h)
        rcases hE'c with rfl | rfl <;> exact ⟨rfl, rfl⟩
      · obtain rfl : E' = Ex' := Option.some.inj (hE'.symm.trans h)
        have hos := hnm.2.2.1
        rcases hE'c with rfl | rfl <;> (rw [hmx] at hos; cases hos)
      · exact (hn x Ex hx hl hni).keeps ((Keeps.refl Γ []).killNames (thruDeps (.trunc i) Γ Ex.ty Ex.path))
          (fun _ _ _ h => by cases h)
    have hyx : y ≠ x := fun e => by rw [e, hx] at hy; cases hy
    have hy2 : (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) y = none := by
      simp only [A2.setE, upd_ne _ _ hyx, killThru]; exact killNames_none hy _
    have hx2 : (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) x = some Ex := by simp [A2.setE]
    have hnint : Ex.ty ≠ .int := by rw [hty]; simp
    exact NameWF.setE hn2 (fun Ex' h => by rw [hy2] at h; cases h)
      (fun Ex' h => by rw [hy2] at h; cases h)
      (fun _ _ => (hn2 x Ex hx2 hl (Or.inl hnint)).mono (fun dd hdd => by
        unfold Entry.vdeps; exact List.mem_append_right _ (compE_vdeps_sub Ex t dd hdd)))

/-- AGORA-897: the same for an element type that holds views (`editBV`'s
    truncation). -/
theorem takeBV_nameWF {Γ : Ctx} (hn : NameWF Γ) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty}
    (hy : Γ y = none) (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true)
    (hty : Ex.ty = .vec t) :
    NameWF (A2.setE (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) y (compE Ex t)) := by
    obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills (.trunc i) Γ Ex.ty Ex.path) hx
    have hn2 : NameWF (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) := by
      refine NameWF.setE ((hn.killHv _).holdOn (fun d hd => by cases hd)) (fun Ex' h => ?_)
        (fun Ex' h hnm => ?_) (fun hl' hni => ?_)
      · obtain ⟨E2, h2, rfl⟩ := holdOn_get h
        have h2' : killHv (thruKills (.trunc i) Γ Ex.ty Ex.path) Γ x = some E2 := h2
        rw [hE'] at h2'; cases h2'
        split <;> (rcases hE'c with rfl | rfl <;> exact ⟨rfl, rfl⟩)
      · obtain ⟨E2, h2, rfl⟩ := holdOn_get h
        have h2' : killHv (thruKills (.trunc i) Γ Ex.ty Ex.path) Γ x = some E2 := h2
        rw [hE'] at h2'; cases h2'
        have hos := hnm.2.2.1
        revert hos; split <;> (rcases hE'c with rfl | rfl <;> (intro hos; simp [hmx, Mode.ownSlot] at hos))
      · exact (hn x Ex hx hl hni).keeps
          (((Keeps.refl Γ []).killHv (thruKills (.trunc i) Γ Ex.ty Ex.path)).holdOn _ _)
          (fun _ _ _ h => by cases h)
    have hyx : y ≠ x := fun e => by rw [e, hx] at hy; cases hy
    have hy2 : (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) y = none := by
      simp only [A2.setE, upd_ne _ _ hyx]; exact holdOn_none (killHv_none hy _)
    have hx2 : (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) x = some Ex := by simp [A2.setE]
    have hnint : Ex.ty ≠ .int := by rw [hty]; simp
    exact NameWF.setE hn2 (fun Ex' h => by rw [hy2] at h; cases h)
      (fun Ex' h => by rw [hy2] at h; cases h)
      (fun _ _ => (hn2 x Ex hx2 hl (Or.inl hnint)).mono (fun dd hdd => by
        unfold Entry.vdeps; exact List.mem_append_right _ (compE_vdeps_sub Ex t dd hdd)))

/-- AGORA-1174 (item 3): re-viewing a kept call's ghost at its result
    holds nothing by name. -/
theorem NameWF.kept {Γ1 : Ctx} {x sv : Var} {E : Entry} {u : Ty} {l : Bool} {y : Var}
    (hn : NameWF (A2.setE Γ1 x E)) (hsvx : sv ≠ x) (hG : Γ1 sv = some { ghostE u y with live := l }) :
    NameWF (upd (A2.setE Γ1 x E) sv (some (ghostE u x))) := by
  have hG' : A2.setE Γ1 x E sv = some { ghostE u y with live := l } := by
    simp [A2.setE, upd_ne _ _ hsvx, hG]
  exact NameWF.setE (x := sv) hn (fun Ex h => by rw [hG'] at h; cases h; simp [ghostE])
    (fun Ex h hnm => by rw [hG'] at h; cases h; simp [Entry.named, ghostE, Mode.ownSlot] at hnm)
    (fun _ _ d hd b t hk => by simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; cases hk)

/-- Source code keeps what contexts hold by name valid. -/
theorem StmtT.names {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : s.src = true → NameWF Γ → NameWF Δ := by
  induction ht with
  | skip => exact fun _ h => h
  | seq _ _ _ iha ihb =>
    intro hs hn; simp only [Stmt.src, Bool.and_eq_true] at hs; exact ihb hs.2 (iha hs.1 hn)
  | sub hw _ ho ih =>
    intro hs hn
    rcases ho with rfl | ho
    · exact ih hs hw.names
    · exact ho.names
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw hks hx _ hy hys _ _ _ hH hsw _ _ ih =>
    intro _ hn
    exact (ih hks (hn.keep hx hys.names hH)).exitScope x
  | @letki _ Γ Δ F x y k Ey a b hks hx _ hy hys _ _ _ hH _ _ ih =>
    intro _ hn
    exact (ih hks (hn.keep hx hys.names (by simpa using hH))).exitScope x
  | @letks _ Γ Δ F x y z k Ey Ez u sw hks hx _ hy hys _ _ _ hH _ _ ih =>
    intro _ hn
    exact (ih hks (hn.keepSelf hx hy hys hH)).exitScope x
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx hxl _ _ _ _ _ hxn _ hy hys hz hzl hzk hH =>
    intro _ hn
    obtain ⟨_, _, hxys, hxH⟩ := assignk_ne hx hxl hxn hy hys hz hzl hzk
    have := (unbind_of_exit hxn (hn.exitScope x)).keep (tz := Ty.kprod sw Ey.ty Ez.ty) (upd_same _ _ _)
      (hys.unbind hxys).names (hH.unbind hxH)
    rwa [keepCtx_unbind] at this
  | @assignm _ Γ F x y Ex Ey hx hxl _ _ _ _ _ hxn _ hy hys hH =>
    intro _ hn
    obtain ⟨_, hxys, hxH⟩ := assignm_ne hx hxl hxn hy hys
    have := (unbind_of_exit hxn (hn.exitScope x)).keep (tz := Ey.ty) (upd_same _ _ _)
      (hys.unbind hxys).names (((show KeepH Γ [y] (Ey.held ++ []) by rw [List.append_nil]; exact hH).unbind hxH))
    rwa [keepCtx_unbind] at this
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw hks hx _ hy hys _ _ _ hH hsw _ _ _ _ _ _ ih =>
    intro _ hn
    exact (ih hks (hn.keep hx hys.names hH)).exitScope x
  | @letak _ Γ Δ F x y k Ey t hks hx _ _ hys _ _ _ _ _ _ ih =>
    intro _ hn
    exact (ih hks (hn.arcKeep hx (hys.names y (by simp)))).exitScope x
  | @letu _ Γ Δ F x t k hks hx _ _ _ _ _ _ ih =>
    intro _ hn
    exact (ih hks (NameWF.setE hn (fun Ex h => by rw [hx] at h; cases h) (fun Ex h => by rw [hx] at h; cases h)
      (fun _ _ d hd _ _ _ => by simp [Entry.vdeps] at hd))).exitScope x
  | @letv _ Γ Γ1 Δ F x r k E hks hx _ hr _ _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE, _⟩ := hr.names hn
    have hx1 : Γ1 x = none := by
      have := (hr.domMode).1 x; rw [hx] at this; cases h : Γ1 x <;> simp_all
    exact (ih hks ((NameWF.setE (E := E) hn1 (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h) hE).bindE r)).exitScope x
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey E hks hx _ _ _ _ _ _ hr _ _ _ _ _ _ ihs ihp =>
    intro _ hn
    obtain ⟨hn1, hE, _⟩ := hr.names (hn.kill .replace false y)
    have hx1 : Γ1 x = none := by
      have := (hr.domMode).1 x; simp only [A2.kill, hx, Option.map_none] at this
      cases h : Γ1 x <;> simp_all
    exact (ihp rfl (ihs hks (NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h)
      (fun Ex h => by rw [hx1] at h; cases h) hE))).exitScope x
  | @withLock _ Γ Δ F a x k Ea t hks hx _ _ _ _ _ _ _ _ _ _ ih =>
    intro _ hn
    exact (ih hks (NameWF.setE hn (fun Ex h => by rw [hx] at h; cases h) (fun Ex h => by rw [hx] at h; cases h)
      (fun _ _ => by unfold NameOK; rw [lockE_vdeps]; exact DepsNamed.nil _))).exitScope x
  | @letd _ Γ Γ1 Δ F x f r k E t H τ hks hx _ hr hmo hty hstr _ _ hH _ _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE, _⟩ := hr.names hn
    have hx1 : Γ1 x = none := by
      have := (hr.domMode).1 x; rw [hx] at this; cases h : Γ1 x <;> simp_all
    have hne : E.ty ≠ .int := hty.ne_int hstr
    exact (ih hks (NameWF.setE hn1 (E := Entry.arm { E with ty := τ, held := H })
      (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h)
      (fun hl _ => (hE hl (Or.inl hne)).widen hmo hH))).exitScope x
  | @letcall _ Γ Γ1 Δ F x f args k E hks hx _ hc _ _ _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE⟩ := hc.names hP hn
    have hx1 : Γ1 x = none := by
      have := (hc.domMode).1 x; rw [hx] at this; cases h : Γ1 x <;> simp_all
    exact (ih hks (NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h) hE)).exitScope x
  | @letcallk _ Γ Γ1 Δ F x f args k E j u sv hks hx _ hc hk _ _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE, _⟩ := hc.names hP hn
    have hx1 : Γ1 x = none := by
      have := (hc.domMode).1 x; rw [hx] at this; cases h : Γ1 x <;> simp_all
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    exact (ih hks ((NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h)
      hE).kept hk.get.2.1 hl)).exitScope x
  | @letrec _ Γ Γ1 Δ F x f k E fn hks hx _ _ _ _ _ hc _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE, _⟩ := hc.names hP hn
    have hx1 : Γ1 x = none := by
      have := (hc.domMode).1 x; rw [hx] at this; cases h : Γ1 x <;> simp_all
    exact (ih hks (NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h) hE)).exitScope x
  | @callc _ Γ Γ1 Δ F x c j zs k Ec E ms q σ sig hks hx _ hc htc _ _ _ _ hcT _ _ _ _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE, hk⟩ := hcT.names hP hn
    have hx1 : Γ1 x = none := by
      have := (hcT.domMode).1 x; rw [hx] at this; cases h : Γ1 x <;> simp_all
    exact (ih hks (NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h) (fun Ex h => by rw [hx1] at h; cases h)
      (recvRes_named hE))).exitScope x
  | @callcE _ Γ Γ1 Δ F x c j zs k Ec E ms q σ sig b hks hx _ _ _ _ _ _ _ _ _ _ _ _ _ hcT _ _ _ _ _ _ ih =>
    intro _ hn
    obtain ⟨hn1, hE, _⟩ := hcT.names hP (hn.kill _ _ _)
    have hx1 : Γ1 x = none := by
      have := (hcT.domMode).1 x; simp only [A2.kill, hx, Option.map_none, Option.isSome_none] at this
      cases h : Γ1 x <;> simp_all
    exact (ih hks ((NameWF.setE hn1 (fun Ex h => by rw [hx1] at h; cases h)
      (fun Ex h => by rw [hx1] at h; cases h) hE).kill _ _ _)).exitScope x
  | @unpair _ Γ Δ F y x z k E a b hks hy hl _ hty _ hx hz hxz _ _ _ _ _ _ _ _ _ _ ih =>
    intro _ hn
    exact ((ih hks ((hn.unpair hy hl (unpair_ne_int hty) hx hz hxz).bindE2 hxz y)).exitScope z).exitScope x
  | @assign _ Γ Γ1 F x r Ex E hx _ hmodes hr hty hxd _ _ =>
    intro _ hn
    obtain ⟨hn1, hE, X, hk⟩ := hr.names hn
    obtain ⟨Ex1, hx1, ht1, hm1, _⟩ := hk x Ex hx
    have hos : Ex.mode.ownSlot = E.mode.ownSlot := by
      rcases hmodes with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> rw [h1, h2] <;> rfl
    have hti : ∀ (hni : ({ E with mode := Ex.mode } : Entry).ty ≠ .int ∨
        ({ E with mode := Ex.mode } : Entry).mode = .rootb), E.ty ≠ .int := by
      intro hni
      rcases hni with h | h
      · exact h
      · exfalso; simp only at h
        rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ <;> rw [h1] at h <;> cases h
    refine NameWF.bindEM ?_ r
    refine hn1.replaced (fun Ex' h => ?_) (fun _ _ d hd _ h => ?_) (fun hl hni => ?_)
    · rw [hx1] at h; cases h
      exact ⟨by rw [ht1, hty], by rw [hm1]⟩
    · rw [vdeps_mode hos] at hd; exact hxd (h ▸ List.mem_map_of_mem hd)
    · have hN := hE hl (Or.inl (hti hni))
      refine NameOK.keeps (Γ0 := Γ1) ?_ ((Keeps.refl _ []).kill _ _ _) (fun _ _ _ h => by cases h)
      show DepsNamed Γ1 ({ E with mode := Ex.mode } : Entry).vdeps
      rw [vdeps_mode hos]; exact hN
  | ite _ _ _ _ _ iha _ => intro hs hn; simp only [Stmt.src, Bool.and_eq_true] at hs; exact iha hs.1 hn
  | «while» => exact fun _ h => h
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D hx hlx htx _ _ hy hly htyy _ hpa _ hx1 hl1 =>
    intro _ hn
    obtain ⟨hn1, hD, hky⟩ := hpa.names hy hly htyy hn
    obtain ⟨Ex2, hx2, ht2, _⟩ := hky x Ex hx
    rw [hx1] at hx2; cases hx2
    refine NameWF.pushE ?_ y Ey
    refine NameWF.setE (hn1.kill _ _ _) (fun Ex' h => ?_) (fun Ex' h hnm => Or.inl ?_) (fun hl hni => ?_)
    · simp only [A2.kill, hx1, Option.map_some, Option.some.injEq] at h; subst h
      exact ⟨by rw [killE_ty], by rw [killE_mode]⟩
    · simp only [A2.kill, hx1, Option.map_some, Option.some.injEq] at h; subst h
      replace hnm : Ex1.named := by
        unfold killE at hnm; split at hnm
        · simp [Entry.named] at hnm
        · exact hnm
      have hv : t.holdsView = false := by have h' := hnm.2.2.2; rw [ht2, htx] at h'; exact h'
      exact ⟨hnm.1, by simp [hnm.2.1, ownHeld, hv], hnm.2.2.1, hnm.2.2.2⟩
    · have hN := hn1 x Ex1 hx1 hl1 (by
        rcases hni with h | h
        · exact Or.inl h
        · exact Or.inr h)
      refine NameOK.keeps (Γ0 := Γ1) ?_ ((Keeps.refl _ []).kill _ _ _) (fun _ _ _ h => by cases h)
      intro d hd
      simp only [Entry.vdeps, List.mem_append] at hd
      rcases hd with hd | hd | hd
      · exact hN d (List.mem_append_left _ hd)
      · exact hN d (List.mem_append_right _ hd)
      · exact hD d (ownHeld_sub _ _ _ hd)
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ harg hyx hx1 hl1 _ =>
    intro _ hn
    have hn1 : NameWF Γ1 := harg.names hn
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    have hm1 : Ex1.mode = .bor := by rw [hE1, hmx]
    obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex1.path) hx1
    refine NameWF.setE (hn1.killNames _) (fun Ex' h => ?_) (fun Ex' h hnm => ?_) (fun hl hni => ?_)
    · obtain rfl : E' = Ex' := Option.some.inj (hE'.symm.trans h)
      rcases hE'c with rfl | rfl <;> exact ⟨rfl, rfl⟩
    · obtain rfl : E' = Ex' := Option.some.inj (hE'.symm.trans h)
      have hos := hnm.2.2.1
      rcases hE'c with rfl | rfl <;> (rw [hm1] at hos; cases hos)
    · exact (hn1 x Ex1 hx1 hl hni).keeps ((Keeps.refl Γ1 []).killNames (thruDeps op Γ1 Ex.ty Ex1.path))
        (fun _ _ _ h => by cases h)
  | @takeB _ Γ Δ F x y i k Ex t hks hy _ hx hmx hl hty _ _ _ _ _ _ _ ih =>
    -- AGORA-889: `editB`'s truncation, then `y` bound as `letv` binds
    exact fun _ hn => (ih hks (takeB_nameWF hn hy hx hmx hl hty)).exitScope y
  | @takeBV _ Γ Δ F x y i k Ex t hks hy _ hx hmx hl hty _ _ _ _ _ _ _ _ _ ih =>
    -- AGORA-897: `editBV`'s truncation, then `y` bound as `letv` binds
    exact fun _ hn => (ih hks (takeBV_nameWF hn hy hx hmx hl hty)).exitScope y
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ _ harg hyx hx1 hl1 _ hthru _ =>
    intro _ hn
    have hn1 : NameWF Γ1 := harg.names hn
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    have hm1 : Ex1.mode = .bor := by rw [hE1, hmx]
    have hos : Ex1.mode.ownSlot = false := by rw [hm1]; rfl
    have hxr := hthru.not_root hx1 hos
    have hk : Keeps Γ1 (holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1)) [] :=
      ((Keeps.refl Γ1 []).killHv _).holdOn _ _
    obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex1.path) hx1
    refine NameWF.setE ((hn1.killHv _).holdOn memDeps_noName) (fun Ex' h => ?_) (fun Ex' h hnm => ?_)
      (fun hl hni => ?_)
    · obtain ⟨E2, h2, rfl⟩ := holdOn_get h
      rw [ite_eq_right hxr]
      have h2' : killHv (thruKills op Γ1 Ex.ty Ex1.path) Γ1 x = some E2 := h2
      rw [hE'] at h2'; cases h2'
      rcases hE'c with rfl | rfl <;> exact ⟨rfl, rfl⟩
    · obtain ⟨E2, h2, rfl⟩ := holdOn_get h
      rw [ite_eq_right hxr] at hnm
      have h2' : killHv (thruKills op Γ1 Ex.ty Ex1.path) Γ1 x = some E2 := h2
      rw [hE'] at h2'; cases h2'
      have hmE : E'.mode = Ex1.mode := by rcases hE'c with rfl | rfl <;> rfl
      have := hnm.2.2.1
      rw [hmE, hos] at this; cases this
    · have hN := hn1 x Ex1 hx1 hl1 hni
      refine NameOK.keeps (Γ0 := Γ1) (fun d hd b t' hk' => ?_) hk (fun _ _ _ h => by cases h)
      have hd' : d ∈ Ex1.vdeps ∨ d ∈ memDeps D := by
        simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd ⊢
        rcases hd with hd | hd | hd
        · exact Or.inl (Or.inl hd)
        · exact Or.inl (Or.inr hd)
        · exact Or.inr hd
      rcases hd' with hd' | hd'
      · exact hN d hd' b t' hk'
      · have := memDeps_noName d hd'; rw [hk'] at this; cases this
  | insert _ _ _ _ ih => exact fun _ hn => ih rfl hn
  | @free _ Γ F x E t hx _ _ _ _ _ =>
    intro _ hn
    exact hn.moved hx
  | panic _ hnΔ _ _ => exact fun _ _ => hnΔ
  | catchR => intro hs; simp [Stmt.src] at hs
  | scope => intro hs; simp [Stmt.src] at hs
  | give => intro hs; simp [Stmt.src] at hs
  | scopeD => intro hs; simp [Stmt.src] at hs
  | scopeL => intro hs; simp [Stmt.src] at hs
  | rbind => intro hs; simp [Stmt.src] at hs
  | frozen => intro hs; simp [Stmt.src] at hs

  | exit _ _ hnΔ _ _ => exact fun _ _ => hnΔ
  | loop _ _ _ hnΔ _ _ => exact fun _ _ => hnΔ
  | block _ ih => exact ih
end A2
