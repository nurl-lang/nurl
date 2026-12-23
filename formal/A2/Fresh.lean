module

public import A2.NameWf

@[expose] public section

/-! A2 — Agora #909: the rules keep fresh borrows fresh (`FreshOK`): a live
fresh borrow's path is structural and rooted at the frame's own bindings. -/

namespace A2
theorem KeepsFrame.of_domMode {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) : KeepsFrame Γ0 Γ := by
  intro r Er hr hm
  cases hE : Γ r with
  | none => have := h.1 r; rw [hE, hr] at this; cases this
  | some E => obtain ⟨E0, h0, hme⟩ := h.2 r E hE; rw [hr] at h0; cases h0; exact ⟨E, rfl, hme ▸ hm⟩

theorem DomMode.at {Γ0 Γ : Ctx} (h : DomMode Γ0 Γ) {x : Var} {E0 : Entry} (hx : Γ0 x = some E0) :
    ∃ E, Γ x = some E ∧ E.mode = E0.mode := by
  cases hE : Γ x with
  | none => have := h.1 x; rw [hE, hx] at this; cases this
  | some E => obtain ⟨E1, h1, hme⟩ := h.2 x E hE; rw [hx] at h1; cases h1; exact ⟨E, rfl, hme⟩

/-- AGORA-1174 (item 3): a kept call's view, re-viewed at its owned
    result, is a fresh borrow of a frame binding. -/
theorem FreshOK.kept {Γ1 : Ctx} {x sv : Var} {E : Entry} {u : Ty} {G : Entry} (h : FreshOK (A2.setE Γ1 x E))
    (hsvx : sv ≠ x) (hG : Γ1 sv = some G) (hGm : G.mode = .bor) (hEm : E.mode = .own) :
    FreshOK (upd (A2.setE Γ1 x E) sv (some (ghostE u x))) :=
  h.setE (x := sv) (E := ghostE u x)
    (fun _ _ _ _ => ⟨by simp [ghostE], fun d hd => by
      simp [ghostE] at hd; subst hd
      exact ⟨by simp, E, by simp [A2.setE, upd_ne _ _ (Ne.symm hsvx)], Or.inl hEm⟩⟩)
    (fun Ex h hm => by
      simp only [A2.setE, upd_ne _ _ hsvx, hG, Option.some.injEq] at h; subst h
      rw [hGm] at hm; rcases hm with hm | ⟨b, hm⟩ <;> cases hm)

theorem CallBT.freshOK {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    (h : CallBT P Γ F f args E Γ1) (hw : FreshOK Γ) : FreshOK Γ1 ∧ FreshE Γ1 E ∧ KeepsFrame Γ Γ1 := by
  obtain ⟨fn, Γ2, hf, hc, hb, rfl⟩ := h
  have hE : E.fresh = false := by obtain ⟨_, _, _, _, _, _, rfl, _⟩ := hc; rfl
  -- (an argument written back is a borrow, no binding of the frame's own)
  refine And.imp_right (And.imp_left fun _ => FreshE.of_fresh hE)
    (backC_ind (Q := fun Γ2 => FreshOK Γ2 ∧ True ∧ KeepsFrame Γ Γ2 ∧ ∀ a ∈ fn.bkArgs args, ∀ Ex, Γ2 a = some Ex → Ex.mode = .bor)
      ?_ ?_ |> fun h => ⟨h.1, h.2.1, h.2.2.1⟩)
  · obtain ⟨h1, _, h3⟩ := hc.freshOK hw
    refine ⟨h1, trivial, h3, fun a ha Ex hEx => ?_⟩
    obtain ⟨_, _, Ea, _, _, _, _, _, _, hEa, _, hm, _⟩ := hc.bk hf hb ha
    obtain ⟨E0, h0, hm0⟩ := hc.domMode.2 a Ex hEx
    rw [hEa] at h0; cases h0; rw [hm0, hm]
  · intro a ha Γ2 ⟨h1, _, h3, h4⟩
    refine ⟨h1.setE_same (Or.inl rfl) fun Ex hEx => h4 a ha Ex hEx, trivial,
      h3.trans (KeepsFrame.setE fun Ex hEx hm => by rw [h4 a ha Ex hEx] at hm; simp [Mode.frame] at hm), fun b hb' Ex hEx => ?_⟩
    by_cases hba : b = a
    · subst hba; simp only [setE, upd_same, Option.some.injEq] at hEx; subst hEx; rfl
    · simp only [setE, upd_ne _ _ hba] at hEx; exact h4 b hb' Ex hEx

theorem StmtT.freshOK {P : Prog} (_hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : s.src = true → FreshOK Γ → FreshOK Δ := by
  induction ht with
  | skip => exact fun _ h => h
  | seq _ _ _ iha ihb =>
    intro hs h; simp only [Stmt.src, Bool.and_eq_true] at hs; exact ihb hs.2 (iha hs.1 h)
  | sub hw _ ho ih =>
    intro hs h
    rcases ho with rfl | ho
    · exact ih hs (h.weaker hw)
    · exact (ih hs (h.weaker hw)).weaker ho
  | ite _ _ _ _ _ iha _ => intro hs h; simp only [Stmt.src, Bool.and_eq_true] at hs; exact iha hs.1 h
  | «while» => exact fun _ h => h
  | insert _ _ _ _ ih => exact fun _ h => ih rfl h
  | block _ ih => exact ih
  | catchR => intro hs; simp [Stmt.src] at hs
  | scope => intro hs; simp [Stmt.src] at hs
  | give => intro hs; simp [Stmt.src] at hs
  | scopeD => intro hs; simp [Stmt.src] at hs
  | scopeL => intro hs; simp [Stmt.src] at hs
  | rbind => intro hs; simp [Stmt.src] at hs
  | frozen => intro hs; simp [Stmt.src] at hs
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw hks hx _ _ _ _ _ _ _ hsw _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.keep hx)) x
  | @letki _ Γ Δ F x y k Ey a b hks hx _ _ _ _ _ _ _ _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.keep hx)) x
  | @letks _ Γ Δ F x y z k Ey Ez u sw hks hx _ _ _ _ _ _ _ _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.keepSelf hx)) x
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx hxl _ _ _ _ _ hxn =>
    intro _ h
    have := (unbind_of_exit hxn (h.exitScope x)).keep (ys := y :: zs) (Ey := Ey) (tz := Ty.kprod sw Ey.ty Ez.ty)
      (H := H) (upd_same _ _ _)
    rwa [keepCtx_unbind] at this
  | @assignm _ Γ F x y Ex Ey hx hxl _ _ _ _ _ hxn =>
    intro _ h
    have := (unbind_of_exit hxn (h.exitScope x)).keep (ys := [y]) (Ey := Ey) (tz := Ey.ty)
      (H := []) (upd_same _ _ _)
    rwa [keepCtx_unbind] at this
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw hks hx _ _ _ _ _ _ _ hsw _ _ _ _ _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.keep hx)) x
  | @letak _ Γ Δ F x y k Ey t hks hx _ _ _ _ _ _ _ _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.arcKeep hx)) x
  | @letu _ Γ Δ F x t k hks hx _ _ _ _ _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.bind hx (FreshE.of_ownSlot (by simp [Mode.ownSlot])))) x
  | @letv _ Γ Γ1 Δ F x r k E hks hx _ hr _ _ _ ih =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hr.freshOK h
    have hx1 : Γ1 x = none := by
      have := (hr.domMode).1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact FreshOK.exitScope (ih hks ((h1.bind (E := E) hx1 hE).bindE r)) x
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey E hks hx _ _ _ _ _ _ hr _ _ _ _ _ _ ihs ihp =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hr.freshOK (h.kill .replace false y)
    have hx1 : Γ1 x = none := by
      have := (hr.domMode).1 x; simp only [A2.kill, hx, Option.map_none] at this
      cases h' : Γ1 x <;> simp_all
    exact FreshOK.exitScope (ihp rfl (ihs hks (h1.bind hx1 hE))) x
  | @withLock _ Γ Δ F a x k Ea t hks hx _ _ _ _ _ _ _ _ _ _ ih =>
    intro _ h
    exact FreshOK.exitScope (ih hks (h.bind hx (FreshE.of_fresh (lockE_fresh t)))) x
  | @letd _ Γ Γ1 Δ F x f r k E t H τ hks hx _ hr hmo hty hstr _ _ hH _ _ _ ih =>
    intro _ h
    obtain ⟨h1, _, _⟩ := hr.freshOK h
    have hx1 : Γ1 x = none := by
      have := (hr.domMode).1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact FreshOK.exitScope (ih hks (h1.bind hx1 (fun _ _ hb _ => by simp [Entry.arm, hmo] at hb))) x
  | @letcall _ Γ Γ1 Δ F x f args k E hks hx _ hc _ _ _ _ ih =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hc.freshOK h
    have hx1 : Γ1 x = none := by
      have := (hc.domMode).1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact FreshOK.exitScope (ih hks (h1.bind hx1 hE)) x
  | @letcallk _ Γ Γ1 Δ F x f args k E j u sv hks hx _ hc hk _ _ _ ih =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hc.freshOK h
    have hx1 : Γ1 x = none := by
      have := (hc.domMode).1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    exact FreshOK.exitScope (ih hks ((h1.bind hx1 hE).kept hk.get.2.1 hl (by simp [ghostE])
      (hc.kept_res hk))) x
  | @letrec _ Γ Γ1 Δ F x f k E fn hks hx _ _ _ _ _ hc _ _ ih =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hc.freshOK h
    have hx1 : Γ1 x = none := by
      have := (hc.domMode).1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    exact FreshOK.exitScope (ih hks (h1.bind hx1 hE)) x
  | @callc _ Γ Γ1 Δ F x c j zs k Ec E ms q σ sig hks hx _ hc htc _ _ _ _ hcT _ _ _ _ _ ih =>
    intro _ h
    obtain ⟨h1, _, _⟩ := hcT.freshOK h
    have hx1 : Γ1 x = none := by
      have := (hcT.domMode).1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hEf : E.fresh = false := by
      obtain ⟨_, _, _, _, _, _, hE, _, _⟩ := hcT; rw [hE]; rfl
    exact FreshOK.exitScope (ih hks (h1.bind hx1 (FreshE.of_fresh (by rw [recvRes_fresh]; exact hEf)))) x
  | @callcE _ Γ Γ1 Δ F x c j zs k Ec E ms q σ sig b hks hx _ _ _ _ _ _ _ _ _ _ _ _ _ hcT _ _ _ _ _ _ ih =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hcT.freshOK (h.kill _ _ _)
    have hx1 : Γ1 x = none := by
      have := (hcT.domMode).1 x; simp only [A2.kill, hx, Option.map_none, Option.isSome_none] at this
      cases h' : Γ1 x <;> simp_all
    exact FreshOK.exitScope (ih hks ((h1.bind hx1 hE).kill _ _ _)) x
  | @unpair _ Γ Δ F y x z k E a b hks hy hl _ hty _ hx hz hxz _ _ _ _ _ _ _ _ _ _ ih =>
    intro _ h
    obtain ⟨h1, _⟩ := h.moved hy
    have hxy : x ≠ y := fun e => by rw [e, hy] at hx; cases hx
    have hzy : z ≠ y := fun e => by rw [e, hy] at hz; cases hz
    have h2 := h1.bind (setE_none (kill_at_none hx _ _ _) hxy) (FreshE.of_fresh (compE_fresh E a))
    have h3 := h2.bind (setE_none (setE_none (kill_at_none hz _ _ _) hzy) (fun e => hxz e.symm))
      (FreshE.of_fresh (compE_fresh E b))
    exact FreshOK.exitScope (FreshOK.exitScope (ih hks (h3.bindE2 hxz y)) z) x
  | @assign _ Γ Γ1 F x r Ex E hx _ hmodes hr hty hxd _ _ =>
    intro _ h
    obtain ⟨h1, hE, _⟩ := hr.freshOK h
    obtain ⟨Ex1, hx1, hm1⟩ := (hr.domMode).at hx
    have hkx : ∀ Ek, A2.kill .replace false x Γ1 x = some Ek → Ek.mode = Ex.mode := by
      intro Ek hEk; simp [A2.kill, hx1] at hEk; rw [← hEk, killE_mode, hm1]
    have hkf : KeepsFrame Γ1 (A2.setE (A2.kill .replace false x Γ1) x { E with mode := Ex.mode }) :=
      (KeepsFrame.kill Γ1 _ _ _).trans (KeepsFrame.setE (fun Ek hEk hm => by
        show Ex.mode.frame; rw [← hkx Ek hEk]; exact hm))
    refine FreshOK.bindEM ?_ r
    refine (h1.kill _ _ _).setE (fun hl hn hb hf => ?_) (fun Ek hEk hm => by
      show Ex.mode.frame; rw [← hkx Ek hEk]; exact hm)
    have hEb : E.mode = .bor := by
      rcases hmodes with ⟨h1', _⟩ | ⟨h1', _⟩ | ⟨_, h2'⟩
      · simp only at hb; rw [h1'] at hb; cases hb
      · simp only at hb; rw [h1'] at hb; cases hb
      · exact h2'
    exact (hE.mono hkf) hl hn hEb hf
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D hx hlx htx _ _ hy hly htyy _ hpa _ hx1 hl1 =>
    intro _ h
    obtain ⟨h1, _⟩ := hpa.freshOK hy h
    have h2 : FreshOK (A2.setE (A2.kill .realloc t.holdsView x Γ1) x { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView }) :=
      h1.reset ((FreshLe.refl Γ1).trans (FreshLe.kill _ _ _ _)) (KeepsFrame.kill _ _ _ _) hx1 rfl rfl rfl rfl rfl
    exact h2.pushE y Ey
  | @free _ Γ F x E t hx _ _ _ _ _ =>
    intro _ h
    exact (h.moved hx).1
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ harg hyx hx1 hl1 _ =>
    intro _ h
    obtain ⟨h1, _⟩ := harg.freshOK h
    exact h1.reset ((FreshLe.refl Γ1).killNames _) ((KeepsFrame.refl Γ1).killNames _) hx1 rfl rfl rfl rfl rfl
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ _ _ _ _ harg hyx hx1 hl1 _ hthru _ =>
    intro _ h
    obtain ⟨h1, _⟩ := harg.freshOK h
    exact h1.reset (((FreshLe.refl Γ1).killHv _).trans (FreshLe.holdOn _ _ _))
      (((KeepsFrame.refl Γ1).killHv _).trans (KeepsFrame.holdOn _ _ _)) hx1 rfl rfl rfl rfl rfl
  | @takeB _ Γ Δ F x y i k Ex t hks hy _ hx hmx hl hty _ _ _ _ _ _ _ ih =>
    intro _ h
    have hyx : y ≠ x := fun e => by rw [e, hx] at hy; cases hy
    have h1 : FreshOK (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) :=
      h.reset ((FreshLe.refl Γ).killNames _) ((KeepsFrame.refl Γ).killNames _) hx rfl rfl rfl rfl rfl
    exact FreshOK.exitScope (ih hks (h1.bind (setE_none (killNames_none hy _) hyx)
      (FreshE.of_fresh (compE_fresh Ex t)))) y
  | @takeBV _ Γ Δ F x y i k Ex t hks hy _ hx hmx hl hty _ _ _ _ _ _ _ _ _ ih =>
    intro _ h
    have hyx : y ≠ x := fun e => by rw [e, hx] at hy; cases hy
    have h1 : FreshOK (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) :=
      h.reset (((FreshLe.refl Γ).killHv _).trans (FreshLe.holdOn _ _ _))
        (((KeepsFrame.refl Γ).killHv _).trans (KeepsFrame.holdOn _ _ _)) hx rfl rfl rfl rfl rfl
    exact FreshOK.exitScope (ih hks (h1.bind (setE_none (holdOn_none (killHv_none hy _)) hyx)
      (FreshE.of_fresh (compE_fresh Ex t)))) y
  | panic _ _ _ _ _ _ hfΔ => exact fun _ h => hfΔ h
  | exit _ _ _ _ _ _ _ hfΔ => exact fun _ h => hfΔ h
  | loop _ _ _ _ _ _ _ _ hfΔ => exact fun _ h => hfΔ h



end A2
