module

public import A2.DtorWitness
public import A2.MoveKeepWitness

@[expose] public section

/-! AGORA-1174 item 2, a witness: a view of a `Vec` of destructor values
kept across the `Vec`'s move into a struct literal, then read. The literal
holds destructor values, so it is bound under its glue (`letd`). The probe
`tools/fuzz/holes/view_of_a_vec_of_destructor_values_kept_across_its_move_into_a_literal_runs_clean.nu`:

```
: ( Vec D ) a ( vec_new [D] )
( vec_push [D] a @ D { 5 } )
: ( Slice D ) s ( slice_from_vec [D] a )
: W w @ W { a 1 }
^ - . ( slice_at [D] s 0 ) n 5
```

`W` is `prod (vec DT) int` (`A2.DtorWitness.GV`) and its glue is
`A2.DtorWitness.glueV`. `StmtT.letdk` keeps `s` as a view of `w`, which owns
`a`'s buffer now (`s_kept_by_letdk`), and the glue drops the elements where
`w`'s scope ends. The program is typed (`main_typed`), and every run of it
is safe (`main_safe`) and, finished, leaks nothing (`main_no_leak`), by the
crown theorems. -/

namespace A2.MoveKeepGlueWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.DtorWitness (P DT GV EP prog_ok prog_codes gvdrop_ok drop_ok)
open A2.MoveKeepWitness (noRootb_keep)

/-- `a` is 0, the numbers 5 and 6 are 1 and 2, the element is 3, `s` is 4,
    the number 1 is 5, `w` is 6, and the element read is 7. -/
def main : Stmt :=
  .letd 0 0 (.new DT) (.letv 1 (.expr (.lit 5)) (.letv 2 (.expr (.lit 6))
    (.letd 3 0 (.pair 1 2) (.seq (.push 0 3) (.letv 4 (.view 0) (.letv 5 (.expr (.lit 1))
      (.letd 6 7 (.pair 0 5) (.letv 7 (.sat 4 (.lit 0)) .skip))))))))

/-- `a`: an owned `Vec` of destructor values, bound by `letd`. -/
def Ea : Entry := ⟨.vec DT, .own, true, [], [], false, false, false, false⟩
/-- The element: a destructor value. -/
def Ed : Entry := ⟨DT, .own, true, [], [], false, false, false, false⟩
/-- `s`: a view of `a`'s buffer. -/
def Es : Entry := ⟨.slice DT, .bor, true, derive 0 Ea .view, Ea.held, false, false, false, false⟩

def K1 : Ctx := setE (fun _ => none) 0 Ea
def K2 : Ctx := setE K1 1 intE
def K3 : Ctx := setE K2 2 intE
def K4 : Ctx := setE K3 3 Ed
/-- After the push: the element is moved in. -/
def K5 : Ctx := setE K4 3 { Ed with live := false, dtor := false }
def K6 : Ctx := setE K5 4 Es
def K7 : Ctx := setE K6 5 intE
/-- After the literal, as `StmtT.letdk` has it. -/
def K8 : Ctx := keepCtx [0] 6 K7 Ea (.dtor 7 GV) []

theorem Es_path : Es.path = [⟨0, .view⟩] := derive_own_vec (E := Ea) (t := DT) rfl rfl _

theorem Es_vdeps : Es.vdeps = [⟨0, .view⟩] := by
  unfold Entry.vdeps; rw [Es_path]; rfl

/-- **`letdk` keeps the view**: a live view of `w`, which owns the buffer
    now, and `w` is bound under the glue's destructor type. -/
theorem s_kept_by_letdk : K8 4 = some (Es.moveAllL [0] 6) ∧ (Es.moveAllL [0] 6).live = true ∧
    (Es.moveAllL [0] 6).path = [⟨6, .view⟩] ∧ (K8 6).map Entry.ty = some (.dtor 7 GV) := by
  refine ⟨by rw [K8, keepCtx_ne (by decide) (by decide)]; rfl, rfl, ?_, ?_⟩
  · rw [Entry.moveAllL_path, Es_path]; decide
  · rw [K8, keepCtx_x]; rfl

theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK3 : NoRootb K3 := hK2.setE (by simp [intE])
  have hK4 : NoRootb K4 := hK3.setE (by simp [Ed])
  have hK5 : NoRootb K5 := hK4.setE (by simp [Ed])
  have hK6 : NoRootb K6 := hK5.setE (by simp [Es])
  have hK7 : NoRootb K7 := hK6.setE (by simp [intE])
  have hy0 : K7 0 = some Ea := by simp [K7, K6, K5, K4, K3, K2, K1, setE, upd]
  have hK8 : NoRootb K8 := noRootb_keep hK7 _ [] (by simp [GV, DT, A2.DtorWitness.T, Ty.dtorViews, Ty.holdsView])
  -- the read `slice_at s 0`
  have hsat : RhsT K8 [] (.sat 4 (.lit 0)) (elemE 4 (Es.moveAllL [0] 6) DT) K8 :=
    RhsT.sat (f := false) s_kept_by_letdk.1 rfl rfl ExprT.lit (fun h => by cases h)
  have hK9 := hK8.setE (x := 7) (E := elemE 4 (Es.moveAllL [0] 6) DT) (by simp [elemE, DT])
  have h7 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 7) (s := .skip) rfl
    (by simp [K8, keepCtx, keepPre, setE, upd, K7, K6, K5, K4, K3, K2, K1]) (by simp) hsat StmtT.skip
    (hK9.endOK _) (fun h => by simp [elemE, DT] at h)
  -- the literal `@ W { a 1 }` under `W`'s glue, keeping `s`
  have hyn : ∀ v E, K7 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 := by
    intro v E hv _ d hd hn
    simp only [K7, K6, K5, K4, K3, K2, K1, setE, upd] at hv
    repeat' (first
      | (split at hv; · cases hv; first
          | (simp [intE, Ed, Ea, Entry.vdeps, Mode.ownSlot] at hd; done)
          | (rw [Es_vdeps] at hd; simp at hd; subst hd; simp [Kind.isName] at hn)))
    cases hv
  have hys : MoveOKd K7 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, by simp, hK7.endOK 0, hyn, by own_free⟩
  have hk := StmtT.letdk (P := P) (ξ := .none) (F := []) (x := 6) (y := 0) (z := 5) (f := 7) (Ey := Ea) (Ez := intE)
    (H := []) (zs := []) (Γ := K7) rfl (by simp [K7, K6, K5, K4, K3, K2, K1, setE, upd]) (by simp) hy0 hys
    (by simp [K7, setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _) (SwapOK.false _ _) rfl (KeepUp.refl _)
    (LetdFn.of gvdrop_ok (fun g hg => by cases hg)) h7.ofNone ((hK9.exitScope 7).endOK _)
  -- `: i one 1`
  have hE := ((hK9.exitScope 7).exitScope 6)
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (r := .expr (.lit 1)) (Γ := K6) (Γ1 := K6) rfl
    (by simp [K6, K5, K4, K3, K2, K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) hk.ofNone (hE.endOK _)
  -- `slice_from_vec a`
  have hview : RhsT K5 [] (.view 0) Es K5 :=
    RhsT.view (f := false) (h := false) (by simp [K5, K4, K3, K2, K1, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h4 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 4) (Γ := K5) (Γ1 := K5) rfl
    (by simp [K5, K4, K3, K2, K1, setE, upd]) (by simp) hview h5.ofNone ((hE.exitScope 5).endOK _)
  -- `vec_push a e`: the destructor value moves in
  have hmove : PushArg K4 [] 3 Ed DT Ed.held
      (setE (kill .replace false 3 K4) 3 { Ed with live := false, dtor := false }) :=
    PushArg.move (t := DT) rfl rfl (by simp) (hK4.noPin _) (DtorSafe.of_none (fun v E h => (hK4 v E h).2.1) _ _ _)
  have hK5' : NoRootb (setE (kill .replace false 3 K4) 3 { Ed with live := false, dtor := false }) :=
    (hK4.kill _ _ _).setE (by simp [Ed])
  have hpush := StmtT.push (P := P) (ξ := .none) (F := []) (Γ := K4) (x := 0) (y := 3)
    (Ex := Ea) (Ey := Ed) (Ex1 := Ea) (t := DT) (D := Ed.held)
    (by simp [K4, K3, K2, K1, setE, upd]) rfl rfl (by simp [canDo, Ea]) (by simp) (by simp [K4, setE, upd]) rfl rfl
    (by decide) hmove (by simp [Ed, roots])
    (by simp [K4, K3, K2, K1, setE, upd, A2.kill, killE, hits, Ed, Ea, Entry.vdeps, Mode.ownSlot])
    rfl (DtorSafe.of_none (fun v E h => (hK5' v E h).2.1) _ _ _) (fun h => by cases h)
  have hpush2 : StmtT P .none K4 [] (.push 0 3) K5 := by
    refine (fun Γ' (h : StmtT P .none K4 [] (.push 0 3) Γ') (e : Γ' = K5) => e ▸ h) _ hpush ?_
    funext v
    simp only [K5, K4, K3, K2, K1, setE, upd, A2.kill]
    by_cases h0 : v = 0
    · subst h0; simp [pushE, Ed, DT, A2.DtorWitness.T, Ty.owning, Ea, ownHeld, Entry.rootTo, A2.rootTo]
    by_cases h3 : v = 3
    · subst h3; simp [killE, hits, Ed, Entry.vdeps, Mode.ownSlot]
    by_cases h1 : v = 1
    · subst h1; simp [killE, hits, intE, Entry.vdeps]
    by_cases h2 : v = 2
    · subst h2; simp [killE, hits, intE, Entry.vdeps]
    · simp [h0, h1, h2, h3]
  have hseq := StmtT.seq (P := P) (ξ := .none) rfl hpush2 h4
  -- `@ D { 5 6 }`, bound by `letd` under `D`'s destructor
  have hpair : RhsT K3 [] (.pair 1 2) EP K3 :=
    RhsT.pair (Ey := intE) (Ez := intE) (by simp [K3, K2, K1, setE, upd]) rfl PushArg.int
      (by simp [K3, K2, K1, setE, upd]) rfl PushArg.int (by simp [intE, Mode.ownSlot])
  have hEd : Entry.arm { EP with ty := .dtor 0 A2.DtorWitness.T, held := [] } = Ed := by
    simp [EP, Ed, Entry.arm, DT, A2.DtorWitness.T, Ty.dtorViews, Ty.holdsView]
  have hE3 := (((hE.exitScope 5).exitScope 4))
  have h3 := StmtT.letd (ξ := .none) (P := P) (Γ := K3) (Γ1 := K3) (F := []) (x := 3) (f := 0) (r := .pair 1 2)
    (s := .seq (.push 0 3) (.letv 4 (.view 0) (.letv 5 (.expr (.lit 1))
      (.letd 6 7 (.pair 0 5) (.letv 7 (.sat 4 (.lit 0)) .skip))))) (E := EP) (t := A2.DtorWitness.T) (H := []) rfl (by simp [K3, K2, K1, setE, upd]) (by simp) hpair rfl
    (Or.inl ⟨rfl, Or.inl rfl⟩) rfl rfl (letd_fn drop_ok) (HeldUp.refl _ _) (by rw [hEd]; exact hseq.ofNone)
    (hE3.endOK _)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (r := .expr (.lit 6)) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) h3.ofNone ((hE3.exitScope 3).endOK _)
  have h1 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 1) (r := .expr (.lit 5)) (Γ := K1) (Γ1 := K1) rfl
    (by simp [K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) h2.ofNone (((hE3.exitScope 3).exitScope 2).endOK _)
  -- `a`, the `Vec` of destructor values, bound by `letd` at its own type
  let EN : Entry := ⟨.vec DT, .own, true, [], [], false, false, false, false⟩
  have hnew : RhsT (fun _ => none) [] (.new DT) EN (fun _ => none) := RhsT.new (by decide)
  have hEa : Entry.arm { EN with ty := .vec DT, held := [] } = Ea := by
    simp [EN, Ea, Entry.arm, DT, A2.DtorWitness.T, Ty.dtorViews, Ty.holdsView]
  exact ⟨_, StmtT.letd (ξ := .none) (P := P) (Γ := fun _ => none) (Γ1 := fun _ => none) (F := []) (x := 0) (f := 0)
    (r := .new DT) (s := .letv 1 (.expr (.lit 5)) (.letv 2 (.expr (.lit 6))
    (.letd 3 0 (.pair 1 2) (.seq (.push 0 3) (.letv 4 (.view 0) (.letv 5 (.expr (.lit 1))
      (.letd 6 7 (.pair 0 5) (.letv 7 (.sat 4 (.lit 0)) .skip)))))))) (E := EN) (t := A2.DtorWitness.T) (H := []) (τ := .vec DT) rfl rfl (by simp) hnew rfl
    (Or.inr ⟨0, rfl, rfl⟩) rfl rfl (letd_fn drop_ok) (HeldUp.refl _ _) (by rw [hEa]; exact h1.ofNone)
    ((((hE3.exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read through the kept view never gets
    stuck, and the glue drops the elements of the `Vec` the struct owns. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 8) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the glue has run, every
    element's destructor has, and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 8) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.MoveKeepGlueWitness
