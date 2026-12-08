module

public import A2.MoveKeepWitness
public import A2.SelfKeep

@[expose] public section

/-! AGORA-1179, a witness: a value that holds a view of its own buffer. An
owner and a fresh view of its buffer go into one literal, and the view is
read back through the literal:

```
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
: Two t @ Two { a s }
: ( Slice i ) p . t s
^ ( slice_at [i] p 0 )
```

The literal `@ Two { a s }` is `letv t (pair a s)`. It is typed by
`StmtT.letks`, because its second field views the first field's buffer
(`SelfView`). `t` owns `a`'s buffer and a view of it, and its entry records
that view as `⟨t, .own⟩` (`t_views_itself`). The field read `. t s` is a
view of `t`'s own tree (`p_views_t`). The program is typed (`main_typed`).
Every run of it is safe (`main_safe`), and when it finishes it leaks nothing
(`main_no_leak`), by the crown theorems. -/

namespace A2.SelfKeepWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (Ea noRootb_keepB)

def P : Prog := []

theorem p_ok : ProgOK P := fun _ h => by cases h
theorem p_codes : ProgCodes P := fun _ h => by cases h

/-- `a` is 0, the number 5 is 1, `s` is 2, `t` is 3, `p` is 4 and the
    element read is 5. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letv 3 (.pair 0 2) (.letv 4 (.snd 3) (.letv 5 (.sat 4 (.lit 0)) .skip))))))

/-- `s`: a fresh view of `a`'s buffer (`RhsT.view`). -/
def Es : Entry := ⟨.slice .int, .bor, true, derive 0 Ea .view, Ea.held, false, false, true, true⟩

/-- The literal's type. -/
def Tt : Ty := .prod Ea.ty (.slice .int)

/-- `t`: `letks`'s literal, holding the view of its own tree. -/
def Et : Entry := keepEB Ea Tt [⟨3, .own⟩] true

/-- `p`: the field read `. t s`. -/
def Ep : Entry := { projE 3 Et (.slice .int) with fresh := false, heldFresh := false }

def K1 : Ctx := setE (fun _ => none) 0 Ea
def K2 : Ctx := setE K1 1 intE
def K3 : Ctx := setE K2 2 Es
/-- After the literal, as `StmtT.letks` has it. -/
def K4 : Ctx := selfCtx 0 3 K3 Ea Tt
def K5 : Ctx := setE K4 4 Ep

theorem Es_path : Es.path = [⟨0, .view⟩] := derive_own_vec (E := Ea) (t := .int) rfl rfl _

/-- **`s` views `a`'s own buffer**, as `letks` asks (`SelfView`). -/
theorem s_selfView : SelfView 0 Es .int := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, fun d hd => ?_, Or.inl fun d hd => ?_⟩
  all_goals rw [Es_path, List.mem_singleton] at hd; subst hd
  · exact ⟨rfl, rfl⟩
  · decide

/-- **The literal views itself**: `t`'s entry records a view of its own
    tree. -/
theorem t_views_itself : K4 3 = some Et ∧ (⟨3, .own⟩ : Dep) ∈ Et.held :=
  ⟨by rw [K4, selfCtx]; exact keepCtx_xB, by simp [Et, keepEB]⟩

/-- **`letks` keeps `s`**, a view of `t` now. -/
theorem s_kept : K4 2 = some (Es.moveAllL [0] 3) ∧ (Es.moveAllL [0] 3).live = true ∧
    (Es.moveAllL [0] 3).path = [⟨3, .view⟩] := by
  refine ⟨by rw [K4, selfCtx, keepCtx_neB (by decide) (by decide)]; rfl, rfl, ?_⟩
  simp [Entry.moveAllL, Es_path, rootToL, Dep.moveToL, Kind.isName]

/-- **The field read is a view of `t`'s own tree**. -/
theorem p_views_t : (⟨3, .own⟩ : Dep) ∈ Ep.path := by
  simp [Ep, projE, Et, keepEB, projHeld, Mode.ownSlot, Ty.holdsView]

/-- **The program is typed**, with the literal by `StmtT.letks`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK3 : NoRootb K3 := hK2.setE (by simp [Es])
  have hK4 : NoRootb K4 := noRootb_keepB hK3 _ _ _ (by simp [Tt])
  have hK5 : NoRootb K5 := hK4.setE (by simp [Ep])
  have hK6 := hK5.setE (x := 5) (E := intE) (by simp [intE])
  -- the read `slice_at p 0`
  have hsat : RhsT K5 [] (.sat 4 (.lit 0)) intE K5 :=
    RhsT.sat (f := false) (E := Ep) (by simp [K5, setE]) rfl rfl ExprT.lit (fun h => by cases h)
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (s := .skip) rfl
    (by simp [K5, K4, selfCtx, keepCtxB, keepPre, setE, upd, K3, K2, K1]) (by simp) hsat StmtT.skip
    (hK6.endOK _) (fun h => by simp [intE] at h)
  -- the field read `. t s`
  have hsnd : RhsT K4 [] (.snd 3) Ep K4 :=
    RhsT.snd (f := false) (E := Et) (a := Ea.ty) (by rw [K4, selfCtx]; exact keepCtx_xB) rfl rfl (fun h => by cases h)
  have h4 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 4) rfl
    (by simp [K4, selfCtx, keepCtxB, keepPre, setE, upd, K3, K2, K1]) (by simp) hsnd h5.ofNone
    ((hK6.exitScope 5).endOK _) (fun h => by simp [Ep] at h)
  -- the literal `@ Two { a s }`
  have hy0 : K3 0 = some Ea := by simp [K3, K2, K1, setE, upd]
  have hyn : ∀ v E, K3 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 := by
    intro v E hv _ d hd hn
    simp only [K3, K2, K1, setE, upd] at hv
    split at hv
    · cases hv; simp only [Entry.vdeps, Es_path] at hd; simp [Es, Ea, Mode.ownSlot] at hd
      subst hd; simp [Kind.isName] at hn
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
    · cases hv
  have hys : MoveOK K3 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK3.endOK 0, hyn, by own_free⟩
  have hk := StmtT.letks (P := P) (ξ := .none) (F := []) (x := 3) (y := 0) (z := 2) (Ey := Ea) (Ez := Es)
    (u := .int) (sw := false) (Γ := K3) rfl (by simp [K3, K2, K1, setE, upd]) (by simp) hy0 hys
    (by simp [K3, setE, upd]) rfl s_selfView (KeepH.nil _ _) h4.ofNone
    (((hK6.exitScope 5).exitScope 4).endOK _)
  -- `slice_from_vec a`, fresh
  have hview : RhsT K2 [] (.view 0) Es K2 :=
    RhsT.view (f := true) (h := true) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], by simp [Ea, Mode.frame]⟩)
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], Or.inl ⟨rfl, rfl⟩⟩)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview hk.ofNone
    ((((hK6.exitScope 5).exitScope 4).exitScope 3).endOK _)
  -- `vec_push a 5`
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

/-- **Every run of it is safe**: the read through the literal's view of its
    own buffer never gets stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 6) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the buffer has been freed
    and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 6) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.SelfKeepWitness
