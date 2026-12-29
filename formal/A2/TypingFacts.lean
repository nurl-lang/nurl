module

public import A2.StepFrame
public import A2.MoveKeep
public import A2.ArcKeep

@[expose] public section

/-! A2 — facts about the typing rules themselves. -/

namespace A2


theorem Exits.up_mono {ξ ξ' : Exits} (h : ∀ n Γ, ξ n Γ → ξ' n Γ) {n : Nat} {Γ : Ctx} (hu : ξ.up n Γ) :
    ξ'.up n Γ :=
  hu.elim (fun h0 => Or.inl (h _ _ h0)) (fun ⟨Γ0, hw, h0⟩ => Or.inr ⟨Γ0, hw, h _ _ h0⟩)

/-- AGORA-1058: an element frame's exits allow at least as much as the
    frame's own do. -/
theorem Exits.give_mono {ξ ξ' : Exits} (h : ∀ n Γ, ξ n Γ → ξ' n Γ) {F : List Var} {v x : Var} :
    ∀ n Γ, ξ.give F v x n Γ → ξ'.give F v x n Γ :=
  fun _ _ ⟨Δ0, Δ, hp, hw, hn, hu⟩ => ⟨Δ0, Δ, hp, hw, hn, Exits.up_mono h hu⟩

/-- AGORA-1058: `PushT` from the push rule's premises ... -/
theorem PushT.mk' {Γ Γ1 : Ctx} {F : List Var} {x y : Var} {Ex Ey Ex1 : Entry} {t : Ty} {D : List Dep}
    (h1 : Γ x = some Ex) (h2 : Ex.live = true) (h3 : Ex.ty = .vec t) (h4 : canDo Ex.mode .realloc)
    (h5 : x ∉ F) (h6 : Γ y = some Ey) (h7 : Ey.live = true) (h8 : Ey.ty = t) (h9 : y ≠ x)
    (h10 : PushArg Γ F y Ey t D Γ1) (h11 : x ∉ roots D) (h12 : Γ1 x = some Ex1) (h13 : Ex1.live = true)
    (h14 : DtorSafe Γ1 .realloc t.holdsView x) (h15 : Ex1.dbind = true → ownHeld true t D ⊆ Ex1.held)
    (h16 : OwnFree x Ex) :
    PushT Γ F x y (setE (kill .realloc t.holdsView x Γ1) x
      (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })) :=
  ⟨Γ1, Ex, Ey, Ex1, t, D, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, h16, rfl⟩

/-- ... and it is the push's typing. -/
theorem PushT.stmt {P : Prog} {ξ : Exits} {Γ Δ : Ctx} {F : List Var} {x y : Var} (h : PushT Γ F x y Δ) :
    StmtT P ξ Γ F (.push x y) Δ := by
  obtain ⟨Γ1, Ex, Ey, Ex1, t, D, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, h16, rfl⟩ := h
  exact StmtT.push h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16

/-! AGORA-1174 (item 3): a call leaves a binding that is no argument of it
as it was, ended at most: what a kept call's view is in the call's
summary. -/

/-- `y`'s entry is `E0`'s, ended or not. -/
def KillsOnly (y : Var) (E0 : Entry) (Γ : Ctx) : Prop := ∃ E, Γ y = some E ∧ E = { E0 with live := E.live }

theorem KillsOnly.kill {y : Var} {E0 : Entry} {Γ : Ctx} (h : KillsOnly y E0 Γ) (e : Eff) (hv : Bool) (a : Var) :
    KillsOnly y E0 (A2.kill e hv a Γ) := by
  obtain ⟨E, hE, he⟩ := h
  refine ⟨killE e hv a E, by simp [A2.kill, hE], ?_⟩
  unfold killE; split
  · rw [he]
  · exact he

theorem KillsOnly.setE_ne {y : Var} {E0 : Entry} {Γ : Ctx} (h : KillsOnly y E0 Γ) {a : Var} (hya : y ≠ a)
    (E : Entry) : KillsOnly y E0 (A2.setE Γ a E) := by
  obtain ⟨E1, hE, he⟩ := h
  exact ⟨E1, by simp [A2.setE, upd_ne _ _ hya, hE], he⟩

theorem KillsOnly.killNames {y : Var} {E0 : Entry} {Γ : Ctx} (h : KillsOnly y E0 Γ) :
    ∀ ds, KillsOnly y E0 (A2.killNames ds Γ)
  | [] => h
  | _d :: ds => (KillsOnly.killNames h ds).kill _ _ _

theorem KillsOnly.callPostAux {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} {E0 : Entry} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx), y ∉ as → KillsOnly y E0 Γ →
      KillsOnly y E0 (A2.callPostAux Γ0 fn args ps as i Γ) := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ h; cases as <;> simpa [A2.callPostAux] using h
  | cons p ps ih =>
    intro as i Γ hy h
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> simpa [A2.callPostAux] using h
    | cons a as =>
      have hya : y ≠ a := fun e => hy (by simp [e])
      have hy' : y ∉ as := fun hm => hy (List.mem_cons_of_mem _ hm)
      cases pm with
      | inp =>
        simp only [A2.callPostAux]; split
        · exact ih as (i + 1) _ hy' (h.kill _ _ _)
        · exact ih as (i + 1) Γ hy' h
      | sink => exact ih as (i + 1) _ hy' ((h.kill _ _ _).setE_ne hya _)
      | inout b => exact ih as (i + 1) _ hy' ((h.kill _ _ _).setE_ne hya _)

/-- The view a kept call keeps is, in the call's summary, the caller's,
    ended or not. -/
theorem CallT.kept_sv {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {E : Entry}
    {j : Nat} {u : Ty} {sv : Var} (hc : CallT P Γ F f args E Γ1) (hk : KeptCall P Γ F x f args j u sv) :
    ∃ l, Γ1 sv = some { ghostE u (args.getD j 0) with live := l } := by
  obtain ⟨fn, hfn, _, _, _, _, _, rfl, _⟩ := hc
  obtain ⟨fn', hfn', _, _, _, _, _, hsv, _, _, hsva, _⟩ := hk
  rw [hfn] at hfn'; cases hfn'
  obtain ⟨E1, h1, he⟩ := ((KillsOnly.callPostAux (Γ0 := Γ) (fn := fn) (args := args)
    (E0 := ghostE u (args.getD j 0)) fn.params args 0 Γ hsva
    ⟨_, hsv, by simp [ghostE]⟩).killNames (mutNames Γ args))
  exact ⟨E1.live, by rw [← he]; exact h1⟩

/-- ... and the result of a kept call is owned. -/
theorem CallT.kept_res {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {E : Entry}
    {j : Nat} {u : Ty} {sv : Var} (hc : CallT P Γ F f args E Γ1) (hk : KeptCall P Γ F x f args j u sv) :
    E.mode = .own := by
  obtain ⟨fn, hfn, _, _, _, _, rfl, _, _⟩ := hc
  obtain ⟨fn', hfn', hro, _⟩ := hk
  rw [hfn] at hfn'; cases hfn'
  simp [callRes, resMode, hro]

/-- Agora #871: a typing holds under any exit targets that allow at least as
    much (`StmtT.mono`): the targets are read only by `exit`. -/
theorem StmtT.mono {P : Prog} {ξ : Exits} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (h : StmtT P ξ Γ F s Δ) : ∀ {ξ' : Exits}, (∀ n Γ, ξ n Γ → ξ' n Γ) → StmtT P ξ' Γ F s Δ := by
  induction h with
  | skip  => intro ξ' hξ; exact StmtT.skip
  | seq a0 a1 a2 ih0 ih1 => intro ξ' hξ; exact StmtT.seq a0 (ih0 hξ) (ih1 hξ)
  | letv a0 a1 a2 a3 a4 a5 a6 ih0 => intro ξ' hξ; exact StmtT.letv a0 a1 a2 a3 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a5 a6
  | letu a0 a1 a2 a3 a4 a5 a6 a7 ih0 => intro ξ' hξ; exact StmtT.letu a0 a1 a2 a3 a4 a5 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a7
  | letk a0 a1 a2 a3 a4 a5 a6 a7 a8 c0 a9 a10 ih0 => intro ξ' hξ; exact StmtT.letk a0 a1 a2 a3 a4 a5 a6 a7 a8 c0 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a10
  | letks a0 a1 a2 a3 a4 a5 a6 a7 a8 c0 a10 ih0 => intro ξ' hξ; exact StmtT.letks a0 a1 a2 a3 a4 a5 a6 a7 a8 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a10
  | letki a0 a1 a2 a3 a4 a5 a6 a6f a7 c0 a10 ih0 => intro ξ' hξ; exact StmtT.letki a0 a1 a2 a3 a4 a5 a6 a6f a7 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a10
  | letak a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ih0 => intro ξ' hξ; exact StmtT.letak a0 a1 a2 a3 a4 a5 a6 a7 a8 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a10
  | letdk a0 a1 a2 a3 a4 a5 a6 a7 a8 c0 b0 b1 b2 a9 a10 a11 ih0 => intro ξ' hξ; exact StmtT.letdk a0 a1 a2 a3 a4 a5 a6 a7 a8 c0 b0 b1 b2 (ih0 (fun _ _ h => ⟨h.1, h.2.1, hξ _ _ h.2.2⟩)) a10 a11
  | letcall a0 a1 a2 a3 a4 a5 a6 a7 ih0 => intro ξ' hξ; exact StmtT.letcall a0 a1 a2 a3 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a5 a6 a7
  | letcallk a0 a1 a2 a3 a4 a5 a6 a7 ih0 => intro ξ' hξ; exact StmtT.letcallk a0 a1 a2 a3 a4 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a6 a7
  | scope a0 a1 a2 a3 ih0 => intro ξ' hξ; exact StmtT.scope a0 a1 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a3
  | rbind a0 a1 a2 a3 a4 a5 a6 ih0 => intro ξ' hξ; exact StmtT.rbind a0 a1 a2 a3 a4 a5 a6
  | frozen a0 a1 a2 a3 ih0 => intro ξ' hξ; exact StmtT.frozen a0 a1 a2 a3
  | assign a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 => intro ξ' hξ; exact StmtT.assign a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
  | assignk a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 => intro ξ' hξ; exact StmtT.assignk a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15
  | assignm a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 => intro ξ' hξ; exact StmtT.assignm a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11
  | ite a0 a1 a2 a3 a4 ih0 ih1 => intro ξ' hξ; exact StmtT.ite a0 a1 a2 (ih0 hξ) (ih1 hξ)
  | «while» a0 a1 a2 ih0 => intro ξ' hξ; exact StmtT.«while» a0 a1 (ih0 hξ)
  | push a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 => intro ξ' hξ; exact StmtT.push a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15
  | free a0 a1 a2 a3 a4 a5 a6 => intro ξ' hξ; exact StmtT.free a0 a1 a2 a3 a4 a5 a6
  | sub a0 a1 a2 ih0 => intro ξ' hξ; exact StmtT.sub a0 (ih0 hξ) a2
  | panic a0 a1 a2 a3 a4 a5 a6 a7 => intro ξ' hξ; exact StmtT.panic a0 a1 a2 a3 a4 a5 a6 a7
  | letrec a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 ih0 => intro ξ' hξ; exact StmtT.letrec a0 a1 a2 a3 a4 a5 a6 a7 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a9
  | unpair a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 a16 a17 a18 ih0 => intro ξ' hξ; exact StmtT.unpair a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 (ih0 (fun _ _ h => ⟨h.1, h.2.1, hξ _ _ h.2.2⟩)) a12 a13 a14 a15 a16 a17 a18
  | callc a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 ih0 => intro ξ' hξ; exact StmtT.callc a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a12 a13 a14
  | catchR a0 a1 a2 a3 a4 a5 ih0 => intro ξ' hξ; exact StmtT.catchR a0 a1 a2 a3 a4 a5
  | letd a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 ih0 => intro ξ' hξ; exact StmtT.letd a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 (ih0 (fun _ _ h => ⟨h.1, h.2.1, hξ _ _ h.2.2⟩)) a11 a12
  | withLock a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 ih0 => intro ξ' hξ; exact StmtT.withLock a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11
  | scopeL a0 a1 a2 a3 a4 a5 a6 a7 a8 ih0 => intro ξ' hξ; exact StmtT.scopeL a0 a1 a2 a3 a4 a5 a6 a7 a8
  | insert a0 a1 a2 a3 ih0 => intro ξ' hξ; exact StmtT.insert a0 a1 a2 a3
  | withElem a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 ih0 ih1 => intro ξ' hξ; exact StmtT.withElem a0 a1 a2 a3 a4 a5 a6 a7 a8 (ih0 (Exits.give_mono (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩))) a10 a11 a12 a13 a14
  | give a0 a1 a2 a3 ih0 ih1 => intro ξ' hξ; exact StmtT.give a0 (ih0 (Exits.give_mono hξ)) a2 a3
  | callcE a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 a16 a17 a18 a19 a20 a21 ih0 => intro ξ' hξ; exact StmtT.callcE a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a17 a18 a19 a20 a21
  | scopeD a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ih0 => intro ξ' hξ; exact StmtT.scopeD a0 a1 (ih0 (fun _ _ h => ⟨h.1, h.2.1, hξ _ _ h.2.2⟩)) a3 a4 a5 a6 a7 a8 a9 a10
  | editB a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a11 a12 a13 => intro ξ' hξ; exact StmtT.editB a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a11 a12 a13
  | editBV a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 a16 => intro ξ' hξ; exact StmtT.editBV a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 a14 a15 a16
  | takeB a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a11 a12 _ a14 ih0 =>
    intro ξ' hξ
    exact StmtT.takeB a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a11 a12 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a14
  | takeBV a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 _ a15 ih0 =>
    intro ξ' hξ
    exact StmtT.takeBV a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 (ih0 (fun _ _ h => ⟨h.1, hξ _ _ h.2⟩)) a15
  | exit a0 a1 a2 a3 a4 a5 a6 a7 a8 => intro ξ' hξ; exact StmtT.exit (a0.elim (fun h => Or.inl (hξ _ _ h)) (fun ⟨Γ0, hw, h⟩ => Or.inr ⟨Γ0, hw, hξ _ _ h⟩)) a1 a2 a3 a4 a5 a6 a7 a8
  | block a0 ih0 => intro ξ' hξ; exact StmtT.block (ih0 (fun n _ h => by cases n with | zero => exact h | succ n => exact hξ _ _ h))
  | loop a0 a1 a2 a3 a4 a5 a6 a7 a8 a9 ih0 => intro ξ' hξ; exact StmtT.loop a0 (ih0 hξ) a2 a3 a4 a5 a6 a7 a8 a9

/-- ... so one under no exit holds under any. -/
theorem StmtT.ofNone {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (h : StmtT P .none Γ F s Δ) {ξ : Exits} : StmtT P ξ Γ F s Δ :=
  h.mono fun _ _ h => h.elim

theorem StmtT.weakenIn {P : Prog} {Γ Γ0 Δ : Ctx} {F : List Var} {s : Stmt} (hw : Weaker Γ Γ0)
    (h : StmtT P ξ Γ0 F s Δ) : StmtT P ξ Γ F s Δ := StmtT.sub hw h (Or.inl rfl)

theorem StmtT.weakenOut {P : Prog} {Γ Δ0 Δ : Ctx} {F : List Var} {s : Stmt} (hwf : CtxWF Γ)
    (hnw : NameWF Γ) (h : StmtT P ξ Γ F s Δ0) (hw : Δ0 = Δ ∨ Weaker Δ0 Δ) : StmtT P ξ Γ F s Δ :=
  StmtT.sub (Weaker.refl hwf hnw) h hw

theorem weakerEq_trans {Γ1 Γ2 Γ3 : Ctx} (h1 : Γ1 = Γ2 ∨ Weaker Γ1 Γ2) (h2 : Γ2 = Γ3 ∨ Weaker Γ2 Γ3) :
    Γ1 = Γ3 ∨ Weaker Γ1 Γ3 := by
  rcases h1 with rfl | h1 <;> rcases h2 with rfl | h2
  · exact Or.inl rfl
  · exact Or.inr h2
  · exact Or.inr h1
  · exact Or.inr (h1.trans h2)

/-- A `skip` only weakens. -/
theorem skip_inv {P : Prog} {Γ Δ : Ctx} {F : List Var} (h : StmtT P ξ Γ F .skip Δ) :
    Γ = Δ ∨ Weaker Γ Δ := by
  generalize hs : Stmt.skip = s at h
  induction h with
  | skip => exact Or.inl rfl
  | sub hw _ ho ih => exact weakerEq_trans (Or.inr hw) (weakerEq_trans (ih hs) ho)
  | _ => cases hs

/-- AGORA-374: a typed push changes an owner or a parameter it may grow,
    whose type is a `Vec` (what renaming the `insert` that wraps it needs). -/
theorem push_canDo {P : Prog} {Γ Δ : Ctx} {F : List Var} {x y : Var} (h : StmtT P ξ Γ F (.push x y) Δ) :
    ∃ Ex t, Γ x = some Ex ∧ Ex.ty = .vec t ∧ canDo Ex.mode .realloc := by
  generalize hs : Stmt.push x y = s at h
  induction h with
  | push hx _ hty hcan => cases hs; exact ⟨_, _, hx, hty, hcan⟩
  | sub hw _ _ ih =>
    obtain ⟨Ex, t, hx, hty, hcan⟩ := ih hs
    obtain ⟨E, hE, hwe⟩ := hw.get' hx
    exact ⟨E, t, hE, hwe.ty ▸ hty, hwe.mode ▸ hcan⟩
  | _ => cases hs

/-! ### Kills, scope ends and rerooting are monotone -/

theorem hits_mono {e : Eff} {hv : Bool} {x : Var} {E E' : Entry} (hw : EntryWeaker E E')
    (hl : E'.live = true) (h : hits e hv x E = true) : hits e hv x E' = true := by
  obtain ⟨ht, hm, _, hlv⟩ := hw
  obtain ⟨_, hp, hh⟩ := hlv hl
  unfold hits at h ⊢
  rw [ht, hm]
  simp only [Bool.and_eq_true, List.any_eq_true] at h ⊢
  obtain ⟨h1, d, hd, h2⟩ := h
  refine ⟨h1, d, ?_, h2⟩
  unfold Entry.vdeps at hd ⊢
  rw [hm]
  simp only [List.mem_append] at hd ⊢
  rcases hd with hd | hd
  · left
    cases ho : E.mode.ownSlot with
    | true => simp [ho] at hd
    | false => simp only [ho, Bool.false_eq_true, ↓reduceIte] at hd ⊢; exact hp ho hd
  · exact Or.inr (hh hd)

theorem killE_weaker {e : Eff} {hv : Bool} {x : Var} {E E' : Entry} (hw : EntryWeaker E E') :
    EntryWeaker (killE e hv x E) (killE e hv x E') := by
  have hw' := hw
  obtain ⟨ht, hm, hr, hlv, hd, hb, ha, hk, hf, hg⟩ := hw
  refine ⟨by rw [killE_ty, killE_ty, ht], by rw [killE_mode, killE_mode, hm], fun h => ?_, fun h => ?_,
      fun h => by rw [killE_dtor] at h ⊢; rw [killE_held, killE_held]; exact hd h,
      by rw [killE_dbind, killE_dbind, hb], fun h => by rw [killE_dtor] at h; rw [killE_dtor, killE_dbind]; exact ha h,
      fun h hos hn d hnm => by
        rw [killE_dbind] at h; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hn
        rw [killE_held, killE_held]; exact hk h hos hn d hnm,
      fun hl hn hb h => by
        rw [killE_fresh] at h ⊢; rw [killE_path, killE_path]; rw [killE_ty] at hn; rw [killE_mode] at hb
        rw [killE_live] at hl; simp only [Bool.and_eq_true] at hl
        exact hf hl.1 hn hb h,
      fun hn hb hhf => by
        rw [killE_heldFresh] at hhf ⊢; rw [killE_ty] at hn; rw [killE_mode, killE_dbind, killE_ty] at hb
        exact hg hn hb hhf⟩
  · unfold Entry.fixed at h; rw [killE_mode, killE_ty] at h; rw [hr h]
  · rw [killE_live] at h
    simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at h
    obtain ⟨hl', hnh⟩ := h
    obtain ⟨hl, hp, hh⟩ := hlv hl'
    have hnh0 : hits e hv x E = false := by
      cases hh0 : hits e hv x E with
      | false => rfl
      | true => rw [hits_mono hw' hl' hh0] at hnh; cases hnh
    refine ⟨by rw [killE_live, hl, hnh0]; rfl, fun ho => ?_, ?_⟩
    · rw [killE_path, killE_path]; rw [killE_mode] at ho; exact hp ho
    · rw [killE_held, killE_held]; exact hh

theorem CtxWF.kill {Γ : Ctx} (h : CtxWF Γ) (e : Eff) (hv : Bool) (x : Var) : CtxWF (kill e hv x Γ) := by
  refine ⟨?live, fun v E' hv' hd hos hn d hdd hnm => ?_, ?armc, ?viewc⟩
  case armc =>
    intro v E' hv' hd
    obtain ⟨E, hE, _, _⟩ := kill_cmode hv'
    simp only [A2.kill, hE, Option.map_some, Option.some.injEq] at hv'
    subst hv'
    rw [killE_dtor] at hd; rw [killE_dbind]; exact h.arm v E hE hd
  case viewc =>
    intro v E' hv' hd
    obtain ⟨E, hE, _, _⟩ := kill_cmode hv'
    simp only [A2.kill, hE, Option.map_some, Option.some.injEq] at hv'
    subst hv'
    rw [killE_dbind] at hd; rw [killE_ty]; exact h.view v E hE hd
  case live =>
    intro v E' hv' hl hn r hr
    obtain ⟨E, hE, hm, _⟩ := kill_cmode hv'
    simp only [A2.kill, hE, Option.map_some, Option.some.injEq] at hv'
    subst hv'
    rw [killE_live] at hl; simp only [Bool.and_eq_true] at hl
    rw [killE_ty, killE_mode] at hn
    rw [killE_vdeps] at hr
    obtain ⟨Er, hEr, hro⟩ := h v E hE hl.1 hn r hr
    exact kill_root hEr hro
  obtain ⟨E, hE, hm, _⟩ := kill_cmode hv'
  simp only [A2.kill, hE, Option.map_some, Option.some.injEq] at hv'
  subst hv'
  rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hn; rw [killE_vdeps] at hdd
  obtain ⟨Er, hEr, hro⟩ := h.dtor v E hE hd hos hn d hdd hnm
  exact kill_root hEr hro

theorem Weaker.kill_entries {Γ Γ' : Ctx} (hw : Weaker Γ Γ') (e : Eff) (hv : Bool) (x : Var) :
    ∀ v, (kill e hv x Γ v = none ↔ kill e hv x Γ' v = none) ∧
      ∀ E E', kill e hv x Γ v = some E → kill e hv x Γ' v = some E' → EntryWeaker E E' := by
  refine fun v => ⟨?_, fun E E' h1 h2 => ?_⟩
  · simp only [A2.kill, Option.map_eq_none_iff]; exact (hw.1 v).1
  · simp only [A2.kill] at h1 h2
    cases hE : Γ v with
    | none => rw [hE] at h1; cases h1
    | some E0 =>
      cases hE' : Γ' v with
      | none => rw [hE'] at h2; cases h2
      | some E0' =>
        rw [hE] at h1; rw [hE'] at h2; cases h1; cases h2
        exact killE_weaker ((hw.1 v).2 E0 E0' hE hE')

/-- AGORA-1077: a kill ends entries only: what the weaker context held
    beyond the other it still holds, reaching less. -/
theorem NewNoReach.kill {Γ Γ' : Ctx} (h : NewNoReach Γ Γ') (e : Eff) (hv : Bool) (x : Var) :
    NewNoReach (kill e hv x Γ) (kill e hv x Γ') := by
  intro v E' hv' hl hn d hd hnm ho
  simp only [A2.kill] at hv'
  obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hv'
  rw [killE_vdeps] at hd
  have hl1 := (killE_live_dep hl (by rwa [killE_ty, killE_mode] at hn)).1
  rcases h v E1 h1 hl1 (by rwa [killE_ty, killE_mode] at hn) d hd hnm ho with ⟨E, hE, hdE⟩ | hX
  · exact Or.inl ⟨killE e hv x E, by simp [A2.kill, hE], by rw [killE_vdeps]; exact hdE⟩
  · exact Or.inr (hX.le (ReachLe.kill e hv x Γ'))

/-- AGORA-1077: one binding set on both sides, to an entry that is no live
    borrowed parameter: what the weaker side held beyond the other reaches
    nothing back still (a reach past the binding's new entry goes through no
    borrowed parameter there), given that of the binding's own new
    dependencies. -/
theorem NewNoReach.setE {Γ Γ' : Ctx} (h : NewNoReach Γ Γ') {x : Var} {E E' : Entry}
    (hE' : E'.mode = .rootb → E'.live = false)
    (hx : E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ d ∈ E'.vdeps, d.kind.isName = false →
      (d.kind = .own → d.root ≠ x) → d ∈ E.vdeps ∨ NoReachX (A2.setE Γ' x E') x d) :
    NewNoReach (A2.setE Γ x E) (A2.setE Γ' x E') := by
  intro v E1 hv hl hn d hd hnm ho
  by_cases hvx : v = x
  · subst hvx
    simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
    rcases hx hl hn d hd hnm ho with hd' | hX
    · exact Or.inl ⟨E, by simp [A2.setE], hd'⟩
    · exact Or.inr hX
  · simp only [A2.setE, upd_ne _ _ hvx] at hv
    rcases h v E1 hv hl hn d hd hnm ho with ⟨E0, h0, hd0⟩ | hX
    · exact Or.inl ⟨E0, by simp only [A2.setE, upd_ne _ _ hvx]; exact h0, hd0⟩
    · refine Or.inr ⟨hX.1, fun Ep hp hm hpl hr => ?_⟩
      by_cases hrx : d.root = x
      · rw [hrx] at hp; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp
        rw [hE' hm] at hpl; cases hpl
      · simp only [A2.setE, upd_ne _ _ hrx] at hp
        exact hX.2 Ep hp hm hpl (Reaches.setE_ne hE' hr hrx)

/-- ... and the same entry on both sides. -/
theorem NewNoReach.setE_same {Γ Γ' : Ctx} (h : NewNoReach Γ Γ') {x : Var} {E : Entry}
    (hE : E.mode = .rootb → E.live = false) : NewNoReach (A2.setE Γ x E) (A2.setE Γ' x E) :=
  h.setE hE fun _ _ _ hd _ _ => Or.inl hd

/-- Reflexivity. -/
theorem NewNoReach.refl (Γ : Ctx) : NewNoReach Γ Γ :=
  NewNoReach.of_le fun _ E h => ⟨E, h, fun _ hd => hd⟩

/-- AGORA-1077: what a context held at a scope's end it held before. -/
theorem NewNoReach.of_exitScope {Γ Γ' : Ctx} {x : Var} (h : NewNoReach (exitScope x Γ) Γ') :
    NewNoReach Γ Γ' := by
  intro v E' hv hl hn d hd hnm ho
  rcases h v E' hv hl hn d hd hnm ho with ⟨E, hE, hdE⟩ | hX
  · refine Or.inl ?_
    by_cases hvx : v = x
    · subst hvx; simp [A2.exitScope] at hE
    · simp only [A2.exitScope, upd_ne _ _ hvx, A2.kill] at hE
      obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hE
      exact ⟨E0, h0, by rw [killE_vdeps] at hdE; exact hdE⟩
  · exact Or.inr hX

/-- ... and a dead entry set on the weaker side holds nothing new. -/
theorem NewNoReach.setE_dead {Γ Γ' : Ctx} (h : NewNoReach Γ Γ') {x : Var} {E' : Entry}
    (hl : E'.live = false) : NewNoReach Γ (A2.setE Γ' x E') := by
  intro v E1 hv hl1 hn d hd hnm ho
  by_cases hvx : v = x
  · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
    rw [hl] at hl1; cases hl1
  · simp only [A2.setE, upd_ne _ _ hvx] at hv
    rcases h v E1 hv hl1 hn d hd hnm ho with hE | hX
    · exact Or.inl hE
    · refine Or.inr ⟨hX.1, fun Ep hp hm hpl hr => ?_⟩
      have hE' : E'.mode = .rootb → E'.live = false := fun _ => hl
      by_cases hrx : d.root = x
      · rw [hrx] at hp; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp
        rw [hl] at hpl; cases hpl
      · simp only [A2.setE, upd_ne _ _ hrx] at hp
        exact hX.2 Ep hp hm hpl (Reaches.setE_ne hE' hr hrx)

theorem Weaker.kill {Γ Γ' : Ctx} (hw : Weaker Γ Γ') (e : Eff) (hv : Bool) (x : Var) :
    Weaker (kill e hv x Γ) (kill e hv x Γ') :=
  ⟨hw.kill_entries e hv x, hw.wf.kill e hv x, hw.names.kill e hv x, hw.2.2.2.kill e hv x⟩

/-- At the end of `x`'s scope, what held `x` by name has ended. -/
theorem NameWF.exitScope {Γ : Ctx} (h : NameWF Γ) (x : Var) : NameWF (exitScope x Γ) := by
  intro v E' hv' hl hn
  have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hv'
  simp only [A2.exitScope, upd_ne _ _ hvx, A2.kill] at hv'
  cases hE : Γ v with
  | none => rw [hE] at hv'; cases hv'
  | some E =>
    rw [hE] at hv'; cases hv'
    have hn' : E.ty ≠ .int ∨ E.mode = .rootb := by rw [killE_ty, killE_mode] at hn; exact hn
    have hl' := killE_live_dep hl hn'
    intro d hd b t hk
    rw [killE_vdeps] at hd
    obtain ⟨Er, hEr, hlr, hh, ht, ho, hc⟩ := h v E hE hl'.1 hn' d hd b t hk
    have hdx : d.root ≠ x := fun e => by
      have := hl'.2 d hd e
      rw [hk] at this; cases this
    exact ⟨Er, by simp [A2.exitScope, upd_ne _ _ hdx, A2.kill, hEr, killE_nil (root_vdeps ho hh)],
      hlr, hh, ht, ho, hc⟩

theorem Weaker.exitScope {Γ Γ' : Ctx} (hw : Weaker Γ Γ') (x : Var) (hdb : DbindSafe Γ' x) :
    Weaker (exitScope x Γ) (exitScope x Γ') := by
  have hk := And.intro (hw.kill_entries Eff.replace false x) (hw.wf.kill Eff.replace false x)
  refine ⟨fun v => ?_, ?_, hw.names.exitScope x, fun v E' hv' hl hn d hd hnm ho => ?_⟩
  case refine_3 =>
    -- AGORA-1077: as for the kill; the binding ended is gone from both
    have hvx : v ≠ x := fun h => by subst h; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hv'
    rcases (hw.2.2.2.kill .replace false x) v E' hv' hl hn d hd hnm ho with ⟨E, hE, hdE⟩ | hX
    · exact Or.inl ⟨E, by simp only [A2.exitScope, upd_ne _ _ hvx]; exact hE, hdE⟩
    · exact Or.inr (hX.le (ReachLe.remove _ _ (ReachLe.refl _) x))
  · by_cases hvx : v = x
    · subst hvx; simp [A2.exitScope]
    · simp only [A2.exitScope, upd_ne _ _ hvx]; exact hk.1 v
  refine ⟨?live, ?dtorc, ?armc, ?viewc⟩
  case armc =>
    intro v E hv' hd
    have hvx : v ≠ x := fun h => by subst h; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hv'
    exact hk.2.arm v E hv' hd
  case viewc =>
    intro v E hv' hd
    have hvx : v ≠ x := fun h => by subst h; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hv'
    exact hk.2.view v E hv' hd
  case dtorc =>
    intro v E hv' hd hos hn d hdd hnm
    have hvx : v ≠ x := fun h => by subst h; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hv'
    obtain ⟨Er, hEr, hro⟩ := hk.2.dtor v E hv' hd hos hn d hdd hnm
    have hrx : d.root ≠ x := by
      obtain ⟨E0, hE0, _, _⟩ := kill_cmode hv'
      simp only [A2.kill, hE0, Option.map_some, Option.some.injEq] at hv'
      subst hv'
      rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hn
      rw [killE_vdeps] at hdd
      exact hdb v E0 hE0 hd hos hn d hdd hnm
    exact ⟨Er, by simp [A2.exitScope, upd_ne _ _ hrx, hEr], hro⟩
  · intro v E hv' hl hn r hr
    have hvx : v ≠ x := fun h => by subst h; simp [A2.exitScope] at hv'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hv'
    obtain ⟨Er, hEr, hro⟩ := hk.2 v E hv' hl hn r hr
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

theorem reroot_subset {p : Var} {D a b : List Dep} (h : a ⊆ b) : reroot p D a ⊆ reroot p D b := by
  intro d hd
  unfold reroot at hd ⊢
  obtain ⟨d0, hd0, hin⟩ := List.mem_flatMap.mp hd
  exact List.mem_flatMap.mpr ⟨d0, h hd0, hin⟩

/-- Rerooting lists with the same memory views gives the same memory views:
    a memory view after it comes from one before it (a name stays a name). -/
theorem reroot_mem_congr {p : Var} {D L L' : List Dep}
    (h : ∀ d, d.kind.isName = false → (d ∈ L' ↔ d ∈ L)) {d : Dep} (hnm : d.kind.isName = false) :
    d ∈ reroot p D L' ↔ d ∈ reroot p D L := by
  have hcn : ∀ a b : Kind, b.isName = true → (comp a b).isName = true := by
    intro a b; cases a <;> cases b <;> simp [comp, Kind.isName]
  have key : ∀ {L1 L2 : List Dep}, (∀ d, d.kind.isName = false → d ∈ L1 → d ∈ L2) →
      d ∈ reroot p D L1 → d ∈ reroot p D L2 := by
    intro L1 L2 hs hd
    rcases mem_reroot hd with ⟨hin, hne⟩ | ⟨k, d', hk, hd', rfl⟩
    · exact mem_reroot_of_ne (hs d hnm hin) hne
    · cases hkn : k.isName with
      | true => rw [hcn _ _ hkn] at hnm; cases hnm
      | false => exact mem_reroot_of_eq (hs ⟨p, k⟩ hkn hk) hd'
  exact ⟨key fun d hn hd => (h d hn).mp hd, key fun d hn hd => (h d hn).mpr hd⟩

/-- ... and a memory view of a rerooted list comes from one of the list
    (Agora #916). -/
theorem reroot_memDeps_subset {p : Var} {D L L' : List Dep} (h : memDeps L' ⊆ memDeps L) :
    memDeps (reroot p D L') ⊆ memDeps (reroot p D L) := by
  have hcn : ∀ a b : Kind, b.isName = true → (comp a b).isName = true := by
    intro a b; cases a <;> cases b <;> simp [comp, Kind.isName]
  intro d hd
  obtain ⟨hd, hnm⟩ := List.mem_filter.mp hd
  have hnm : d.kind.isName = false := by simpa using hnm
  have hs : ∀ d : Dep, d.kind.isName = false → d ∈ L' → d ∈ L := fun d hn hd =>
    (List.mem_filter.mp (h (List.mem_filter.mpr ⟨hd, by simp [hn]⟩))).1
  refine List.mem_filter.mpr ⟨?_, by simp [hnm]⟩
  rcases mem_reroot hd with ⟨hin, hne⟩ | ⟨k, d', hk, hd', rfl⟩
  · exact mem_reroot_of_ne (hs d hnm hin) hne
  · cases hkn : k.isName with
    | true => rw [hcn _ _ hkn] at hnm; cases hnm
    | false => exact mem_reroot_of_eq (hs ⟨p, k⟩ hkn hk) hd'

theorem rerootE_weaker {p : Var} {D : List Dep} {E E' : Entry} (hw : EntryWeaker E E') :
    EntryWeaker (rerootE p D E) (rerootE p D E') := by
  obtain ⟨ht, hm, hr, hlv, hd, hb, ha, hk, hf, hg⟩ := hw
  refine ⟨ht, hm, fun h => by rw [hr h], fun hl => ?_,
      fun h => ⟨(hd h).1, reroot_subset (hd h).2⟩, hb, ha,
      fun h hos hn d hnm => reroot_mem_congr (hk h hos hn) hnm,
      fun hl' hn' hbo h => ⟨(hf hl' hn' hbo h).1, reroot_subset (hf hl' hn' hbo h).2⟩,
      fun hn' hb' hhf => hg hn' hb' hhf⟩
  obtain ⟨hl', hp, hh⟩ := hlv hl
  exact ⟨hl', fun ho => reroot_subset (hp ho), reroot_subset hh⟩

theorem CtxWF.exitRoot {Γ' : Ctx} (h : CtxWF Γ') (p : Var) (D : List Dep)
    (hD : ∀ d ∈ D, d.root ≠ p ∧ ∃ Er, Γ' d.root = some Er ∧ Er.mode.isRoot = true) :
    CtxWF (exitRoot p D Γ') := by
  have hroot : ∀ r, (∃ Er, Γ' r = some Er ∧ Er.mode.isRoot = true) → r ≠ p →
      ∃ Er, A2.exitRoot p D Γ' r = some Er ∧ Er.mode.isRoot = true := by
    intro r ⟨Er, hEr, hro⟩ hrp
    exact ⟨rerootE p D Er, by simp [A2.exitRoot, upd_ne _ _ hrp, hEr], hro⟩
  refine ⟨?live, ?dtorc, ?armc, ?viewc⟩
  case armc =>
    intro v E hv' hd
    have hvp : v ≠ p := fun h => by subst h; simp [A2.exitRoot] at hv'
    simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv'
    exact h.arm v E0 h0 hd
  case viewc =>
    intro v E hv' hd
    have hvp : v ≠ p := fun h => by subst h; simp [A2.exitRoot] at hv'
    simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv'
    exact h.view v E0 h0 hd
  case dtorc =>
    intro v E hv' hd hos hn dep hdd hnm
    have hvp : v ≠ p := fun h => by subst h; simp [A2.exitRoot] at hv'
    simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
    cases hE : Γ' v with
    | none => rw [hE] at hv'; cases hv'
    | some E0 =>
      rw [hE] at hv'; simp only [Option.map_some, Option.some.injEq] at hv'; subst hv'
      rw [vdeps_reroot] at hdd
      rcases mem_reroot hdd with ⟨hd0, hne⟩ | ⟨k, d', _, hd', rfl⟩
      · exact hroot _ (h.dtor v E0 hE hd hos hn dep hd0 hnm) hne
      · obtain ⟨hne, hex⟩ := hD d' hd'
        exact hroot _ hex hne
  intro v E hv' hl hn r hr
  have hvp : v ≠ p := fun h => by subst h; simp [A2.exitRoot] at hv'
  simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
  cases hE : Γ' v with
  | none => rw [hE] at hv'; cases hv'
  | some E0 =>
    rw [hE] at hv'; simp only [Option.map_some, Option.some.injEq] at hv'; subst hv'
    have hroot : ∀ r, (∃ Er, Γ' r = some Er ∧ Er.mode.isRoot = true) → r ≠ p →
        ∃ Er, A2.exitRoot p D Γ' r = some Er ∧ Er.mode.isRoot = true := by
      intro r ⟨Er, hEr, hro⟩ hrp
      exact ⟨rerootE p D Er, by simp [A2.exitRoot, upd_ne _ _ hrp, hEr], hro⟩
    rw [vdeps_reroot] at hr
    obtain ⟨dep, hd, rfl⟩ := List.mem_map.mp hr
    rcases mem_reroot hd with ⟨hd0, hne⟩ | ⟨k, d', _, hd', rfl⟩
    · exact hroot _ (h v E0 hE hl hn _ (List.mem_map_of_mem hd0)) hne
    · obtain ⟨hne, hex⟩ := hD d' hd'
      exact hroot _ hex hne

theorem Weaker.exitRoot {Γ Γ' : Ctx} (hw : Weaker Γ Γ') (p : Var) (D : List Dep)
    (hD : ∀ d ∈ D, d.root ≠ p ∧ ∃ Er, Γ' d.root = some Er ∧ Er.mode.isRoot = true)
    (hp : ∀ Ep, Γ' p = some Ep → Ep.mode.ownSlot = false)
    (hDn : DepsNamed Γ' D)
    -- (AGORA-1077: what `Γ'` then holds beyond `Γ` reaches nothing back:
    -- `NoSelf.newNoReach` of `NoSelf.exitRoot`, `D` being what a borrowed
    -- parameter held)
    (hR : NewNoReach (exitRoot p D Γ) (exitRoot p D Γ')) :
    Weaker (exitRoot p D Γ) (exitRoot p D Γ') := by
  refine ⟨fun v => ⟨?_, fun E E' h1 h2 => ?_⟩, hw.wf.exitRoot p D hD,
    hw.names.exitRoot p D hp (fun d hd => (hD d hd).1) hDn, hR⟩
  · by_cases hvp : v = p
    · subst hvp; simp [A2.exitRoot]
    · simp only [A2.exitRoot, upd_ne _ _ hvp, Option.map_eq_none_iff]; exact (hw.1 v).1
  · have hvp : v ≠ p := fun h => by subst h; simp [A2.exitRoot] at h1
    simp only [A2.exitRoot, upd_ne _ _ hvp] at h1 h2
    cases hE : Γ v with
    | none => rw [hE] at h1; cases h1
    | some E0 =>
      cases hE' : Γ' v with
      | none => rw [hE'] at h2; cases h2
      | some E0' =>
        rw [hE] at h1; rw [hE'] at h2; cases h1; cases h2
        exact rerootE_weaker ((hw.1 v).2 E0 E0' hE hE')


/-! ### The invariant of what runs inside a run-time form -/

theorem catchOK_src {m : Mem} {s : Stmt} (h : s.src = true) : CatchOK m s := by
  induction s with
  | seq a b iha _ => simp only [Stmt.src, Bool.and_eq_true] at h; exact iha h.1
  | _ => simp_all [Stmt.src, CatchOK]

theorem Inv.seqIn {m : Mem} {Γ : Ctx} {F : List Var} {a b : Stmt} (hi : Inv m Γ F (.seq a b)) :
    Inv m Γ F a :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simp [Stmt.vars, hv])
    nvF := hi.nvF
    anch := fun p E hp hm hps => (hi.anch p E hp hm hps).anti (fun v hv => by simp [Stmt.killVars, hv])
    spineNd := hi.spineNd
    spineDom := hi.spineDom
    catchOK := hi.catchOK
    cover := hi.cover
    pinOut := hi.pinOut
    pinIn := hi.pinIn
    dtorOut := hi.dtorOut
    dtorIn := hi.dtorIn }

theorem Inv.scopeIn {m : Mem} {Γ : Ctx} {F : List Var} {x : Var} {k : Stmt} {Ex : Entry}
    (hi : Inv m Γ F (.scope x k)) (hx : Γ x = some Ex) (hnrb : Ex.mode ≠ .rootb) : Inv m Γ F k :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simp [Stmt.vars, hv])
    nvF := hi.nvF
    anch := fun p E hp hm hps => AnchoredS.anti (hi.anch p E hp hm (by
      simp only [Stmt.spine, List.mem_cons, not_or]
      refine ⟨fun h => ?_, hps⟩
      subst h; rw [hx] at hp; cases hp; exact hnrb hm)) (fun v hv => by simp [Stmt.killVars, hv])
    spineNd := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.2
    spineDom := fun v hv => hi.spineDom v (by simp [Stmt.spine, hv])
    catchOK := hi.catchOK
    cover := hi.cover
    pinOut := fun p E hp hm hps r hr hrk => by
      have hpx : p ≠ x := fun h => by subst h; rw [hx] at hp; cases hp; exact hnrb hm
      exact hi.pinOut p E hp hm (by simp [Stmt.spine, hpx, hps]) r hr (by simp [Stmt.spine, hrk])
    pinIn := hi.pinIn
    dtorOut := fun v E hv hd hos hn hvs d hdd hnm hdk => by
      by_cases hvx : v = x
      · subst hvx; exact hi.dtorIn.1 E hv hd hos hn d hdd hnm hdk
      · exact hi.dtorOut v E hv hd hos hn (by simp [Stmt.spine, hvx, hvs]) d hdd hnm
          (by simp [Stmt.spine, hdk])
    dtorIn := hi.dtorIn.2 }

theorem Inv.scopeLIn {m : Mem} {Γ : Ctx} {F : List Var} {k : Nat} {t : Ty} {x : Var} {s : Stmt} {Ex : Entry}
    (hi : Inv m Γ F (.scopeL k t x s)) (hx : Γ x = some Ex) (hnrb : Ex.mode ≠ .rootb) : Inv m Γ F s :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simp [Stmt.vars, hv])
    nvF := hi.nvF
    anch := fun p E hp hm hps => AnchoredS.anti (hi.anch p E hp hm (by
      simp only [Stmt.spine, List.mem_cons, not_or]
      refine ⟨fun h => ?_, hps⟩
      subst h; rw [hx] at hp; cases hp; exact hnrb hm)) (fun v hv => by simp [Stmt.killVars, hv])
    spineNd := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.2
    spineDom := fun v hv => hi.spineDom v (by simp [Stmt.spine, hv])
    catchOK := hi.catchOK
    cover := hi.cover
    pinOut := fun p E hp hm hps r hr hrk => by
      have hpx : p ≠ x := fun h => by subst h; rw [hx] at hp; cases hp; exact hnrb hm
      exact hi.pinOut p E hp hm (by simp [Stmt.spine, hpx, hps]) r hr (by simp [Stmt.spine, hrk])
    pinIn := hi.pinIn
    dtorOut := fun v E hv hd hos hn hvs d hdd hnm hdk => by
      by_cases hvx : v = x
      · subst hvx; exact hi.dtorIn.1 E hv hd hos hn d hdd hnm hdk
      · exact hi.dtorOut v E hv hd hos hn (by simp [Stmt.spine, hvx, hvs]) d hdd hnm
          (by simp [Stmt.spine, hdk])
    dtorIn := hi.dtorIn.2 }

/-- A destructor scope binds, names and catches as a plain scope does, and
    the invariant reads a statement only through those. -/
theorem Inv.scopeD_iff {m : Mem} {Γ : Ctx} {F : List Var} {x : Var} {f : Nat} {k : Stmt} :
    Inv m Γ F (.scopeD x f k) ↔ Inv m Γ F (.scope x k) := by
  constructor <;> intro hi <;> exact
    { toMInv := hi.toMInv
      nvS := fun v hv => hi.nvS v (by simpa [Stmt.vars] using hv)
      nvF := hi.nvF
      anch := fun p E hp hm hps => AnchoredS.anti (hi.anch p E hp hm (by simpa [Stmt.spine] using hps))
        (fun v hv => by simpa [Stmt.killVars] using hv)
      spineNd := by simpa [Stmt.spine] using hi.spineNd
      spineDom := fun v hv => hi.spineDom v (by simpa [Stmt.spine] using hv)
      catchOK := by simpa [CatchOK] using hi.catchOK
      cover := hi.cover
      pinOut := fun p E hp hm hps r hr => by
        have := hi.pinOut p E hp hm (by simpa [Stmt.spine] using hps) r hr
        simpa [Stmt.spine] using this
      pinIn := hi.pinIn
      dtorOut := fun v E hv hd hos hn hvs d hdd hnm => by
        have := hi.dtorOut v E hv hd hos hn (by simpa [Stmt.spine] using hvs) d hdd hnm
        simpa [Stmt.spine] using this
      dtorIn := hi.dtorIn }

/-- Agora #803: so does a lock scope (its check-out's frame may become a
    destructor frame, `Step.scopeLPD`). -/
theorem Inv.scopeL_iff {m : Mem} {Γ : Ctx} {F : List Var} {k : Nat} {t : Ty} {x : Var} {s : Stmt} :
    Inv m Γ F (.scopeL k t x s) ↔ Inv m Γ F (.scope x s) := by
  constructor <;> intro hi <;> exact
    { toMInv := hi.toMInv
      nvS := fun v hv => hi.nvS v (by simpa [Stmt.vars] using hv)
      nvF := hi.nvF
      anch := fun p E hp hm hps => AnchoredS.anti (hi.anch p E hp hm (by simpa [Stmt.spine] using hps))
        (fun v hv => by simpa [Stmt.killVars] using hv)
      spineNd := by simpa [Stmt.spine] using hi.spineNd
      spineDom := fun v hv => hi.spineDom v (by simpa [Stmt.spine] using hv)
      catchOK := by simpa [CatchOK] using hi.catchOK
      cover := hi.cover
      pinOut := fun p E hp hm hps r hr => by
        have := hi.pinOut p E hp hm (by simpa [Stmt.spine] using hps) r hr
        simpa [Stmt.spine] using this
      pinIn := hi.pinIn
      dtorOut := fun v E hv hd hos hn hvs d hdd hnm => by
        have := hi.dtorOut v E hv hd hos hn (by simpa [Stmt.spine] using hvs) d hdd hnm
        simpa [Stmt.spine] using this
      dtorIn := hi.dtorIn }

/-- AGORA-1246: a block reads as its body: the invariant reads a statement
    only through its variables, spine, killable names and catches, and a
    block adds none of them. -/
theorem Inv.blockIn {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F (.block s)) :
    Inv m Γ F s :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simpa [Stmt.vars] using hv)
    nvF := hi.nvF
    anch := fun p E hp hm hps => AnchoredS.anti (hi.anch p E hp hm (by simpa [Stmt.spine] using hps))
      (fun v hv => by simpa [Stmt.killVars] using hv)
    spineNd := by simpa [Stmt.spine] using hi.spineNd
    spineDom := fun v hv => hi.spineDom v (by simpa [Stmt.spine] using hv)
    catchOK := by simpa [CatchOK] using hi.catchOK
    cover := hi.cover
    pinOut := fun p E hp hm hps r hr => by
      have := hi.pinOut p E hp hm (by simpa [Stmt.spine] using hps) r hr
      simpa [Stmt.spine] using this
    pinIn := by simpa [PinOK] using hi.pinIn
    dtorOut := fun v E hv hd hos hn hvs d hdd hnm => by
      have := hi.dtorOut v E hv hd hos hn (by simpa [Stmt.spine] using hvs) d hdd hnm
      simpa [Stmt.spine] using this
    dtorIn := by simpa [DtorPinOK] using hi.dtorIn }

theorem Inv.rbindIn {m : Mem} {Γ : Ctx} {F : List Var} {p : Var} {k : Stmt} {Ep : Entry}
    (hi : Inv m Γ F (.rbind p k)) (hp : Γ p = some Ep) (hroots : AnchoredS Γ Ep F (p :: k.killVars)) :
    Inv m Γ F k :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simp [Stmt.vars, hv])
    nvF := hi.nvF
    anch := fun q E hq hmq hqs => by
      by_cases hqp : q = p
      · subst hqp; rw [hp] at hq; cases hq; exact hroots.anti fun v hv => List.mem_cons_of_mem _ hv
      · exact AnchoredS.anti (hi.anch q E hq hmq (by simp [Stmt.spine, hqp, hqs])) (fun v hv => by simp [Stmt.killVars, hv])
    spineNd := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.2
    spineDom := fun v hv => hi.spineDom v (by simp [Stmt.spine, hv])
    catchOK := hi.catchOK
    cover := hi.cover
    pinOut := fun q E hq hmq hqs r hr hrk => by
      by_cases hqp : q = p
      · subst hqp; exact hi.pinIn.1 E hq hmq r hr hrk
      · exact hi.pinOut q E hq hmq (by simp [Stmt.spine, hqp, hqs]) r hr (by simp [Stmt.spine, hrk])
    pinIn := hi.pinIn.2
    dtorOut := fun v E hv hd hos hn hvs d hdd hnm hdk => by
      by_cases hvp : v = p
      · subst hvp; exact hi.dtorIn.1 E hv hd hos hn d hdd hnm hdk
      · exact hi.dtorOut v E hv hd hos hn (by simp [Stmt.spine, hvp, hvs]) d hdd hnm
          (by simp [Stmt.spine, hdk])
    dtorIn := hi.dtorIn.2 }

theorem Inv.frozenIn {m : Mem} {Γ : Ctx} {F z z' io : List Var} {k : Stmt} (hi : Inv m Γ F (.frozen z io k))
    (hz : ∀ v ∈ z', v ∈ z) : Inv m Γ (F ++ z') k :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simp [Stmt.vars, hv])
    nvF := fun v hv => by
      rcases List.mem_append.mp hv with hv | hv
      · exact hi.nvF v hv
      · exact hi.nvS v (by simp [Stmt.vars, hz v hv])
    anch := fun p E hp hm hps => ((hi.anch p E hp hm hps).mono (fun _ h => List.mem_append_left _ h)).anti
      (fun v hv => by simp [Stmt.killVars, hv])
    spineNd := hi.spineNd
    spineDom := hi.spineDom
    catchOK := hi.catchOK
    cover := hi.cover
    pinOut := hi.pinOut
    pinIn := hi.pinIn
    dtorOut := hi.dtorOut
    dtorIn := hi.dtorIn }


/-- A run-time scope never binds what is lent out. -/
theorem StmtT.spine_F {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) :
    ∀ v ∈ s.spine, v ∉ F := by
  induction ht with
  | seq _ _ _ iha _ => exact iha
  | sub _ _ _ ih => exact ih
  | scope _ hxF _ _ ih =>
    intro v hv
    simp only [Stmt.spine, List.mem_cons] at hv
    rcases hv with rfl | hv
    · exact hxF
    · exact ih v hv
  | rbind _ _ _ _ hpF _ _ ih =>
    intro v hv
    simp only [Stmt.spine, List.mem_cons] at hv
    rcases hv with rfl | hv
    · exact hpF
    · exact ih v hv
  | frozen _ _ _ _ ih => exact fun v hv hF => ih v hv (List.mem_append_left _ hF)
  | catchR _ _ _ _ _ _ ih => exact fun v hv hF => ih v hv (List.mem_append_left _ hF)
  | scopeD _ hxF _ _ _ _ _ _ _ _ _ ih =>
    intro v hv
    simp only [Stmt.spine, List.mem_cons] at hv
    rcases hv with rfl | hv
    · exact hxF
    · exact ih v hv
  | scopeL _ hxF _ _ _ _ _ _ _ ih =>
    intro v hv
    simp only [Stmt.spine, List.mem_cons] at hv
    rcases hv with rfl | hv
    · exact hxF
    · exact ih v hv
  | block _ ih => exact ih
  | give _ _ _ _ ih _ => exact ih
  | _ => intro v hv; simp [Stmt.spine] at hv


theorem Inv.catchIn {m : Mem} {Γ : Ctx} {F : List Var} {x : Var} {m0 : Mem} {k : Stmt}
    (hi : Inv m Γ F (.catchR x m0 k)) : Inv m Γ (F ++ (List.range m0.nv).filter (· ≠ x)) k :=
  { toMInv := hi.toMInv
    nvS := fun v hv => hi.nvS v (by simp [Stmt.vars, hv])
    nvF := fun v hv => by
      rcases List.mem_append.mp hv with hv | hv
      · exact hi.nvF v hv
      · simp only [List.mem_filter, List.mem_range] at hv
        exact Nat.lt_of_lt_of_le hv.1 hi.catchOK.2.2.1
    anch := fun p E hp hm hps => ((hi.anch p E hp hm hps).mono (fun _ h => List.mem_append_left _ h)).anti
      (fun v hv => by simp [Stmt.killVars, hv])
    spineNd := hi.spineNd
    spineDom := hi.spineDom
    catchOK := hi.catchOK.2.2.2.2
    cover := hi.cover
    pinOut := hi.pinOut
    pinIn := hi.pinIn
    dtorOut := hi.dtorOut
    dtorIn := hi.dtorIn }

/-! ### A2-drop.2: typing gives no `letd` binding a new view

What a panic's unwind and a `recover` frame need of the context a body's
typing ends in: every binding `letd` made outside the running scopes views,
in memory, no more there than it does now (`StmtT.dkeep`). -/

/-- What `Inv.dtorOut` says: no binding `letd` made outside the scopes `sp`
    views one of their bindings in memory. -/
def DtorOut (Γ : Ctx) (sp : List Var) : Prop :=
  ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    v ∉ sp → ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ∉ sp

/-- Inside the scope of `x`: `x` itself, by `DtorIn`. -/
theorem DtorOut.inner {Γ : Ctx} {x : Var} {k : Stmt} (ho : DtorOut Γ (x :: k.spine))
    (hin : DtorIn Γ x k) : DtorOut Γ k.spine := fun v E hv hd hos hn hvs d hdd hnm hr => by
  by_cases hvx : v = x
  · subst hvx; exact hin E hv hd hos hn d hdd hnm hr
  · exact ho v E hv hd hos hn (by simp [hvx, hvs]) d hdd hnm (List.mem_cons_of_mem _ hr)

/-- A weaker context keeps what a binding `letd` made views (`dheld`). -/
theorem Weaker.dbind_back {Γ Γ' : Ctx} (hw : Weaker Γ Γ') {v : Var} {E' : Entry} (hv : Γ' v = some E')
    (hd : E'.dbind = true) (hos : E'.mode.ownSlot = true) (hn : E'.ty ≠ .int ∨ E'.mode = .rootb) :
    ∃ E, Γ v = some E ∧ E.dbind = true ∧ E.mode.ownSlot = true ∧ (E.ty ≠ .int ∨ E.mode = .rootb) ∧
      ∀ d ∈ E'.vdeps, d.kind.isName = false → d ∈ E.vdeps := by
  obtain ⟨E, hE, hwe⟩ := hw.get' hv
  have hd0 : E.dbind = true := by rw [← hwe.dbind]; exact hd
  have hos0 : E.mode.ownSlot = true := by rw [← hwe.mode]; exact hos
  have hn0 : E.ty ≠ .int ∨ E.mode = .rootb := by rw [← hwe.ty, ← hwe.mode]; exact hn
  refine ⟨E, hE, hd0, hos0, hn0, fun d hdd hnm => ?_⟩
  simp only [Entry.vdeps, hos, hos0, ↓reduceIte, List.nil_append] at hdd ⊢
  exact (hwe.dheld hd0 hos0 hn0 d hnm).mp hdd

theorem DtorOut.weaker {Γ Γ' : Ctx} {sp : List Var} (hw : Weaker Γ Γ') (h : DtorOut Γ sp) :
    DtorOut Γ' sp := by
  intro v E' hv hd hos hn hvs d hdd hnm
  obtain ⟨E, hE, hd0, hos0, hn0, heq⟩ := hw.dbind_back hv hd hos hn
  exact h v E hE hd0 hos0 hn0 hvs d (heq d hdd hnm) hnm

theorem DtorPinOK.weaker {Γ Γ' : Ctx} {s : Stmt} (hw : Weaker Γ Γ') (h : DtorPinOK Γ s) :
    DtorPinOK Γ' s :=
  h.of_dbind fun _ _ hv hd hos hn => by
    obtain ⟨E, hE, hd0, hos0, hn0, heq⟩ := hw.dbind_back hv hd hos hn
    exact ⟨E, hE, hd0, hos0, hn0, heq⟩

/-- A weaker context keeps a `letd` binding's views as they are, so what
    it does not gain from the weaker, it does not gain from the stronger. -/
theorem DKeep.weaker_left {Γ Γ0 Γ' : Ctx} {sp : List Var} (hw : Weaker Γ Γ0) (h : DKeep Γ0 Γ' sp) :
    DKeep Γ Γ' sp := by
  intro v E' hv hd hos hn hvs
  obtain ⟨E0, h0, hd0, hos0, hn0, hs0⟩ := h v E' hv hd hos hn hvs
  obtain ⟨E, hE, hdE, hosE, hnE, heq⟩ := hw.dbind_back h0 hd0 hos0 hn0
  exact ⟨E, hE, hdE, hosE, hnE, fun d hdd hnm => heq d (hs0 d hdd hnm) hnm⟩

theorem DKeep.weaker_right {Γ Δ0 Δ : Ctx} {sp : List Var} (hw : Weaker Δ0 Δ) (h : DKeep Γ Δ0 sp) :
    DKeep Γ Δ sp := by
  intro v E' hv hd hos hn hvs
  obtain ⟨E1, h1, hd1, hos1, hn1, heq⟩ := hw.dbind_back hv hd hos hn
  obtain ⟨E0, h0, hd0, hos0, hn0, hs0⟩ := h v E1 h1 hd1 hos1 hn1 hvs
  exact ⟨E0, h0, hd0, hos0, hn0, fun d hdd hnm => hs0 d (heq d hdd hnm) hnm⟩

theorem DKeep.exitScope_cons {Γ Γ' : Ctx} {sp : List Var} {x : Var} (h : DKeep Γ Γ' (x :: sp)) :
    DKeep Γ (A2.exitScope x Γ') sp := by
  intro v E hv hd hos hn hvs
  have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hv
  exact (h.exitScope x) v E hv hd hos hn (by simp [hvx, hvs])

/-- A binding a statement opens and ends: outside it, the statement keeps
    what its parts keep. -/
theorem DKeep.bind {Γ Γ1 Δ : Ctx} {x : Var} {E : Entry} (h1 : DKeep Γ Γ1 [])
    (h2 : DKeep (A2.setE Γ1 x E) Δ []) : DKeep Γ (A2.exitScope x Δ) [] :=
  (((h1.mono fun _ _ h => by cases h).setE (y := x) (E := E)
    fun _ _ _ h => absurd (List.mem_singleton_self x) h).trans
    (h2.mono fun _ _ h => by cases h) fun _ h => h).exitScope_cons

/-- Moving `y` out leaves its entry, dead and disarmed, with what it views. -/
theorem DKeep.moveOut {Γ : Ctx} {y : Var} {E : Entry} (hy : Γ y = some E) (e : Eff) (hv : Bool) :
    DKeep Γ (A2.setE (A2.kill e hv y Γ) y { E with live := false, dtor := false }) [] :=
  ((DKeep.refl Γ []).kill e hv y).setE fun hd hos hn _ => ⟨E, hy, hd, hos, hn, fun _ h _ => h⟩

theorem PushArg.dkeep {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {D : List Dep}
    {Γ1 : Ctx} (hy : Γ y = some E) (h : PushArg Γ F y E t D Γ1) : DKeep Γ Γ1 [] := by
  cases h with
  | move => exact DKeep.moveOut hy _ _
  | int => exact DKeep.refl Γ []
  | slice => exact DKeep.refl Γ []

/-- Agora #295: `x`'s entry after a change's argument is handed over, when
    the argument is not `x` and `x` is still live: as it was (handing the
    value over only ends bindings). -/
theorem EditArg.at_ne {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) {x : Var} (hyx : ∀ y, op.stored = some y → y ≠ x) {Ex Ex1 : Entry}
    (hx : Γ x = some Ex) (hx1 : Γ1 x = some Ex1) (hl1 : Ex1.live = true) : Ex1 = Ex := by
  cases h with
  | @push y Ey _ _ _ _ _ _ hpa =>
    cases hpa with
    | move =>
      have hne : x ≠ y := fun e => hyx y rfl e.symm
      simp only [A2.setE, upd_ne _ _ hne, A2.kill, hx, Option.map_some, Option.some.injEq] at hx1
      subst hx1
      unfold killE at hl1 ⊢
      split
      · rename_i hh; simp [hh] at hl1
      · rfl
    | int => rw [hx] at hx1; cases hx1; rfl
    | slice => rw [hx] at hx1; cases hx1; rfl
  | trunc => rw [hx] at hx1; cases hx1; rfl
  | @set _ y Ey _ _ _ _ _ _ _ hpa =>
    cases hpa with
    | move =>
      have hne : x ≠ y := fun e => hyx y rfl e.symm
      simp only [A2.setE, upd_ne _ _ hne, A2.kill, hx, Option.map_some, Option.some.injEq] at hx1
      subst hx1
      unfold killE at hl1 ⊢
      split
      · rename_i hh; simp [hh] at hl1
      · rfl
    | int => rw [hx] at hx1; cases hx1; rfl
    | slice => rw [hx] at hx1; cases hx1; rfl

theorem EditArg.dkeep {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) : DKeep Γ Γ1 [] := by
  cases h with
  | push hy _ _ hpa => exact hpa.dkeep hy
  | trunc => exact DKeep.refl _ []
  | set _ hy _ _ hpa => exact hpa.dkeep hy

/-- A right-hand side gives no `letd` binding a new view: it only kills, and
    moves a binding out as it is. -/
theorem RhsT.dkeep {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (h : RhsT Γ F r E Γ1) :
    DKeep Γ Γ1 [] := by
  cases h with
  | moveOwn hy => exact DKeep.moveOut hy _ _
  | moveUp hy => exact DKeep.moveOut hy _ _
  | pop => exact (DKeep.refl Γ []).kill _ _ _
  | remove => exact (DKeep.refl Γ []).kill _ _ _
  | splitOff => exact (DKeep.refl Γ []).kill _ _ _
  | pair hy _ hp1 hz _ hp2 _ => exact (hp1.dkeep hy).trans (hp2.dkeep hz) fun _ h => h
  | inl hy _ hp _ => exact hp.dkeep hy
  | inr hy _ hp _ => exact hp.dkeep hy
  | takel hy => exact DKeep.moveOut hy _ _
  | taker hy => exact DKeep.moveOut hy _ _
  | pack hy _ _ hp _ => exact hp.dkeep hy
  | arcNew hy _ _ _ _ _ _ hp => exact hp.dkeep hy
  | arcNewS hy => exact DKeep.moveOut hy _ _
  | lockNew hy _ _ _ _ _ hp => exact hp.dkeep hy
  | cellNew hy _ _ _ _ _ hp => exact hp.dkeep hy
  | chanSend _ _ _ hy _ _ hp => exact hp.dkeep hy
  | lockRestore _ _ _ hy _ _ hp => exact hp.dkeep hy
  | take => exact ((DKeep.refl Γ []).kill _ _ _).setE (fun h => by cases h)
  | takeS => exact ((DKeep.refl Γ []).kill _ _ _).setE (fun h => by cases h)
  | fold hy => exact DKeep.moveOut hy _ _
  | _ => exact DKeep.refl Γ []

theorem DKeep.killNames {Γ Γ' : Ctx} {sp : List Var} (h : DKeep Γ Γ' sp) :
    ∀ ds, DKeep Γ (A2.killNames ds Γ') sp
  | [] => h
  | d :: ds => show DKeep Γ (A2.kill d.kind.bound false d.root (A2.killNames ds Γ')) sp from
      (DKeep.killNames h ds).kill _ _ _

theorem DKeep.killHv {Γ Γ' : Ctx} {sp : List Var} (h : DKeep Γ Γ' sp) :
    ∀ ks, DKeep Γ (A2.killHv ks Γ') sp
  | [] => h
  | (e, b, r) :: ks => show DKeep Γ (A2.kill e b r (A2.killHv ks Γ')) sp from (DKeep.killHv h ks).kill _ _ _

/-- Holding more, at bindings `letd` did not make, keeps what each binding
    `letd` made views. -/
theorem DKeep.holdOn {Γ Γ' : Ctx} {sp : List Var} (h : DKeep Γ Γ' sp) {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ' v = some E → E.dbind = false) : DKeep Γ (A2.holdOn rs D Γ') sp := by
  intro v E hE hd hos hn hvs
  obtain ⟨E0, h0, rfl⟩ := holdOn_get hE
  by_cases hvr : v ∈ rs
  · rw [ite_eq_left hvr, Entry.hold_dbind, hrs v hvr E0 h0] at hd; cases hd
  · rw [ite_eq_right hvr] at hd hos hn ⊢; exact h v E0 h0 hd hos hn hvs

/-- Agora #295: the roots of a change through a borrow that stores a view
    were made by no `letd` (`ThruV`), so their holding it keeps what each
    binding `letd` made views. -/
theorem DKeep.thruV {Γ Γ1 : Ctx} {sp : List Var} (h : DKeep Γ Γ1 sp) {op : Edit} {tx : Ty}
    {P D : List Dep} (hV : ThruV Γ1 op tx P D) : DKeep Γ (holdThru D P (killThruV op tx P Γ1)) sp :=
  (h.killHv _).holdOn fun v hv E hE => by
    obtain ⟨E0, h0, _, _, _, _, _, hb, _⟩ := killHv_same hE
    rw [hb]; exact hV.dbind hv h0

/-- A call moves a `sink` argument as it is, and changes an `inout` one that
    `letd` made only if it holds no views (`CallDtorSafe`): what it views
    stays. -/
theorem DKeep.callPostAux {Γ0 : Ctx} {fn : Fn} {args : List Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx), DKeep Γ0 Γ [] →
      (∀ j (hj : j < ps.length) b, ps[j].1 = .inout b → ∀ Ea, Γ0 (as.getD j 0) = some Ea →
        Ea.dbind = true → ps[j].2.holdsView = false) →
      DKeep Γ0 (A2.callPostAux Γ0 fn args ps as i Γ) [] := by
  intro ps
  induction ps with
  | nil => intro as i Γ h _; cases as <;> simpa [A2.callPostAux] using h
  | cons p ps ih =>
    intro as i Γ h hv
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> simpa [A2.callPostAux] using h
    | cons a as =>
      have hv' : ∀ j (hj : j < ps.length) b, ps[j].1 = .inout b → ∀ Ea, Γ0 (as.getD j 0) = some Ea →
          Ea.dbind = true → ps[j].2.holdsView = false := fun j hj b hb Ea ha hd => by
        have := hv (j + 1) (by simp; omega) b (by simpa using hb) Ea (by simpa using ha) hd
        simpa using this
      cases pm with
      | inp =>
        simp only [A2.callPostAux]; split
        · exact ih as (i + 1) _ (h.kill _ _ _) hv'
        · exact ih as (i + 1) Γ h hv'
      | sink =>
        simp only [A2.callPostAux]
        refine ih as (i + 1) _ ((h.kill _ _ _).setE fun hd hos hn _ => ?_) hv'
        cases ha : Γ0 a with
        | none => simp [argE, ha, intE] at hd
        | some Ea =>
          simp only [argE, ha, Option.getD_some] at hd hos hn
          exact ⟨Ea, rfl, hd, hos, hn, fun d hdd _ => by simpa [Entry.vdeps, argE, ha] using hdd⟩
      | inout b =>
        simp only [A2.callPostAux]
        refine ih as (i + 1) _ ((h.kill _ _ _).setE fun hd hos hn _ => ?_) hv'
        cases ha : Γ0 a with
        | none => simp [argE, ha, intE] at hd
        | some Ea =>
          simp only [argE, ha, Option.getD_some] at hd hos hn
          have ht : t.holdsView = false := hv 0 (by simp) b rfl Ea (by simpa using ha) hd
          exact ⟨Ea, rfl, hd, hos, hn, fun d hdd _ => by simpa [Entry.vdeps, argE, ha, ht] using hdd⟩

theorem CallT.dkeep {P : Prog} {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    {Γ' : Ctx} (h : CallT P Γ F f args E Γ') : DKeep Γ Γ' [] := by
  obtain ⟨fn, _, _, _, _, hds, _, rfl, _⟩ := h
  exact (DKeep.callPostAux (fn := fn) (args := args) fn.params args 0 Γ (DKeep.refl Γ [])
    fun j hj b hb Ea ha hd => absurd hd (by rw [hds.2.2 j hj b hb Ea ha]; simp)).killNames _

theorem CallBT.dkeep {P : Prog} {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    {Γ' : Ctx} (h : CallBT P Γ F f args E Γ') : DKeep Γ Γ' [] := by
  obtain ⟨fn, Γ1, _, h, _, rfl⟩ := h
  exact backC_ind (Q := fun Γ2 => DKeep Γ Γ2 []) h.dkeep fun a _ _ h2 => h2.setE (fun hd => by cases hd)

/-- At a borrowed parameter's end, what depended on it depends on what it
    borrowed (`reroot`). A binding `letd` made gains no view by it: a
    dependency by name stays one, and none depends on the parameter in
    memory. -/
theorem DKeep.exitRoot {Γ Δ : Ctx} {p : Var} {sp : List Var} (D : List Dep) (h : DKeep Γ Δ sp)
    (hno : ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → v ≠ p → v ∉ sp → ∀ d ∈ E.vdeps, d.kind.isName = false →
        d.root ≠ p) :
    DKeep Γ (A2.exitRoot p D Δ) sp := by
  intro v E' hv hd hos hn hvs
  have hvp : v ≠ p := fun e => by subst e; simp [A2.exitRoot] at hv
  simp only [A2.exitRoot, upd_ne _ _ hvp] at hv
  obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hv
  have hos1 : E1.mode.ownSlot = true := hos
  obtain ⟨E0, h0, hd0, hos0, hn0, hs0⟩ := h v E1 h1 hd hos1 hn hvs
  refine ⟨E0, h0, hd0, hos0, hn0, fun d hdd hnm => ?_⟩
  simp only [Entry.vdeps, rerootE, hos1, ↓reduceIte, List.nil_append] at hdd
  have hin1 : ∀ d', d' ∈ E1.held → d' ∈ E1.vdeps := fun d' h => by
    simp only [Entry.vdeps, hos1, ↓reduceIte, List.nil_append]; exact h
  have hcn : ∀ a b : Kind, b.isName = true → (comp a b).isName = true := by
    intro a b; cases a <;> cases b <;> simp [comp, Kind.isName]
  rcases mem_reroot hdd with ⟨h1', _⟩ | ⟨k, d', hk, _, rfl⟩
  · exact hs0 d (hin1 d h1') hnm
  · exfalso
    cases hkn : k.isName with
    | true => rw [hcn _ _ hkn] at hnm; cases hnm
    | false => exact hno v E0 h0 hd0 hos0 hn0 hvp hvs ⟨p, k⟩ (hs0 ⟨p, k⟩ (hin1 _ hk) hkn) hkn rfl

theorem DKeep.of_src {Γ Δ : Ctx} {s : Stmt} (hs : s.src = true)
    (ih : DtorOut Γ s.spine → DtorPinOK Γ s → DKeep Γ Δ s.spine) : DKeep Γ Δ [] := by
  have h := ih (fun _ _ _ _ _ _ _ _ _ _ hr => by rw [src_spine hs] at hr; cases hr)
    (DtorPinOK.of_spine_nil (src_spine hs))
  rwa [src_spine hs] at h

/-- A2-drop.2: a statement's typing gives no binding `letd` made, outside the
    running scopes, a new view. The one rule that could, a borrowed
    parameter's end (`reroot`), meets none that views the parameter in
    memory (`DtorOut`, which every frame passes inward by `DtorIn`). -/
theorem StmtT.dkeep {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx} (h : StmtT P ξ Γ F s Δ) :
    DtorOut Γ s.spine → DtorPinOK Γ s → DKeep Γ Δ s.spine := by
  induction h with
  | skip => exact fun _ _ => DKeep.refl _ _
  | seq hb _ _ iha ihb =>
    intro ho hp
    exact (iha ho hp).trans ((DKeep.of_src hb ihb).mono fun _ _ h => by cases h) fun _ h => h
  | letv hs _ _ hr _ _ _ ih => exact fun _ _ => DKeep.bind hr.dkeep (DKeep.of_src hs ih)
  | letu hs _ _ _ _ _ _ _ ih => exact fun _ _ => DKeep.bind (DKeep.refl _ _) (DKeep.of_src hs ih)
  | letk hs _ _ _ hys _ _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (DKeep.keepPre fun w hw => by
      obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2) (DKeep.of_src hs ih)
  | letks hs _ _ _ hys _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (DKeep.keepPre fun w hw => by
      obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2) (DKeep.of_src hs ih)
  | letki hs _ _ _ hys _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (DKeep.keepPre fun w hw => by
      obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2) (DKeep.of_src hs ih)
  | letdk hs _ _ _ hys _ _ _ _ _ _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (DKeep.keepPre fun w hw => by
      obtain ⟨_, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2) (DKeep.of_src hs ih)
  | letak hs _ _ _ hys _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (DKeep.arcPre (by
      obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys _ (List.mem_singleton_self _); exact hend.2.2))
      (DKeep.of_src hs ih)
  | withLock hs _ _ _ _ _ _ _ _ _ _ _ ih => exact fun _ _ => DKeep.bind (DKeep.refl _ _) (DKeep.of_src hs ih)
  | @scopeL _ Γ Δ F k t x s0 _ _ _ _ _ _ _ _ _ ih =>
    intro ho hp
    exact ((ih (DtorOut.inner ho hp.1) hp.2).mono fun v hv h => hv (List.mem_cons_of_mem _ h)).exitScope x
  | letcall hs _ _ hc _ _ _ _ ih => exact fun _ _ => DKeep.bind hc.dkeep (DKeep.of_src hs ih)
  | letcallk hs _ _ hc _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind hc.dkeep
      (((DKeep.refl _ _).setE (fun h => by simp [ghostE] at h)).trans (DKeep.of_src hs ih) (fun _ h => h))
  | @scope _ Γ Δ F x k _ _ _ _ ih =>
    intro ho hp
    exact ((ih (DtorOut.inner ho hp.1) hp.2).mono fun v hv h => hv (List.mem_cons_of_mem _ h)).exitScope x
  | @rbind _ Γ Δ F p k E _ _ _ _ _ _ _ ih =>
    intro ho hp
    refine ((ih (DtorOut.inner ho hp.1) hp.2).mono fun v hv h => hv (List.mem_cons_of_mem _ h)).exitRoot _
      fun v E hv hd hos hn _ hvs d hdd hnm h => ?_
    exact ho v E hv hd hos hn hvs d hdd hnm (by simp [Stmt.spine, h])
  | frozen _ _ _ _ ih => exact ih
  | assign _ _ _ hr =>
    intro _ _
    exact (hr.dkeep.kill _ _ _).setE fun hd => absurd hd (by simp [hr.dtor_false.2])
  | assignk _ _ _ _ _ _ _ _ _ _ hys =>
    intro _ _
    exact (DKeep.keepPre fun w hw => by
      obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2).setE
      fun hd => absurd hd (by simp [keepE])
  | assignm _ _ _ _ _ _ _ _ _ hy hys =>
    intro _ _
    obtain ⟨Ey', hy', _, _, _, hyd, _, hend, _⟩ := hys _ (List.mem_singleton_self _)
    rw [hy] at hy'; cases hy'
    exact (DKeep.keepPre fun w hw => by
      obtain ⟨_, _, _, _, _, _, _, hend, _⟩ := hys w hw; exact hend.2.2).setE
      fun hd => absurd hd (by simp [keepE, Ty.dtorViews_of_holdsDtor hyd])
  | ite ha _ _ _ _ iha _ => exact fun _ _ => DKeep.of_src ha iha
  | «while» => exact fun _ _ => DKeep.refl _ _
  | @push _ _ _ _ _ _ _ _ Ex1 t D hx _ _ _ _ hy _ _ _ hpa _ hx1 _ _ hdb =>
    intro _ _
    -- (S2b: a push into a container `letd` made moves nothing, `pushE`)
    by_cases hdb0 : Ex1.dbind = false
    · exact ((hpa.dkeep hy).kill _ _ _).setE fun hd => by simp [hdb0] at hd
    have hdb1 : Ex1.dbind = true := by simpa using hdb0
    rw [pushE_of_dbind (by exact hdb1)]
    refine ((hpa.dkeep hy).kill _ _ _).setE fun hd hos hn _ => ?_
    obtain ⟨E0, h0, hd0, hos0, hn0, hs0⟩ := (hpa.dkeep hy) _ _ hx1 hd hos hn (by simp)
    rw [hx] at h0; cases h0
    -- (Agora #782: what is pushed into it, it views already)
    have hsub := hdb hd
    refine ⟨_, hx, hd0, hos0, hn0, fun d hdd hnm => hs0 d ?_ hnm⟩
    have hdd' : d ∈ Ex1.vdeps ++ ownHeld true t D := by
      simpa [Entry.vdeps, List.append_assoc] using hdd
    rcases List.mem_append.mp hdd' with hdd | hdd
    · exact hdd
    · have hos1 : Ex1.mode.ownSlot = true := hos
      simp only [Entry.vdeps, hos1, ↓reduceIte, List.nil_append]; exact hsub hdd
  | free hx => exact fun _ _ => DKeep.moveOut hx _ _
  | insert _ _ _ _ ih => exact ih
  | withElem hs _ _ _ _ _ _ _ hr _ _ _ _ _ _ ihs ihp =>
    exact fun _ _ => DKeep.bind (((DKeep.refl _ []).kill _ _ _).trans hr.dkeep fun _ h => h)
      ((DKeep.of_src hs ihs).trans (DKeep.of_src rfl ihp) fun _ h => h)
  | sub hw _ hw' ih =>
    intro ho hp
    have h0 := ih (ho.weaker hw) (hp.weaker hw)
    rcases hw' with rfl | hw'
    · exact h0.weaker_left hw
    · exact (h0.weaker_right hw').weaker_left hw
  | panic _ _ _ _ hdk => exact fun _ _ => hdk
  | exit _ _ _ _ _ hdk => exact fun _ _ => hdk
  | block _ ih => exact ih
  | give _ _ _ _ ihs ihp =>
    intro ho hp
    exact (ihs ho hp).trans ((DKeep.of_src rfl ihp).mono fun _ _ h => by cases h) fun _ h => h
  | loop _ _ _ _ _ _ hdk _ _ => exact fun _ _ => hdk
  | letrec hs _ _ _ _ _ _ hc _ _ ih => exact fun _ _ => DKeep.bind hc.dkeep (DKeep.of_src hs ih)
  | unpair hs hy _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (DKeep.moveOut hy _ _) (DKeep.bind (DKeep.refl _ []) (DKeep.of_src hs ih))
  | callc hk _ _ _ _ _ _ _ _ hc _ _ _ _ _ ih => exact fun _ _ => DKeep.bind hc.dkeep (DKeep.of_src hk ih)
  | callcE hk _ _ _ _ _ _ _ _ _ _ _ _ _ _ hc _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind (((DKeep.refl _ []).kill _ _ _).trans hc.dkeep fun _ h => h)
      (((DKeep.refl _ []).kill _ _ _).trans (DKeep.of_src hk ih) fun _ h => h)
  | catchR _ _ _ _ _ _ ih => exact ih
  | letd hs _ _ hr _ _ _ _ _ _ _ _ _ ih => exact fun _ _ => DKeep.bind hr.dkeep (DKeep.of_src hs ih)
  | @scopeD _ Γ Δ F x f k _ _ _ _ _ _ _ _ _ _ _ ih =>
    intro ho hp
    exact ((ih (DtorOut.inner ho hp.1) hp.2).mono fun v hv h => hv (List.mem_cons_of_mem _ h)).exitScope x
  | editB hx hmx _ _ _ _ harg hyx hx1 hl1 _ =>
    intro _ _
    refine (harg.dkeep.killNames _).setE fun _ hos _ _ => ?_
    rw [harg.at_ne hyx hx hx1 hl1, hmx] at hos; cases hos
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ _ harg hyx hx1 hl1 _ _ hV =>
    intro _ _
    refine (harg.dkeep.thruV (hV.mono (List.subset_append_left _ _))).setE fun _ hos _ _ => ?_
    have hm : Ex1.mode = .bor := by rw [harg.at_ne hyx hx hx1 hl1, hmx]
    exact absurd hos (by show ¬ (Ex1.mode.ownSlot = true); rw [hm]; decide)
  | takeB hs _ _ _ hmx _ _ _ _ _ _ _ _ _ ih =>
    exact fun _ _ => DKeep.bind ((((DKeep.refl _ []).killNames _).setE fun _ hos _ _ => by
      rw [hmx] at hos; cases hos)) (DKeep.of_src hs ih)
  | takeBV hs _ _ _ hmx _ _ _ _ _ _ _ hV _ _ _ ih =>
    exact fun _ _ => DKeep.bind ((((DKeep.refl _ []).thruV (hV.mono (List.nil_subset _))).setE fun _ hos _ _ => by
      rw [hmx] at hos; cases hos)) (DKeep.of_src hs ih)

/-! ### A2-drop.2: a binding `letd` made stays one -/

theorem DStay.weaker_left {Γ Γ0 Γ' : Ctx} {sp : List Var} (hw : Weaker Γ Γ0) (h : DStay Γ0 Γ' sp) :
    DStay Γ Γ' sp := by
  intro v E hv hd hos hvs
  cases h0 : Γ0 v with
  | none => exact absurd ((hw.1 v).1.mpr h0) (by rw [hv]; simp)
  | some E0 =>
    have hwe := (hw.1 v).2 E E0 hv h0
    exact h v E0 h0 (by rw [hwe.dbind]; exact hd) (by rw [hwe.mode]; exact hos) hvs

theorem DStay.weaker_right {Γ Δ0 Δ : Ctx} {sp : List Var} (hw : Weaker Δ0 Δ) (h : DStay Γ Δ0 sp) :
    DStay Γ Δ sp := by
  intro v E hv hd hos hvs
  obtain ⟨E0, h0, hd0, hos0⟩ := h v E hv hd hos hvs
  cases h1 : Δ v with
  | none => exact absurd ((hw.1 v).1.mpr h1) (by rw [h0]; simp)
  | some E1 =>
    have hwe := (hw.1 v).2 E0 E1 h0 h1
    exact ⟨E1, rfl, by rw [hwe.dbind]; exact hd0, by rw [hwe.mode]; exact hos0⟩

theorem DStay.exitRoot {Γ Δ : Ctx} {p : Var} {sp : List Var} (D : List Dep) (h : DStay Γ Δ sp) :
    DStay Γ (A2.exitRoot p D Δ) (p :: sp) := fun v E hv hd hos hvs => by
  have hvp : v ≠ p := fun e => hvs (by simp [e])
  obtain ⟨E', h', hd', hos'⟩ := h v E hv hd hos (fun hm => hvs (List.mem_cons_of_mem _ hm))
  exact ⟨rerootE p D E', by simp [A2.exitRoot, upd_ne _ _ hvp, h'], hd', hos'⟩

/-- A binding the statement opens and ends: outside it, what its parts keep. -/
theorem DStay.bind {Γ Γ1 Δ : Ctx} {x : Var} {E : Entry} (hx : Γ x = none) (h1 : DStay Γ Γ1 [])
    (h2 : DStay (A2.setE Γ1 x E) Δ []) : DStay Γ (A2.exitScope x Δ) [] := by
  intro v E0 hv hd hos _
  have hvx : v ≠ x := fun e => by rw [e, hx] at hv; cases hv
  have h12 : DStay Γ (A2.setE Γ1 x E) [] := h1.setE fun E0 h0 _ _ _ => by rw [hx] at h0; cases h0
  exact ((h12.trans h2 fun _ h => h).exitScope (x := x)) v E0 hv hd hos (by simp [hvx])

theorem DStay.moveOut {Γ : Ctx} {y : Var} {E : Entry} (hy : Γ y = some E) (e : Eff) (hv : Bool) :
    DStay Γ (A2.setE (A2.kill e hv y Γ) y { E with live := false, dtor := false }) [] :=
  ((DStay.refl Γ []).kill e hv y).setE fun E0 h0 hd hos _ => by
    rw [hy] at h0; cases h0; exact ⟨hd, hos⟩

theorem PushArg.dstay {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {D : List Dep}
    {Γ1 : Ctx} (hy : Γ y = some E) (h : PushArg Γ F y E t D Γ1) : DStay Γ Γ1 [] := by
  cases h with
  | move => exact DStay.moveOut hy _ _
  | int => exact DStay.refl Γ []
  | slice => exact DStay.refl Γ []

theorem EditArg.dstay {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) : DStay Γ Γ1 [] := by
  cases h with
  | push hy _ _ hpa => exact hpa.dstay hy
  | trunc => exact DStay.refl _ []
  | set _ hy _ _ hpa => exact hpa.dstay hy

theorem RhsT.dstay {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (h : RhsT Γ F r E Γ1) :
    DStay Γ Γ1 [] := by
  cases h with
  | moveOwn hy => exact DStay.moveOut hy _ _
  | moveUp hy => exact DStay.moveOut hy _ _
  | pop => exact (DStay.refl Γ []).kill _ _ _
  | remove => exact (DStay.refl Γ []).kill _ _ _
  | splitOff => exact (DStay.refl Γ []).kill _ _ _
  | pair hy _ hp1 hz _ hp2 _ => exact (hp1.dstay hy).trans (hp2.dstay hz) fun _ h => h
  | inl hy _ hp _ => exact hp.dstay hy
  | inr hy _ hp _ => exact hp.dstay hy
  | takel hy => exact DStay.moveOut hy _ _
  | taker hy => exact DStay.moveOut hy _ _
  | pack hy _ _ hp _ => exact hp.dstay hy
  | arcNew hy _ _ _ _ _ _ hp => exact hp.dstay hy
  | arcNewS hy => exact DStay.moveOut hy _ _
  | lockNew hy _ _ _ _ _ hp => exact hp.dstay hy
  | cellNew hy _ _ _ _ _ hp => exact hp.dstay hy
  | chanSend _ _ _ hy _ _ hp => exact hp.dstay hy
  | lockRestore _ _ _ hy _ _ hp => exact hp.dstay hy
  | take hy _ _ _ _ hdb =>
    exact ((DStay.refl Γ []).kill _ _ _).setE fun E0 h0 hd _ _ => by
      rw [hy] at h0; cases h0; rw [hdb] at hd; cases hd
  | takeS hy _ _ _ _ hdb =>
    exact ((DStay.refl Γ []).kill _ _ _).setE fun E0 h0 hd _ _ => by
      rw [hy] at h0; cases h0; rw [hdb] at hd; cases hd
  | fold hy => exact DStay.moveOut hy _ _
  | _ => exact DStay.refl Γ []

theorem DStay.killNames {Γ Γ' : Ctx} {sp : List Var} (h : DStay Γ Γ' sp) :
    ∀ ds, DStay Γ (A2.killNames ds Γ') sp
  | [] => h
  | d :: ds => show DStay Γ (A2.kill d.kind.bound false d.root (A2.killNames ds Γ')) sp from
      (DStay.killNames h ds).kill _ _ _

theorem DStay.killHv {Γ Γ' : Ctx} {sp : List Var} (h : DStay Γ Γ' sp) :
    ∀ ks, DStay Γ (A2.killHv ks Γ') sp
  | [] => h
  | (e, b, r) :: ks => show DStay Γ (A2.kill e b r (A2.killHv ks Γ')) sp from (DStay.killHv h ks).kill _ _ _

theorem DStay.holdOn {Γ Γ' : Ctx} {sp : List Var} (h : DStay Γ Γ' sp) (rs : List Var) (D : List Dep) :
    DStay Γ (A2.holdOn rs D Γ') sp := fun v E hE hd hos hvs => by
  obtain ⟨E', h', hd', hos'⟩ := h v E hE hd hos hvs
  exact ⟨_, holdOn_some h', by split <;> exact hd', by split <;> exact hos'⟩

/-- A call moves a `sink` argument and changes an `inout` one as it is. -/
theorem DStay.callPostAux {Γ0 : Ctx} {fn : Fn} {args : List Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx), DStay Γ0 Γ [] →
      DStay Γ0 (A2.callPostAux Γ0 fn args ps as i Γ) [] := by
  intro ps
  induction ps with
  | nil => intro as i Γ h; cases as <;> simpa [A2.callPostAux] using h
  | cons p ps ih =>
    intro as i Γ h
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> simpa [A2.callPostAux] using h
    | cons a as =>
      cases pm with
      | inp =>
        simp only [A2.callPostAux]; split
        · exact ih as (i + 1) _ (h.kill _ _ _)
        · exact ih as (i + 1) Γ h
      | sink =>
        simp only [A2.callPostAux]
        refine ih as (i + 1) _ ((h.kill _ _ _).setE fun E0 h0 hd hos _ => ?_)
        simp only [argE, h0, Option.getD_some]; exact ⟨hd, hos⟩
      | inout b =>
        simp only [A2.callPostAux]
        refine ih as (i + 1) _ ((h.kill _ _ _).setE fun E0 h0 hd hos _ => ?_)
        simp only [argE, h0, Option.getD_some]; exact ⟨hd, hos⟩

theorem CallT.dstay {P : Prog} {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    {Γ' : Ctx} (h : CallT P Γ F f args E Γ') : DStay Γ Γ' [] := by
  obtain ⟨fn, _, _, _, _, _, _, rfl, _⟩ := h
  exact (DStay.callPostAux (fn := fn) (args := args) fn.params args 0 Γ (DStay.refl Γ [])).killNames _

theorem CallBT.dstay {P : Prog} {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    {Γ' : Ctx} (h : CallBT P Γ F f args E Γ') : DStay Γ Γ' [] := by
  obtain ⟨fn, Γ1, _, h, hb, rfl⟩ := h
  exact backC_ind (Q := fun Γ2 => DStay Γ Γ2 []) h.dstay fun a ha _ h2 => h2.setE fun E0 h0 _ hos _ => by
    have := (hb a ha).1; simp only [argE, h0, Option.getD_some] at this; rw [this] at hos; cases hos

/-- A2-drop.2: a statement's typing keeps every binding `letd` made outside
    the running scopes: its flag never changes. -/
theorem StmtT.dstay {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx} (h : StmtT P ξ Γ F s Δ) :
    DStay Γ Δ s.spine := by
  have src0 : ∀ {Γ Δ : Ctx} {s : Stmt}, s.src = true → DStay Γ Δ s.spine → DStay Γ Δ [] :=
    fun hs h => by rwa [src_spine hs] at h
  induction h with
  | skip => exact DStay.refl _ _
  | seq hb _ _ iha ihb => exact iha.trans (src0 hb ihb) fun _ _ h => by cases h
  | letv hs hx _ hr _ _ _ ih => exact DStay.bind hx hr.dstay (src0 hs ih)
  | letu hs hx _ _ _ _ _ _ ih => exact DStay.bind hx (DStay.refl _ _) (src0 hs ih)
  | letk hs hx _ _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx DStay.keepPre (src0 hs ih)
  | letks hs hx _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx DStay.keepPre (src0 hs ih)
  | letki hs hx _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx DStay.keepPre (src0 hs ih)
  | letdk hs hx _ _ _ _ _ _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx DStay.keepPre (src0 hs ih)
  | letak hs hx _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx DStay.arcPre (src0 hs ih)
  | withLock hs hx _ _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx (DStay.refl _ _) (src0 hs ih)
  | scopeL _ _ _ _ _ _ _ _ _ ih => exact ih.exitScope
  | letcall hs hx _ hc _ _ _ _ ih => exact DStay.bind hx hc.dstay (src0 hs ih)
  | letcallk hs hx _ hc hk _ _ _ ih =>
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    obtain ⟨_, hsvx, _⟩ := hk.get
    refine DStay.bind hx hc.dstay (((DStay.refl _ _).setE fun E0 h0 hd _ _ => ?_).trans (src0 hs ih) fun _ h => h)
    simp [A2.setE, upd_ne _ _ hsvx, hl] at h0; subst h0; simp [ghostE] at hd
  | scope _ _ _ _ ih => exact ih.exitScope
  | rbind _ _ _ _ _ _ _ ih => exact ih.exitRoot _
  | frozen _ _ _ _ ih => exact ih
  | assign hx _ _ hr _ _ _ _ _ hdb =>
    exact (hr.dstay.kill _ _ _).setE fun E0 h0 hd _ _ => by rw [hx] at h0; cases h0; rw [hdb] at hd; cases hd
  | assignk hx _ _ _ _ _ hxb =>
    exact DStay.keepPre.setE fun E0 h0 hd _ _ => by rw [hx] at h0; cases h0; rw [hxb] at hd; cases hd
  | assignm hx _ _ _ _ _ hxb =>
    exact DStay.keepPre.setE fun E0 h0 hd _ _ => by rw [hx] at h0; cases h0; rw [hxb] at hd; cases hd
  | ite ha _ _ _ _ iha _ => exact src0 ha iha
  | «while» => exact DStay.refl _ _
  | push hx _ _ _ _ hy _ _ _ hpa _ hx1 _ _ _ =>
    refine ((hpa.dstay hy).kill _ _ _).setE fun E0 h0 hd hos _ => ?_
    obtain ⟨E1, h1, hd1, hos1⟩ := (hpa.dstay hy) _ E0 h0 hd hos (by simp)
    rw [hx1] at h1; cases h1
    exact ⟨by simpa using hd1, by simpa using hos1⟩
  | free hx => exact DStay.moveOut hx _ _
  | insert _ _ _ _ ih => exact ih
  | withElem hs hx _ _ _ _ _ _ hr _ _ _ _ _ _ ihs ihp =>
    exact DStay.bind hx (((DStay.refl _ []).kill _ _ _).trans hr.dstay fun _ h => h)
      ((src0 hs ihs).trans (src0 rfl ihp) fun _ h => h)
  | sub hw _ hw' ih =>
    rcases hw' with rfl | hw'
    · exact ih.weaker_left hw
    · exact (ih.weaker_right hw').weaker_left hw
  | panic _ _ _ _ _ hst => exact hst
  | exit _ _ _ _ _ _ hst => exact hst
  | block _ ih => exact ih
  | give _ _ _ _ ihs ihp => exact ihs.trans (src0 rfl ihp) fun _ _ h => by cases h
  | loop _ _ _ _ _ _ _ hst _ => exact hst
  | letrec hs hx _ _ _ _ _ hc _ _ ih => exact DStay.bind hx hc.dstay (src0 hs ih)
  | @unpair _ Γ Δ F y x z k E a b hks hy _ _ _ _ hx hz hxz _ _ _ _ _ _ _ _ _ _ ih =>
    have hzy : z ≠ y := fun e => by rw [e, hy] at hz; cases hz
    have hz1 : (A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x
        ((Rhs.var y).bindE x (compE E a))) z = none := by
      simp [A2.setE, upd_ne _ _ (Ne.symm hxz), upd_ne _ _ hzy, A2.kill, hz]
    exact DStay.bind hx (DStay.moveOut hy _ _) (DStay.bind hz1 (DStay.refl _ []) (src0 hks ih))
  | callc hk hx _ _ _ _ _ _ _ hc _ _ _ _ _ ih => exact DStay.bind hx hc.dstay (src0 hk ih)
  | callcE hk hx _ _ _ _ _ _ _ _ _ _ _ _ _ hc _ _ _ _ _ _ ih =>
    exact DStay.bind hx (((DStay.refl _ []).kill _ _ _).trans hc.dstay fun _ h => h)
      (((DStay.refl _ []).kill _ _ _).trans (src0 hk ih) fun _ h => h)
  | catchR _ _ _ _ _ hst _ => exact hst
  | letd hs hx _ hr _ _ _ _ _ _ _ _ _ ih => exact DStay.bind hx hr.dstay (src0 hs ih)
  | scopeD _ _ _ _ _ _ _ _ _ _ _ ih => exact ih.exitScope
  | editB hx hmx _ _ _ _ harg _ _ _ _ =>
    refine (harg.dstay.killNames _).setE fun E0 h0 _ hos _ => ?_
    rw [hx] at h0; cases h0; rw [hmx] at hos; cases hos
  | editBV hx hmx _ _ _ _ _ harg _ _ _ _ _ _ =>
    refine ((harg.dstay.killHv _).holdOn _ _).setE fun E0 h0 _ hos _ => ?_
    rw [hx] at h0; cases h0; rw [hmx] at hos; cases hos
  | takeB hs hy _ hx hmx _ _ _ _ _ _ _ _ _ ih =>
    exact DStay.bind hy (((DStay.refl _ []).killNames _).setE fun E0 h0 _ hos _ => by
      rw [hx] at h0; cases h0; rw [hmx] at hos; cases hos) (src0 hs ih)
  | takeBV hs hy _ hx hmx _ _ _ _ _ _ _ _ _ _ _ ih =>
    exact DStay.bind hy ((((DStay.refl _ []).killHv _).holdOn _ _).setE fun E0 h0 _ hos _ => by
      rw [hx] at h0; cases h0; rw [hmx] at hos; cases hos) (src0 hs ih)

theorem HeapOK.set_bor {m : Mem} (hh : HeapOK m) (x : Var) (w : Option Val) :
    HeapOK (m.set x ⟨false, w⟩) := by
  have hown : ∀ o U, OwnedAt (m.set x ⟨false, w⟩) o U → OwnedAt m o U := fun o U h => by
    rcases ownedAt_set.mp h with ⟨_, h⟩ | ⟨_, h⟩
    · cases h
    · exact h
  exact ⟨fun o U h => hh.nodup o U (hown o U h),
    fun o1 o2 U1 U2 hne h1 h2 => hh.disj o1 o2 U1 U2 hne (hown o1 U1 h1) (hown o2 U2 h2),
    fun o U h => hh.alloc o U (hown o U h),
    hh.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o U h i hi => hh.notPay (hown o U h) hi), hh.views⟩

end A2
