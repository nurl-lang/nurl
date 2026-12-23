module

public import A2.MoveKeepViewWitness

@[expose] public section

/-! AGORA-1174 item 2, a witness: a view of a `Vec` kept across the `Vec`'s
move into a literal of a struct with a destructor whose other field is a
view of a second `Vec`, then read. The literal holds a view and runs a
destructor, so its binding is armed: the destructor may read what it views.
The probe
`tools/fuzz/holes/view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_and_a_view_runs_clean.nu`:

```
: ( Vec i ) b ( vec_new [i] )
( vec_push [i] b 7 )
: ( Slice i ) t ( slice_from_vec [i] b )
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
:drop W w @ W { a t }
^ - ( slice_at [i] s 0 ) 5
```

The literal is `letd w 0 (pair a t)`. Typed by `StmtT.letdk`, `s` is kept
as a view of `w`, which owns `a`'s buffer now, and `w`, armed, views `b`'s
buffer as `t` does (`kept_and_armed`). The program is typed (`main_typed`),
and every run of it is safe (`main_safe`) and, finished, leaks nothing
(`main_no_leak`), by the crown theorems. -/

namespace A2.MoveKeepArmedWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (Ea noRootb_keep)
open A2.MoveKeepViewWitness (Es Et Ht K1 K2 K3 K4 K5 K6 Es_vdeps Et_vdeps Ht_eq t_keepZ t_keepH)

/-- The struct `W { ( Vec i ) v  ( Slice i ) t }`. -/
def T : Ty := .prod (.vec .int) (.slice .int)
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
  have hc : sigCtx dfn 1 = some R0 := by simp [sigCtx, dfn, R0, resMode]
  exact StmtT.assign (Ex := R0) (E := intE) hc (by simp) (Or.inr (Or.inr ⟨rfl, rfl⟩))
    (RhsT.expr ExprT.lit) rfl (by simp [intE, roots, Entry.vdeps, Mode.ownSlot]) (by simp [hc])
    (by
      intro p E hp hm d hd _
      rcases sigCtx_cases hp with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
      · rcases mem_regionP_vdeps hd with hd | ⟨rfl, _⟩
        · have hv0 : p = 0 := by simp [dfn] at hvl; omega
          subst hv0
          simp [dfn, paramE, DT, T, Ty.hasFn, Entry.vdeps, Mode.ownSlot] at hd
        · simp [dfn] at hvl ⊢; subst hvl; decide
      · unfold resMode at hm; split at hm <;> cases hm
      · simp [regionE] at hm)
    (DtorSafe.of_none (fun v E h => (sigCtx_flags h).1) _ _ _) rfl

theorem dfn_ok : FnOK P dfn := by
  refine ⟨rfl, by decide, by decide, rfl, KeepOK.nil rfl, by simp [dfn], ?_, by simp [dfn], by simp [dfn], by simp [dfn],
    by simp [dfn], by simp [dfn], ?_, _, dfn_body, ?_, ?_, ?_⟩
  · intro pt hpt; simp [dfn] at hpt; subst hpt; simp [DT, T, Ty.ok, Ty.isStruct, Ty.holdsView, Ty.hasFn]
  · refine ⟨fun i hi hs _ => ?_, fun i hi b hb _ => ?_, fun h => by simp [dfn] at h⟩
    · simp [dfn] at hi; subst hi; simp [dfn] at hs
    · simp [dfn] at hi; subst hi; simp [dfn] at hb
  · intro v E h
    simp only [setE, upd, kill] at h
    split at h
    · cases h; exact ⟨rfl, rfl⟩
    · cases hv : sigCtx dfn v with
      | none => rw [hv] at h; cases h
      | some E0 =>
        rw [hv] at h; simp only [Option.map_some, Option.some.injEq] at h; subst h
        rw [killE_dtor, killE_dbind]; exact sigCtx_flags hv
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

/-- `a` is 0, the number 5 is 1, `b` is 2, the number 7 is 3, `s` is 4, `t`
    is 5, `w` is 6, and the element read is 7. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.new .int) (.letv 3 (.expr (.lit 7)) (.seq (.push 2 3)
      (.letv 4 (.view 0) (.letv 5 (.view 2) (.letd 6 0 (.pair 0 5)
        (.letv 7 (.sat 4 (.lit 0)) .skip)))))))))

/-- After the literal, as `StmtT.letdk` has it: `w` armed. -/
def K7 : Ctx := keepCtx [0] 6 K6 Ea DT Ht

/-! ### A context with one armed binding -/

/-- Every binding but `x` is no borrowed parameter and runs no destructor;
    `x` is no borrowed parameter and views only what is rooted at `r`. -/
def ArmedAt (x r : Var) (Γ : Ctx) : Prop :=
  (∀ v E, Γ v = some E → v ≠ x → E.mode ≠ .rootb ∧ E.dtor = false ∧ E.dbind = false) ∧
  ∀ E, Γ x = some E → E.mode ≠ .rootb ∧ ∀ d ∈ E.vdeps, d.root = r

/-- Ending or replacing anything but `r` is fine there. -/
theorem ArmedAt.endOK {x r : Var} {Γ : Ctx} (h : ArmedAt x r Γ) {w : Var} (hw : w ≠ r) : EndOK Γ w := by
  refine ⟨fun p E hp hm => ?_, fun v E hv hd _ => ?_, fun v E hv hd _ _ d hdv _ => ?_⟩
  · by_cases hpx : p = x
    · subst hpx; exact absurd hm (h.2 E hp).1
    · exact absurd hm (h.1 p E hp hpx).1
  · by_cases hvx : v = x
    · subst hvx
      have hr := (h.2 E hv).2
      unfold hitsMem
      simp only [Bool.and_eq_false_iff, List.any_eq_false]
      exact Or.inr fun d hd' => by simp [hr d hd', Ne.symm hw]
    · rw [(h.1 v E hv hvx).2.1] at hd; cases hd
  · by_cases hvx : v = x
    · subst hvx; rw [(h.2 E hv).2 d hdv]; exact Ne.symm hw
    · rw [(h.1 v E hv hvx).2.2] at hd; cases hd

theorem ArmedAt.setE {x r : Var} {Γ : Ctx} (h : ArmedAt x r Γ) {v : Var} (hvx : v ≠ x) {E : Entry}
    (hE : E.mode ≠ .rootb ∧ E.dtor = false ∧ E.dbind = false) : ArmedAt x r (A2.setE Γ v E) := by
  refine ⟨fun w E' hw hwx => ?_, fun E' hE' => ?_⟩
  · simp only [A2.setE, upd] at hw
    split at hw
    · cases hw; exact hE
    · exact h.1 w E' hw hwx
  · rw [A2.setE, upd_ne _ _ (Ne.symm hvx)] at hE'; exact h.2 E' hE'

theorem ArmedAt.kill {x r : Var} {Γ : Ctx} (h : ArmedAt x r Γ) (e : Eff) (hv : Bool) (w : Var) :
    ArmedAt x r (A2.kill e hv w Γ) := by
  have hk : ∀ v E', A2.kill e hv w Γ v = some E' → ∃ E, Γ v = some E ∧ E' = killE e hv w E := by
    intro v E' h'
    simp only [A2.kill] at h'
    cases hg : Γ v with
    | none => rw [hg] at h'; cases h'
    | some E => rw [hg] at h'; simp only [Option.map_some, Option.some.injEq] at h'; exact ⟨E, rfl, h'.symm⟩
  refine ⟨fun v E' hv' hvx => ?_, fun E' hE' => ?_⟩
  · obtain ⟨E, hE, rfl⟩ := hk v E' hv'
    rw [killE_mode, killE_dtor, killE_dbind]; exact h.1 v E hE hvx
  · obtain ⟨E, hE, rfl⟩ := hk x E' hE'
    obtain ⟨h1, h2⟩ := h.2 E hE
    refine ⟨by rw [killE_mode]; exact h1, fun d hd => h2 d ?_⟩
    unfold killE at hd; split at hd
    · simpa [Entry.vdeps] using hd
    · exact hd

theorem ArmedAt.exitScope {x r : Var} {Γ : Ctx} (h : ArmedAt x r Γ) {w : Var} (hwx : w ≠ x) :
    ArmedAt x r (A2.exitScope w Γ) := by
  have hk := h.kill .replace false w
  refine ⟨fun v E hv hvx => ?_, fun E hE => ?_⟩
  · simp only [A2.exitScope, upd] at hv
    split at hv
    · cases hv
    · exact hk.1 v E hv hvx
  · have hxw : x ≠ w := Ne.symm hwx
    simp only [A2.exitScope, upd, hxw, ↓reduceIte] at hE
    exact hk.2 E hE

/-- ... and once `x`'s scope ends, nothing is armed. -/
theorem ArmedAt.exitSelf {x r : Var} {Γ : Ctx} (h : ArmedAt x r Γ) : NoRootb (A2.exitScope x Γ) := by
  have hk := h.kill .replace false x
  intro v E hv
  simp only [A2.exitScope, upd] at hv
  split at hv
  · cases hv
  · rename_i hvx; exact hk.1 v E hv hvx

/-- **`letdk` keeps `s`, and arms `w`**: `s` is a live view of `w`, which owns
    `a`'s buffer now, and `w`, of the destructor type, runs its destructor
    viewing `b`'s buffer as `t` does. -/
theorem kept_and_armed : K7 4 = some (Es.moveAllL [0] 6) ∧ (Es.moveAllL [0] 6).live = true ∧
    K7 6 = some (keepE Ea DT Ht) ∧ (keepE Ea DT Ht).dtor = true ∧ (keepE Ea DT Ht).vdeps = [⟨2, comp .view .self⟩] := by
  refine ⟨by rw [K7, keepCtx_ne (by decide) (by decide)]; rfl, rfl, keepCtx_x, by decide, ?_⟩
  rw [keepE_vdeps, Ht_eq]; rfl

theorem K7_armed : ArmedAt 6 2 K7 := by
  have hK6 : NoRootb K6 := by
    have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
    exact ((((hK1.setE (by simp [intE])).setE (by simp [Ea])).setE (by simp [intE])).setE (by simp [Es])).setE
      (by simp [Et])
  refine ⟨fun v E hv hvx => ?_, fun E hE => ?_⟩
  · rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd rfl hvx
    · obtain ⟨h1, _, h3⟩ := hK6 _ _ h0; exact ⟨h1, rfl, h3⟩
    · exact hK6 v E0 h0
  · rw [K7, keepCtx_x] at hE; cases hE
    refine ⟨by simp [keepE], fun d hd => ?_⟩
    rw [keepE_vdeps, Ht_eq] at hd; simp [Ea] at hd; subst hd; rfl

theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK3 : NoRootb K3 := hK2.setE (by simp [Ea])
  have hK4 : NoRootb K4 := hK3.setE (by simp [intE])
  have hK5 : NoRootb K5 := hK4.setE (by simp [Es])
  have hK6 : NoRootb K6 := hK5.setE (by simp [Et])
  have hy0 : K6 0 = some Ea := by simp [K6, K5, K4, K3, K2, K1, setE, upd]
  have hA8 := K7_armed.setE (v := 7) (E := intE) (by decide) (by simp [intE])
  -- the read `slice_at s 0`
  have hsat : RhsT K7 [] (.sat 4 (.lit 0)) intE K7 :=
    RhsT.sat (f := false) kept_and_armed.1 rfl rfl ExprT.lit (fun h => by cases h)
  have h7 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 7) (s := .skip) rfl
    (by simp [K7, keepCtx, keepPre, setE, upd, K6, K5, K4, K3, K2, K1]) (by simp) hsat StmtT.skip
    (hA8.endOK (by decide)) (fun h => by simp [intE] at h)
  have hA7 := hA8.exitScope (w := 7) (by decide)
  -- the literal `@ W { a t }` under `W`'s destructor, keeping `s`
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
  have hys : MoveOKd K6 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, by simp, hK6.endOK 0, hyn, by own_free⟩
  have hk := StmtT.letdk (P := P) (ξ := .none) (F := []) (x := 6) (y := 0) (z := 5) (f := 0) (Ey := Ea) (Ez := Et)
    (H := Ht) (zs := []) (Γ := K6) rfl (by simp [K6, K5, K4, K3, K2, K1, setE, upd]) (by simp) hy0 hys
    (by simp [K6, setE, upd]) rfl t_keepZ t_keepH (SwapOK.false _ _) rfl (KeepUp.refl _)
    (LetdFn.of drop_ok (fun g hg => by cases hg)) h7.ofNone (hA7.endOK (by decide))
  have hE := hA7.exitSelf
  -- `slice_from_vec b`, then `slice_from_vec a`
  have hviewt : RhsT K5 [] (.view 2) Et K5 :=
    RhsT.view (f := false) (h := false) (by simp [K5, K4, K3, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h5 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 5) (Γ := K5) (Γ1 := K5) rfl
    (by simp [K5, K4, K3, K2, K1, setE, upd]) (by simp) hviewt hk.ofNone (hE.endOK _)
  have hviews : RhsT K4 [] (.view 0) Es K4 :=
    RhsT.view (f := false) (h := false) (by simp [K4, K3, K2, K1, setE, upd]) rfl rfl rfl
      (fun h => by cases h) (fun h => by cases h)
  have h4 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 4) (Γ := K4) (Γ1 := K4) rfl
    (by simp [K4, K3, K2, K1, setE, upd]) (by simp) hviews h5.ofNone ((hE.exitScope 5).endOK _)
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
    (((hE.exitScope 5).exitScope 4).endOK _)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (r := .new .int) (Γ := K2) (Γ1 := K2)
    rfl (by simp [K2, K1, setE, upd]) (by simp) (RhsT.new rfl) h3.ofNone
    ((((hE.exitScope 5).exitScope 4).exitScope 3).endOK _)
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
    (((((hE.exitScope 5).exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none)
    (Γ1 := fun _ => none) rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    ((((((hE.exitScope 5).exitScope 4).exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read through the kept view never gets
    stuck, and the destructor runs viewing `b`'s buffer while `b` lives. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 8) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the destructor has run, both
    buffers have been freed and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 8) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.MoveKeepArmedWitness
