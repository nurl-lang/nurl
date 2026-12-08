module

public import A2.NoRootb

@[expose] public section

/-! AGORA-1173 (Agora #799), a witness: a view of a `Vec` kept across the
`Vec`'s move into a literal, then read. The probe
`tools/fuzz/holes/view_of_a_vec_kept_across_its_move_into_a_literal_runs_clean.nu`:

```
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
: W w @ W { a 1 }
^ - ( slice_at [i] s 0 ) 5
```

The literal `@ W { a 1 }` is `letv w (pair a one)`. Typed by `RhsT.pair`,
the move of `a` (`PushArg.move`) ends `s` (`s_ended_by_pair`), and the read
does not type. Typed by `StmtT.letk`, `s` is kept as a view of `w`, which
owns `a`'s buffer now (`s_kept_by_letk`). The program is typed
(`main_typed`), and every run of it is safe (`main_safe`) and, finished,
leaks nothing (`main_no_leak`), by the crown theorems. -/

namespace A2.MoveKeepWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)

def P : Prog := []

theorem p_ok : ProgOK P := fun _ h => by cases h
theorem p_codes : ProgCodes P := fun _ h => by cases h

/-- `a` is 0, the number 5 is 1, `s` is 2, the number 1 is 3, `w` is 4, and
    the element read is 5. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letv 3 (.expr (.lit 1)) (.letv 4 (.pair 0 3)
      (.letv 5 (.sat 2 (.lit 0)) .skip))))))

/-- `a`: an owned `Vec`. -/
def Ea : Entry := ⟨.vec .int, .own, true, [], [], false, false, false, false⟩
/-- `s`: a view of `a`'s buffer, as `slice_from_vec` gives it (`RhsT.view`). -/
def Es : Entry := ⟨.slice .int, .bor, true, derive 0 Ea .view, Ea.held, false, false, false, false⟩

def K1 : Ctx := setE (fun _ => none) 0 Ea
def K2 : Ctx := setE K1 1 intE
def K4 : Ctx := setE K2 2 Es
def K5 : Ctx := setE K4 3 intE
/-- After the literal, as `StmtT.letk` has it. -/
def K6 : Ctx := keepCtx [0] 4 K5 Ea (.prod Ea.ty .int) []

theorem Es_path : Es.path = [⟨0, .view⟩] := derive_own_vec (E := Ea) (t := .int) rfl rfl _

theorem Es_vdeps : Es.vdeps = [⟨0, .view⟩] := by
  unfold Entry.vdeps; rw [Es_path]; rfl

/-- **The move-and-kill typing ends the view**: `RhsT.pair` moves `a` by
    `PushArg.move`, which kills `.replace` at `a`. -/
theorem s_ended_by_pair : kill .replace false 0 K5 2 = some { Es with live := false } := by
  have hh : hits .replace false 0 Es = true := by
    unfold hits; rw [Es_vdeps]; rfl
  simp [kill, K5, K4, setE, upd, killE, hh]

/-- **`letk` keeps it**: a live view of `w`, which owns the buffer now. -/
theorem s_kept_by_letk : K6 2 = some (Es.moveAllL [0] 4) ∧ (Es.moveAllL [0] 4).live = true ∧
    (Es.moveAllL [0] 4).path = [⟨4, .view⟩] := by
  refine ⟨by rw [K6, keepCtx_ne (by decide) (by decide)]; rfl, rfl, ?_⟩
  rw [Entry.moveAllL_path, Es_path]; decide

/-- A context with no borrowed parameter and no destructor binding keeps
    being one after the move. -/
theorem noRootb_keepB {Γ : Ctx} (h : NoRootb Γ) {ys : List Var} {x : Var} {Ey : Entry}
    (tz : Ty) (H : List Dep) (hf : Bool) (hdv : tz.dtorViews = false) :
    NoRootb (keepCtxB ys x Γ Ey tz H hf) := by
  intro v E hv
  rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · simp [keepEB, hdv]
  · obtain ⟨h1, _, h3⟩ := h _ _ h0; exact ⟨h1, rfl, h3⟩
  · exact h v E0 h0

theorem noRootb_keep {Γ : Ctx} (h : NoRootb Γ) {ys : List Var} {x : Var} {Ey : Entry}
    (tz : Ty) (H : List Dep) (hdv : tz.dtorViews = false) : NoRootb (keepCtx ys x Γ Ey tz H) :=
  noRootb_keepB h tz H false hdv

/-- **The program is typed**, with the literal by `StmtT.letk`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK4 : NoRootb K4 := hK2.setE (by simp [Es])
  have hK5 : NoRootb K5 := hK4.setE (by simp [intE])
  have hy0 : K5 0 = some Ea := by simp [K5, K4, K2, K1, setE, upd]
  have hK6 : NoRootb K6 := noRootb_keep hK5 _ [] (by simp)
  -- the read `slice_at s 0`
  have hsat : RhsT K6 [] (.sat 2 (.lit 0)) intE K6 :=
    RhsT.sat (f := false) s_kept_by_letk.1 rfl rfl ExprT.lit (fun h => by cases h)
  have hK7 := hK6.setE (x := 5) (E := intE) (by simp [intE])
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (s := .skip) rfl
    (by simp [K6, keepCtx, keepPre, moveCtx, setE, upd, K5, K4, K2, K1]) (by simp) hsat StmtT.skip
    (hK7.endOK _) (fun h => by simp [intE] at h)
  -- the literal `@ W { a 1 }`, keeping `s`
  have hyn : ∀ v E, K5 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 := by
    intro v E hv _ d hd hn
    simp only [K5, K4, K2, K1, setE, upd] at hv
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; rw [Es_vdeps] at hd; simp at hd; subst hd; simp [Kind.isName] at hn
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
    · cases hv
  have hys : MoveOK K5 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK5.endOK 0, hyn, by own_free⟩
  have hk := StmtT.letk (P := P) (ξ := .none) (F := []) (x := 4) (y := 0) (z := 3) (Ey := Ea) (Ez := intE) (H := [])
    (zs := []) (Γ := K5) rfl (by simp [K5, K4, K2, K1, setE, upd]) (by simp) hy0 hys
    (by simp [K5, setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _) (SwapOK.false _ _) h5.ofNone
    ((hK7.exitScope 5).endOK _)
  -- `: i one 1`
  have h3 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 3) (r := .expr (.lit 1)) (Γ := K4) (Γ1 := K4) rfl
    (by simp [K4, K2, K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) hk.ofNone
    (((hK7.exitScope 5).exitScope 4).endOK _)
  -- `slice_from_vec a`
  have hview : RhsT K2 [] (.view 0) Es K2 :=
    RhsT.view (f := false) (h := false) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview h3.ofNone
    ((((hK7.exitScope 5).exitScope 4).exitScope 3).endOK _)
  -- `vec_push a 5`: the element is a number, so the context is as it was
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
    (((((hK7.exitScope 5).exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none) (Γ1 := fun _ => none)
    rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    ((((((hK7.exitScope 5).exitScope 4).exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read through the kept view never gets
    stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 6) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the buffer `w` owns has been
    freed and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 6) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.MoveKeepWitness
