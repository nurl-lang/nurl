module

public import A2.MoveKeepWitness

@[expose] public section

/-! AGORA-1174, a witness (in progress): the `sink` callee that hands its
parameter back whole,

```
@ wrap sink ( Vec i ) v → W { ^ @ W { v 1 } }
```

keeps its parameter (`Fn.keeps`, `KeepOK`): typed beside a ghost view of
`v` (`sigCtxK`), its body leaves the ghost rooted at the result slot. -/

namespace A2.SinkKeepWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)

/-- `v` is 0, the result slot 1, the number 1 is 2. -/
def wrap : Fn where
  params := [(.sink, .vec .int)]
  resTy := .prod (.vec .int) .int
  resOwn := true
  lends := []
  rholds := []
  outHolds := []
  body := .letv 2 (.expr (.lit 1)) (.assign 1 (.pair 0 2))
  nvars := 3
  keeps := [0]

def P : Prog := [wrap]

/-- The parameter, owned. -/
def Ea : Entry := ⟨.vec .int, .own, true, [], [], false, false, false, false⟩
/-- The result slot, empty. -/
def Er : Entry := ⟨.prod (.vec .int) .int, .own, false, [], [], false, false, false, false⟩

/-- The body, from any context that binds the parameter and the result
    slot as the signature does, beside bindings that view the parameter
    only: the literal is assigned to the result slot by `assignk`. -/
theorem wrap_body {Γ0 : Ctx} (h0 : Γ0 0 = some Ea) (h1 : Γ0 1 = some Er) (h2 : Γ0 2 = none)
    (hnr : NoRootb Γ0) (hdeps : ∀ v E, Γ0 v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view) :
    StmtT P .none Γ0 [] wrap.body
      (exitScope 2 (keepCtx [0] 1 (setE Γ0 2 intE) Ea (.prod (.vec .int) .int) [])) := by
  have hK : NoRootb (setE Γ0 2 intE) := hnr.setE (by simp [intE])
  have hy0 : setE Γ0 2 intE 0 = some Ea := by simp [setE, upd, h0]
  have hr1 : setE Γ0 2 intE 1 = some Er := by simp [setE, upd, h1]
  have hdeps' : ∀ v E, setE Γ0 2 intE v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view := by
    intro v E hv d hd
    simp only [setE, upd] at hv
    split at hv
    · cases hv; simp only [intE, Entry.vdeps, List.append_nil] at hd; cases hd
    · exact hdeps v E hv d hd
  have hys : MoveOK (setE Γ0 2 intE) [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK.endOK 0, fun v E hv _ d hd hn => by
      rw [(hdeps' v E hv d hd).2] at hn; cases hn⟩
  have ha := StmtT.assignk (P := P) (ξ := (Exits.none).under 2) (F := []) (x := 1) (y := 0) (z := 2)
    (Ex := Er) (Ey := Ea) (Ez := intE) (H := []) (zs := []) hr1 rfl rfl (by simp) rfl rfl rfl
    (fun v E hv _ hm => by
      obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hm
      rw [(hdeps' v E hv d hd).1] at hdr; cases hdr)
    (hK.endOK 1) hy0 hys (by simp [setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _)
  exact StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (r := .expr (.lit 1)) (Γ := Γ0) (Γ1 := Γ0)
    rfl h2 (by simp) (RhsT.expr ExprT.lit) ha
    ((MoveKeepWitness.noRootb_keep hK _ [] (by simp)).endOK _)

/-- The signature binds the parameter and the result slot, nothing else. -/
theorem sig_eq : sigCtx wrap = fun v => if v = 0 then some Ea else if v = 1 then some Er else none := by
  rw [sigCtx_noRegion (by decide)]
  funext v
  rcases Nat.lt_trichotomy v 1 with h | rfl | h
  · have : v = 0 := by omega
    subst this; simp [wrap, paramE, Ea, Ty.hasFn]
  · simp [wrap, Er, resMode]
  · have h0 : v ≠ 0 := by omega
    have h1 : v ≠ 1 := by omega
    simp [wrap, h0, h1, Nat.not_lt.mpr (Nat.le_of_lt h)]

theorem sig_noRootb : NoRootb (sigCtx wrap) := by
  rw [sig_eq]; intro v E hv
  dsimp only at hv
  split at hv
  · cases hv; simp [Ea]
  · split at hv
    · cases hv; simp [Er]
    · cases hv

theorem sigK_eq : sigCtxK wrap 0 .int = upd (sigCtx wrap) 4 (some (ghostE .int 0)) := rfl

theorem sigK_noRootb : NoRootb (sigCtxK wrap 0 .int) := by
  rw [sigK_eq]; intro v E hv
  simp only [upd] at hv
  split at hv
  · cases hv; simp [ghostE]
  · exact sig_noRootb v E hv

theorem sigK_deps : ∀ v E, sigCtxK wrap 0 .int v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view := by
  rw [sigK_eq]; intro v E hv d hd
  simp only [upd] at hv
  split at hv
  · cases hv; simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; exact ⟨rfl, rfl⟩
  · rw [sig_eq] at hv
    dsimp only at hv
    split at hv
    · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
    · split at hv
      · cases hv; simp [Er, Entry.vdeps, Mode.ownSlot] at hd
      · cases hv

theorem sig_deps : ∀ v E, sigCtx wrap v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view := by
  intro v E hv d hd
  rw [sig_eq] at hv
  dsimp only at hv
  split at hv
  · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
  · split at hv
    · cases hv; simp [Er, Entry.vdeps, Mode.ownSlot] at hd
    · cases hv

/-- Where the body ends. -/
def D (Γ0 : Ctx) : Ctx := exitScope 2 (keepCtx [0] 1 (setE Γ0 2 intE) Ea (.prod (.vec .int) .int) [])

theorem D_noRootb {Γ0 : Ctx} (h : NoRootb Γ0) : NoRootb (D Γ0) :=
  (MoveKeepWitness.noRootb_keep (h.setE (by simp [intE])) _ [] (by simp)).exitScope 2

theorem D_res (Γ0 : Ctx) : D Γ0 1 = some (keepE Ea (.prod (.vec .int) .int) []) := by
  simp only [D, exitScope, upd, kill, keepCtx_x]
  simp [killE, hits, keepE, Entry.vdeps, Ea, Mode.ownSlot]

theorem D_ghost (Γ0 : Ctx) (h4 : Γ0 4 = some (ghostE .int 0)) :
    D Γ0 4 = some ((ghostE .int 0).moveAllL [0] 1) := by
  simp only [D, exitScope, upd, kill]
  rw [keepCtx_ne (by decide) (by decide)]
  simp [setE, upd, h4, killE, hits, ghostE, Entry.vdeps, Entry.moveAllL, Mode.ownSlot, rootToL, Dep.moveToL, Kind.isName]

/-- The end `FnOK` and `KeepOK` ask of the result and the parameters. -/
theorem D_end {Γ0 : Ctx} (h : NoRootb Γ0) :
    (∀ v E, D Γ0 v = some E → E.dtor = false ∧ E.dbind = false) ∧
    (∃ Er, D Γ0 wrap.params.length = some Er ∧ Er.live = true ∧ Er.ty = wrap.resTy ∧
      Er.mode = resMode wrap ∧
      (∀ d ∈ Er.path, isRegionIdx wrap d.root ∨ (d.root, d.kind) ∈ wrap.lends) ∧
      (∀ d ∈ Er.held, isRegionIdx wrap d.root ∨ (d.root, d.kind) ∈ wrap.rholds) ∧
      (wrap.resOwn = true → wrap.resTy.holdsView = false → Er.held = [])) ∧
    (∀ i (h : i < wrap.params.length) b, wrap.params[i].1 = .inout b →
      ∃ Ei, D Γ0 i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isRegionIdx wrap d.root ∨ (i, d.root, d.kind) ∈ wrap.outHolds) ∧
        (wrap.params[i].2.holdsView = false → Ei.held = [])) := by
  refine ⟨fun v E hv => ⟨(D_noRootb h v E hv).2.1, (D_noRootb h v E hv).2.2⟩,
    ⟨_, D_res Γ0, rfl, rfl, by simp [resMode, wrap, keepE], by simp [keepE], by simp [keepE, Ea],
      fun _ _ => by simp [keepE, Ea]⟩, fun i hi b hb => ?_⟩
  simp [wrap] at hi; subst hi; simp [wrap] at hb

theorem sig_4 : sigCtx wrap 4 = none := by rw [sig_eq]; simp

/-- **`wrap` keeps its parameter**: beside the ghost view of `v`, its body
    ends with the ghost viewing the result slot only. -/
theorem wrap_keeps : KeepOK P wrap 0 := by
  have h0 : sigCtxK wrap 0 .int 0 = some Ea := by rw [sigK_eq]; simp [upd, sig_eq]
  have h1 : sigCtxK wrap 0 .int 1 = some Er := by rw [sigK_eq]; simp [upd, sig_eq]
  have h2 : sigCtxK wrap 0 .int 2 = none := by rw [sigK_eq]; simp [upd, sig_eq]
  have h4 : sigCtxK wrap 0 .int 4 = some (ghostE .int 0) := by rw [sigK_eq]; simp [upd]
  refine ⟨by decide, .int, rfl, D (sigCtxK wrap 0 .int),
    wrap_body h0 h1 h2 sigK_noRootb sigK_deps, D_end sigK_noRootb |>.1, D_end sigK_noRootb |>.2.1,
    D_end sigK_noRootb |>.2.2, _, D_ghost _ h4, rfl, rfl, rfl, fun d hd => ?_⟩
  simp [ghostE, Entry.vdeps, Mode.ownSlot, rootToL, Dep.moveToL, Kind.isName, wrap] at hd ⊢
  exact hd

theorem wrap_ok : FnOK P wrap := by
  have h0 : sigCtx wrap 0 = some Ea := by rw [sig_eq]; simp
  have h1 : sigCtx wrap 1 = some Er := by rw [sig_eq]; simp
  have h2 : sigCtx wrap 2 = none := by rw [sig_eq]; simp
  refine ⟨rfl, by decide, by decide, rfl, fun j hj => ?_, by simp [wrap, Ty.owning], ?_, by simp [wrap],
    by simp [wrap], by simp [wrap], by simp [wrap], by simp [wrap], ?_, D (sigCtx wrap),
    wrap_body h0 h1 h2 sig_noRootb sig_deps, D_end sig_noRootb |>.1, D_end sig_noRootb |>.2.1,
    D_end sig_noRootb |>.2.2⟩
  · simp [wrap] at hj; subst hj; exact wrap_keeps
  · intro pt hpt; simp [wrap] at hpt; subst hpt; simp [Ty.ok, Ty.owning]
  · refine ⟨fun i hi hs hd => ?_, fun i hi b hb _ => ?_, fun _ hd => ?_⟩
    · simp [wrap] at hi; subst hi; simp [wrap, Ty.holdsDtor] at hd
    · simp [wrap] at hi; subst hi; simp [wrap] at hb
    · simp [wrap, Ty.holdsDtor] at hd

end A2.SinkKeepWitness
