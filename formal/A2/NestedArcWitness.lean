module

public import A2.ArcSelfWitness

@[expose] public section

/-! AGORA-1180, a witness: a view of a `Vec` that follows it through nested
literals into an `Arc` and back out through the outer literal. The probe
`tools/fuzz/holes/view_of_a_vec_moved_through_nested_literals_into_an_arc_runs_clean.nu`
(`gpu_host_alloc`'s shape):

```
: Impl { i kind ( Vec i ) host }
: Res { ( Arc Impl ) a }
: Host { ( Slice i ) p i n ? Res own }

: ( Vec i ) buf ( vec_new [i] )
( vec_push [i] buf 5 )
: ( Slice i ) p ( slice_from_vec [i] buf )
: Host h @ Host { p 1 @ ?Res { T @ Res { ( arc_new [Impl] @ Impl { 3 buf } ) } } }
^ - ( slice_at [i] . h p 0 ) 5
```

`Res`, of one field, is the `Arc` itself; `Host`'s fields are nested pairs,
`p` first. Each step is a typing rule that keeps what viewed the moved
owner:

* `@ Impl { 3 buf }`, `StmtT.letk` with its swap flag: `p` views the
  literal (`⟨4, .view⟩`);
* `arc_new`, `StmtT.letak`: `p` views the payload through the new share
  (`⟨5, .share⟩`), and is fresh still, a share of the frame's own binding;
* `T …`, `StmtT.letki`: the option holds the share, `p` views through it
  (`⟨6, .share⟩`);
* `{ 1 … }`, `StmtT.letk` with its swap flag (`⟨8, .share⟩`);
* `@ Host { p … }`, `StmtT.letks` with its swap flag: `p`, all of whose
  path is shares of the owner (`SelfView`'s second case), is copied into
  the literal beside the tree it reaches, as the literal's own view
  (`⟨9, .own⟩`), which lands through the payload the literal's share holds.

The field read `. h p` is a view of `h`'s own tree (`q_views_h`), read by
`slice_at`. The program is typed (`main_typed`), and every run of it is
safe (`main_safe`) and, finished, leaks nothing (`main_no_leak`), by the
crown theorems. -/

namespace A2.NestedArcWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)
open A2.MoveKeepWitness (Ea noRootb_keepB noRootb_keep)
open A2.SelfKeepWitness (P p_ok p_codes Es K1 K2 K3 Es_path)
open A2.ArcKeepWitness (noRootb_arcKeep)
open A2.ArcSelfWitness (K3_noName)

/-- `Impl`: the number, then the `Vec`. -/
def T : Ty := Ty.kprod true Ea.ty .int
/-- `? Res`: `None` (a number's type), or the share. -/
def O : Ty := Ty.ksum true (.arc T) .int
/-- `Host`'s last two fields, `n` and `own`. -/
def N : Ty := Ty.kprod true O .int
/-- `Host`: the view first. -/
def Th : Ty := Ty.kprod true N (.slice .int)

/-- `buf` is 0, the number 5 is 1, `p` is 2, the number 3 is 3, `Impl` is 4,
    the share is 5, the option is 6, the number 1 is 7, `{ n own }` is 8,
    `h` is 9, the field read is 10 and the element read is 11. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letv 3 (.expr (.lit 3)) (.letv 4 (.pair 3 0)
      (.letv 5 (.arcNew T 4) (.letv 6 (.inr .int 5) (.letv 7 (.expr (.lit 1))
        (.letv 8 (.pair 7 6) (.letv 9 (.pair 2 8) (.letv 10 (.fst 9)
          (.letv 11 (.sat 10 (.lit 0)) .skip))))))))))))

def E5 : Entry := arcOwnE T
def E6 : Entry := keepE E5 O []
def E8 : Entry := keepE E6 N []
/-- `h`: `letks`'s literal, holding the view of its own tree. -/
def E9 : Entry := keepEB E8 Th [⟨9, .own⟩] true

def K4 : Ctx := setE K3 3 intE
/-- After `@ Impl { 3 buf }`. -/
def K5 : Ctx := keepCtx [0] 4 K4 Ea T []
/-- After `arc_new`. -/
def K6 : Ctx := arcKeepCtx 4 5 K5 T
/-- After `T …`. -/
def K7 : Ctx := keepCtx [5] 6 K6 E5 O []
def K8 : Ctx := setE K7 7 intE
/-- After `{ 1 … }`. -/
def K9 : Ctx := keepCtx [6] 8 K8 E6 N []
/-- After `@ Host { p … }`. -/
def K10 : Ctx := selfCtx 8 9 K9 E8 Th

/-- `p`, kept at each step. -/
def P4 : Entry := Es.moveAllL [0] 4
def P5 : Entry := P4.arcTo 4 5
def P7 : Entry := P5.moveAllL [5] 6
def P9 : Entry := P7.moveAllL [6] 8

/-- The field read `. h p`. -/
def Eq : Entry := { projE 9 E9 (.slice .int) with fresh := false, heldFresh := false }

def K11 : Ctx := setE K10 10 Eq

theorem P4_path : P4.path = [⟨4, .view⟩] := by
  rw [P4, Entry.moveAllL_path, Es_path]; decide
theorem P5_path : P5.path = [⟨5, .share⟩] := by
  rw [P5, Entry.arcTo_path, P4_path]; decide
theorem P9_path : P9.path = [⟨8, .share⟩] := by
  rw [P9, Entry.moveAllL_path, P7, Entry.moveAllL_path, P5_path]; decide

theorem P9_held : P9.held = [] := by
  have h4 : P4.held = [] := by rw [P4, Entry.moveAllL_held]; rfl
  rw [P9, Entry.moveAllL_held, P7, Entry.moveAllL_held, P5, Entry.arcTo_held, h4]; rfl

/-- **`p` is kept through every move**: after the four literals and
    `arc_new`, a live view through `{ n own }`'s shares. -/
theorem p_kept : K9 2 = some P9 ∧ P9.live = true ∧ P9.path = [⟨8, .share⟩] := by
  have h5 : K5 2 = some P4 := by rw [K5, keepCtx_ne (by decide) (by decide)]; rfl
  have h6 : K6 2 = some P5 := by rw [K6, arcKeepCtx_ne (by decide) (by decide), h5]; rfl
  have h7 : K7 2 = some P7 := by rw [K7, keepCtx_ne (by decide) (by decide), h6]; rfl
  have h8 : K8 2 = some P7 := by simp [K8, setE, upd, h7]
  exact ⟨by rw [K9, keepCtx_ne (by decide) (by decide), h8]; rfl, rfl, P9_path⟩

/-- **`p` views only the payload `{ n own }` reaches through its shares**,
    fresh: what `letks` asks of the view it copies beside its owner. -/
theorem p_selfView : SelfView 8 P9 .int := by
  refine ⟨rfl, rfl, P9_held, rfl, rfl, rfl, fun d hd => ?_, Or.inr fun d hd => ?_⟩
  all_goals rw [P9_path, List.mem_singleton] at hd; subst hd
  · exact ⟨rfl, rfl⟩
  · rfl

/-- **The literal views itself**: `h`'s entry records a view of its own
    tree. -/
theorem h_views_itself : K10 9 = some E9 ∧ (⟨9, .own⟩ : Dep) ∈ E9.held :=
  ⟨by rw [K10, selfCtx]; exact keepCtx_xB, by simp [E9, keepEB]⟩

/-- **The field read is a view of `h`'s own tree**. -/
theorem q_views_h : (⟨9, .own⟩ : Dep) ∈ Eq.path := by
  simp [Eq, projE, E9, keepEB, projHeld, Mode.ownSlot, Ty.holdsView]

/-! No binding holds a name, so no move is refused one. -/

def NoName (Γ : Ctx) : Prop := ∀ v E, Γ v = some E → ∀ d ∈ E.vdeps, d.kind.isName = false

theorem NoName.setE' {Γ : Ctx} (h : NoName Γ) {x : Var} {E : Entry}
    (hE : ∀ d ∈ E.vdeps, d.kind.isName = false) : NoName (setE Γ x E) := by
  intro v E' hv
  simp only [setE, upd] at hv
  split at hv
  · cases hv; exact hE
  · exact h v E' hv

theorem NoName.keepB {Γ : Ctx} (h : NoName Γ) {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty}
    {H : List Dep} {hf : Bool} (hE : ∀ d ∈ (keepEB Ey tz H hf).vdeps, d.kind.isName = false) :
    NoName (keepCtxB ys x Γ Ey tz H hf) := by
  intro v E hv d hd
  rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · exact hE d hd
  · exact h v E0 h0 d (by simpa [Entry.vdeps] using hd)
  · rw [Entry.moveAllL_vdeps] at hd
    rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨_, hnm, _⟩
    · exact h v E0 h0 d hd
    · exact hnm

theorem NoName.arcKeep {Γ : Ctx} (h : NoName Γ) (y x : Var) (t : Ty) : NoName (arcKeepCtx y x Γ t) := by
  intro v E hv d hd
  rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · simp [arcOwnE, Entry.vdeps, Mode.ownSlot] at hd
  · exact h v E0 h0 d (by simpa [Entry.vdeps] using hd)
  · rw [Entry.arcTo_vdeps] at hd
    obtain ⟨d0, h0', rfl⟩ := List.mem_map.mp hd
    rcases Dep.arcTo_cases y x d0 with ⟨he, _⟩ | ⟨_, _, he⟩
    · rw [he]; exact h v E0 h0 d0 h0'
    · rw [he]; rfl

theorem NoName.noRoot {Γ : Ctx} (h : NoName Γ) (w : Var) :
    ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w :=
  fun v E hv _ d hd hn => by rw [h v E hv d hd] at hn; cases hn

theorem keepE_noName {Ey : Entry} {tz : Ty} {H : List Dep} {hf : Bool} (hy : Ey.held = [])
    (hH : ∀ d ∈ H, d.kind.isName = false) : ∀ d ∈ (keepEB Ey tz H hf).vdeps, d.kind.isName = false := by
  intro d hd
  simp only [keepEB, Entry.vdeps, Mode.ownSlot, hy, List.nil_append] at hd
  simpa using hH d (by simpa using hd)

theorem nK3 : NoName K3 := K3_noName
theorem nK4 : NoName K4 := nK3.setE' (by simp [intE, Entry.vdeps, Mode.ownSlot])
theorem nK5 : NoName K5 := nK4.keepB (keepE_noName rfl (by simp))
theorem nK6 : NoName K6 := nK5.arcKeep 4 5 T
theorem nK7 : NoName K7 := nK6.keepB (keepE_noName rfl (by simp))
theorem nK8 : NoName K8 := nK7.setE' (by simp [intE, Entry.vdeps, Mode.ownSlot])
theorem nK9 : NoName K9 := nK8.keepB (keepE_noName rfl (by simp))

/-- **The program is typed**: the literals by `StmtT.letk`, `StmtT.letki`
    and `StmtT.letks`, `arc_new` by `StmtT.letak`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK3 : NoRootb K3 := hK2.setE (by simp [Es])
  have hK4 : NoRootb K4 := hK3.setE (by simp [intE])
  have hK5 : NoRootb K5 := noRootb_keep hK4 _ [] (by simp [T])
  have hK6 : NoRootb K6 := noRootb_arcKeep hK5 4 5 T
  have hK7 : NoRootb K7 := noRootb_keep hK6 _ [] (by simp [O, Ty.ksum, Ty.dtorViews, Ty.dnest])
  have hK8 : NoRootb K8 := hK7.setE (by simp [intE])
  have hK9 : NoRootb K9 := noRootb_keep hK8 _ [] (by simp [N])
  have hK10 : NoRootb K10 := noRootb_keepB hK9 _ _ _ (by simp [Th])
  have hK11 : NoRootb K11 := hK10.setE (by simp [Eq])
  have hK12 := hK11.setE (x := 11) (E := intE) (by simp [intE])
  -- the read `slice_at q 0`
  have hq : K11 10 = some Eq := by simp [K11, setE, upd]
  have hsat : RhsT K11 [] (.sat 10 (.lit 0)) intE K11 :=
    RhsT.sat (f := false) (E := Eq) hq rfl rfl ExprT.lit (fun h => by cases h)
  have h11 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 11) (s := .skip) rfl
    (by simp [K11, K10, selfCtx, keepCtxB, keepPre, setE, upd, K9, keepCtx, K8, K7, K6, arcKeepCtx,
      arcPre, K5, K4, K3, K2, K1]) (by simp) hsat StmtT.skip (hK12.endOK _) (fun h => by simp [intE] at h)
  -- the field read `. h p`
  have hfst : RhsT K10 [] (.fst 9) Eq K10 :=
    RhsT.fst (f := false) (E := E9) (a := .slice .int) (b := N) h_views_itself.1 rfl rfl (fun h => by cases h)
  have h10 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 10) rfl
    (by simp [K10, selfCtx, keepCtxB, keepPre, setE, upd, K9, keepCtx, K8, K7, K6, arcKeepCtx, arcPre,
      K5, K4, K3, K2, K1]) (by simp) hfst h11.ofNone ((hK12.exitScope 11).endOK _) (fun h => by simp [Eq] at h)
  -- `@ Host { p … }`: the view copied in beside the tree it reaches
  have hy8 : K9 8 = some E8 := keepCtx_x
  have hys8 : MoveOK K9 [] [8] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨E8, hy8, rfl, rfl, rfl, by decide, by simp, hK9.endOK 8, nK9.noRoot 8, by own_free⟩
  have h9 := StmtT.letks (P := P) (ξ := .none) (F := []) (x := 9) (y := 8) (z := 2) (Ey := E8) (Ez := P9)
    (u := .int) (sw := true) (Γ := K9) rfl
    (by simp [K9, keepCtx, keepPre, setE, upd, K8, K7, K6, arcKeepCtx, arcPre, K5, K4, K3, K2, K1]) (by simp)
    hy8 hys8 p_kept.1 p_kept.2.1 p_selfView (KeepH.nil _ _) h10.ofNone
    (((hK12.exitScope 11).exitScope 10).endOK _)
  -- `{ 1 … }`: the option moved in, second
  have hy6 : K8 6 = some E6 := by simp [K8, setE, upd, K7, keepCtx_x, E6]
  have hys6 : MoveOK K8 [] [6] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨E6, hy6, rfl, rfl, rfl, by decide, by simp, hK8.endOK 6, nK8.noRoot 6, by own_free⟩
  have h8 := StmtT.letk (P := P) (ξ := .none) (F := []) (x := 8) (y := 6) (z := 7) (Ey := E6) (Ez := intE)
    (H := []) (zs := []) (sw := true) (Γ := K8) rfl
    (by simp [K8, K7, keepCtx, keepPre, setE, upd, K6, arcKeepCtx, arcPre, K5, K4, K3, K2, K1]) (by simp)
    hy6 hys6 (by simp [K8, setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _)
    (fun _ => ⟨rfl, rfl, by decide⟩) h9.ofNone ((((hK12.exitScope 11).exitScope 10).exitScope 9).endOK _)
  -- `: i n 1`
  have h7 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 7) (r := .expr (.lit 1)) (Γ := K7) (Γ1 := K7)
    rfl (by simp [K7, keepCtx, keepPre, setE, upd, K6, arcKeepCtx, arcPre, K5, K4, K3, K2, K1]) (by simp)
    (RhsT.expr ExprT.lit) h8.ofNone (((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).endOK _)
  -- `T …`: the share moved into the option
  have hy5 : K6 5 = some E5 := arcKeepCtx_x
  have hys5 : MoveOK K6 [] [5] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨E5, hy5, rfl, rfl, rfl, by decide, by simp, hK6.endOK 5, nK6.noRoot 5, by own_free⟩
  have h6 := StmtT.letki (P := P) (ξ := .none) (F := []) (x := 6) (y := 5) (Ey := E5) (a := .int) (b := true)
    (Γ := K6) rfl (by simp [K6, arcKeepCtx, arcPre, setE, upd, K5, keepCtx, keepPre, K4, K3, K2, K1]) (by simp)
    hy5 hys5 rfl rfl rfl (KeepH.nil _ _) h7.ofNone
    ((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).endOK _)
  -- `arc_new [Impl] …`, keeping `p` as a share of the block
  have hy4 : K5 4 = some (keepE Ea T []) := keepCtx_x
  have hys4 : MoveOK K5 [] [4] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨_, hy4, rfl, rfl, rfl, rfl, by simp, hK5.endOK 4, nK5.noRoot 4, by own_free⟩
  have h5 := StmtT.letak (P := P) (ξ := .none) (F := []) (x := 5) (y := 4) (Ey := keepE Ea T []) (t := T)
    (Γ := K5) rfl (by simp [K5, keepCtx, keepPre, setE, upd, K4, K3, K2, K1]) (by simp) hy4 hys4.s rfl
    ⟨by decide, Or.inl ⟨by decide, by own_free⟩⟩ (by decide) (by decide) h6.ofNone
    (((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).exitScope 6).endOK _)
  -- `@ Impl { 3 buf }`, the owner second
  have hy0 : K4 0 = some Ea := by simp [K4, K3, K2, K1, setE, upd]
  have hys0 : MoveOK K4 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK4.endOK 0, nK4.noRoot 0, by own_free⟩
  have h4 := StmtT.letk (P := P) (ξ := .none) (F := []) (x := 4) (y := 0) (z := 3) (Ey := Ea) (Ez := intE)
    (H := []) (zs := []) (sw := true) (Γ := K4) rfl (by simp [K4, K3, K2, K1, setE, upd]) (by simp) hy0 hys0
    (by simp [K4, setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _) (fun _ => ⟨rfl, rfl, rfl⟩) h5.ofNone
    ((((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).exitScope 6).exitScope
      5).endOK _)
  -- `: i kind 3`
  have h3 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 3) (r := .expr (.lit 3)) (Γ := K3) (Γ1 := K3)
    rfl (by simp [K3, K2, K1, setE, upd]) (by simp) (RhsT.expr ExprT.lit) h4.ofNone
    (((((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).exitScope 6).exitScope
      5).exitScope 4).endOK _)
  -- `slice_from_vec buf`, fresh
  have hview : RhsT K2 [] (.view 0) Es K2 :=
    RhsT.view (f := true) (h := true) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], by simp [Ea, Mode.frame]⟩)
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], Or.inl ⟨rfl, rfl⟩⟩)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview h3.ofNone
    ((((((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).exitScope 6).exitScope
      5).exitScope 4).exitScope 3).endOK _)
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
    (((((((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).exitScope 6).exitScope
      5).exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none)
    (Γ1 := fun _ => none) rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    ((((((((((((hK12.exitScope 11).exitScope 10).exitScope 9).exitScope 8).exitScope 7).exitScope 6).exitScope
      5).exitScope 4).exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read of `. h p`, a view of the buffer
    in the payload `h`'s tree reaches through its share, never gets stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 12) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]; intro f u h; exact absurd h.dtorFree (by decide)) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the buffer has been freed
    with the block, and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 12) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end p_ok p_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]; intro f u h; exact absurd h.dtorFree (by decide)) (by decide) hr

end A2.NestedArcWitness
