module

public import A2.SelfKeepWitness
public import A2.ArcKeepWitness

@[expose] public section

/-! AGORA-1179, a witness: a value that holds a view of its own buffer,
moved into an `Arc`, read after through the view kept beside it. The probe
`tools/fuzz/holes/view_kept_beside_its_vec_in_a_literal_moved_into_an_arc_runs_clean.nu`:

```
: Two { (Slice i) s (Vec i) v }
buf = vec_new; vec_push 5
p = slice_from_vec buf
: Two t @ Two { p buf }
a = arc_new [Two] t
return slice_at p 0 - 5
```

The literal `@ Two { p buf }` is `letv t (pair p buf)`. It is typed by
`StmtT.letks` with its swap flag set, the view first: `t` owns `buf`'s
buffer and a view of it, recorded as `⟨t, .own⟩`, and `p` is kept as a view
of `t`. The literal is held-fresh (`selfCtx`): its `Vec` holds no view, so
all `t` holds in memory is its own tree (`t_arcSelf`). `arc_new` moves `t`
whole into a new block whose payload views itself (`RhsT.arcNewS`,
`PaySelf`): `StmtT.letak` types it and keeps `p` as a share of `a`
(`p_kept_by_letak`), so the read after it is typed. The program is typed
(`main_typed`), and every run of it is safe (`main_safe`) and, finished,
leaks nothing (`main_no_leak`), by the crown theorems. -/

namespace A2.ArcSelfWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (Ea noRootb_keepB)
open A2.SelfKeepWitness (P p_ok p_codes Es K1 K2 K3 Es_path s_selfView)
open A2.ArcKeepWitness (noRootb_arcKeep)

/-- `buf` is 0, the number 5 is 1, `p` is 2, `t` is 3, `a` is 4 and the
    element read is 5. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letv 3 (.pair 2 0) (.letv 4 (.arcNew (.prod (.slice .int) Ea.ty) 3)
      (.letv 5 (.sat 2 (.lit 0)) .skip))))))

/-- `Two`: the view first, then the `Vec`. -/
def Tt : Ty := .prod (.slice .int) Ea.ty

/-- `t`: `letks`'s literal, holding the view of its own tree, held-fresh. -/
def Et : Entry := keepEB Ea Tt [⟨3, .own⟩] true

/-- After the literal, as `StmtT.letks` has it. -/
def K4 : Ctx := selfCtx 0 3 K3 Ea Tt
/-- After `arc_new`, as `StmtT.letak` has it. -/
def K5 : Ctx := arcKeepCtx 3 4 K4 Tt

/-- `p`, kept by `letks` as a view of `t`, then by `letak` as a share of `a`. -/
def Ep : Entry := (Es.moveAllL [0] 3).arcTo 3 4

theorem t_at : K4 3 = some Et := by rw [K4, selfCtx]; exact keepCtx_xB

/-- **The literal holds in memory only its own tree**, held-fresh. -/
theorem t_arcSelf : ArcSelf 3 Et :=
  ⟨rfl, rfl, fun d hd => by simp [Et, keepEB, Ea] at hd; exact Or.inr hd⟩

/-- **`letak` keeps `p`**: a live view of the block `a` shares. -/
theorem p_kept_by_letak : K5 2 = some Ep ∧ Ep.live = true ∧ Ep.ty = .slice .int ∧
    Ep.path = [⟨4, .share⟩] := by
  have h2 : K4 2 = some (Es.moveAllL [0] 3) := by
    rw [K4, selfCtx, keepCtx_neB (by decide) (by decide)]; rfl
  refine ⟨by rw [K5, arcKeepCtx_ne (by decide) (by decide), h2]; rfl, by rw [Ep, Entry.arcTo_live]; rfl,
    by rw [Ep, Entry.arcTo_ty]; rfl, ?_⟩
  have hp : (Es.moveAllL [0] 3).path = [⟨3, .view⟩] := by
    simp [Entry.moveAllL, Es_path, rootToL, Dep.moveToL, Kind.isName]
  rw [Ep, Entry.arcTo_path, hp]; decide

/-- Nothing in `K3` holds a name. -/
theorem K3_noName : ∀ v E, K3 v = some E → ∀ d ∈ E.vdeps, d.kind.isName = false := by
  intro v E hv d hd
  simp only [K3, K2, K1, setE, upd] at hv
  split at hv
  · cases hv; simp only [Entry.vdeps, Es_path] at hd; simp [Es, Ea, Mode.ownSlot] at hd
    subst hd; rfl
  split at hv
  · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
  split at hv
  · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
  · cases hv

/-- **The program is typed**, the literal by `StmtT.letks` and `arc_new` by
    `StmtT.letak`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK3 : NoRootb K3 := hK2.setE (by simp [Es])
  have hK4 : NoRootb K4 := noRootb_keepB hK3 _ _ _ (by simp [Tt])
  have hK5 : NoRootb K5 := noRootb_arcKeep hK4 3 4 Tt
  have hK6 := hK5.setE (x := 5) (E := intE) (by simp [intE])
  -- the read `slice_at p 0`, through the share
  have hsat : RhsT K5 [] (.sat 2 (.lit 0)) intE K5 :=
    RhsT.sat (f := false) p_kept_by_letak.1 p_kept_by_letak.2.1 p_kept_by_letak.2.2.1 ExprT.lit
      (fun h => by cases h)
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (s := .skip) rfl
    (by simp [K5, arcKeepCtx, arcPre, K4, selfCtx, keepCtxB, keepPre, setE, upd, K3, K2, K1]) (by simp)
    hsat StmtT.skip (hK6.endOK _) (fun h => by simp [intE] at h)
  -- `arc_new` of the literal, keeping `p` as a share of `a`
  have hyn : ∀ v E, K4 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 3 := by
    intro v E hv _ d hd hn
    exfalso
    rw [K4, selfCtx] at hv
    rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepEB, Entry.vdeps, Mode.ownSlot, Ea] at hd; subst hd; cases hn
    · rw [K3_noName _ E0 h0 d (by simpa [Entry.vdeps] using hd)] at hn; cases hn
    · rw [Entry.moveAllL_vdeps] at hd
      rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨_, hnm, _⟩
      · rw [K3_noName v E0 h0 d hd] at hn; cases hn
      · rw [hnm] at hn; cases hn
  have hys : MoveOKs K4 [] [3] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨_, t_at, rfl, rfl, by decide, by decide, by simp, hK4.endOK 3, hyn⟩
  have h4 := StmtT.letak (P := P) (ξ := .none) (F := []) (x := 4) (y := 3) (Ey := Et) (t := Tt)
    (Γ := K4) rfl (by simp [K4, selfCtx, keepCtxB, keepPre, setE, upd, K3, K2, K1]) (by simp) t_at hys rfl
    ⟨by decide, Or.inr ⟨by decide, by decide, t_arcSelf⟩⟩ (by decide) (by decide) h5.ofNone ((hK6.exitScope 5).endOK _)
  -- the literal `@ Two { p buf }`, the view first
  have hy0 : K3 0 = some Ea := by simp [K3, K2, K1, setE, upd]
  have hyn0 : ∀ v E, K3 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 :=
    fun v E hv _ d hd hn => by rw [K3_noName v E hv d hd] at hn; cases hn
  have hys0 : MoveOK K3 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK3.endOK 0, hyn0, by own_free⟩
  have hk := StmtT.letks (P := P) (ξ := .none) (F := []) (x := 3) (y := 0) (z := 2) (Ey := Ea) (Ez := Es)
    (u := .int) (sw := true) (Γ := K3) rfl (by simp [K3, K2, K1, setE, upd]) (by simp) hy0 hys0
    (by simp [K3, setE, upd]) rfl s_selfView (KeepH.nil _ _) h4.ofNone
    (((hK6.exitScope 5).exitScope 4).endOK _)
  -- `slice_from_vec buf`, fresh
  have hview : RhsT K2 [] (.view 0) Es K2 :=
    RhsT.view (f := true) (h := true) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], by simp [Ea, Mode.frame]⟩)
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], Or.inl ⟨rfl, rfl⟩⟩)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview hk.ofNone
    ((((hK6.exitScope 5).exitScope 4).exitScope 3).endOK _)
  -- `vec_push buf 5`
  have hpusha := StmtT.push (P := P) (ξ := .none) (F := []) (Γ := K2) (Γ1 := K2) (x := 0) (y := 1)
    (Ex := Ea) (Ey := intE) (Ex1 := Ea) (t := .int) (D := [])
    (by simp [K2, K1, setE, upd]) rfl rfl (by simp [canDo, Ea]) (by simp) (by simp [K2, setE, upd]) rfl rfl
    (by decide) PushArg.int (by simp [roots]) (by simp [K2, K1, setE, upd]) rfl
    (DtorSafe.of_none (fun v E h => (hK2 v E h).2.1) _ _ _) (fun h => by cases h)
  have hpusha2 : StmtT P .none K2 [] (.push 0 1) K2 := by
    refine (fun Γ' (h : StmtT P .none K2 [] (.push 0 1) Γ') (e : Γ' = K2) => e ▸ h) _ hpusha ?_
    funext v
    simp only [K2, K1, setE, upd, kill]
    by_cases h0 : v = 0
    · subst h0; simp [pushE, intE, Ty.owning, Ea, ownHeld]
    by_cases h1 : v = 1
    · subst h1; simp [killE, hits, intE, Entry.vdeps]
    · simp [h0, h1]
  have hseqa := StmtT.seq (P := P) (ξ := .none) rfl hpusha2 h2
  have h1 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 1) (r := .expr (.lit 5)) (Γ := K1) (Γ1 := K1) rfl
    (by simp [K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) hseqa.ofNone
    (((((hK6.exitScope 5).exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none)
    (Γ1 := fun _ => none) rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    ((((((hK6.exitScope 5).exitScope 4).exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read through the view kept beside its
    `Vec`, now in the block's payload, never gets stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 6) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]; intro f u h; exact absurd h.dtorFree (by decide)) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the payload's buffer has
    been freed with its block, and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 6) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]; intro f u h; exact absurd h.dtorFree (by decide)) (by decide) hr

end A2.ArcSelfWitness
