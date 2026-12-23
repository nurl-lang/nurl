module

public import A2.MoveKeepWitness

@[expose] public section

/-! AGORA-1174 item 2, a witness: a view of a `Vec` kept across the `Vec`'s
move into a struct literal bound with a destructor (`letd`), then read. The
probe `tools/fuzz/holes/view_of_a_vec_kept_across_its_move_into_a_letd_struct_runs_clean.nu`:

```
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
:drop W w @ W { a 1 }
^ - ( slice_at [i] s 0 ) 5
```

The literal `@ W { a 1 }` under `W`'s destructor is `letd w 0 (pair a one)`.
Typed by `StmtT.letdk`, `s` is kept as a view of `w`, which owns `a`'s
buffer now (`s_kept_by_letdk`), and the destructor runs where `w`'s scope
ends. The program is typed (`main_typed`), and every run of it is safe
(`main_safe`) and, finished, leaks nothing (`main_no_leak`), by the crown
theorems. -/

namespace A2.MoveKeepDtorWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (Ea Es K1 K2 K4 K5 Es_path noRootb_keep)

/-- The struct `W { ( Vec i ) a  i b }`. -/
def T : Ty := .prod (.vec .int) .int
def DT : Ty := .dtor 0 T

/-- `W`'s destructor: `@ drop in self → i { = r 0 }`. -/
def dfn : Fn where
  params := [(.inp, DT)]
  resTy := .int
  resOwn := false
  lends := []
  rholds := []
  outHolds := []
  body := .assign 1 (.expr (.lit 0))
  nvars := 2

def P : Prog := [dfn]

theorem dfn_not_thru : ¬ ThruFn P 0 := by
  intro h
  cases h with
  | here hf hb => simp [P] at hf; subst hf; simp [dfn, Stmt.hasThru] at hb
  | call hf hg _ => simp [P] at hf; subst hf; simp [dfn, Stmt.calls] at hg

theorem dtor_ok : DtorOK P 0 DT :=
  ⟨dfn, rfl, rfl, rfl, rfl, rfl, rfl, rfl, fun h => absurd h dfn_not_thru, rfl⟩

theorem drop_ok : DropFnOK P 0 T := Or.inl ⟨dtor_ok, by decide⟩

def R0 : Entry := ⟨.int, .bor, false, [], [], false, false, false, false⟩

theorem dfn_body : StmtT P ξ (sigCtx dfn) [] dfn.body
    (setE (kill .replace false 1 (sigCtx dfn)) 1 { intE with mode := R0.mode }) := by
  have hc : sigCtx dfn 1 = some R0 := by simp [↓sigCtx_noRegion (fn := dfn) (by decide) rfl, dfn, R0, resMode]
  have hflags : ∀ v E, sigCtx dfn v = some E → E.dtor = false ∧ E.dbind = false := by
    intro v E h
    rcases v with _ | _ | v <;> simp [↓sigCtx_noRegion (fn := dfn) (by decide) rfl, dfn, paramE, resMode] at h <;> subst h <;> exact ⟨rfl, rfl⟩
  exact StmtT.assign (Ex := R0) (E := intE) hc (by simp) (Or.inr (Or.inr ⟨rfl, rfl⟩))
    (RhsT.expr ExprT.lit) rfl (by simp [intE, roots, Entry.vdeps, Mode.ownSlot]) (by simp [hc])
    (by
      intro p E hp hm d hd _
      rcases p with _ | _ | p <;> simp [↓sigCtx_noRegion (fn := dfn) (by decide) rfl, dfn, paramE, resMode, DT, T, Ty.hasFn] at hp <;> subst hp <;>
        simp [Entry.vdeps, Mode.ownSlot] at hd <;> simp at hm)
    (DtorSafe.of_none (fun v E h => (hflags v E h).1) _ _ _) rfl

theorem dfn_ok : FnOK P dfn := by
  refine ⟨rfl, by decide, by decide, rfl, KeepOK.nil rfl, by simp [dfn], ?_, by simp [dfn], by simp [dfn], by simp [dfn],
    by simp [dfn], by simp [dfn], ?_, _, dfn_body, ?_, ?_, ?_⟩
  · intro pt hpt; simp [dfn] at hpt; subst hpt; simp [DT, T, Ty.ok, Ty.isStruct, Ty.viewsFlat]
  · refine ⟨fun i hi hs _ => ?_, fun i hi b hb _ => ?_, fun h => by simp [dfn] at h⟩
    · simp [dfn] at hi; subst hi; simp [dfn] at hs
    · simp [dfn] at hi; subst hi; simp [dfn] at hb
  · intro v E h
    rcases v with _ | _ | v <;> simp [setE, upd, kill, killE, ↓sigCtx_noRegion (fn := dfn) (by decide) rfl, dfn, paramE, intE] at h <;>
      subst h <;> exact ⟨rfl, rfl⟩
  · exact ⟨{ intE with mode := R0.mode }, by simp [setE, upd, dfn], rfl, rfl, by simp [R0, resMode, dfn], by simp [intE], by simp [intE],
      by simp [dfn]⟩
  · refine ⟨?_, fun _ hp => by cases hp⟩; intro i hi b hb; simp [dfn] at hi; subst hi; simp [dfn] at hb

theorem prog_ok : ProgOK P := by
  intro fn hfn
  simp only [P, List.mem_cons, List.mem_nil_iff, or_false] at hfn
  subst hfn; exact dfn_ok

theorem prog_codes : ProgCodes P := by
  intro fn hfn
  simp only [P, List.mem_cons, List.mem_nil_iff, or_false] at hfn
  subst hfn; simp [dfn, Stmt.codesOK, Rhs.codeOK]

/-- `a` is 0, the number 5 is 1, `s` is 2, the number 1 is 3, `w` is 4, and
    the element read is 5. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letv 3 (.expr (.lit 1)) (.letd 4 0 (.pair 0 3)
      (.letv 5 (.sat 2 (.lit 0)) .skip))))))

/-- After the literal, as `StmtT.letdk` has it. -/
def K6 : Ctx := keepCtx [0] 4 K5 Ea DT []

/-- **`letdk` keeps the view**: a live view of `w`, which owns the buffer
    now, and `w` is bound at the destructor type. -/
theorem s_kept_by_letdk : K6 2 = some (Es.moveAllL [0] 4) ∧ (Es.moveAllL [0] 4).live = true ∧
    (Es.moveAllL [0] 4).path = [⟨4, .view⟩] ∧ (K6 4).map Entry.ty = some DT := by
  refine ⟨by rw [K6, keepCtx_ne (by decide) (by decide)]; rfl, rfl, ?_, ?_⟩
  · rw [Entry.moveAllL_path, Es_path]; decide
  · rw [K6, keepCtx_x]; rfl

/-- **The program is typed**, with the literal by `StmtT.letdk`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK4 : NoRootb K4 := hK2.setE (by simp [Es])
  have hK5 : NoRootb K5 := hK4.setE (by simp [intE])
  have hy0 : K5 0 = some Ea := by simp [K5, K4, K2, K1, setE, upd]
  have hK6 : NoRootb K6 := noRootb_keep hK5 _ [] (by simp [DT, T, Ty.dtorViews, Ty.holdsView])
  -- the read `slice_at s 0`
  have hsat : RhsT K6 [] (.sat 2 (.lit 0)) intE K6 :=
    RhsT.sat (f := false) s_kept_by_letdk.1 rfl rfl ExprT.lit (fun h => by cases h)
  have hK7 := hK6.setE (x := 5) (E := intE) (by simp [intE])
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (s := .skip) rfl
    (by simp [K6, keepCtx, keepPre, setE, upd, K5, K4, K2, K1]) (by simp) hsat StmtT.skip
    (hK7.endOK _) (fun h => by simp [intE] at h)
  -- the literal `@ W { a 1 }` under `W`'s destructor, keeping `s`
  have hyn : ∀ v E, K5 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 := by
    intro v E hv _ d hd hn
    simp only [K5, K4, K2, K1, setE, upd] at hv
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; rw [MoveKeepWitness.Es_vdeps] at hd; simp at hd; subst hd; simp [Kind.isName] at hn
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
    · cases hv
  have hys : MoveOK K5 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK5.endOK 0, hyn, by own_free⟩
  have hk := StmtT.letdk (P := P) (ξ := .none) (F := []) (x := 4) (y := 0) (z := 3) (f := 0) (Ey := Ea) (Ez := intE)
    (H := []) (zs := []) (Γ := K5) rfl (by simp [K5, K4, K2, K1, setE, upd]) (by simp) hy0 hys.d
    (by simp [K5, setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _) (SwapOK.false _ _) rfl (KeepUp.refl _)
    (LetdFn.of drop_ok (fun g hg => by cases hg)) h5.ofNone ((hK7.exitScope 5).endOK _)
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
    stuck, and the destructor runs on the struct that owns the buffer. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 6) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the destructor has run, the
    buffer `w` owns has been freed and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 6) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.MoveKeepDtorWitness
