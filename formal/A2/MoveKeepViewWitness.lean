module

public import A2.MoveKeepWitness

@[expose] public section

/-! AGORA-1174, a witness: a view of a `Vec` kept across the `Vec`'s move
into a literal whose other field is a view of a second `Vec`, then both
views read. The probe
`tools/fuzz/holes/view_kept_in_a_literal_beside_its_moved_owner_and_a_second_view_runs_clean.nu`:

```
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Vec i ) b ( vec_new [i] )
( vec_push [i] b 7 )
: ( Slice i ) s ( slice_from_vec [i] a )
: ( Slice i ) t ( slice_from_vec [i] b )
: W w @ W { a t }
^ - + ( slice_at [i] s 0 ) ( slice_at [i] t 0 ) 12
```

The literal `@ W { a t }` is `letv w (pair a t)`. Typed by `StmtT.letk`,
its second field is a copied view (`KeepZ.slice`): the literal holds `b`'s
buffer as `t` does (`w_holds_b`), `s` is kept as a view of `w`, which owns
`a`'s buffer now, and `t` stays as it was (`views_kept_by_letk`). The
program is typed (`main_typed`), and every run of it is safe (`main_safe`)
and, finished, leaks nothing (`main_no_leak`), by the crown theorems. -/

namespace A2.MoveKeepViewWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (Ea noRootb_keep)

def P : Prog := []

theorem p_ok : ProgOK P := fun _ h => by cases h
theorem p_codes : ProgCodes P := fun _ h => by cases h

/-- `a` is 0, the number 5 is 1, `b` is 2, the number 7 is 3, `s` is 4, `t`
    is 5, `w` is 6, and the elements read are 7 and 8. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.new .int) (.letv 3 (.expr (.lit 7)) (.seq (.push 2 3)
      (.letv 4 (.view 0) (.letv 5 (.view 2) (.letv 6 (.pair 0 5)
        (.letv 7 (.sat 4 (.lit 0)) (.letv 8 (.sat 5 (.lit 0)) .skip))))))))))

/-- `s`: a view of `a`'s buffer; `t`: one of `b`'s (`RhsT.view`). -/
def Es : Entry := ⟨.slice .int, .bor, true, derive 0 Ea .view, Ea.held, false, false, false, false⟩
def Et : Entry := ⟨.slice .int, .bor, true, derive 2 Ea .view, Ea.held, false, false, false, false⟩

/-- What the literal holds of `t`: `b`'s buffer. -/
def Ht : List Dep := derive 5 Et .self ++ Et.held

def K1 : Ctx := setE (fun _ => none) 0 Ea
def K2 : Ctx := setE K1 1 intE
def K3 : Ctx := setE K2 2 Ea
def K4 : Ctx := setE K3 3 intE
def K5 : Ctx := setE K4 4 Es
def K6 : Ctx := setE K5 5 Et
/-- After the literal, as `StmtT.letk` has it. -/
def K7 : Ctx := keepCtx [0] 6 K6 Ea (.prod Ea.ty Et.ty) Ht

theorem Es_vdeps : Es.vdeps = [⟨0, .view⟩] := by
  unfold Entry.vdeps; rw [show Es.path = [⟨0, .view⟩] from derive_own_vec (E := Ea) (t := .int) rfl rfl _]; rfl

theorem Et_vdeps : Et.vdeps = [⟨2, .view⟩] := by
  unfold Entry.vdeps; rw [show Et.path = [⟨2, .view⟩] from derive_own_vec (E := Ea) (t := .int) rfl rfl _]; rfl

theorem Ht_eq : Ht = [⟨2, comp .view .self⟩] := by
  simp [Ht, derive, Et, Mode.isRoot, Ea, rootKind]

/-- **The literal holds `b`'s buffer**, as `t` does. -/
theorem w_holds_b : K7 6 = some (keepE Ea (.prod Ea.ty (.slice .int)) Ht) ∧ ⟨2, comp .view .self⟩ ∈ (keepE Ea (.prod Ea.ty (.slice .int)) Ht).vdeps :=
  ⟨keepCtx_x, by rw [keepE_vdeps, Ht_eq]; simp [Ea]⟩

/-- **`letk` keeps both views**: `s`, now of `w`, and `t`, as it was. -/
theorem views_kept_by_letk : K7 4 = some (Es.moveAllL [0] 6) ∧ (Es.moveAllL [0] 6).live = true ∧
    K7 5 = some (Et.moveAllL [0] 6) ∧ (Et.moveAllL [0] 6).live = true := by
  refine ⟨by rw [K7, keepCtx_ne (by decide) (by decide)]; rfl, rfl,
    by rw [K7, keepCtx_ne (by decide) (by decide)]; rfl, rfl⟩

/-- The view's form (`KeepZ.slice`): no dependency of `t` is rooted at `a`. -/
theorem t_keepZ : KeepZ 0 5 Et Ht [] :=
  KeepZ.slice rfl (Or.inl rfl) (by rw [Et_vdeps]; simp) rfl

/-- ... and what it adds is fit for the literal: rooted at the owner `b`. -/
theorem t_keepH : KeepH K6 [0] (Ea.held ++ Ht) := by
  have hb : K6 2 = some Ea := by simp [K6, K5, K4, K3, setE, upd]
  rw [show Ea.held ++ Ht = Ht from rfl, Ht_eq]
  refine ⟨fun d hd b t hk => ?_, fun d hd => ?_⟩
  · simp at hd; subst hd; cases hk
  · simp at hd; subst hd
    refine ⟨fun w hw => ?_, Ea, hb, rfl⟩
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨by decide, fun Ep hp hm _ => by rw [hb] at hp; cases hp; cases hm⟩

/-- **The program is typed**, with the literal by `StmtT.letk`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK3 : NoRootb K3 := hK2.setE (by simp [Ea])
  have hK4 : NoRootb K4 := hK3.setE (by simp [intE])
  have hK5 : NoRootb K5 := hK4.setE (by simp [Es])
  have hK6 : NoRootb K6 := hK5.setE (by simp [Et])
  have hy0 : K6 0 = some Ea := by simp [K6, K5, K4, K3, K2, K1, setE, upd]
  have hK7 : NoRootb K7 := noRootb_keep hK6 _ _ (by simp)
  -- the reads `slice_at t 0`, then `slice_at s 0`
  have hK8 := hK7.setE (x := 7) (E := intE) (by simp [intE])
  have hK9 := hK8.setE (x := 8) (E := intE) (by simp [intE])
  have hsat8 : RhsT (setE K7 7 intE) [] (.sat 5 (.lit 0)) intE (setE K7 7 intE) :=
    RhsT.sat (f := false) (E := Et.moveAllL [0] 6)
      (by show setE K7 7 intE 5 = _; rw [setE, upd_ne _ _ (by decide)]; exact views_kept_by_letk.2.2.1) rfl rfl ExprT.lit
      (fun h => by cases h)
  have h8 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 8) (s := .skip) rfl
    (by simp [K7, keepCtx, keepPre, moveCtx, setE, upd, K6, K5, K4, K3, K2, K1]) (by simp) hsat8 StmtT.skip
    (hK9.endOK _) (fun h => by simp [intE] at h)
  have hsat7 : RhsT K7 [] (.sat 4 (.lit 0)) intE K7 :=
    RhsT.sat (f := false) views_kept_by_letk.1 rfl rfl ExprT.lit (fun h => by cases h)
  have h7 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 7) rfl
    (by simp [K7, keepCtx, keepPre, moveCtx, setE, upd, K6, K5, K4, K3, K2, K1]) (by simp) hsat7 h8.ofNone
    ((hK9.exitScope 8).endOK _) (fun h => by simp [intE] at h)
  -- the literal `@ W { a t }`, keeping `s`
  have hyn : ∀ v E, K6 v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ 0 := by
    intro v E hv _ d hd hn
    simp only [K6, K5, K4, K3, K2, K1, setE, upd] at hv
    split at hv
    · cases hv; rw [Et_vdeps] at hd; simp at hd; subst hd; simp [Kind.isName] at hn
    split at hv
    · cases hv; rw [Es_vdeps] at hd; simp at hd; subst hd; simp [Kind.isName] at hn
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; simp [intE, Entry.vdeps, Mode.ownSlot] at hd
    split at hv
    · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
    · cases hv
  have hys : MoveOK K6 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK6.endOK 0, hyn, by own_free⟩
  have hk := StmtT.letk (P := P) (ξ := .none) (F := []) (x := 6) (y := 0) (z := 5) (Ey := Ea) (Ez := Et) (H := Ht)
    (zs := []) (Γ := K6) rfl (by simp [K6, K5, K4, K3, K2, K1, setE, upd]) (by simp) hy0 hys
    (by simp [K6, setE, upd]) rfl t_keepZ t_keepH (SwapOK.false _ _) h7.ofNone
    (((hK9.exitScope 8).exitScope 7).endOK _)
  -- `slice_from_vec b`, then `slice_from_vec a`
  have hviewt : RhsT K5 [] (.view 2) Et K5 :=
    RhsT.view (f := false) (h := false) (by simp [K5, K4, K3, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (Γ := K5) (Γ1 := K5) rfl
    (by simp [K5, K4, K3, K2, K1, setE, upd]) (by simp) hviewt hk.ofNone
    ((((hK9.exitScope 8).exitScope 7).exitScope 6).endOK _)
  have hviews : RhsT K4 [] (.view 0) Es K4 :=
    RhsT.view (f := false) (h := false) (by simp [K4, K3, K2, K1, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h4 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 4) (Γ := K4) (Γ1 := K4) rfl
    (by simp [K4, K3, K2, K1, setE, upd]) (by simp) hviews h5.ofNone
    (((((hK9.exitScope 8).exitScope 7).exitScope 6).exitScope 5).endOK _)
  -- `vec_push b 7`: the element is a number, so the context is as it was
  have hpushb := StmtT.push (P := P) (ξ := .none) (F := []) (Γ := K4) (Γ1 := K4) (x := 2) (y := 3)
    (Ex := Ea) (Ey := intE) (Ex1 := Ea) (t := .int) (D := [])
    (by simp [K4, K3, setE, upd]) rfl rfl (by simp [canDo, Ea]) (by simp) (by simp [K4, setE, upd]) rfl rfl
    (by decide) PushArg.int (by simp [roots]) (by simp [K4, K3, setE, upd]) rfl
    (DtorSafe.of_none (fun v E h => (hK4 v E h).2.1) _ _ _) (fun h => by cases h)
  have hpushb2 : StmtT P .none K4 [] (.push 2 3) K4 := by
    refine (fun Γ' (h : StmtT P .none K4 [] (.push 2 3) Γ') (e : Γ' = K4) => e ▸ h) _ hpushb ?_
    funext v
    simp only [K4, K3, K2, K1, setE, upd, kill]
    by_cases h2 : v = 2
    · subst h2; simp [pushE, intE, Ty.owning, Ea, ownHeld]
    by_cases h3 : v = 3
    · subst h3; simp [killE, hits, intE, Entry.vdeps]
    by_cases h1 : v = 1
    · subst h1; simp [killE, hits, intE, Entry.vdeps]
    by_cases h0 : v = 0
    · subst h0; simp [killE, hits, Ea, Entry.vdeps, Mode.ownSlot]
    · simp [h0, h1, h2, h3]
  have hseqb := StmtT.seq (P := P) (ξ := .none) rfl hpushb2 h4
  have h3 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 3) (r := .expr (.lit 7)) (Γ := K3) (Γ1 := K3) rfl
    (by simp [K3, K2, K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) hseqb.ofNone
    ((((((hK9.exitScope 8).exitScope 7).exitScope 6).exitScope 5).exitScope 4).endOK _)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (r := .new .int) (Γ := K2) (Γ1 := K2)
    rfl (by simp [K2, K1, setE, upd]) (by simp) (RhsT.new rfl) h3.ofNone
    (((((((hK9.exitScope 8).exitScope 7).exitScope 6).exitScope 5).exitScope 4).exitScope 3).endOK _)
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
    ((((((((hK9.exitScope 8).exitScope 7).exitScope 6).exitScope 5).exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none)
    (Γ1 := fun _ => none) rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    (((((((((hK9.exitScope 8).exitScope 7).exitScope 6).exitScope 5).exitScope 4).exitScope 3).exitScope 2).exitScope
      1).endOK _)⟩

/-- **Every run of it is safe**: the reads through the kept views never get
    stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 9) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, both buffers have been freed
    and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 9) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.MoveKeepViewWitness
