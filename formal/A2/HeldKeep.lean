module

public import A2.SinkKeepWitness

@[expose] public section

/-! AGORA-1181: a library constructor that holds its argument whole, by its
declared summary, is a kept call.

`box_new` and `rc_new` are raw code (B). nurlc reads them by their declared
summaries (`eng_prim`): the one parameter is consumed (`0`) and the result
holds it whole (`* 0 - held`). A caller's view of a `Vec` handed to one is
kept, a view of the result now (AGORA-869).

A2 reads such a summary as a function of the program (`heldFn u`): a `sink`
parameter handed back whole, `= r v`, typed by `StmtT.assignm`. In A2 a
`Box (Vec u)` and an `Rc (Vec u)` made by the constructor are the `Vec` they
hold: the handle's block is the library's (B), and the value in it is the
argument's tree, moved whole, with its buffer where it was. B proves that
of the raw code (`B.boxNew_keeps`, `B.srcNew_keeps`): the new block holds
the value whole and no other block changes.

So `heldFn u` keeps its parameter (`held_keeps`, `KeepOK`), is well typed
(`held_ok`, `FnOK`), and a call of it is typed by `StmtT.letcallk`, which
keeps the caller's view of the argument (AGORA-1174): A2's kept call accepts
the summarised callee as it is, with no rule of its own. The witness is the
probe `tools/fuzz/holes/view_of_a_vec_moved_into_box_new_read_after_runs_clean.nu`:

```
: ( Vec i ) a ( vec_new [i] )
( vec_push [i] a 5 )
: ( Slice i ) s ( slice_from_vec [i] a )
: ( Box ( Vec i ) ) b ( box_new [( Vec i )] a )
^ - ( slice_at [i] s 0 ) 5
```

typed (`main_typed`), safe (`main_safe`) and, finished, leak-free
(`main_no_leak`), by the crown theorems. -/

namespace A2.HeldKeep
open A2
open A2.DynCell (NoRootb noRootb_empty)

/-- The summarised constructor: `v` is 0, the result slot 1. -/
def heldFn (u : Ty) : Fn where
  params := [(.sink, .vec u)]
  resTy := .vec u
  resOwn := true
  lends := []
  rholds := []
  outHolds := []
  body := .assign 1 (.var 0)
  nvars := 2
  keeps := [0]

section
variable {u : Ty}

/-- What the element type must be: no closure, no view, no destructor
    value, and a type A2 admits. -/
structure ElemOK (u : Ty) : Prop where
  fn : u.hasFn = false
  view : u.holdsView = false
  dtor : u.holdsDtor = false
  ok : (Ty.vec u).ok = true

/-- The parameter, owned. -/
def Ea (u : Ty) : Entry := ⟨.vec u, .own, true, [], [], false, false, false, false⟩
/-- The result slot, empty. -/
def Er (u : Ty) : Entry := ⟨.vec u, .own, false, [], [], false, false, false, false⟩

/-- The body, from any context that binds the parameter and the result slot
    as the signature does, beside bindings that view the parameter only. -/
theorem held_body (P : Prog) (hu : ElemOK u) {Γ0 : Ctx} (h0 : Γ0 0 = some (Ea u)) (h1 : Γ0 1 = some (Er u))
    (hnr : NoRootb Γ0) (hdeps : ∀ v E, Γ0 v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view) :
    StmtT P .none Γ0 [] (heldFn u).body (keepCtx [0] 1 Γ0 (Ea u) (.vec u) []) := by
  have hys : MoveOK Γ0 [] [0] := fun w hw => by
    rw [List.mem_singleton] at hw; subst hw
    refine ⟨Ea u, h0, rfl, rfl, by simp [Ea, Ty.owning], by simp [Ea, Ty.holdsDtor, hu.dtor], by simp,
      hnr.endOK 0, (fun v E hv _ d hd hn => by rw [(hdeps v E hv d hd).2] at hn; cases hn), by own_free⟩
  exact StmtT.assignm (P := P) (ξ := .none) (F := []) (x := 1) (y := 0) (Ex := Er u) (Ey := Ea u)
    h1 rfl rfl (by simp) rfl rfl rfl
    (fun v E hv _ hm => by
      obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hm
      rw [(hdeps v E hv d hd).1] at hdr; cases hdr)
    (hnr.endOK 1) h0 hys (KeepH.nil _ _)

/-- The signature binds the parameter and the result slot, nothing else. -/
theorem sig_eq (hu : ElemOK u) :
    sigCtx (heldFn u) = fun v => if v = 0 then some (Ea u) else if v = 1 then some (Er u) else none := by
  rw [sigCtx_noRegion (by simp [heldFn, regioned, Ty.holdsView, hu.view]) rfl]
  funext v
  rcases Nat.lt_trichotomy v 1 with h | rfl | h
  · have : v = 0 := by omega
    subst this; simp [heldFn, paramE, Ea, Ty.hasFn, hu.fn]
  · simp [heldFn, Er, resMode]
  · have h0 : v ≠ 0 := by omega
    have h1 : v ≠ 1 := by omega
    simp [heldFn, h0, h1, Nat.not_lt.mpr (Nat.le_of_lt h)]

theorem sig_noRootb (hu : ElemOK u) : NoRootb (sigCtx (heldFn u)) := by
  rw [sig_eq hu]; intro v E hv
  dsimp only at hv
  split at hv
  · cases hv; simp [Ea]
  · split at hv
    · cases hv; simp [Er]
    · cases hv

theorem sigK_eq : sigCtxK (heldFn u) 0 u = upd (sigCtx (heldFn u)) 3 (some (ghostE u 0)) := rfl

theorem sigK_noRootb (hu : ElemOK u) : NoRootb (sigCtxK (heldFn u) 0 u) := by
  rw [sigK_eq]; intro v E hv
  simp only [upd] at hv
  split at hv
  · cases hv; simp [ghostE]
  · exact sig_noRootb hu v E hv

theorem sig_deps (hu : ElemOK u) :
    ∀ v E, sigCtx (heldFn u) v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view := by
  intro v E hv d hd
  rw [sig_eq hu] at hv
  dsimp only at hv
  split at hv
  · cases hv; simp [Ea, Entry.vdeps, Mode.ownSlot] at hd
  · split at hv
    · cases hv; simp [Er, Entry.vdeps, Mode.ownSlot] at hd
    · cases hv

theorem sigK_deps (hu : ElemOK u) :
    ∀ v E, sigCtxK (heldFn u) 0 u v = some E → ∀ d ∈ E.vdeps, d.root = 0 ∧ d.kind = .view := by
  rw [sigK_eq]; intro v E hv d hd
  simp only [upd] at hv
  split at hv
  · cases hv; simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; exact ⟨rfl, rfl⟩
  · exact sig_deps hu v E hv d hd

/-- Where the body ends. -/
def D (u : Ty) (Γ0 : Ctx) : Ctx := keepCtx [0] 1 Γ0 (Ea u) (.vec u) []

theorem D_noRootb (hu : ElemOK u) {Γ0 : Ctx} (h : NoRootb Γ0) : NoRootb (D u Γ0) :=
  MoveKeepWitness.noRootb_keep h _ [] (by simp [Ty.dtorViews_of_holdsDtor hu.dtor])

theorem D_res (Γ0 : Ctx) : D u Γ0 1 = some (keepE (Ea u) (.vec u) []) := by
  simp only [D, keepCtx_x]

theorem keepE_eq (hu : ElemOK u) : keepE (Ea u) (.vec u) [] = Ea u := by
  have h1 : (Ty.vec u).dtorViews = false := Ty.dtorViews_of_holdsDtor (by simp [Ty.holdsDtor, hu.dtor])
  simp [keepE, Ea, h1]

/-- The end `FnOK` and `KeepOK` ask of the result and the parameters. -/
theorem D_end (hu : ElemOK u) {Γ0 : Ctx} (h : NoRootb Γ0) :
    (∀ v E, D u Γ0 v = some E → E.dtor = false ∧ E.dbind = false) ∧
    (∃ Er, D u Γ0 (heldFn u).params.length = some Er ∧ Er.live = true ∧ Er.ty = (heldFn u).resTy ∧
      Er.mode = resMode (heldFn u) ∧
      (∀ d ∈ Er.path, isResRegion (heldFn u) d.root ∨ (d.root, d.kind) ∈ (heldFn u).lends) ∧
      (∀ d ∈ Er.held, isResRegion (heldFn u) d.root ∨ (d.root, d.kind) ∈ (heldFn u).rholds) ∧
      ((heldFn u).resOwn = true → (heldFn u).resTy.holdsView = false → Er.held = [])) ∧
    (∀ i (h : i < (heldFn u).params.length) b, (heldFn u).params[i].1 = .inout b →
      ∃ Ei, D u Γ0 i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isRegionIdx (heldFn u) d.root ∨ (i, d.root, d.kind) ∈ (heldFn u).outHolds) ∧
        ((heldFn u).params[i].2.holdsView = false → Ei.held = [])) := by
  refine ⟨fun v E hv => ⟨(D_noRootb hu h v E hv).2.1, (D_noRootb hu h v E hv).2.2⟩,
    ⟨_, D_res Γ0, ?_⟩, fun i hi b hb => ?_⟩
  · rw [keepE_eq hu]
    exact ⟨rfl, rfl, by simp [resMode, heldFn, Ea], by simp [Ea], by simp [Ea], fun _ _ => by simp [Ea]⟩
  · simp [heldFn] at hi; subst hi; simp [heldFn] at hb

theorem D_ghost (Γ0 : Ctx) (h3 : Γ0 3 = some (ghostE u 0)) :
    D u Γ0 3 = some ((ghostE u 0).moveAllL [0] 1) := by
  simp only [D]
  rw [keepCtx_ne (by decide) (by decide)]
  simp [h3]

/-- **The summarised constructor keeps its parameter**: beside the ghost view
    of `v`, its body ends with the ghost viewing the result slot only. -/
theorem held_keeps (P : Prog) (hu : ElemOK u) : KeepOK P (heldFn u) 0 := by
  have h0 : sigCtxK (heldFn u) 0 u 0 = some (Ea u) := by rw [sigK_eq]; simp [upd, sig_eq hu]
  have h1 : sigCtxK (heldFn u) 0 u 1 = some (Er u) := by rw [sigK_eq]; simp [upd, sig_eq hu]
  have h3 : sigCtxK (heldFn u) 0 u 3 = some (ghostE u 0) := by rw [sigK_eq]; simp [upd]
  refine ⟨by simp [heldFn], u, rfl, D u (sigCtxK (heldFn u) 0 u),
    held_body P hu h0 h1 (sigK_noRootb hu) (sigK_deps hu), (D_end hu (sigK_noRootb hu)).1,
    (D_end hu (sigK_noRootb hu)).2.1, (D_end hu (sigK_noRootb hu)).2.2, ?_⟩
  rw [show keepIdx (heldFn u) 0 = 3 from rfl, D_ghost _ h3]
  simp [ghostE, Entry.moveAllL, rootToL, Dep.moveToL, Kind.isName, heldFn]

/-- **The summarised constructor is well typed.** -/
theorem held_ok (P : Prog) (hu : ElemOK u) : FnOK P (heldFn u) := by
  have h0 : sigCtx (heldFn u) 0 = some (Ea u) := by rw [sig_eq hu]; simp
  have h1 : sigCtx (heldFn u) 1 = some (Er u) := by rw [sig_eq hu]; simp
  refine ⟨rfl, by simp [heldFn], by simp [heldFn, Stmt.vars, Rhs.vars], by simpa [heldFn] using hu.ok, fun j hj => ?_,
    by simp [heldFn, Ty.owning], ?_, by simp [heldFn], by simp [heldFn], by simp [heldFn], by simp [heldFn],
    by simp [heldFn], ?_, D u (sigCtx (heldFn u)),
    held_body P hu h0 h1 (sig_noRootb hu) (sig_deps hu), (D_end hu (sig_noRootb hu)).1,
    by simpa only [isOutRegion_nil (show (heldFn u).thruOn = [] from rfl)] using (D_end hu (sig_noRootb hu)).2.1,
    by simpa only [isOutRegion_nil (show (heldFn u).thruOn = [] from rfl)] using (D_end hu (sig_noRootb hu)).2.2,
    fun _ hp => by cases hp⟩
  · simp [heldFn] at hj; subst hj; exact held_keeps P hu
  · intro pt hpt; simp [heldFn] at hpt; subst hpt; simp [Ty.owning, hu.ok]
  · refine ⟨fun i hi hs hd => ?_, fun i hi b hb _ => ?_, fun _ hd => ?_⟩
    · simp [heldFn] at hi; subst hi; simp [heldFn, Ty.holdsDtor, hu.dtor] at hd
    · simp [heldFn] at hi; subst hi; simp [heldFn] at hb
    · simp [heldFn, Ty.holdsDtor, hu.dtor] at hd

end

/-! ### The caller: `box_new` of a `Vec` whose buffer `s` views -/

/-- The element type: integers. -/
theorem int_ok : ElemOK .int := ⟨rfl, rfl, rfl, rfl⟩

/-- The program: `box_new [( Vec i )]` by its summary. -/
def P : Prog := [heldFn .int]

theorem prog_ok : ProgOK P := by
  intro fn hfn
  simp only [P, List.mem_cons, List.mem_nil_iff, or_false] at hfn
  subst hfn; exact held_ok P int_ok

theorem prog_codes : ProgCodes P := by
  intro fn hfn
  simp only [P, List.mem_cons, List.mem_nil_iff, or_false] at hfn
  subst hfn; simp [heldFn, Stmt.codesOK, Rhs.codeOK]

/-- `a` is 0, the number 5 is 1, `s` is 2, `b` is 3, the element read 4. -/
def main : Stmt :=
  .letv 0 (.new .int) (.letv 1 (.expr (.lit 5)) (.seq (.push 0 1)
    (.letv 2 (.view 0) (.letcall 3 0 [0] (.letv 4 (.sat 2 (.lit 0)) .skip)))))

def K1 : Ctx := setE (fun _ => none) 0 (Ea .int)
def K2 : Ctx := setE K1 1 intE
/-- `s`: a fresh view of `a`'s buffer, as the callee's ghost stands for it. -/
def K4 : Ctx := setE K2 2 (ghostE .int 0)

/-- The result: the box, which is the `Vec` it holds, owned. -/
def Eb : Entry := Ea .int

theorem callRes_eq : callRes K4 (heldFn .int) [0] = Eb := by
  simp [callRes, heldFn, argE, K4, K2, K1, setE, upd, heldOfRes_eq, resArgs, resArgsAux, Ty.isText, Fn.resFree, argMem, coarseMem, compAll, comp, memDeps,
    argNames, nameDeps, Entry.vdeps, Mode.ownSlot, ownHeld, resMode, Eb, Ea]

theorem K4_noRootb : NoRootb K4 :=
  ((noRootb_empty.setE (by simp [Ea])).setE (by simp [intE])).setE (by simp [ghostE])

theorem mutNames_nil : mutNames K4 [0] = [] := by
  simp [mutNames, argNames, argE, nameDeps, Entry.vdeps, Mode.ownSlot, K4, K2, K1, Ea, setE, upd]

theorem callPost_eq :
    callPost K4 (heldFn .int) [0] = setE (kill .replace false 0 K4) 0 { Ea .int with live := false } := by
  simp only [callPost, callPostAux, heldFn, mutNames_nil, killNames, List.foldr]
  simp [argE, K4, K2, K1, setE, upd, Ea]

theorem held_not_thru : ¬ ThruFn P 0 := by
  intro h
  cases h with
  | here hf hb => simp [P] at hf; subst hf; simp [heldFn, Stmt.hasThru] at hb
  | call hf hg _ => simp [P] at hf; subst hf; simp [heldFn, Stmt.calls] at hg

/-- The call: `a` is handed over `sink`. -/
theorem call_ok : CallT P K4 [] 0 [0] Eb (callPost K4 (heldFn .int) [0]) := by
  refine ⟨heldFn .int, rfl, rfl, ?_, ?_, CallDtorSafe.of_none (fun v E hE => (K4_noRootb v E hE).2) _ _,
    callRes_eq.symm, rfl, fun h => absurd h held_not_thru, ThruCallOK.nil rfl⟩
  · intro i hi
    rcases i with _ | i
    · refine ⟨Ea .int, by simp [K4, K2, K1, setE, upd], rfl, ⟨rfl, rfl, rfl⟩, fun _ => ?_,
        fun _ => K4_noRootb.noPin _⟩
      refine ⟨by simp, by simp [Ea, roots, memDeps, Entry.vdeps, Mode.ownSlot],
        fun _ => by simp [Ea, roots, Entry.vdeps, Mode.ownSlot],
        (fun _ h => by simp [heldFn] at h), fun j hj hji => ?_⟩
      rcases j with _ | j
      · exact absurd rfl hji
      · simp [heldFn] at hj
    · simp [heldFn] at hi
  · intro d hd; rw [mutNames_nil] at hd; cases hd

/-- **`letcallk` keeps `s`**: the constructor keeps its parameter, and `s`
    is the ghost's view of `a`, viewed by nothing. -/
theorem kept : KeptCall P K4 [] 3 0 [0] 0 .int 2 := by
  refine ⟨heldFn .int, rfl, rfl, rfl, rfl, by simp [heldFn], rfl, by simp [K4, setE, upd], by simp, by decide,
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
def K5 : Ctx := upd (setE (callPost K4 (heldFn .int) [0]) 3 Eb) 2 (some (ghostE .int 3))

theorem K5_noRootb : NoRootb K5 := by
  intro v E hv
  simp only [K5, upd] at hv
  split at hv
  · cases hv; simp [ghostE]
  · rw [callPost_eq] at hv
    exact ((K4_noRootb.kill _ _ _).setE (by simp [Ea])).setE (by simp [Eb, Ea]) v E hv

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
  -- `: b ( box_new a )`, keeping `s`
  have hc := StmtT.letcallk (P := P) (ξ := .none) (F := []) (x := 3) (f := 0) (args := [0]) (Γ := K4)
    (E := Eb) (j := 0) (u := .int) (sv := 2) rfl (by simp [K4, K2, K1, setE, upd]) (by simp) call_ok kept
    h4 ((hK6.exitScope 4).endOK _) (fun d hd => by rw [mutNames_nil] at hd; cases hd)
  -- `slice_from_vec a`: a fresh view of an owner's buffer
  have hview : RhsT K2 [] (.view 0) (ghostE .int 0) K2 :=
    RhsT.view (E := Ea .int) (t := .int) (f := true) (h := true) (by simp [K2, K1, setE, upd]) rfl rfl rfl
      (fun _ => ⟨Ea .int, by simp [K2, K1, setE, upd], by simp [Ea, Mode.frame]⟩)
      (fun _ => ⟨Ea .int, by simp [K2, K1, setE, upd], Or.inl ⟨rfl, rfl⟩⟩)
  have h2 := StmtT.letv (P := P) (ξ := .none) (F := []) (x := 2) (Γ := K2) (Γ1 := K2) rfl
    (by simp [K2, K1, setE, upd]) (by simp) hview hc.ofNone
    (((hK6.exitScope 4).exitScope 3).endOK _)
  -- `vec_push a 5`: the element is a number, so the context is as it was
  have hpush := StmtT.push (P := P) (ξ := .none) (F := []) (Γ := K2) (Γ1 := K2) (x := 0) (y := 1)
    (Ex := Ea .int) (Ey := intE) (Ex1 := Ea .int) (t := .int) (D := [])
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

/-- **... and leaks nothing**: when it finishes, the buffer the box holds has
    been freed and no block is left. -/
theorem main_no_leak {m' : Mem} (hr : Steps P (emptyMem 5) main (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Δ, ht⟩ := main_typed
  exact no_leak_end prog_ok prog_codes ht rfl (by simp [main, Stmt.codesOK, Rhs.codeOK]) (by decide) hr

end A2.HeldKeep
