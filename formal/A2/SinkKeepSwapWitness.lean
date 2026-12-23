module

public import A2.MoveKeepWitness

@[expose] public section

/-! AGORA-1177, a witness: a view of a `Vec` kept across the `Vec`'s move
into a `sink` callee that hands it back whole as the second field of its
result. The probe
`tools/fuzz/holes/view_of_a_vec_handed_to_a_sink_that_hands_it_back_whole_runs_clean.nu`:

```
@ wrap sink ( Vec i ) v → W { ^ @ W { 1 v } }
```

The literal puts the owner second, beside a number: `assignk` with its
swap flag set (`SwapOK`: the first field is copied, and the owner holds
nothing). So `wrap` keeps its parameter (`KeepOK`, `wrap_keeps`), the
caller's view `s` is kept across the call (`StmtT.letcallk`, `kept`), a
view of the result `w` now, and the read types. The program is typed
(`main_typed`), and every run of it is safe (`main_safe`) and, finished,
leaks nothing (`main_no_leak`), by the crown theorems. -/

namespace A2.SinkKeepSwapWitness
open A2
open A2.DynCell (NoRootb noRootb_empty)

/-- `v` is 0, the result slot 1, the number 1 is 2. -/
def wrap : Fn where
  params := [(.sink, .vec .int)]
  resTy := .prod .int (.vec .int)
  resOwn := true
  lends := []
  rholds := []
  outHolds := []
  body := .letv 2 (.expr (.lit 1)) (.assign 1 (.pair 2 0))
  nvars := 3
  keeps := [0]

def P : Prog := [wrap]

/-- The parameter, owned. -/
def Ea : Entry := ⟨.vec .int, .own, true, [], [], false, false, false, false⟩
/-- The result slot, empty. -/
def Er : Entry := ⟨.prod .int (.vec .int), .own, false, [], [], false, false, false, false⟩

/-- The body, from any context that binds the parameter and the result
    slot as the signature does, beside bindings that view the parameter
    only: the literal is assigned to the result slot by `assignk`. -/
theorem wrap_body {Γ0 : Ctx} (h0 : Γ0 0 = some Ea) (h1 : Γ0 1 = some Er) (h2 : Γ0 2 = none)
    (hnr : NoRootb Γ0) (hdeps : ∀ v E, Γ0 v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view) :
    StmtT P .none Γ0 [] wrap.body
      (exitScope 2 (keepCtx [0] 1 (setE Γ0 2 intE) Ea (.prod .int (.vec .int)) [])) := by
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
    exact ⟨Ea, hy0, rfl, rfl, rfl, rfl, by simp, hK.endOK 0, (fun v E hv _ d hd hn => by
      rw [(hdeps' v E hv d hd).2] at hn; cases hn), by own_free⟩
  have ha := StmtT.assignk (P := P) (ξ := (Exits.none).under 2) (F := []) (x := 1) (y := 0) (z := 2)
    (Ex := Er) (Ey := Ea) (Ez := intE) (H := []) (zs := []) (sw := true) hr1 rfl rfl (by simp) rfl rfl rfl
    (fun v E hv _ hm => by
      obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hm
      rw [(hdeps' v E hv d hd).1] at hdr; cases hdr)
    (hK.endOK 1) hy0 hys (by simp [setE, upd]) rfl (KeepZ.int rfl rfl) (KeepH.nil _ _)
    (fun _ => ⟨rfl, rfl, rfl⟩)
  exact StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (r := .expr (.lit 1)) (Γ := Γ0) (Γ1 := Γ0)
    rfl h2 (by simp) (RhsT.expr ExprT.lit) ha
    ((MoveKeepWitness.noRootb_keep hK _ [] (by simp)).endOK _)

/-- The signature binds the parameter and the result slot, nothing else. -/
theorem sig_eq : sigCtx wrap = fun v => if v = 0 then some Ea else if v = 1 then some Er else none := by
  rw [sigCtx_noRegion (by decide) rfl]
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
def D (Γ0 : Ctx) : Ctx := exitScope 2 (keepCtx [0] 1 (setE Γ0 2 intE) Ea (.prod .int (.vec .int)) [])

theorem D_noRootb {Γ0 : Ctx} (h : NoRootb Γ0) : NoRootb (D Γ0) :=
  (MoveKeepWitness.noRootb_keep (h.setE (by simp [intE])) _ [] (by simp)).exitScope 2

theorem D_res (Γ0 : Ctx) : D Γ0 1 = some (keepE Ea (.prod .int (.vec .int)) []) := by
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
      (∀ d ∈ Er.path, isResRegion wrap d.root ∨ (d.root, d.kind) ∈ wrap.lends) ∧
      (∀ d ∈ Er.held, isResRegion wrap d.root ∨ (d.root, d.kind) ∈ wrap.rholds) ∧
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
    D_end sigK_noRootb |>.2.2, ?_⟩
  rw [show keepIdx wrap 0 = 4 from rfl, D_ghost _ h4]
  simp [ghostE, Entry.moveAllL, rootToL, Dep.moveToL, Kind.isName, wrap]

theorem wrap_ok : FnOK P wrap := by
  have h0 : sigCtx wrap 0 = some Ea := by rw [sig_eq]; simp
  have h1 : sigCtx wrap 1 = some Er := by rw [sig_eq]; simp
  have h2 : sigCtx wrap 2 = none := by rw [sig_eq]; simp
  refine ⟨rfl, by decide, by decide, rfl, fun j hj => ?_, by simp [wrap, Ty.owning], ?_, by simp [wrap],
    by simp [wrap], by simp [wrap], by simp [wrap], by simp [wrap], ?_, D (sigCtx wrap),
    wrap_body h0 h1 h2 sig_noRootb sig_deps, D_end sig_noRootb |>.1,
    by simpa only [isOutRegion_nil (show wrap.thruOn = [] from rfl)] using (D_end sig_noRootb).2.1,
    by simpa only [isOutRegion_nil (show wrap.thruOn = [] from rfl)] using (D_end sig_noRootb).2.2,
    fun _ hp => by cases hp⟩
  · simp [wrap] at hj; subst hj; exact wrap_keeps
  · intro pt hpt; simp [wrap] at hpt; subst hpt; simp [Ty.ok, Ty.owning, Ty.viewsFlat]
  · refine ⟨fun i hi hs hd => ?_, fun i hi b hb _ => ?_, fun _ hd => ?_⟩
    · simp [wrap] at hi; subst hi; simp [wrap, Ty.holdsDtor] at hd
    · simp [wrap] at hi; subst hi; simp [wrap] at hb
    · simp [wrap, Ty.holdsDtor] at hd

theorem prog_ok : ProgOK P := by
  intro fn hfn
  simp only [P, List.mem_cons, List.mem_nil_iff, or_false] at hfn
  subst hfn; exact wrap_ok

theorem prog_codes : ProgCodes P := by
  intro fn hfn
  simp only [P, List.mem_cons, List.mem_nil_iff, or_false] at hfn
  subst hfn; simp [wrap, Stmt.codesOK, Rhs.codeOK]

/-! ### The caller

```
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
: W w ( wrap a )
^ - ( slice_at [i] s 0 ) 5
```

`a` moves into `wrap`, which ends `s` under the plain call (`StmtT.letcall`:
`callPost` kills what viewed a `sink` argument). Typed by `StmtT.letcallk`,
`s` is kept, a view of `w`, which owns `a`'s buffer now, and the read types.
The program is typed (`main_typed`), and every run of it is safe
(`main_safe`) and, finished, leaks nothing (`main_no_leak`). -/

/-- `a` is 0, the number 5 is 1, `s` is 2, `w` is 3, the element read 4. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letcall 3 0 [0] (.letv 4 (.sat 2 (.lit 0)) .skip)))))

def K1 : Ctx := setE (fun _ => none) 0 Ea
def K2 : Ctx := setE K1 1 intE
/-- `s`: a fresh view of `a`'s buffer, as the callee's ghost stands for it. -/
def K4 : Ctx := setE K2 2 (ghostE .int 0)

/-- The result: `wrap`'s literal, owned. -/
def Ew : Entry := ⟨.prod .int (.vec .int), .own, true, [], [], false, false, false, false⟩

theorem callRes_eq : callRes K4 wrap [0] = Ew := by
  simp [callRes, wrap, argE, K4, K2, K1, setE, upd, heldOfRes_eq, resArgs, resArgsAux, Ty.isText, Fn.resFree, argMem, coarseMem, compAll, comp, memDeps,
    argNames, nameDeps, Entry.vdeps, Mode.ownSlot, ownHeld, resMode, Ew, Ea]

theorem K4_noRootb : NoRootb K4 :=
  ((noRootb_empty.setE (by simp [Ea])).setE (by simp [intE])).setE (by simp [ghostE])

theorem mutNames_nil : mutNames K4 [0] = [] := by
  simp [mutNames, argNames, argE, nameDeps, Entry.vdeps, Mode.ownSlot, K4, K2, K1, Ea, setE, upd]

theorem callPost_eq : callPost K4 wrap [0] = setE (kill .replace false 0 K4) 0 { Ea with live := false } := by
  simp only [callPost, callPostAux, wrap, mutNames_nil, killNames, List.foldr]
  simp [argE, K4, K2, K1, setE, upd, Ea]

theorem wrap_not_thru : ¬ ThruFn P 0 := by
  intro h
  cases h with
  | here hf hb => simp [P] at hf; subst hf; simp [wrap, Stmt.hasThru] at hb
  | call hf hg _ => simp [P] at hf; subst hf; simp [wrap, Stmt.calls] at hg

/-- The call: `a` is handed over `sink`. -/
theorem call_ok : CallT P K4 [] 0 [0] Ew (callPost K4 wrap [0]) := by
  refine ⟨wrap, rfl, rfl, ?_, ?_, CallDtorSafe.of_none (fun v E hE => (K4_noRootb v E hE).2) _ _,
    callRes_eq.symm, rfl, fun h => absurd h wrap_not_thru, ThruCallOK.nil rfl⟩
  · intro i hi
    rcases i with _ | i
    · refine ⟨Ea, by simp [K4, K2, K1, setE, upd], rfl, ⟨rfl, rfl, rfl⟩, fun _ => ?_,
        fun _ => K4_noRootb.noPin _⟩
      refine ⟨by simp, by simp [Ea, roots, memDeps, Entry.vdeps, Mode.ownSlot],
        fun _ => by simp [Ea, roots, Entry.vdeps, Mode.ownSlot],
        (fun _ h => by simp [wrap] at h), fun j hj hji => ?_⟩
      rcases j with _ | j
      · exact absurd rfl hji
      · simp [wrap] at hj
    · simp [wrap] at hi
  · intro d hd; rw [mutNames_nil] at hd; cases hd

/-- **`letcallk` keeps `s`**: `wrap` keeps its parameter, and `s` is the
    ghost's view of `a`, viewed by nothing. -/
theorem kept : KeptCall P K4 [] 3 0 [0] 0 .int 2 := by
  refine ⟨wrap, rfl, rfl, rfl, rfl, by simp [wrap], rfl, by simp [K4, setE, upd], by simp, by decide,
    by simp, fun v E hv => ?_⟩
  simp only [K4, K2, K1, setE, upd] at hv
  split at hv
  · cases hv; simp [ghostE, roots, Entry.vdeps, Mode.ownSlot]
  split at hv
  · cases hv; simp [intE, roots, Entry.vdeps, Mode.ownSlot]
  split at hv
  · cases hv; simp [Ea, roots, Entry.vdeps, Mode.ownSlot]
  · cases hv

/-- After the call, as `letcallk` has it. -/
def K5 : Ctx := upd (setE (callPost K4 wrap [0]) 3 Ew) 2 (some (ghostE .int 3))

theorem K5_noRootb : NoRootb K5 := by
  intro v E hv
  simp only [K5, upd] at hv
  split at hv
  · cases hv; simp [ghostE]
  · rw [callPost_eq] at hv
    exact ((K4_noRootb.kill _ _ _).setE (by simp [Ea])).setE (by simp [Ew]) v E hv

/-- **The program is typed**, with the call by `StmtT.letcallk`. -/
theorem main_typed : ∃ Δ, StmtT P .none (fun _ => none) [] main Δ := by
  have hK1 : NoRootb K1 := noRootb_empty.setE (by simp [Ea])
  have hK2 : NoRootb K2 := hK1.setE (by simp [intE])
  have hK6 : NoRootb (setE K5 4 intE) := K5_noRootb.setE (by simp [intE])
  -- the read `slice_at s 0`, through the kept view
  have hsat : RhsT K5 [] (.sat 2 (.lit 0)) intE K5 :=
    RhsT.sat (f := false) (show K5 2 = some (ghostE .int 3) by simp [K5, upd]) rfl rfl ExprT.lit (fun h => by cases h)
  have h4 := StmtT.letv (P := P) (ξ := (Exits.none).under 3) (F := []) (x := 4) (s := .skip) rfl
    (by simp only [K5, callPost_eq]; simp [setE, upd, kill, K4, K2, K1]) (by simp) hsat StmtT.skip
    (hK6.endOK _) (fun h => by simp [intE] at h)
  -- `: W w ( wrap a )`, keeping `s`
  have hc := StmtT.letcallk (P := P) (ξ := .none) (F := []) (x := 3) (f := 0) (args := [0]) (Γ := K4)
    (E := Ew) (j := 0) (u := .int) (sv := 2) rfl (by simp [K4, K2, K1, setE, upd]) (by simp) call_ok kept
    h4 ((hK6.exitScope 4).endOK _) (fun d hd => by rw [mutNames_nil] at hd; cases hd)
  -- `slice_from_vec a`: a fresh view of an owner's buffer
  have hview : RhsT K2 [] (.view 0) (ghostE .int 0) K2 :=
    RhsT.view (E := Ea) (t := .int) (f := true) (h := true) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], by simp [Ea, Mode.frame]⟩)
      (fun _ => ⟨Ea, by simp [K2, K1, setE, upd], Or.inl ⟨rfl, rfl⟩⟩)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview hc.ofNone
    (((hK6.exitScope 4).exitScope 3).endOK _)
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
    ((((hK6.exitScope 4).exitScope 3).exitScope 2).endOK _)
  exact ⟨_, StmtT.letv (P := P) (ξ := .none) (F := []) (x := 0) (r := .new .int) (Γ := fun _ => none)
    (Γ1 := fun _ => none) rfl rfl (by simp) (RhsT.new rfl) h1.ofNone
    (((((hK6.exitScope 4).exitScope 3).exitScope 2).exitScope 1).endOK _)⟩

/-- **Every run of it is safe**: the read through the kept view never gets
    stuck. -/
theorem main_safe {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem 5) main (.ok m' s')) :
    ¬ Stuck P m' s' := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact memory_safe prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

/-- **... and leaks nothing**: when it finishes, the buffer `w` owns has been
    freed and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 5) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.SinkKeepSwapWitness
