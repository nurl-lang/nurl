module

public import A2.MoveKeepSwapWitness

@[expose] public section

/-! AGORA-1177, a witness: a view of a `Vec` kept across the `Vec`'s move
into a struct literal handed to `arc_new`, then read. The probe
`tools/fuzz/holes/view_of_a_vec_moved_into_an_arc_payload_read_after_runs_clean.nu`:

```
: ( Vec i ) buf ( vec_new [i] )
( vec_push [i] buf 5 )
: ( Slice i ) p ( slice_from_vec [i] buf )
: ( Arc Impl ) a ( arc_new [Impl] @ Impl { 3 buf } )
^ - ( slice_at [i] p 0 ) 5
```

The literal `@ Impl { 3 buf }` is `letv w (pair three buf)`, typed by
`StmtT.letk` with its swap flag set: `p` is kept as a view of `w`
(`MoveKeepSwapWitness`). `arc_new` moves `w` whole into a new block:
`StmtT.letak` types it, and keeps `p` as a share of `a`, the block's one
share (`p_kept_by_letak`), so the read after it is typed. The program is
typed (`main_typed`), and every run of it is safe (`main_safe`) and,
finished, leaks nothing (`main_no_leak`), by the crown theorems. -/

namespace A2.ArcKeepWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (P p_ok p_codes Ea Es K1 K2 K4 K5 Es_path Es_vdeps)
open A2.MoveKeepSwapWitness (K6 s_kept_by_letk)

/-- The payload's type, `Impl`: the number first, then the `Vec`. -/
def T : Ty := .prod .int Ea.ty

/-- `buf` is 0, the number 5 is 1, `p` is 2, the number 3 is 3, the literal
    is 4, `a` is 5, and the element read is 6. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letv 3 (.expr (.lit 3)) (.letv 4 (.pair 3 0)
      (.letv 5 (.arcNew T 4) (.letv 6 (.sat 2 (.lit 0)) .skip)))))))

/-- After `arc_new`, as `StmtT.letak` has it: `a` the block's one share,
    the literal moved, and its views shares of `a`. -/
def K7 : Ctx := arcKeepCtx 4 5 K6 T

/-- The kept view, as `letk` left it. -/
def Ep : Entry := Es.moveAllL [0] 4

/-- **`letak` keeps it**: a live view of the block `a` shares. -/
theorem p_kept_by_letak : K7 2 = some (Ep.arcTo 4 5) ∧ (Ep.arcTo 4 5).live = true ∧
    (Ep.arcTo 4 5).ty = .slice .int ∧ (Ep.arcTo 4 5).path = [⟨5, .share⟩] := by
  refine ⟨by rw [K7, arcKeepCtx_ne (by decide) (by decide), s_kept_by_letk.1]; rfl,
    by rw [Entry.arcTo_live]; exact s_kept_by_letk.2.1, by rw [Entry.arcTo_ty]; rfl, ?_⟩
  rw [Entry.arcTo_path, Ep, s_kept_by_letk.2.2]; decide

theorem noRootb_arcKeep {Γ : Ctx} (h : NoRootb Γ) (y x : Var) (t : Ty) : NoRootb (arcKeepCtx y x Γ t) := by
  intro v E hv
  rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · simp [arcOwnE]
  · obtain ⟨h1, _, h3⟩ := h _ _ h0; exact ⟨h1, rfl, h3⟩
  · simpa using h v E0 h0

/-- Nothing in `K5` holds a name. -/
theorem K5_noName : ∀ v E, K5 v = some E → ∀ d ∈ E.vdeps, d.kind.isName = false := by
  intro v E hv d hd
  simp only [K5, K4, K2, K1, setE, upd] at hv
  split at hv
  · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
  split at hv
  · cases hv; rw [Es_vdeps] at hd; simp at hd; subst hd; rfl
  split at hv
  · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
  split at hv
  · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
  · cases hv

/-- **The program is typed**, with `arc_new` by `StmtT.letak`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK4 : NoRootb K4 := hK2.setE (by simp [Es])
  have hK5 : NoRootb K5 := hK4.setE (by simp [intE])
  have hy0 : K5 0 = some Ea := by simp [K5, K4, K2, K1, setE, upd]
  have hK6 : NoRootb K6 := MoveKeepWitness.noRootb_keep hK5 _ [] (by simp)
  have hK7 : NoRootb K7 := noRootb_arcKeep hK6 4 5 T
  -- the read `slice_at p 0`, through the share
  have hsat : RhsT K7 [] (.sat 2 (.lit 0)) intE K7 :=
    RhsT.sat (f := false) p_kept_by_letak.1 p_kept_by_letak.2.1 p_kept_by_letak.2.2.1 ExprT.lit
      (fun h => by cases h)
  have hK8 := hK7.setE (x := 6) (E := intE) (by simp [intE])
  have h6 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 6) (s := .skip) rfl
    (by simp [K7, arcKeepCtx, arcPre, K6, keepCtx, keepPre, moveCtx, setE, upd, K5, K4, K2, K1]) (by simp)
    hsat StmtT.skip (hK8.endOK _) (fun h => by simp [intE] at h)
  -- `arc_new` of the literal, keeping `p` as a share of `a`
  have hy4 : K6 4 = some (keepE Ea T []) := keepCtx_x
  have hyn : ∀ v E, K6 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 4 := by
    intro v E hv _ d hd hn
    exfalso
    rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE, Entry.vdeps, Mode.ownSlot, Ea] at hd
    · rw [K5_noName _ E0 h0 d (by simpa [Entry.vdeps] using hd)] at hn; cases hn
    · rw [Entry.moveAllL_vdeps] at hd
      rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨_, hnm, _⟩
      · rw [K5_noName v E0 h0 d hd] at hn; cases hn
      · rw [hnm] at hn; cases hn
  have hys : MoveOK K6 [] [4] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨_, hy4, rfl, rfl, rfl, rfl, by simp, hK6.endOK 4, hyn, by own_free⟩
  have h5 := StmtT.letak (P := P) (ξ := .none) (F := []) (x := 5) (y := 4) (Ey := keepE Ea T []) (t := T)
    (Γ := K6) rfl (by simp [K6, keepCtx, keepPre, moveCtx, setE, upd, K5, K4, K2, K1]) (by simp) hy4 hys.s rfl
    ⟨by decide, Or.inl ⟨by decide, by own_free⟩⟩ (by decide) (by decide) h6.ofNone ((hK8.exitScope 6).endOK _)
  -- the literal `@ Impl { 3 buf }`, keeping `p`: the owner second (`SwapOK`)
  have hyn0 : ∀ v E, K5 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 :=
    fun v E hv _ d hd hn => by rw [K5_noName v E hv d hd] at hn; cases hn
  have hys0 : MoveOK K5 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK5.endOK 0, hyn0, by own_free⟩
  have hk := StmtT.letk (P := P) (ξ := .none) (F := []) (x := 4) (y := 0) (z := 3) (Ey := Ea) (Ez := intE) (H := [])
    (zs := []) (sw := true) (Γ := K5) rfl (by simp [K5, K4, K2, K1, setE, upd]) (by simp) hy0 hys0
    (by simp [K5, setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _) (fun _ => ⟨rfl, rfl, rfl⟩) h5.ofNone
    (((hK8.exitScope 6).exitScope 5).endOK _)
  -- `: i three 3`
  have h3 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 3) (r := .expr (.lit 3)) (Γ := K4) (Γ1 := K4) rfl
    (by simp [K4, K2, K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) hk.ofNone
    ((((hK8.exitScope 6).exitScope 5).exitScope 4).endOK _)
  -- `slice_from_vec buf`
  have hview : RhsT K2 [] (.view 0) Es K2 :=
    RhsT.view (f := false) (h := false) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview h3.ofNone
    (((((hK8.exitScope 6).exitScope 5).exitScope 4).exitScope 3).endOK _)
  -- `vec_push buf 5`: the element is a number, so the context is as it was
  have hpush := StmtT.push (P := P) (ξ := .none) (F := []) (Γ := K2) (Γ1 := K2) (x := 0) (y := 1)
    (Ex := Ea) (Ey := intE) (Ex1 := Ea) (t := .int) (D := [])
    (by simp [K2, K1, setE, upd]) rfl rfl (by simp [canDo, Ea]) (by simp) (by simp [K2, setE, upd]) rfl rfl
    (by decide) PushArg.int (by simp [roots]) (by simp [K2, K1, setE, upd]) rfl
    (DtorSafe.of_none (fun v E h => (hK2 v E h).2.1) _ _ _) (fun h => by cases h)
  have hpush2 : StmtT P .none K2 [] (.push 0 1) K2 := by
    refine (fun Γ' (h : StmtT P .none K2 [] (.push 0 1) Γ') (e : Γ' = K2) => e ▸ h) _ hpush ?_
    funext v
    simp only [K2, K1, setE, upd, kill]
    by_cases h0 : v = 0
    · subst h0; simp [pushE, intE, Ty.owning, Ea, ownHeld]
    by_cases h1 : v = 1
    · subst h1; simp [killE, hits, intE, Entry.vdeps]
    · simp [h0, h1]
  have hseq := StmtT.seq (P := P) (ξ := .none) rfl hpush2 h2
  have h1 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 1) (r := .expr (.lit 5)) (Γ := K1) (Γ1 := K1) rfl
    (by simp [K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) hseq.ofNone
    ((((((hK8.exitScope 6).exitScope 5).exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none) (Γ1 := fun _ => none)
    rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    (((((((hK8.exitScope 6).exitScope 5).exitScope 4).exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read through the kept share never
    gets stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 7) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]; intro f u h; exact absurd h.dtorFree (by decide)) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the block `a` shared has
    been swept with the buffer its payload owns, and nothing is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 7) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]; intro f u h; exact absurd h.dtorFree (by decide)) (by decide) hr

end A2.ArcKeepWitness
