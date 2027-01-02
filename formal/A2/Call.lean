module

public import A2.Rename
public import A2.Preservation

@[expose] public section

/-! A2 — the call step.

A call binds its parameters and runs the callee's body, renamed apart, inside
their scopes (`callStmt`).  The context it runs in is the caller's view of the
callee's own starting context (`RSetup.canon`): the renaming lemma types the
body there, and the summary the callee was checked against says what the
parameters' exits leave. -/

namespace A2

theorem DomTy.exitScope_fresh {Γ Γ1 Δ : Ctx} {x : Var} {E : Entry} (hx : Γ x = none)
    (h1 : DomTy Γ Γ1) (h2 : DomTy (A2.setE Γ1 x E) Δ) : DomTy Γ (A2.exitScope x Δ) := by
  refine ⟨fun y => ?_, fun y E' hy => ?_⟩
  · by_cases hyx : y = x
    · subst hyx; simp [A2.exitScope, hx]
    · simp only [A2.exitScope, upd_ne _ _ hyx, kill_dom]
      rw [h2.1 y]; simp only [A2.setE, upd_ne _ _ hyx]; exact h1.1 y
  · have hyx : y ≠ x := fun e => by subst e; simp [A2.exitScope] at hy
    simp only [A2.exitScope, upd_ne _ _ hyx] at hy
    obtain ⟨E1, h1', hm1, _⟩ := kill_cmode hy
    simp only [A2.kill, h1', Option.map_some, Option.some.injEq] at hy; subst hy
    obtain ⟨E2, h2', hm2, ht2⟩ := h2.2 y E1 h1'
    simp only [A2.setE, upd_ne _ _ hyx] at h2'
    obtain ⟨E3, h3, hm3, ht3⟩ := h1.2 y E2 h2'
    exact ⟨E3, h3, by rw [killE_mode, hm2, hm3], by rw [killE_ty, ht2, ht3]⟩

/-- Source code keeps every binding's mode and type, and binds nothing new. -/
theorem StmtT.domTy {P : Prog} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : s.src = true → DomTy Γ Δ := by
  induction ht with
  | skip => exact fun _ => DomTy.refl _
  | seq _ _ _ iha ihb =>
    intro hs; simp only [Stmt.src, Bool.and_eq_true] at hs; exact (iha hs.1).trans (ihb hs.2)
  | letv hks hx _ hr _ _ _ ih => exact fun _ => DomTy.exitScope_fresh hx hr.domTy (ih hks)
  | letu hks hx _ _ _ _ _ _ ih => exact fun _ => DomTy.exitScope_fresh hx (DomTy.refl _) (ih hks)
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw hks hx _ _ _ _ _ _ _ hsw _ _ ih =>
    intro _
    have hm : DomTy Γ (A2.keepPre (y :: zs) x Γ) := ⟨fun v => by unfold A2.keepPre; split <;> simp,
      fun v E hv => by
        rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩ <;> exact ⟨E0, h0, rfl, rfl⟩⟩
    exact DomTy.exitScope_fresh hx hm (ih hks)
  | @letki _ Γ Δ F x y k Ey a b hks hx _ _ _ _ _ _ _ _ _ ih =>
    intro _
    have hm : DomTy Γ (A2.keepPre [y] x Γ) := ⟨fun v => by unfold A2.keepPre; split <;> simp,
      fun v E hv => by
        rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩ <;> exact ⟨E0, h0, rfl, rfl⟩⟩
    exact DomTy.exitScope_fresh hx hm (ih hks)
  | @letks _ Γ Δ F x y z k Ey Ez u sw hks hx _ _ _ _ _ _ _ _ _ ih =>
    intro _
    have hm : DomTy Γ (A2.keepPre [y] x Γ) := ⟨fun v => by unfold A2.keepPre; split <;> simp,
      fun v E hv => by
        rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩ <;> exact ⟨E0, h0, rfl, rfl⟩⟩
    exact DomTy.exitScope_fresh hx hm (ih hks)
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw hks hx _ _ _ _ _ _ _ hsw _ _ _ _ _ _ ih =>
    intro _
    have hm : DomTy Γ (A2.keepPre (y :: zs) x Γ) := ⟨fun v => by unfold A2.keepPre; split <;> simp,
      fun v E hv => by
        rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩ <;> exact ⟨E0, h0, rfl, rfl⟩⟩
    exact DomTy.exitScope_fresh hx hm (ih hks)
  | @letak _ Γ Δ F x y k Ey t hks hx _ _ _ _ _ _ _ _ _ ih =>
    intro _
    have hm : DomTy Γ (A2.arcPre y x Γ) := ⟨fun v => by unfold A2.arcPre; split <;> simp,
      fun v E hv => by
        unfold A2.arcPre at hv; split at hv <;> obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv <;>
          exact ⟨E0, h0, by simp, by simp⟩⟩
    exact DomTy.exitScope_fresh hx hm (ih hks)
  | withLock hks hx _ _ _ _ _ _ _ _ _ _ ih => exact fun _ => DomTy.exitScope_fresh hx (DomTy.refl _) (ih hks)
  | withElem hks hx _ _ _ _ _ _ hr _ _ _ _ _ _ ihs ihp =>
    exact fun _ => DomTy.exitScope_fresh hx (((DomTy.refl _).kill _ _ _).trans hr.domTy)
      ((ihs hks).trans (ihp rfl))
  | letd hks hx _ hr _ _ _ _ _ _ _ _ _ ih => exact fun _ => DomTy.exitScope_fresh hx hr.domTy (ih hks)
  | letcall hks hx _ hc _ _ _ _ ih => exact fun _ => DomTy.exitScope_fresh hx hc.domTy (ih hks)
  | @letcallk _ Γ Γ1 Δ F x f args k E j u sv hks hx _ hc hk _ _ _ ih =>
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    exact fun _ => DomTy.exitScope_fresh hx hc.domTy (((DomTy.refl _).setE
      ⟨{ ghostE u (args.getD j 0) with live := l }, by simp [A2.setE, upd_ne _ _ hk.get.2.1, hl],
        by simp [ghostE], by simp [ghostE]⟩).trans (ih hks))
  | letrec hks hx _ _ _ _ _ hc _ _ ih => exact fun _ => DomTy.exitScope_fresh hx hc.domTy (ih hks)
  | callc hks hx _ _ _ _ _ _ _ hcT _ _ _ _ _ ih => exact fun _ => DomTy.exitScope_fresh hx hcT.domTy (ih hks)
  | callcE hks hx _ _ _ _ _ _ _ _ _ _ _ _ _ hcT _ _ _ _ _ _ ih =>
    exact fun _ => DomTy.exitScope_fresh hx (((DomTy.refl _).kill _ _ _).trans hcT.domTy)
      (((DomTy.refl _).kill _ _ _).trans (ih hks))
  | @unpair _ Γ Δ F y x z k E a b hks hy _ _ _ _ hx hz hxz _ _ _ _ _ _ _ _ _ _ ih =>
    intro _
    have hxy : x ≠ y := fun e => by rw [e, hy] at hx; cases hx
    have hzy : z ≠ y := fun e => by rw [e, hy] at hz; cases hz
    have h1 : DomTy Γ (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) :=
      ((DomTy.refl Γ).kill .replace false y).setE ⟨E, hy, rfl, rfl⟩
    refine DomTy.exitScope_fresh hx h1 (DomTy.exitScope_fresh ?_ (DomTy.refl _) (ih hks))
    simp [A2.setE, upd_ne _ _ (Ne.symm hxz), upd_ne _ _ hzy, A2.kill, hz]
  | panic _ _ hdom hm =>
    exact fun _ => ⟨fun v => (hdom v).symm, fun v E hv => by
      obtain ⟨E0, h0, hm0, ht0, _⟩ := hm v E hv; exact ⟨E0, h0, hm0, ht0⟩⟩
  | catchR => intro hs; simp [Stmt.src] at hs
  | scopeD => intro hs; simp [Stmt.src] at hs
  | scopeL => intro hs; simp [Stmt.src] at hs
  | scope => intro hs; simp [Stmt.src] at hs
  | give => intro hs; simp [Stmt.src] at hs
  | rbind => intro hs; simp [Stmt.src] at hs
  | frozen => intro hs; simp [Stmt.src] at hs
  | @assign _ Γ Γ1 F x r Ex E hx _ _ hr hty _ _ _ =>
    intro _
    exact (hr.domTy.kill _ _ _).setE ⟨Ex, hx, rfl, by simp [hty]⟩
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx _ hxm _ hxt =>
    intro _
    have hm : DomTy Γ (A2.keepPre (y :: zs) x Γ) := ⟨fun v => by unfold A2.keepPre; split <;> simp,
      fun v E hv => by
        rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩ <;> exact ⟨E0, h0, rfl, rfl⟩⟩
    exact hm.setE ⟨Ex, hx, by simp [keepE, hxm], by simp [keepE, hxt]⟩
  | @assignm _ Γ F x y Ex Ey hx _ hxm _ hxt =>
    intro _
    have hm : DomTy Γ (A2.keepPre ([y]) x Γ) := ⟨fun v => by unfold A2.keepPre; split <;> simp,
      fun v E hv => by
        rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩ <;> exact ⟨E0, h0, rfl, rfl⟩⟩
    exact hm.setE ⟨Ex, hx, by simp [keepE, hxm], by simp [keepE, hxt]⟩
  | ite _ _ _ _ _ iha _ => intro _; exact iha (by assumption)
  | «while» => exact fun _ => DomTy.refl _
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D hx _ _ _ _ hy _ _ _ hpa _ hx1 _ =>
    intro _
    obtain ⟨E0, h0, hm0, ht0⟩ := (hpa.domTy hy).2 x Ex1 hx1
    exact ((hpa.domTy hy).kill _ _ _).setE ⟨E0, h0, by simpa using hm0, by simpa using ht0⟩
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ _ _ _ _ _ _ harg _ hx1 _ _ =>
    intro _
    obtain ⟨E0, h0, hm0, ht0⟩ := harg.domTy.2 x Ex1 hx1
    exact (harg.domTy.killNames (thruDeps op Γ1 Ex.ty Ex1.path)).setE ⟨E0, h0, hm0, ht0⟩
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ _ _ _ _ _ _ _ harg _ hx1 _ _ _ _ =>
    intro _
    obtain ⟨E0, h0, hm0, ht0⟩ := harg.domTy.2 x Ex1 hx1
    exact ((harg.domTy.killHv (thruKills op Γ1 Ex.ty Ex1.path)).holdOn _ _).setE ⟨E0, h0, hm0, ht0⟩
  | @takeB _ Γ Δ F x y i k Ex t hks hy _ hx _ _ _ _ _ _ _ _ _ _ ih =>
    exact fun _ => DomTy.exitScope_fresh hy (((DomTy.refl Γ).killNames
      (thruDeps (.trunc i) Γ Ex.ty Ex.path)).setE ⟨Ex, hx, rfl, rfl⟩) (ih hks)
  | @takeBV _ Γ Δ F x y i k Ex t hks hy _ hx _ _ _ _ _ _ _ _ _ _ _ _ ih =>
    exact fun _ => DomTy.exitScope_fresh hy ((((DomTy.refl Γ).killHv
      (thruKills (.trunc i) Γ Ex.ty Ex.path)).holdOn _ _).setE ⟨Ex, hx, rfl, rfl⟩) (ih hks)
  | @free _ Γ F x E t hx _ _ _ _ _ => exact fun _ => ((DomTy.refl Γ).kill _ _ _).setE ⟨E, hx, rfl, rfl⟩
  | insert _ _ _ _ ih => exact fun _ => ih rfl
  | sub hw _ ho ih =>
    intro hs
    have h0 := (DomTy.weaker hw).trans (ih hs)
    rcases ho with rfl | hwo
    · exact h0
    · exact h0.trans (DomTy.weaker hwo)

  | exit _ _ _ hdom hm =>
    exact fun _ => ⟨fun v => (hdom v).symm, fun v E hv => by
      obtain ⟨E0, h0, hm0, ht0, _⟩ := hm v E hv; exact ⟨E0, h0, hm0, ht0⟩⟩
  | loop _ _ _ _ hdom hm =>
    exact fun _ => ⟨fun v => (hdom v).symm, fun v E hv => by
      obtain ⟨E0, h0, hm0, ht0, _⟩ := hm v E hv; exact ⟨E0, h0, hm0, ht0⟩⟩
  | block _ ih => exact ih
/-! ### What the call sets up -/

/-- The dependencies of an integer, or of a dead binding, say nothing; the
    call forgets them.  (A2-drop.2: but not what a binding `letd` made
    views in memory: dead, it may still own its value on a path that did not
    move it, and those views are what its destructor will read.) -/
noncomputable def Entry.clean (E : Entry) : Entry :=
  open Classical in
  if ¬ E.fixed ∧ (E.ty = .int ∨ E.live = false) then
    { E with path := [],
             held := if E.dbind = true ∧ E.mode.ownSlot = true ∧ E.ty ≠ .int then memDeps E.held else [] }
  else E

@[simp] theorem Entry.clean_dtor (E : Entry) : E.clean.dtor = E.dtor := by
  unfold Entry.clean; split <;> rfl

@[simp] theorem Entry.clean_dbind (E : Entry) : E.clean.dbind = E.dbind := by
  unfold Entry.clean; split <;> rfl

/-- What the call keeps of a binding is some of what it had. -/
theorem Entry.clean_vdeps_sub {E : Entry} {d : Dep} (hd : d ∈ E.clean.vdeps) : d ∈ E.vdeps := by
  unfold Entry.clean at hd
  split at hd
  · simp only [Entry.vdeps, ite_self, List.nil_append] at hd
    have hheld : d ∈ E.held := by
      split at hd
      · exact (List.mem_filter.mp hd).1
      · cases hd
    exact List.mem_append_right _ hheld
  · exact hd

/-- ... and all that a binding `letd` made views in memory. -/
theorem Entry.clean_vdeps_mem {E : Entry} (hd : E.dbind = true) (hos : E.mode.ownSlot = true)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hnm : d.kind.isName = false) :
    d ∈ E.clean.held ↔ d ∈ E.held := by
  have hn' : E.ty ≠ .int := by
    rcases hn with h | h
    · exact h
    · rw [h] at hos; cases hos
  unfold Entry.clean
  split
  · simp only [show E.dbind = true ∧ E.mode.ownSlot = true ∧ E.ty ≠ .int from ⟨hd, hos, hn'⟩]
    simp [memDeps, List.mem_filter, hnm, hn']
  · exact Iff.rfl

/-- What an entry of a type holds, as far as the type can: one that holds no
    closure holds nothing by name. In memory first, then by name (AGORA-937
    3d: the order a lent parameter's lift gives back, its region's memory and
    then its argument's names). -/
def typedDeps (t : Ty) (ds : List Dep) : List Dep := if t.hasFn then memDeps ds ++ nameDeps ds else memDeps ds

theorem typedDeps_hasFn {t : Ty} (h : t.hasFn = true) (ds : List Dep) :
    typedDeps t ds = memDeps ds ++ nameDeps ds := by
  simp [typedDeps, h]

/-- ... the same dependencies, reordered. -/
theorem mem_memDeps_nameDeps {ds : List Dep} {d : Dep} : d ∈ memDeps ds ++ nameDeps ds ↔ d ∈ ds := by
  simp only [memDeps, nameDeps, List.mem_append, List.mem_filter]
  cases d.kind.isName <;> simp

theorem typedDeps_noFn {t : Ty} (h : t.hasFn = false) (ds : List Dep) : typedDeps t ds = memDeps ds := by
  simp [typedDeps, h]

theorem typedDeps_sub (t : Ty) (ds : List Dep) : typedDeps t ds ⊆ ds := by
  unfold typedDeps; split
  · exact fun _ hd => mem_memDeps_nameDeps.mp hd
  · exact fun _ hd => (List.mem_filter.mp hd).1

/-- AGORA-374: what a parameter's coarse image holds lies on the roots of
    what it is the image of. -/
theorem typedDeps_coarse {t : Ty} {L : List Dep} {d : Dep} (hd : d ∈ typedDeps t (L.map Dep.coarse)) :
    ∃ d0 ∈ L, d = d0.coarse := by
  obtain ⟨d0, h0, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ hd); exact ⟨d0, h0, rfl⟩

theorem typedDeps_coarse_roots {t : Ty} {L : List Dep} {d : Dep} (hd : d ∈ typedDeps t (L.map Dep.coarse)) :
    d.root ∈ roots L := by
  obtain ⟨d0, h0, rfl⟩ := typedDeps_coarse hd
  show d0.root ∈ L.map (·.root)
  exact List.mem_map_of_mem h0

theorem mem_typedDeps {t : Ty} {ds : List Dep} {d : Dep} (hd : d ∈ typedDeps t ds) :
    d ∈ ds ∧ (d.kind.isName = true → t.hasFn = true) := by
  unfold typedDeps at hd; split at hd
  · exact ⟨mem_memDeps_nameDeps.mp hd, fun _ => by assumption⟩
  · obtain ⟨hd, hn⟩ := List.mem_filter.mp hd
    exact ⟨hd, fun hn' => by simp [hn'] at hn⟩

theorem mem_typedDeps_of {t : Ty} {ds : List Dep} {d : Dep} (hd : d ∈ ds)
    (h : d.kind.isName = true → t.hasFn = true) : d ∈ typedDeps t ds := by
  unfold typedDeps; split
  · exact mem_memDeps_nameDeps.mpr hd
  · rename_i hf
    refine List.mem_filter.mpr ⟨hd, ?_⟩
    cases hn : d.kind.isName
    · rfl
    · exact absurd (h hn) (by simpa using hf)

/-- An `in` parameter, as the caller sees it: a borrow of its argument,
    holding by name only what its type can (a closure, in something). -/
def callPe (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) (v : Var) : Entry :=
  match ps[v]? with
  | some (.inp, _) =>
    if (argE Γ (args.getD v 0)).ty = .int then ⟨.int, .rootb, true, [], [], false, false, false, false⟩
    else ⟨(argE Γ (args.getD v 0)).ty, .rootb, true,
          -- (AGORA-374: the callee sees its argument in the four memory ways)
          typedDeps (argE Γ (args.getD v 0)).ty ((derive (args.getD v 0) (argE Γ (args.getD v 0)) .self).map Dep.coarse),
          typedDeps (argE Γ (args.getD v 0)).ty ((argE Γ (args.getD v 0)).held.map Dep.coarse), false, false, false, false⟩
  | _ => ⟨.int, .rootb, true, [], [], false, false, false, false⟩

/-- The caller's binding of the result, before the result is moved in. -/
def callX (fn : Fn) : Entry := ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩

theorem callX_vdeps (fn : Fn) : (callX fn).vdeps = [] := by
  unfold Entry.vdeps callX; cases (resMode fn).ownSlot <;> rfl

/-- Every caller binding but the `inout` arguments and those written back is
    lent out for the call (at most: the run-time form records this bound) ... -/
def zOf (fn : Fn) (args : List Var) (base : Nat) : List Var :=
  (List.range base).filter (fun v => !(fn.ownArgs args).contains v)

/-- AGORA-1316 (A2/THRU_PARAM_DESIGN.md, stages 3 and 4a): the roots of the
    arguments at the callee's `thru` parameters, which it changes in place:
    each argument, or the owner a borrow of the whole of it reaches
    (`argRootOf`). -/
def thruArgsL (Γ : Ctx) (fn : Fn) (args : List Var) : List Var :=
  fn.thruOn.map fun p => argRootOf Γ (args.getD p 0)

@[simp] theorem thruArgsL_nil {Γ : Ctx} {fn : Fn} {args : List Var} (h : fn.thruOn = []) :
    thruArgsL Γ fn args = [] := by
  simp [thruArgsL, h]

/-- AGORA-937 (3d, route U): the roots a body that changes elements through
    a borrow changes inside, through what the arguments hold views of
    (`CallThruOK`). Where the call passes no views, none, nor where the callee
    has `thru` parameters, whose roots are what it changes (its other regions
    are sealed, `regionS`). -/
def thruW (Γ : Ctx) (fn : Fn) (args : List Var) : List Var :=
  (if fn.body.hasThru && fn.thruOn.isEmpty then callR Γ args else []) ++ thruArgsL Γ fn args

/-- ... and the typing lends all of them but what the closures handed to the
    call may change, and (route U) the roots the callee changes inside. -/
def zN (Γ : Ctx) (fn : Fn) (args : List Var) (base : Nat) : List Var :=
  (zOf fn args base).filter (fun v => !(roots (mutNames Γ args)).contains v && !(thruW Γ fn args).contains v)

theorem zN_sub {Γ : Ctx} {fn : Fn} {args : List Var} {base : Nat} :
    ∀ v ∈ zN Γ fn args base, v ∈ zOf fn args base := fun _ h => (List.mem_filter.mp h).1

theorem mem_zN {Γ : Ctx} {fn : Fn} {args : List Var} {base : Nat} {v : Var} :
    v ∈ zN Γ fn args base ↔
      v ∈ zOf fn args base ∧ v ∉ roots (mutNames Γ args) ∧ v ∉ thruW Γ fn args := by
  simp [zN, List.mem_filter, Bool.and_eq_true, List.contains_eq_mem]

theorem thruW_nil {Γ : Ctx} {fn : Fn} {args : List Var} (h : callR Γ args = []) (ht : fn.thruOn = []) :
    thruW Γ fn args = [] := by
  unfold thruW; split <;> simp [h, ht]


def bndOf (ps : List (PMode × Ty)) (v : Var) : Option (Eff × Bool) :=
  match ps[v]? with
  | some (.inout b, t) => some (b, t.elem.holdsView)
  | _ => none

/-- AGORA-1174: what a call keeps of a caller view, if anything: the kept
    parameter `j`, the element type `u` of its `Vec`, and the caller's view
    `sv` of the argument, which the callee's ghost (`sigCtxK`) stands for. -/
abbrev KeptV := Option (Nat × Ty × Var)

/-- The callee's view of its parameters, with the ghost of a kept view. -/
def sigOf (fn : Fn) : KeptV → Ctx
  | none => sigCtx fn
  | some (j, u, _) => sigCtxK fn j u

/-- AGORA-1316: ... with `thru` parameters (a callee with them keeps no view,
    `ThruCallOK`, so its view is `sigCtxT`). -/
def sigOfT (fn : Fn) : KeptV → Ctx
  | none => sigCtxT fn
  | some (j, u, _) => sigCtxK fn j u

theorem sigOfT_nil {fn : Fn} (h : fn.thruOn = []) (kv : KeptV) : sigOfT fn kv = sigOf fn kv := by
  rcases kv with _ | ⟨j, u, sv⟩
  · simp [sigOfT, sigOf, sigCtxT, h]
  · rfl

/-- The caller view a call keeps: of the argument at `j` and nothing else,
    as the ghost is of `j` (`ghostE`); not lent, not passed, not the
    result's binding, and depended on by no binding. -/
def KeptOK (Γ : Ctx) (F : List Var) (x : Var) (fn : Fn) (args : List Var) : KeptV → Prop
  | none => True
  | some (j, u, sv) => j ∈ fn.keeps ∧ fn.params[j]? = some (.sink, .vec u) ∧
      Γ sv = some (ghostE u (args.getD j 0)) ∧ sv ∉ F ∧ sv ≠ x ∧ sv ∉ args ∧
      ∀ v E, Γ v = some E → sv ∉ roots E.vdeps

/-- AGORA-1174: the call's renaming, the ghost of a kept view to the view. -/
def keptRen (fn : Fn) (args : List Var) (base : Nat) : KeptV → Var → Var
  | none => callRen fn.params args base
  | some (j, _, sv) => fun v => if v = keepIdx fn j then sv else callRen fn.params args base v

/-- ... and what the call lends: all `zN` lends but a kept view. -/
def zNk (Γ : Ctx) (fn : Fn) (args : List Var) (base : Nat) : KeptV → List Var
  | none => zN Γ fn args base
  | some (_, _, sv) => (zN Γ fn args base).filter (· ≠ sv)

theorem mem_Fc_zNk {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV} {v : Var}
    (hv : v ∈ F ++ zN Γ fn args base) (hne : ∀ j u sv, kv = some (j, u, sv) → v ≠ sv) :
    v ∈ F ++ zNk Γ fn args base kv := by
  rcases List.mem_append.mp hv with h1 | h1
  · exact List.mem_append_left _ h1
  · apply List.mem_append_right
    rcases kv with _ | ⟨j, u, sv⟩
    · exact h1
    · exact List.mem_filter.mpr ⟨h1, by simpa using hne j u sv rfl⟩

theorem zNk_sub {Γ : Ctx} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV} {v : Var}
    (h : v ∈ zNk Γ fn args base kv) : v ∈ zN Γ fn args base := by
  match kv with
  | none => exact h
  | some (_, _, _) => exact (List.mem_filter.mp h).1

@[simp] theorem keptRen_none (fn : Fn) (args : List Var) (base : Nat) :
    keptRen fn args base none = callRen fn.params args base := rfl
@[simp] theorem zNk_none (Γ : Ctx) (fn : Fn) (args : List Var) (base : Nat) :
    zNk Γ fn args base none = zN Γ fn args base := rfl
@[simp] theorem sigOf_none (fn : Fn) : sigOf fn none = sigCtx fn := rfl

/-- A borrowed parameter's view of its argument (`callPe`); a `thru`
    parameter is no borrowed parameter in the callee (`sigCtxT`: a borrow of
    its region), and is given the view of nothing (AGORA-1316). -/
def thruPe (Γ : Ctx) (fn : Fn) (args : List Var) (v : Var) : Entry :=
  if fn.thruOn.contains v then ⟨.int, .rootb, true, [], [], false, false, false, false⟩
  else callPe Γ fn.params args v

/-- Without `thru` parameters, `callPe`. -/
theorem thruPe_nil {Γ : Ctx} {fn : Fn} {args : List Var} (ht : fn.thruOn = []) :
    thruPe Γ fn args = callPe Γ fn.params args := by
  funext v; simp [thruPe, ht]

open Classical in
/-- AGORA-1174: a kept view `kv` is the ghost's image (`ρ`): so it is no
    frame binding and the call lends it to nobody (`Fc`). -/
noncomputable def callS (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var)
    (kv : KeptV := none) : RSetup where
  ρ := keptRen fn args base kv
  R := callR Γ args
  pe := thruPe Γ fn args
  Φ := fun y => if ∃ v, keptRen fn args base kv v = y then none
    else (setE (callPost Γ fn args) x (callX fn) y).map Entry.clean
  Fc := F ++ zNk Γ fn args base kv
  bnd := bndOf fn.params
  pty := fun v => ((fn.params[v]?).map (·.2)).getD .int
  N := (argNames Γ args).filter (fun d => !(inoutArgs fn.params args).contains d.root)
  sym := symNames fn.params
  σ := fun v => if fn.nvars ≤ v ∧ v < fn.nvars + fn.params.length then
      -- (AGORA-1316: a `thru` parameter's region stands for its argument's
      -- root, stage 4a)
      (if fn.thruOn.contains (v - fn.nvars) then
        [⟨argRootOf Γ (args.getD (v - fn.nvars) 0), (argKindOf Γ (args.getD (v - fn.nvars) 0)).coarse⟩]
      else if (argE Γ (args.getD (v - fn.nvars) 0)).ty = .int then []
        else coarseMem (argE Γ (args.getD (v - fn.nvars) 0)).held)
    else []
  isPi := isRegionIdx fn
  isReg := isRegionIdx fn
  Rd := argMem Γ args
  Rf := argMemF Γ fn.params args
  peReg := fun v => (fn.params[v]?.map regioned).getD false
  -- (AGORA-1316: the arguments at `thru` parameters, which the call changes)
  T := thruArgsL Γ fn args

/-- AGORA-937: a callee variable below `fn.nvars` (a parameter, the result
    slot, a body variable) is at no region's index: a parameter's region is
    numbered from `fn.nvars` on. -/
theorem callS_isPi_lt {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} {base : Nat} {x : Var} {kv : KeptV}
    {v : Var} (hv : v < fn.nvars) : (callS Γ F fn args base x kv).isPi v = false := by
  simp [callS, isRegionIdx, Fn.thruOn, Nat.not_le.mpr hv]

/-- AGORA-937 stage 3: ... nor at a region index at all (`isReg`). -/
theorem callS_isReg_lt {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} {base : Nat} {x : Var} {kv : KeptV}
    {v : Var} (hv : v < fn.nvars) : (callS Γ F fn args base x kv).isReg v = false := by
  simp [callS, isRegionIdx, Fn.thruOn, Nat.not_le.mpr hv]

/-- AGORA-937 (turn-on 3): the call's regions are the signature's region
    indices. -/
theorem callS_isPi {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} {base : Nat} {x : Var} {kv : KeptV}
    (v : Var) : (callS Γ F fn args base x kv).isPi v = isRegionIdx fn v := rfl

/-- What a call's typing says of its arguments, with the caller's names and
    its borrowed parameters' anchors: the part of `CallH` that no run-time
    frame enters into, so source typing has it at every call (`CallT.toA`). -/
structure CallA (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Prop where
  len     : args.length = fn.params.length
  arg     : ∀ i (h : i < fn.params.length), ∃ Ea, Γ (args.getD i 0) = some Ea ∧ Ea.live = true ∧
              paramOK fn.params[i].1 fn.params[i].2 Ea ∧
              (fn.params[i].1.moves = true →
                args.getD i 0 ∉ F ∧ args.getD i 0 ∉ roots (memDeps Ea.vdeps) ∧
                (fn.params[i].1 = .sink → args.getD i 0 ∉ roots Ea.vdeps) ∧
                (∀ b, fn.params[i].1 = .inout b → ∀ d ∈ Ea.vdeps,
                  d.root = args.getD i 0 → d.kind.bound = b ∧ b ≠ .none) ∧
                ∀ j < fn.params.length, j ≠ i →
                  args.getD j 0 ≠ args.getD i 0 ∧
                  args.getD i 0 ∉ roots (memDeps (argE Γ (args.getD j 0)).vdeps) ∧
                  (fn.params[i].1 = .sink → args.getD i 0 ∉ roots (argE Γ (args.getD j 0)).vdeps) ∧
                  (∀ b, fn.params[i].1 = .inout b → ∀ d ∈ (argE Γ (args.getD j 0)).vdeps,
                    d.root = args.getD i 0 → d.kind.bound = b ∧ b ≠ .none)) ∧
              (fn.params[i].1 = .sink ∨ fn.params[i].1 = .inout .replace → NoPin Γ (args.getD i 0))
  nfree   : NamesFree Γ F fn.params args
  names   : NameWF Γ
  /-- AGORA-937: regions allowed, as in a callee's body (`RootbAnchR`); and
      (B3) held anchors of roots that are no argument and hold no views. -/
  anch    : RootbAnchRS Γ F args
  /-- AGORA-1316 (stage 4b): the end at a part parameter's argument's root
      spares every live borrowed parameter (`ThruArgsOK.rootb`). -/
  thruRb  : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → Ep.live = true → ∀ j ∈ fn.thruOn,
              hits (thruEff Γ (argRootOf Γ (args.getD j 0)) .drop) false (argRootOf Γ (args.getD j 0)) Ep = false

/-- AGORA-1100: a call's `inout` arguments are not lent: each is an argument
    the call changes, which `CallT` keeps out of the frame list. -/
theorem CallA.inout_notF {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var}
    (h : CallA Γ F fn args) : ∀ v ∈ inoutArgs fn.params args, v ∉ F := by
  intro v hv
  simp only [inoutArgs, List.mem_map, List.mem_filter, List.mem_range] at hv
  obtain ⟨i, ⟨hi, hm⟩, rfl⟩ := hv
  obtain ⟨Ea, -, -, -, hmv⟩ := h.arg i hi
  refine (hmv.1 ?_).1
  rw [List.getElem?_eq_getElem hi] at hm
  rcases hp : fn.params[i] with ⟨pm, t⟩
  rw [hp] at hm
  cases pm <;> simp_all [PMode.moves]

/-- AGORA-1528: the context after a direct call: the arguments it writes back
    are live again. -/
def callPostB (Γ : Ctx) (fn : Fn) (args : List Var) : Ctx := backC Γ args (fn.bkArgs args) (callPost Γ fn args)

theorem callPostB_nil {Γ : Ctx} {fn : Fn} {args : List Var} (h : fn.thruOn = []) :
    callPostB Γ fn args = callPost Γ fn args := by
  simp [callPostB, Fn.bkArgs_nil h, backC, setAll]

/-- What that context keeps, as `CallH`'s fields say of `callPost`. -/
structure PostB (Γ : Ctx) (x : Var) (fn : Fn) (args : List Var) : Prop where
  wf     : CtxWF (callPostB Γ fn args)
  dm     : DomMode Γ (callPostB Γ fn args)
  names  : NameWF (setE (callPostB Γ fn args) x (callRes Γ fn args))
  fresh  : FreshOK (callPostB Γ fn args)
  noSelf : NoSelfDep (callPostB Γ fn args)

/-- What a well-typed call, in a well-formed configuration, gives. -/
structure CallH (P : Prog) (Γ : Ctx) (F : List Var) (x : Var) (fn : Fn) (args : List Var) (base : Nat)
    (kv : KeptV := none) : Prop extends CallA Γ F fn args where
  /-- AGORA-1174: the view the call keeps, if any. -/
  kept    : KeptOK Γ F x fn args kv
  keptLt  : ∀ j u sv, kv = some (j, u, sv) → sv < base
  prog    : ProgOK P
  fnok    : FnOK P fn
  postdt  : DomTy Γ (callPost Γ fn args)
  resnames : NameWF (setE (callPost Γ fn args) x (callRes Γ fn args))
  fresh   : Γ x = none
  xF      : x ∉ F
  xlt     : x < base
  domlt   : ∀ v E, Γ v = some E → v < base
  noio    : ∀ v E b, Γ v = some E → E.mode ≠ .inout b
  Flt     : ∀ v ∈ F, v < base
  wf      : CtxWF Γ
  /-- AGORA-1077: no live binding reaches itself (`NoSelf`). -/
  noSelf  : NoSelf Γ
  /-- Agora #909: the caller's fresh borrows reach only its frame's own blocks. -/
  freshOK : FreshOK Γ
  /-- AGORA-1095: no argument holds a name that may replace its binding: the
      callee, renamed, meets only the names `RSetup.N` may hold. -/
  norepl  : NoRepl Γ args
  noInout : ∀ v E b, Γ v = some E → E.mode ≠ .inout b
  rbLive  : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true
  postwf  : CtxWF (callPost Γ fn args)
  postdm  : DomMode Γ (callPost Γ fn args)
  reswf   : ∀ r ∈ roots (callRes Γ fn args).vdeps, ∃ Er, callPost Γ fn args r = some Er ∧ Er.mode.isRoot = true
  /-- A2-drop.2: the call ends no view a destructor reads, and changes no
      `letd` binding that holds views. -/
  dsafe   : CallDtorSafe Γ fn.params args
  /-- Agora #295: a body that changes elements through a borrow, or calls
      a function that may, is handed no argument that holds views, or
      (AGORA-937, route U) only views of memory it changes strictly inside
      its elements (`CallThruOK`). -/
  thru    : fn.body.Thru P → callR Γ args = [] ∨ CallThruOK P Γ F fn args ∨ fn.thruOn ≠ []
  /-- AGORA-1316: the callee's `thru` parameters and the owners handed to
      them (`CallT`'s last premise). -/
  thruCall : ThruCallOK P Γ F fn args
  /-- The store binds no region (`MInv.noRegion`): a call as it runs. -/
  noRegion : ∀ v E, Γ v = some E → E.mode ≠ .region
  /-- AGORA-1528: the arguments it writes back are borrows, none lent. -/
  back    : BackOK Γ F fn args
  postB   : PostB Γ x fn args

/-- AGORA-1077: the call's after-context holds nothing in memory rooted at
    its own binding. -/
theorem CallH.postNoSelfDep {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var}
    {base : Nat} (h : CallH P Γ F x fn args base kv) : NoSelfDep (callPost Γ fn args) := by
  refine callPost_noSelfDep h.fnok h.len (fun a ha => ?_) (fun k hk b t hpk => ?_) h.noSelf.noSelfDep
  · obtain ⟨i, hi, rfl⟩ := mem_args ha
    obtain ⟨Ea, hEa, _⟩ := h.arg i (h.len ▸ hi)
    exact ⟨Ea, hEa⟩
  · obtain ⟨Ea, hEa, hl, hok, hmv, _⟩ := h.arg k hk
    obtain ⟨_, hself, _, _, hoth⟩ := hmv (by rw [hpk]; rfl)
    refine ⟨Ea, hEa, hl, ?_, hself, fun j hj hjk => ⟨(hoth j hj hjk).1, (hoth j hj hjk).2.1⟩⟩
    rw [hpk] at hok; obtain ⟨ht, _, ho⟩ := hok
    intro he; rw [he] at ht; rw [← ht] at ho; cases ho

theorem derive_roots_cases {y : Var} {E : Entry} {k : Kind} {r : Var} (hr : r ∈ roots (derive y E k)) :
    (r = y ∧ E.mode.isRoot = true) ∨ (E.mode.isRoot = false ∧ r ∈ roots E.vdeps) := by
  unfold derive at hr
  cases hrt : E.mode.isRoot with
  | true => simp only [hrt, ↓reduceIte, roots, List.map_cons, List.map_nil, List.mem_singleton] at hr
            exact Or.inl ⟨hr, rfl⟩
  | false =>
    simp only [hrt, Bool.false_eq_true, ↓reduceIte, roots, List.map_map, List.mem_map,
      Function.comp] at hr
    obtain ⟨dep, hd, rfl⟩ := hr
    have hos : E.mode.ownSlot = false := by cases hm : E.mode <;> simp_all [Mode.isRoot, Mode.ownSlot]
    exact Or.inr ⟨rfl, by simp [roots, Entry.vdeps, hos, List.mem_map_of_mem hd]⟩

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

theorem argLt (h : CallH P Γ F x fn args base kv) {i : Nat} (hi : i < fn.params.length) :
    args.getD i 0 < base := by
  obtain ⟨Ea, hEa, _⟩ := h.arg i hi; exact h.domlt _ _ hEa

/-- The argument of an `inout` or `sink` parameter is passed nowhere else. -/
theorem moving (h : CallH P Γ F x fn args base kv) {i j : Nat} (hi : i < fn.params.length)
    (hj : j < fn.params.length) (hm : fn.params[i].1.moves = true) (he : args.getD j 0 = args.getD i 0) :
    j = i := by
  refine Classical.byContradiction fun hne => ?_
  obtain ⟨_, _, _, _, hmv, _⟩ := h.arg i hi
  exact ((hmv hm).2.2.2.2 j hj hne).1 he

/-- ... nor reached from any argument in memory. -/
theorem moving_root (h : CallH P Γ F x fn args base kv) {i j : Nat} (hi : i < fn.params.length)
    (hj : j < fn.params.length) (hm : fn.params[i].1.moves = true) :
    args.getD i 0 ∉ roots (memDeps (argE Γ (args.getD j 0)).vdeps) := by
  obtain ⟨Ea, hEa, _, _, hmv, _⟩ := h.arg i hi
  by_cases hji : j = i
  · subst hji
    have : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
    rw [this]; exact (hmv hm).2.1
  · exact ((hmv hm).2.2.2.2 j hj hji).2.1

/-- A `sink` argument is reached from no argument at all. -/
theorem moving_sink (h : CallH P Γ F x fn args base kv) {i j : Nat} (hi : i < fn.params.length)
    (hj : j < fn.params.length) (hs : fn.params[i].1 = .sink) :
    args.getD i 0 ∉ roots (argE Γ (args.getD j 0)).vdeps := by
  obtain ⟨Ea, hEa, _, _, hmv, _⟩ := h.arg i hi
  have hm : fn.params[i].1.moves = true := by rw [hs]; rfl
  by_cases hji : j = i
  · subst hji
    have : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
    rw [this]; exact (hmv hm).2.2.1 hs
  · exact ((hmv hm).2.2.2.2 j hj hji).2.2.1 hs

/-- An `inout` argument is reached from another argument only by a name of
    the parameter's bound. -/
theorem moving_name (h : CallH P Γ F x fn args base kv) {i j : Nat} (hi : i < fn.params.length)
    (hj : j < fn.params.length) {b : Eff} (hb : fn.params[i].1 = .inout b) (hji : j ≠ i) :
    ∀ d ∈ (argE Γ (args.getD j 0)).vdeps, d.root = args.getD i 0 → d.kind.bound = b ∧ b ≠ .none := by
  obtain ⟨_, _, _, _, hmv, _⟩ := h.arg i hi
  have hm : fn.params[i].1.moves = true := by rw [hb]; rfl
  exact ((hmv hm).2.2.2.2 j hj hji).2.2.2 b hb

/-- ... and from itself only so. -/
theorem moving_self (h : CallH P Γ F x fn args base kv) {i : Nat} (hi : i < fn.params.length)
    {b : Eff} (hb : fn.params[i].1 = .inout b) :
    ∀ d ∈ (argE Γ (args.getD i 0)).vdeps, d.root = args.getD i 0 → d.kind.bound = b ∧ b ≠ .none := by
  obtain ⟨Ea, hEa, _, _, hmv, _⟩ := h.arg i hi
  have hm : fn.params[i].1.moves = true := by rw [hb]; rfl
  have : argE Γ (args.getD i 0) = Ea := by unfold argE; rw [hEa]; rfl
  rw [this]; exact (hmv hm).2.2.2.1 b hb
end CallH

/-! ### The context after the call, at the bindings it does not touch -/

def Survives (Γ0 : Ctx) (fn : Fn) (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (E : Entry) : Prop :=
  (∀ pa ∈ ps.zip as, (pa.1.1 = .sink → hits .replace false pa.2 E = false) ∧
    (∀ b, pa.1.1 = .inout b → hits b pa.1.2.elem.holdsView pa.2 E = false)) ∧
  -- (AGORA-1316 stage 4b) nor the end at a part parameter's argument's root
  ∀ k a t, as[k]? = some a → ps[k]? = some (.inp, t) → fn.thruOn.contains (i + k) = true →
    fn.thruPart.contains (i + k) = true →
    hits (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) E = false

/-- ... read at the next parameter. -/
theorem Survives.tail {Γ0 : Ctx} {fn : Fn} {p : PMode × Ty} {ps : List (PMode × Ty)} {a : Var} {as : List Var}
    {i : Nat} {E : Entry} (h : Survives Γ0 fn (p :: ps) (a :: as) i E) : Survives Γ0 fn ps as (i + 1) E :=
  ⟨fun pa hpa => h.1 pa (by simp [hpa]), fun k a' t ha hp h1 h2 =>
    h.2 (k + 1) a' t (by simpa using ha) (by simpa using hp) (by rwa [show i + (k + 1) = i + 1 + k by omega])
      (by rwa [show i + (k + 1) = i + 1 + k by omega])⟩

theorem Survives.cons {Γ0 : Ctx} {fn : Fn} {pm : PMode} {t : Ty} {ps : List (PMode × Ty)} {a : Var}
    {as : List Var} {i : Nat} {E : Entry} (h1 : pm = .sink → hits .replace false a E = false)
    (h2 : ∀ b, pm = .inout b → hits b t.elem.holdsView a E = false)
    (h0 : pm = .inp → fn.thruOn.contains i = true → fn.thruPart.contains i = true →
      hits (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) E = false)
    (h : Survives Γ0 fn ps as (i + 1) E) : Survives Γ0 fn ((pm, t) :: ps) (a :: as) i E := by
  refine ⟨fun pa hpa => ?_, fun k a' t' ha hp hk1 hk2 => ?_⟩
  · simp only [List.zip_cons_cons, List.mem_cons] at hpa
    rcases hpa with rfl | hpa
    · exact ⟨h1, h2⟩
    · exact h.1 pa hpa
  · cases k with
    | zero =>
      simp at ha hp; subst ha
      exact h0 (by rw [hp.1]) hk1 hk2
    | succ k =>
      exact h.2 k a' t' (by simpa using ha) (by simpa using hp) (by rwa [show i + 1 + k = i + (k + 1) by omega])
        (by rwa [show i + 1 + k = i + (k + 1) by omega])

/-- A kill keeps what it hits not. -/
theorem killE_hits_eq {e e' : Eff} {hv hv' : Bool} {x x' : Var} {E : Entry} :
    hits e' hv' x' (killE e hv x E) = hits e' hv' x' E := by
  unfold hits; rw [killE_ty, killE_mode, killE_vdeps]

theorem callPostAux_frame {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y) →
      ∀ E, callPostAux Γ0 fn args ps as i Γ y = some E →
        ∃ E0, Γ y = some E0 ∧ E.ty = E0.ty ∧ E.mode = E0.mode ∧ E.path = E0.path ∧ E.held = E0.held ∧
          (E.live = true → E0.live = true ∧ Survives Γ0 fn ps as i E0) := by
  intro ps
  induction ps with
  | nil =>
    intro as i Γ _ E hE
    cases as <;> exact ⟨E, by simpa [callPostAux] using hE, rfl, rfl, rfl, rfl,
      fun hl => ⟨hl, fun pa hpa => by simp at hpa, fun k a t h1 h2 => by simp at h1 h2⟩⟩
  | cons p ps ih =>
    intro as i Γ hy E hE
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil =>
      cases pm <;> exact ⟨E, by simpa [callPostAux] using hE, rfl, rfl, rfl, rfl,
        fun hl => ⟨hl, fun pa hpa => by simp at hpa, fun k a t h1 h2 => by simp at h1 h2⟩⟩
    | cons a as =>
      have hy' : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y :=
        fun pa hpa => hy pa (by simp [hpa])
      have hsurv : ∀ E0, (pm = .sink → hits .replace false a E0 = false) →
          (∀ b, pm = .inout b → hits b t.elem.holdsView a E0 = false) →
          (pm = .inp → fn.thruOn.contains i = true → fn.thruPart.contains i = true →
            hits (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) E0 = false) →
          Survives Γ0 fn ps as (i + 1) E0 → Survives Γ0 fn ((pm, t) :: ps) (a :: as) i E0 :=
        fun E0 h1 h2 h0 h3 => Survives.cons h1 h2 h0 h3
      cases pm with
      | inp =>
        simp only [callPostAux] at hE
        by_cases hc : fn.thruOn.contains i = true ∧ fn.thruPart.contains i = true
        · rw [ite_eq_left hc] at hE
          obtain ⟨E1, h0, h1, h2, h3, h4, h5⟩ := ih as (i + 1) _ hy' E hE
          simp only [A2.kill] at h0
          cases hE0 : Γ y with
          | none => rw [hE0] at h0; cases h0
          | some E0 =>
            rw [hE0] at h0; simp only [Option.map_some, Option.some.injEq] at h0; subst h0
            refine ⟨E0, rfl, by rw [h1, killE_ty], by rw [h2, killE_mode], by rw [h3, killE_path],
              by rw [h4, killE_held], fun hl => ?_⟩
            obtain ⟨hl1, hs⟩ := h5 hl
            rw [killE_live] at hl1
            simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hl1
            exact ⟨hl1.1, hsurv E0 (fun h => by cases h) (fun _ h => by cases h) (fun _ _ _ => hl1.2)
              ⟨fun pa hpa => by have := hs.1 pa hpa; simpa only [killE_hits_eq] using this,
               fun k a' t' h1' h2' h3' h4' => by
                 have := hs.2 k a' t' h1' h2' h3' h4'; simpa only [killE_hits_eq] using this⟩⟩
        · rw [ite_eq_right hc] at hE
          obtain ⟨E0, h0, h1, h2, h3, h4, h5⟩ := ih as (i + 1) Γ hy' E hE
          exact ⟨E0, h0, h1, h2, h3, h4, fun hl => ⟨(h5 hl).1,
            hsurv E0 (fun h => by cases h) (fun _ h => by cases h) (fun _ h1' h2' => absurd ⟨h1', h2'⟩ hc)
              (h5 hl).2⟩⟩
      | sink =>
        have hay : a ≠ y := hy ((.sink, t), a) (by simp) rfl
        obtain ⟨E1, h0, h1, h2, h3, h4, h5⟩ := ih as (i + 1) _ hy' E hE
        simp only [setE, upd_ne _ _ hay.symm, A2.kill] at h0
        cases hE0 : Γ y with
        | none => rw [hE0] at h0; cases h0
        | some E0 =>
          rw [hE0] at h0; simp only [Option.map_some, Option.some.injEq] at h0; subst h0
          refine ⟨E0, rfl, by rw [h1, killE_ty], by rw [h2, killE_mode], by rw [h3, killE_path],
            by rw [h4, killE_held], fun hl => ?_⟩
          obtain ⟨hl1, hs⟩ := h5 hl
          rw [killE_live] at hl1
          simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hl1
          refine ⟨hl1.1, hsurv E0 (fun _ => hl1.2) (fun _ h => by cases h) (fun h => by cases h)
            ⟨fun pa hpa => ?_, fun k a' t' h1' h2' h3' h4' => ?_⟩⟩
          · have := hs.1 pa hpa; simpa only [killE_hits_eq] using this
          · have := hs.2 k a' t' h1' h2' h3' h4'; simpa only [killE_hits_eq] using this
      | inout b =>
        have hay : a ≠ y := hy ((.inout b, t), a) (by simp) rfl
        obtain ⟨E1, h0, h1, h2, h3, h4, h5⟩ := ih as (i + 1) _ hy' E hE
        simp only [setE, upd_ne _ _ hay.symm, A2.kill] at h0
        cases hE0 : Γ y with
        | none => rw [hE0] at h0; cases h0
        | some E0 =>
          rw [hE0] at h0; simp only [Option.map_some, Option.some.injEq] at h0; subst h0
          refine ⟨E0, rfl, by rw [h1, killE_ty], by rw [h2, killE_mode], by rw [h3, killE_path],
            by rw [h4, killE_held], fun hl => ?_⟩
          obtain ⟨hl1, hs⟩ := h5 hl
          rw [killE_live] at hl1
          simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hl1
          refine ⟨hl1.1, hsurv E0 (fun h => by cases h) (fun b' h => by cases h; exact hl1.2) (fun h => by cases h)
            ⟨fun pa hpa => ?_, fun k a' t' h1' h2' h3' h4' => ?_⟩⟩
          · have := hs.1 pa hpa; simpa only [killE_hits_eq] using this
          · have := hs.2 k a' t' h1' h2' h3' h4'; simpa only [killE_hits_eq] using this

/-- AGORA-1316: `callPostAux_frame`'s converse: a binding the call neither
    moves nor changes, live, and hit by none of the call's kills of the
    arguments it moves or changes (`Survives`), is live after them, with
    what it depends on. -/
theorem callPostAux_frame_live {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y) →
      ∀ E0, Γ y = some E0 → E0.live = true → Survives Γ0 fn ps as i E0 →
        ∃ E, callPostAux Γ0 fn args ps as i Γ y = some E ∧ E.live = true ∧ E.vdeps = E0.vdeps := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ E0 h0 hl _; cases as <;> exact ⟨E0, by simpa [callPostAux] using h0, hl, rfl⟩
  | cons p ps ih =>
    intro as i Γ hy E0 h0 hl hs
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact ⟨E0, by simpa [callPostAux] using h0, hl, rfl⟩
    | cons a as =>
      have hy' : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y :=
        fun pa hpa => hy pa (by simp [hpa])
      have hs' : Survives Γ0 fn ps as (i + 1) E0 := hs.tail
      obtain ⟨hsk, hio⟩ := hs.1 ((pm, t), a) (by simp)
      cases pm with
      | inp =>
        simp only [callPostAux]
        by_cases hc : fn.thruOn.contains i = true ∧ fn.thruPart.contains i = true
        · rw [ite_eq_left hc]
          have hk := hs.2 0 a t rfl rfl (by simpa using hc.1) (by simpa using hc.2)
          have h0' : (kill (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) Γ) y = some E0 := by
            simp only [A2.kill, h0, Option.map_some, Option.some.injEq]; unfold killE; rw [hk]; rfl
          exact ih as (i + 1) _ hy' E0 h0' hl hs'
        · rw [ite_eq_right hc]; exact ih as (i + 1) Γ hy' E0 h0 hl hs'
      | sink =>
        have hay : a ≠ y := hy ((.sink, t), a) (by simp) rfl
        have hk : killE .replace false a E0 = E0 := by unfold killE; rw [hsk rfl]; rfl
        have h0' : (setE (kill .replace false a Γ) a { argE Γ0 a with live := false, dtor := false }) y =
            some E0 := by simp only [setE, upd_ne _ _ hay.symm, A2.kill, h0, Option.map_some, hk]
        exact ih as (i + 1) _ hy' E0 h0' hl hs'
      | inout b =>
        have hay : a ≠ y := hy ((.inout b, t), a) (by simp) rfl
        have hk : killE b t.elem.holdsView a E0 = E0 := by unfold killE; rw [hio b rfl]; rfl
        have h0' : (setE (kill b t.elem.holdsView a Γ) a
            { argE Γ0 a with heldFresh := (if t.holdsView then false else (argE Γ0 a).heldFresh), held := if t.holdsView then
              (argE Γ0 a).held ++ outHeld Γ0 fn args i ++ heldOfArgs Γ0 args else (argE Γ0 a).held }) y =
            some E0 := by simp only [setE, upd_ne _ _ hay.symm, A2.kill, h0, Option.map_some, hk]
        exact ih as (i + 1) _ hy' E0 h0' hl hs'

/-- ... and keeps its flags: a call changes them only where it moves a
    binding or hands it over. -/
theorem callPostAux_frame_flags {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y) →
      ∀ E, callPostAux Γ0 fn args ps as i Γ y = some E →
        ∃ E0, Γ y = some E0 ∧ E.dtor = E0.dtor ∧ E.dbind = E0.dbind := by
  intro ps
  induction ps with
  | nil =>
    intro as i Γ _ E hE
    cases as <;> exact ⟨E, by simpa [callPostAux] using hE, rfl, rfl⟩
  | cons p ps ih =>
    intro as i Γ hy E hE
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact ⟨E, by simpa [callPostAux] using hE, rfl, rfl⟩
    | cons a as =>
      have hy' : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y :=
        fun pa hpa => hy pa (by simp [hpa])
      cases pm with
      | inp =>
        simp only [callPostAux] at hE; split at hE
        · obtain ⟨E1, h0, h1, h2⟩ := ih as (i + 1) _ hy' E hE
          simp only [A2.kill] at h0
          obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp h0
          exact ⟨E0, hE0, by rw [h1, killE_dtor], by rw [h2, killE_dbind]⟩
        · exact ih as (i + 1) Γ hy' E hE
      | sink =>
        have hay : a ≠ y := hy ((.sink, t), a) (by simp) rfl
        obtain ⟨E1, h0, h1, h2⟩ := ih as (i + 1) _ hy' E hE
        simp only [setE, upd_ne _ _ hay.symm, A2.kill] at h0
        cases hE0 : Γ y with
        | none => rw [hE0] at h0; cases h0
        | some E0 =>
          rw [hE0] at h0; simp only [Option.map_some, Option.some.injEq] at h0; subst h0
          exact ⟨E0, rfl, by rw [h1, killE_dtor], by rw [h2, killE_dbind]⟩
      | inout b =>
        have hay : a ≠ y := hy ((.inout b, t), a) (by simp) rfl
        obtain ⟨E1, h0, h1, h2⟩ := ih as (i + 1) _ hy' E hE
        simp only [setE, upd_ne _ _ hay.symm, A2.kill] at h0
        cases hE0 : Γ y with
        | none => rw [hE0] at h0; cases h0
        | some E0 =>
          rw [hE0] at h0; simp only [Option.map_some, Option.some.injEq] at h0; subst h0
          exact ⟨E0, rfl, by rw [h1, killE_dtor], by rw [h2, killE_dbind]⟩

/-- A2-drop.2: a call arms nothing. A binding armed after it was armed
    before, with its mode and type, and views in memory no more: a `sink` is
    disarmed, and an `inout` binding `letd` made holds no views
    (`CallDtorSafe`), so the callee leaves what it views. -/
theorem callPostAux_armed {Γ0 : Ctx} {fn : Fn} {args : List Var}
    (harm : ∀ v E, Γ0 v = some E → E.dtor = true → E.dbind = true) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ y E1, Γ y = some E1 → E1.dtor = true → ∃ E0, Γ0 y = some E0 ∧ E0.dtor = true ∧
        E1.mode = E0.mode ∧ E1.ty = E0.ty ∧ ∀ d ∈ E1.vdeps, d.kind.isName = false → d ∈ E0.vdeps) →
      (∀ j (hj : j < ps.length) b, ps[j].1 = .inout b → ∀ Ea, Γ0 (as.getD j 0) = some Ea →
        Ea.dbind = true → ps[j].2.holdsView = false) →
      ∀ y E1, callPostAux Γ0 fn args ps as i Γ y = some E1 → E1.dtor = true → ∃ E0, Γ0 y = some E0 ∧
        E0.dtor = true ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty ∧
        ∀ d ∈ E1.vdeps, d.kind.isName = false → d ∈ E0.vdeps := by
  intro ps
  induction ps with
  | nil => intro as i Γ h _; cases as <;> simpa [callPostAux] using h
  | cons p ps ih =>
    intro as i Γ h hv
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> simpa [callPostAux] using h
    | cons a as =>
      have hv' : ∀ j (hj : j < ps.length) b, ps[j].1 = .inout b → ∀ Ea, Γ0 (as.getD j 0) = some Ea →
          Ea.dbind = true → ps[j].2.holdsView = false := fun j hj b hb Ea ha hd => by
        have := hv (j + 1) (by simp; omega) b (by simpa using hb) Ea (by simpa using ha) hd
        simpa using this
      -- killing keeps what this asks of an entry
      have hk : ∀ e hv0 x y E1, A2.kill e hv0 x Γ y = some E1 → E1.dtor = true → ∃ E0, Γ0 y = some E0 ∧
          E0.dtor = true ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty ∧
          ∀ d ∈ E1.vdeps, d.kind.isName = false → d ∈ E0.vdeps := by
        intro e hv0 x y E1 hy hd
        simp only [A2.kill] at hy
        obtain ⟨E2, h2, rfl⟩ := Option.map_eq_some_iff.mp hy
        rw [killE_dtor] at hd
        obtain ⟨E0, h0, hd0, hm0, ht0, hs0⟩ := h y E2 h2 hd
        exact ⟨E0, h0, hd0, by rw [killE_mode]; exact hm0, by rw [killE_ty]; exact ht0,
          fun d hdd hnm => hs0 d (by rwa [killE_vdeps] at hdd) hnm⟩
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ (hk _ _ _) hv'
        · exact ih as (i + 1) Γ h hv'
      | sink =>
        simp only [callPostAux]
        refine ih as (i + 1) _ (fun y E1 hy hd => ?_) hv'
        by_cases hya : y = a
        · subst hya; simp only [setE, upd_same, Option.some.injEq] at hy; subst hy; simp at hd
        · simp only [setE, upd_ne _ _ hya] at hy; exact hk _ _ _ y E1 hy hd
      | inout b =>
        simp only [callPostAux]
        refine ih as (i + 1) _ (fun y E1 hy hd => ?_) hv'
        by_cases hya : y = a
        · subst hya; simp only [setE, upd_same, Option.some.injEq] at hy; subst hy
          cases ha : Γ0 y with
          | none => simp [argE, ha, intE] at hd
          | some Ea =>
            simp only [argE, ha, Option.getD_some] at hd
            have ht : t.holdsView = false := hv 0 (by simp) b rfl Ea (by simpa using ha) (harm y Ea ha hd)
            exact ⟨Ea, rfl, hd, by simp [argE, ha], by simp [argE, ha],
              fun d hdd _ => by simpa [Entry.vdeps, argE, ha, ht] using hdd⟩
        · simp only [setE, upd_ne _ _ hya] at hy; exact hk _ _ _ y E1 hy hd

theorem killNames_flags : ∀ (ds : List Dep) {Γ : Ctx} {y : Var} {E1 : Entry}, killNames ds Γ y = some E1 →
    ∃ E2, Γ y = some E2 ∧ E1.dtor = E2.dtor ∧ E1.mode = E2.mode ∧ E1.ty = E2.ty ∧ E1.vdeps = E2.vdeps ∧
      E1.dbind = E2.dbind
  | [], _, _, _, h => ⟨_, h, rfl, rfl, rfl, rfl, rfl⟩
  | d :: ds, Γ, y, E1, h => by
    have h' : (A2.kill d.kind.bound false d.root (killNames ds Γ)) y = some E1 := h
    simp only [A2.kill] at h'
    obtain ⟨E3, h3, rfl⟩ := Option.map_eq_some_iff.mp h'
    obtain ⟨E2, h2, hd, hm, ht, hv, hb⟩ := killNames_flags ds h3
    exact ⟨E2, h2, by rw [killE_dtor]; exact hd, by rw [killE_mode]; exact hm, by rw [killE_ty]; exact ht,
      by rw [killE_vdeps]; exact hv, by rw [killE_dbind]; exact hb⟩

/-- AGORA-1174: a binding none depends on stays so through a call that does
    not pass it: an `inout` argument gains only what the arguments hold. -/
theorem callPostAux_noRoot {Γ0 : Ctx} {fn : Fn} {args : List Var} {s : Var}
    (h0 : ∀ v E, Γ0 v = some E → s ∉ roots E.vdeps) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ k b t, ps[k]? = some (.inout b, t) → t.holdsView = true →
        ∀ d ∈ outHeld Γ0 fn args (i + k) ++ heldOfArgs Γ0 args, d.root ≠ s) →
      (∀ v E, Γ v = some E → s ∉ roots E.vdeps) →
      ∀ v E, callPostAux Γ0 fn args ps as i Γ v = some E → s ∉ roots E.vdeps := by
  have hA : ∀ a, s ∉ roots (argE Γ0 a).vdeps := fun a => by
    unfold argE
    cases ha : Γ0 a with
    | none => simp [intE, Entry.vdeps, roots, Mode.ownSlot]
    | some E => exact h0 a E ha
  have hk : ∀ (Γ : Ctx), (∀ v E, Γ v = some E → s ∉ roots E.vdeps) → ∀ e hv x,
      ∀ v E, A2.kill e hv x Γ v = some E → s ∉ roots E.vdeps := by
    intro Γ h e hv x v E hE
    simp only [A2.kill] at hE
    obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hE
    rw [killE_vdeps]; exact h v E1 h1
  intro ps
  induction ps with
  | nil => intro as i Γ _ h; cases as <;> exact h
  | cons p ps ih =>
    intro as i Γ hio h
    obtain ⟨pm, t⟩ := p
    have hio' : ∀ k b t, ps[k]? = some (.inout b, t) → t.holdsView = true →
        ∀ d ∈ outHeld Γ0 fn args (i + 1 + k) ++ heldOfArgs Γ0 args, d.root ≠ s := by
      intro k b t hp hv
      have := hio (k + 1) b t (by simpa using hp) hv
      rwa [show i + (k + 1) = i + 1 + k by omega] at this
    cases as with
    | nil => cases pm <;> exact h
    | cons a as =>
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ hio' (hk Γ h _ _ _)
        · exact ih as (i + 1) Γ hio' h
      | sink =>
        refine ih as (i + 1) _ hio' (fun v E hE => ?_)
        by_cases hva : v = a
        · subst hva; simp only [A2.setE, upd_same, Option.some.injEq] at hE; subst hE
          simpa [Entry.vdeps] using hA v
        · simp only [A2.setE, upd_ne _ _ hva] at hE; exact hk Γ h _ _ _ v E hE
      | inout b =>
        refine ih as (i + 1) _ hio' (fun v E hE => ?_)
        by_cases hva : v = a
        · subst hva; simp only [A2.setE, upd_same, Option.some.injEq] at hE; subst hE
          intro hm
          obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hm
          simp only [Entry.vdeps] at hd
          have hA' := hA v
          rcases List.mem_append.mp hd with hd | hd
          · exact hA' (hdr ▸ List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_left _ hd))
          · split at hd
            · rename_i hv
              rcases List.mem_append.mp hd with hd | hd
              · rcases List.mem_append.mp hd with hd | hd
                · exact hA' (hdr ▸ List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ hd))
                · exact hio 0 b t (by simp) hv d (List.mem_append_left _ (by simpa using hd)) hdr
              · exact hio 0 b t (by simp) hv d (List.mem_append_right _ hd) hdr
            · exact hA' (hdr ▸ List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ hd))
        · simp only [A2.setE, upd_ne _ _ hva] at hE; exact hk Γ h _ _ _ v E hE

theorem callPost_noRoot {P : Prog} {Γ : Ctx} {fn : Fn} {args : List Var} {s : Var} (hfn : FnOK P fn)
    (hlen : args.length = fn.params.length) (h0 : ∀ v E, Γ v = some E → s ∉ roots E.vdeps)
    (hs : s ∉ args) : ∀ v E, callPost Γ fn args v = some E → s ∉ roots E.vdeps := by
  obtain ⟨_, _, _, _, _, _, _, _, _, houts, _⟩ := hfn
  have hA : ∀ a, s ∉ roots (argE Γ a).vdeps := fun a => by
    unfold argE
    cases ha : Γ a with
    | none => simp [intE, Entry.vdeps, roots, Mode.ownSlot]
    | some E => exact h0 a E ha
  intro v E hE
  obtain ⟨E2, h2, _, _, _, hv2, _⟩ := killNames_flags _ hE
  rw [hv2]
  refine callPostAux_noRoot h0 fn.params args 0 Γ (fun k b t _ _ d hd => ?_) h0 v E2 h2
  rcases List.mem_append.mp hd with hd | hd
  · simp only [outHeld, List.mem_flatMap, List.mem_filter] at hd
    obtain ⟨o, ⟨ho, _⟩, hdo⟩ := hd
    obtain ⟨⟨hj, _⟩, _, _⟩ := houts o ho
    unfold argDeps at hdo
    split at hdo
    · cases hdo
    · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp hdo
      simp only [Dep.coarse_root]
      intro he
      have hr0 : d1.root ∈ roots (derive (args.getD o.2.1 0) (argE Γ (args.getD o.2.1 0)) o.2.2) :=
        List.mem_map_of_mem hd1
      rw [he] at hr0
      rcases derive_roots_cases hr0 with ⟨hr, _⟩ | ⟨_, hr⟩
      · apply hs; rw [hr, List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (hlen ▸ hj)]
        exact List.getElem_mem _
      · exact hA _ hr
  · simp only [heldOfArgs] at hd
    rcases List.mem_append.mp hd with hd | hd
    · obtain ⟨d0, hd0, _, _, rfl⟩ := mem_compAll.mp hd
      obtain ⟨a'', _, _, hd0'⟩ := mem_argMem.mp hd0
      obtain ⟨d3, hd3, hr3, _⟩ := coarseMem_root hd0'
      intro he
      apply hA a''
      rw [← he, ← hr3]
      exact List.mem_map_of_mem (f := Dep.root) (by unfold Entry.vdeps; exact List.mem_append_right _ hd3)
    · simp only [argNames, List.mem_flatMap] at hd
      obtain ⟨a', _, hda⟩ := hd
      split at hda
      · cases hda
      · intro he
        apply hA a'
        rw [← he]
        exact List.mem_map_of_mem (f := Dep.root) (List.mem_filter.mp hda).1

/-- AGORA-937 B4: what a binding the call leaves rests on, where no `inout`
    parameter holds views: a binding of the start, with what it depended on,
    live and armed only if that one was. -/
def BaseOf (Γ0 : Ctx) (y : Var) (E : Entry) : Prop :=
  ∃ U, Γ0 y = some U ∧ U.vdeps = E.vdeps ∧ U.ty = E.ty ∧ U.mode = E.mode ∧
    (E.live = true → U.live = true) ∧ (E.dtor = true → U.dtor = true)

theorem callPostAux_base {Γ0 : Ctx} {fn : Fn} {args : List Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ (b : Eff) (t : Ty), (PMode.inout b, t) ∈ ps → t.holdsView = false) →
      (∀ a ∈ as, ∃ E0, Γ0 a = some E0) →
      (∀ y E, Γ y = some E → BaseOf Γ0 y E) →
      ∀ y E, callPostAux Γ0 fn args ps as i Γ y = some E → BaseOf Γ0 y E := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ _ hb; cases as <;> exact hb
  | cons p ps ih =>
    intro as i Γ hio has hb
    obtain ⟨pm, t⟩ := p
    have hio' : ∀ (b : Eff) (t : Ty), (PMode.inout b, t) ∈ ps → t.holdsView = false := fun b t h => hio b t (by simp [h])
    have hk : ∀ e hv x, ∀ y E, (A2.kill e hv x Γ) y = some E → BaseOf Γ0 y E := by
      intro e hv x y E hy
      simp only [A2.kill] at hy
      cases h1 : Γ y with
      | none => rw [h1] at hy; cases hy
      | some E1 =>
        rw [h1] at hy; simp only [Option.map_some, Option.some.injEq] at hy; subst hy
        obtain ⟨U, hU, hv0, ht, hm, hl, hd⟩ := hb y E1 h1
        have hvd : (killE e hv x E1).vdeps = E1.vdeps := by
          unfold Entry.vdeps; rw [killE_mode, killE_path, killE_held]
        exact ⟨U, hU, by rw [hvd]; exact hv0, by rw [killE_ty]; exact ht, by rw [killE_mode]; exact hm,
          fun h' => hl (killE_live_le h'), fun h' => hd (by rw [killE_dtor] at h'; exact h')⟩
    cases as with
    | nil => cases pm <;> exact hb
    | cons a as =>
      obtain ⟨E0, h0⟩ := has a (by simp)
      have has' : ∀ a' ∈ as, ∃ E0, Γ0 a' = some E0 := fun a' h' => has a' (by simp [h'])
      have hae : argE Γ0 a = E0 := by unfold argE; rw [h0]; rfl
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ hio' has' (hk _ _ _)
        · exact ih as (i + 1) Γ hio' has' hb
      | sink =>
        refine ih as (i + 1) _ hio' has' (fun y E hy => ?_)
        by_cases hya : y = a
        · subst hya
          simp only [A2.setE, upd_same, Option.some.injEq] at hy; subst hy
          refine ⟨E0, h0, ?_, ?_, ?_, ?_, ?_⟩ <;> simp [hae, Entry.vdeps]
        · simp only [A2.setE, upd_ne _ _ hya] at hy
          exact hk .replace false a y E hy
      | inout b =>
        have hhv := hio b t (by simp)
        refine ih as (i + 1) _ hio' has' (fun y E hy => ?_)
        by_cases hya : y = a
        · subst hya
          simp only [A2.setE, upd_same, Option.some.injEq, hhv, Bool.false_eq_true, ↓reduceIte] at hy
          subst hy
          refine ⟨E0, h0, ?_, ?_, ?_, ?_, ?_⟩ <;> simp [hae, Entry.vdeps]
        · simp only [A2.setE, upd_ne _ _ hya] at hy
          exact hk _ _ a y E hy

/-- ... and so is what the whole call leaves. -/
theorem callPost_base {Γ : Ctx} {fn : Fn} {args : List Var}
    (hio : ∀ (i : Nat) (b : Eff) (t : Ty), fn.params[i]? = some (PMode.inout b, t) → t.holdsView = false)
    (has : ∀ a ∈ args, ∃ E0, Γ a = some E0) {y : Var} {E : Entry}
    (hy : callPost Γ fn args y = some E) : BaseOf Γ y E := by
  obtain ⟨E1, h1, ht, hm, hp, hh, hl⟩ := killNames_get _ hy
  obtain ⟨E2, h2, hd, -, -, -, -⟩ := killNames_flags _ hy
  rw [h1] at h2; cases h2
  obtain ⟨U, hU, hv, ht', hm', hl', hd'⟩ := callPostAux_base fn.params args 0 Γ
    (fun b t h => by
      obtain ⟨i, hi, he⟩ := List.getElem_of_mem h
      exact hio i b t (by rw [List.getElem?_eq_getElem hi, he]))
    has (fun y E h => ⟨E, h, rfl, rfl, rfl, id, id⟩) y E1 h1
  have hvd : E.vdeps = E1.vdeps := by unfold Entry.vdeps; rw [hm, hp, hh]
  exact ⟨U, hU, by rw [hvd]; exact hv, by rw [ht]; exact ht', by rw [hm]; exact hm',
    fun h' => hl' (hl h').1, fun h' => hd' (by rw [← hd]; exact h')⟩

/-- A2-drop.2: a call makes no binding one `letd` made. -/
theorem callPostAux_dbind {Γ0 : Ctx} {fn : Fn} {args : List Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ y E1, Γ y = some E1 → E1.dbind = true → ∃ E0, Γ0 y = some E0 ∧ E0.dbind = true) →
      ∀ y E1, callPostAux Γ0 fn args ps as i Γ y = some E1 → E1.dbind = true →
        ∃ E0, Γ0 y = some E0 ∧ E0.dbind = true := by
  intro ps
  induction ps with
  | nil => intro as i Γ h; cases as <;> simpa [callPostAux] using h
  | cons p ps ih =>
    intro as i Γ h
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> simpa [callPostAux] using h
    | cons a as =>
      have hk : ∀ e hv0 x y E1, A2.kill e hv0 x Γ y = some E1 → E1.dbind = true →
          ∃ E0, Γ0 y = some E0 ∧ E0.dbind = true := by
        intro e hv0 x y E1 hy hd
        simp only [A2.kill] at hy
        obtain ⟨E2, h2, rfl⟩ := Option.map_eq_some_iff.mp hy
        rw [killE_dbind] at hd; exact h y E2 h2 hd
      have harg : ∀ (E1 : Entry), E1.dbind = (argE Γ0 a).dbind → E1.dbind = true →
          ∃ E0, Γ0 a = some E0 ∧ E0.dbind = true := by
        intro E1 he hd
        cases ha : Γ0 a with
        | none => simp [argE, ha, intE] at he; rw [he] at hd; cases hd
        | some Ea =>
          refine ⟨Ea, rfl, ?_⟩
          simp only [argE, ha, Option.getD_some] at he
          rw [← he]; exact hd
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ (hk _ _ _)
        · exact ih as (i + 1) Γ h
      | sink =>
        simp only [callPostAux]
        refine ih as (i + 1) _ (fun y E1 hy hd => ?_)
        by_cases hya : y = a
        · subst hya; simp only [setE, upd_same, Option.some.injEq] at hy; subst hy; exact harg _ rfl hd
        · simp only [setE, upd_ne _ _ hya] at hy; exact hk _ _ _ y E1 hy hd
      | inout b =>
        simp only [callPostAux]
        refine ih as (i + 1) _ (fun y E1 hy hd => ?_)
        by_cases hya : y = a
        · subst hya; simp only [setE, upd_same, Option.some.injEq] at hy; subst hy; exact harg _ rfl hd
        · simp only [setE, upd_ne _ _ hya] at hy; exact hk _ _ _ y E1 hy hd

/-- What the context after the call says of a moved or changed argument. -/
def postEnt (Γ0 : Ctx) (fn : Fn) (args : List Var) (i : Nat) (a : Var) (t : Ty) : PMode → Entry
  | .sink => { argE Γ0 a with live := false, dtor := false }
  | .inout _ => { argE Γ0 a with heldFresh := (if t.holdsView then false else (argE Γ0 a).heldFresh), held := if t.holdsView then
      (argE Γ0 a).held ++ outHeld Γ0 fn args i ++ heldOfArgs Γ0 args else (argE Γ0 a).held }
  | .inp => argE Γ0 a

theorem callPostAux_at {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i k : Nat) (Γ : Ctx) {pm : PMode} {t : Ty},
      as[k]? = some y → (∀ k', k' ≠ k → as[k']? ≠ some y) → ps[k]? = some (pm, t) → pm.moves = true →
      ∀ E, callPostAux Γ0 fn args ps as i Γ y = some E →
        let E0 := postEnt Γ0 fn args (i + k) y t pm
        E.ty = E0.ty ∧ E.mode = E0.mode ∧ E.path = E0.path ∧ E.held = E0.held ∧ (E.live = true → E0.live = true) := by
  intro ps
  induction ps with
  | nil => intro as i k Γ pm t _ _ hp; simp at hp
  | cons p ps ih =>
    intro as i k Γ pm t ha hu hp hm E hE
    obtain ⟨pm0, t0⟩ := p
    cases as with
    | nil => simp at ha
    | cons a as =>
      cases k with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at ha hp
        subst ha; cases hp
        have hyn : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ a := by
          intro pa hpa _ he
          obtain ⟨k', hk', _, rfl⟩ := RSetup.mem_zip_getD hpa
          have hk2 : k' < as.length := by
            have := List.length_zip (l₁ := ps) (l₂ := as); omega
          refine hu (k' + 1) (by omega) ?_
          simp only [List.getElem?_cons_succ]
          rw [← he]; simp [List.getD, hk2]
        cases pm with
        | inp => cases hm
        | sink =>
          obtain ⟨E0, h0, h1, h2, h3, h4, h5⟩ := callPostAux_frame ps as (i + 1) _ hyn E hE
          simp only [setE, upd_same, Option.some.injEq] at h0; subst h0
          exact ⟨h1, h2, h3, h4, fun hl => (h5 hl).1⟩
        | inout b =>
          obtain ⟨E0, h0, h1, h2, h3, h4, h5⟩ := callPostAux_frame ps as (i + 1) _ hyn E hE
          simp only [setE, upd_same, Option.some.injEq] at h0; subst h0
          exact ⟨h1, h2, h3, h4, fun hl => (h5 hl).1⟩
      | succ k =>
        simp only [List.getElem?_cons_succ] at ha hp
        have hu' : ∀ k', k' ≠ k → as[k']? ≠ some y := fun k' hk' => by
          have := hu (k' + 1) (by omega); simpa using this
        have := fun Γ' => ih as (i + 1) k Γ' ha hu' hp hm E
        rw [show i + (k + 1) = i + 1 + k by omega]
        cases pm0 with
        | inp => simp only [callPostAux] at hE; split at hE <;> exact this _ hE
        | sink => exact this _ hE
        | inout b => exact this _ hE

/-- AGORA-1179: `callPostAux_frame`'s held-fresh bit. -/
theorem callPostAux_frame_hf {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y) →
      ∀ E, callPostAux Γ0 fn args ps as i Γ y = some E →
        ∃ E0, Γ y = some E0 ∧ E.heldFresh = E0.heldFresh := by
  intro ps
  induction ps with
  | nil =>
    intro as i Γ _ E hE
    cases as <;> exact ⟨E, by simpa [callPostAux] using hE, rfl⟩
  | cons p ps ih =>
    intro as i Γ hy E hE
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact ⟨E, by simpa [callPostAux] using hE, rfl⟩
    | cons a as =>
      have hy' : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ y :=
        fun pa hpa => hy pa (by simp [hpa])
      cases pm with
      | inp =>
        simp only [callPostAux] at hE; split at hE
        · obtain ⟨E1, h0, h1⟩ := ih as (i + 1) _ hy' E hE
          simp only [A2.kill] at h0
          obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp h0
          exact ⟨E0, hE0, by rw [h1, killE_heldFresh]⟩
        · exact ih as (i + 1) Γ hy' E hE
      | sink =>
        have hay : a ≠ y := hy ((.sink, t), a) (by simp) rfl
        obtain ⟨E1, h0, h1⟩ := ih as (i + 1) _ hy' E hE
        simp only [setE, upd_ne _ _ hay.symm, A2.kill] at h0
        obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp h0
        exact ⟨E0, hE0, by rw [h1, killE_heldFresh]⟩
      | inout b =>
        have hay : a ≠ y := hy ((.inout b, t), a) (by simp) rfl
        obtain ⟨E1, h0, h1⟩ := ih as (i + 1) _ hy' E hE
        simp only [setE, upd_ne _ _ hay.symm, A2.kill] at h0
        obtain ⟨E0, hE0, rfl⟩ := Option.map_eq_some_iff.mp h0
        exact ⟨E0, hE0, by rw [h1, killE_heldFresh]⟩

/-- AGORA-1179: an `inout` argument whose type holds views is not held-fresh
    after the call. -/
theorem callPostAux_at_hf {Γ0 : Ctx} {fn : Fn} {args : List Var} {y : Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i k : Nat) (Γ : Ctx) {b : Eff} {t : Ty},
      as[k]? = some y → (∀ k', k' ≠ k → as[k']? ≠ some y) → ps[k]? = some (.inout b, t) →
      t.holdsView = true → ∀ E, callPostAux Γ0 fn args ps as i Γ y = some E → E.heldFresh = false := by
  intro ps
  induction ps with
  | nil => intro as i k Γ b t _ _ hp; simp at hp
  | cons p ps ih =>
    intro as i k Γ b t ha hu hp htv E hE
    obtain ⟨pm0, t0⟩ := p
    cases as with
    | nil => simp at ha
    | cons a as =>
      cases k with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at ha hp
        subst ha; cases hp
        have hyn : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ a := by
          intro pa hpa _ he
          obtain ⟨k', hk', _, rfl⟩ := RSetup.mem_zip_getD hpa
          have hk2 : k' < as.length := by
            have := List.length_zip (l₁ := ps) (l₂ := as); omega
          refine hu (k' + 1) (by omega) ?_
          simp only [List.getElem?_cons_succ]
          rw [← he]; simp [List.getD, hk2]
        obtain ⟨E0, h0, h1⟩ := callPostAux_frame_hf ps as (i + 1) _ hyn E hE
        simp only [setE, upd_same, Option.some.injEq] at h0; subst h0
        simp [h1, htv]
      | succ k =>
        simp only [List.getElem?_cons_succ] at ha hp
        have hu' : ∀ k', k' ≠ k → as[k']? ≠ some y := fun k' hk' => by
          have := hu (k' + 1) (by omega); simpa using this
        have := fun Γ' => ih as (i + 1) k Γ' ha hu' hp htv E
        cases pm0 with
        | inp => simp only [callPostAux] at hE; split at hE <;> exact this _ hE
        | sink => exact this _ hE
        | inout b => exact this _ hE

/-- AGORA-1179: running the closures keeps the held-fresh bit. -/
theorem killNames_hf : ∀ (ds : List Dep) {Γ : Ctx} {y : Var} {E1 : Entry}, killNames ds Γ y = some E1 →
    ∃ E2, Γ y = some E2 ∧ E1.heldFresh = E2.heldFresh
  | [], _, _, _, h => ⟨_, h, rfl⟩
  | d :: ds, Γ, y, E1, h => by
    have h' : (A2.kill d.kind.bound false d.root (killNames ds Γ)) y = some E1 := h
    simp only [A2.kill] at h'
    obtain ⟨E3, h3, rfl⟩ := Option.map_eq_some_iff.mp h'
    obtain ⟨E2, h2, hb⟩ := killNames_hf ds h3
    exact ⟨E2, h2, by rw [killE_heldFresh]; exact hb⟩

/-! ### The renaming of a call -/

theorem callRen_cases (ps : List (PMode × Ty)) (args : List Var) (base v : Nat) :
    (∃ b t, ps[v]? = some (.inout b, t) ∧ callRen ps args base v = args.getD v 0) ∨
    ((∀ b t, ps[v]? ≠ some (.inout b, t)) ∧ callRen ps args base v = base + v) := by
  unfold callRen
  cases hv : ps[v]? with
  | none => exact Or.inr ⟨fun _ _ h' => (by cases h'), rfl⟩
  | some p =>
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inout b => exact Or.inl ⟨b, t, rfl, rfl⟩
    | inp => exact Or.inr ⟨fun _ _ h' => (by cases h'), rfl⟩
    | sink => exact Or.inr ⟨fun _ _ h' => (by cases h'), rfl⟩

/-- AGORA-1174: a callee variable that is the ghost of the view a call keeps. -/
def IsGhost (fn : Fn) (kv : KeptV) (v : Var) : Prop := ∃ j u sv, kv = some (j, u, sv) ∧ v = keepIdx fn j

theorem keptRen_cases (fn : Fn) (args : List Var) (base : Nat) (kv : KeptV) (v : Var) :
    (¬ IsGhost fn kv v ∧ keptRen fn args base kv v = callRen fn.params args base v) ∨
    (∃ j u sv, kv = some (j, u, sv) ∧ v = keepIdx fn j ∧ keptRen fn args base kv v = sv) := by
  match kv with
  | none => exact Or.inl ⟨fun hg => (by obtain ⟨_, _, _, h, _⟩ := hg; cases h), rfl⟩
  | some (j, u, sv) =>
    by_cases hv : v = keepIdx fn j
    · exact Or.inr ⟨j, u, sv, rfl, hv, by simp [keptRen, hv]⟩
    · refine Or.inl ⟨fun hg => ?_, by simp [keptRen, hv]⟩
      obtain ⟨j', u', sv', h, hv'⟩ := hg
      cases h; exact hv hv'

theorem keptRen_ghost (fn : Fn) (args : List Var) (base j : Nat) (u : Ty) (sv : Var) :
    keptRen fn args base (some (j, u, sv)) (keepIdx fn j) = sv := by simp [keptRen]

/-- A ghost's index is no parameter's. -/
theorem keepIdx_param (fn : Fn) (j : Nat) : fn.params[keepIdx fn j]? = none := by
  unfold keepIdx; rw [List.getElem?_eq_none]; omega

theorem mem_inoutArgs {ps : List (PMode × Ty)} {args : List Var} {v : Nat} {b : Eff} {t : Ty}
    (h : ps[v]? = some (.inout b, t)) : args.getD v 0 ∈ inoutArgs ps args := by
  have hv : v < ps.length := (List.getElem?_eq_some_iff.mp h).1
  unfold inoutArgs
  refine List.mem_map.mpr ⟨v, List.mem_filter.mpr ⟨List.mem_range.mpr hv, ?_⟩, rfl⟩
  simp [h]

theorem inoutArgs_mem {ps : List (PMode × Ty)} {args : List Var} {a : Var} (h : a ∈ inoutArgs ps args) :
    ∃ v b t, ps[v]? = some (.inout b, t) ∧ args.getD v 0 = a := by
  unfold inoutArgs at h
  obtain ⟨v, hv, rfl⟩ := List.mem_map.mp h
  obtain ⟨_, hm⟩ := List.mem_filter.mp hv
  split at hm
  · rename_i b t hp; exact ⟨v, b, t, hp, rfl⟩
  · cases hm

theorem resMode_ne' (fn : Fn) : resMode fn ≠ .rootb := by unfold resMode; split <;> simp
theorem resMode_inout (fn : Fn) (b : Eff) : resMode fn ≠ .inout b := by unfold resMode; split <;> simp
theorem resMode_region (fn : Fn) : resMode fn ≠ .region := by unfold resMode; split <;> simp
theorem resMode_dyn (fn : Fn) : resMode fn ≠ .dyn := by unfold resMode; split <;> simp

theorem clean_fixed_iff (E : Entry) : E.clean.fixed ↔ E.fixed := by
  unfold Entry.clean; split <;> simp [Entry.fixed_def]
theorem fixed_setLive (E : Entry) (b : Bool) : ({E with live := b} : Entry).fixed ↔ E.fixed := by
  simp [Entry.fixed_def]
theorem fixed_setHeld (E : Entry) (H : List Dep) : ({E with held := H} : Entry).fixed ↔ E.fixed := by
  simp [Entry.fixed_def]
theorem fixed_setHeldFresh (E : Entry) (f : Bool) (H : List Dep) :
    ({E with heldFresh := f, held := H} : Entry).fixed ↔ E.fixed := by
  simp [Entry.fixed_def]
theorem clean_mode (E : Entry) : E.clean.mode = E.mode := by unfold Entry.clean; split <;> rfl
@[simp] theorem clean_heldFresh (E : Entry) : E.clean.heldFresh = E.heldFresh := by unfold Entry.clean; split <;> rfl
theorem clean_ty (E : Entry) : E.clean.ty = E.ty := by unfold Entry.clean; split <;> rfl
theorem clean_live (E : Entry) : E.clean.live = E.live := by unfold Entry.clean; split <;> rfl

@[simp] theorem Entry.clean_fresh (E : Entry) : E.clean.fresh = E.fresh := by
  unfold Entry.clean; split <;> rfl

/-- A live binding that holds memory is not cleaned. -/
theorem Entry.clean_eq {E : Entry} (hl : E.live = true) (hn : E.ty ≠ .int) : E.clean = E := by
  unfold Entry.clean; rw [ite_eq_right]; rintro ⟨_, h | h⟩
  · exact hn h
  · rw [hl] at h; cases h
theorem clean_fixed {E : Entry} (h : E.fixed) : E.clean = E := by
  unfold Entry.clean; rw [ite_eq_right (fun hc => hc.1 h)]
theorem clean_id {E : Entry} (h : E.ty ≠ .int ∨ E.mode = .rootb) (hl : E.live = true) : E.clean = E := by
  unfold Entry.clean; rw [ite_eq_right]; rintro ⟨h1, h2 | h2⟩
  · rcases h with h | h
    · exact h h2
    · exact h1 (Or.inl h)
  · rw [hl] at h2; cases h2

/-- Moving a binding out (`live` and `dtor` cleared) keeps whether it is
    fixed: that is its mode and type. -/
theorem fixed_moveOut (E : Entry) : ({E with live := false, dtor := false} : Entry).fixed ↔ E.fixed := by
  simp [Entry.fixed]

theorem hits_false_dep {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : hits e hv x E = false)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) (d : Dep) (hd : d ∈ E.vdeps) (hr : d.root = x) :
    e.kills hv d.kind = false := by
  cases hk : e.kills hv d.kind with
  | false => rfl
  | true =>
    have : hits e hv x E = true := by
      unfold hits
      simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq, List.any_eq_true]
      refine ⟨?_, d, hd, hr, hk⟩
      rcases hn with h' | h'
      · exact Or.inl h'
      · exact Or.inr (by rw [h'])
    rw [this] at h; cases h

theorem mem_zip_of {ps : List (PMode × Ty)} {as : List Var} {v : Nat} {p : PMode × Ty}
    (hv : ps[v]? = some p) (hva : v < as.length) : (p, as.getD v 0) ∈ ps.zip as := by
  have hvl : v < ps.length := (List.getElem?_eq_some_iff.mp hv).1
  refine List.mem_iff_getElem.mpr ⟨v, by simp only [List.length_zip]; omega, ?_⟩
  simp [List.getD, hva, (List.getElem?_eq_some_iff.mp hv).2]

theorem held_vdeps {E : Entry} {r : Var} (h : r ∈ roots E.held) : r ∈ roots E.vdeps := by
  simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at h ⊢; exact Or.inr h

theorem held_memDeps_vdeps {E : Entry} {r : Var} (h : r ∈ roots (memDeps E.held)) :
    r ∈ roots (memDeps E.vdeps) := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp h
  obtain ⟨hd, hn⟩ := List.mem_filter.mp hd
  exact List.mem_map_of_mem (List.mem_filter.mpr ⟨by unfold Entry.vdeps; exact List.mem_append_right _ hd, hn⟩)

/-- AGORA-1077: a call's after-context reaches no binding from itself where
    the context before reached none: a borrowed parameter keeps what it
    held, anchored where the call moves nothing (`RootbAnchRS`); a binding
    the call leaves alone holds what it held; an argument the call changes
    holds nothing rooted at itself, and no borrowed parameter reaches it. -/
theorem callPost_noSelf_of {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} (hc : CallT P Γ F f args E Γ1) (hw : CtxWF Γ) (hns : NoSelf Γ)
    (hanc' : ∀ fn, P[f]? = some fn → ∀ q E0, Γ q = some E0 → E0.mode = .rootb → ∀ d ∈ E0.vdeps,
      d.kind.isName = false → ∀ i b t, fn.params[i]? = some (.inout b, t) → args.getD i 0 ≠ d.root) :
    NoSelf Γ1 := by
  have hsd := CallT.noSelfDep hP hc hns.noSelfDep
  obtain ⟨-, hdm, -⟩ := CallT.wf hP hc hw
  obtain ⟨fn, hf, hlen, hargs, _, _, rfl, rfl, _⟩ := hc
  -- a borrowed parameter after the call is one before, holding what it held
  have hrb : ∀ q E1, callPost Γ fn args q = some E1 → E1.mode = .rootb →
      ∃ E0, Γ q = some E0 ∧ E0.mode = .rootb ∧ (E1.live = true → E0.live = true) ∧
        E1.vdeps = E0.vdeps := by
    intro q E1 hq hm
    obtain ⟨E2, h2, -, hm2, hp2, hh2, hl2⟩ := killNames_get _ hq
    obtain ⟨Ey, hEy, hmy⟩ := hdm.2 q E1 hq
    have hmy' : Ey.mode = .rootb := by rw [← hmy]; exact hm
    have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ q := by
      intro pa hpa hmo hpy
      obtain ⟨k, hk, _, rfl⟩ := RSetup.mem_zip_getD hpa
      simp only at hmo hpy
      obtain ⟨Ea, hEa, _, hok, _⟩ := hargs k hk
      rw [hpy, hEy] at hEa; cases hEa
      generalize hp : fn.params[k] = p at hmo hok
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp => cases hmo
      | sink => obtain ⟨_, hmo', _⟩ := hok; rw [hmy'] at hmo'; cases hmo'
      | inout b => obtain ⟨_, hcd, _⟩ := hok; exact hcd.not_rootb hmy'
    obtain ⟨E0, h0, -, hm0, hp0, hh0, hl0⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
    refine ⟨E0, h0, by rw [← hm0, ← hm2]; exact hm, fun hl => (hl0 (hl2 hl).1).1, ?_⟩
    unfold Entry.vdeps; rw [hm2, hp2, hh2, hm0, hp0, hh0]
  -- no borrowed parameter holds an argument the call changes
  have hanc := hanc' fn hf
  -- a reach among borrowed parameters after the call is one before
  have hreach : ∀ p r, Reaches (callPost Γ fn args) p r → ∀ Ep, callPost Γ fn args p = some Ep →
      Ep.mode = .rootb → Ep.live = true → Reaches Γ p r := by
    intro p r h
    induction h with
    | dir hv hd hn ho =>
      intro Ep hp hm _
      rw [hv, Option.some.injEq] at hp; subst hp
      obtain ⟨E0, h0, _, _, hvd⟩ := hrb _ _ hv hm
      exact .dir h0 (hvd ▸ hd) hn ho
    | @thru w p' r' Ep' h1 hp hm hl h2 ih1 ih2 =>
      intro Ew hw' hmw hlw
      obtain ⟨E0, h0, hm0, hl0, _⟩ := hrb _ _ hp hm
      exact .thru (ih1 Ew hw' hmw hlw) h0 hm0 (hl0 hl) (ih2 Ep' hp hm hl)
  intro v Ev hv hl hn hr
  obtain ⟨E1, d, hv1, hd, hnm, hko, hrd⟩ := hr.first
  rw [hv, Option.some.injEq] at hv1; subst hv1
  rcases hrd with hrd | ⟨Ep, hp, hm, hpl, hpr⟩
  · by_cases hk : d.kind = .own
    · exact hko hk hrd
    · exact hsd v _ hv hl hn d hd hnm hk hrd
  have hpr' := hreach _ _ hpr Ep hp hm hpl
  obtain ⟨Ep0, hp0, hmp0, hlp0, _⟩ := hrb _ _ hp hm
  by_cases hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ v
  · -- a binding the call leaves alone: as it was
    obtain ⟨E2, h2, ht2, hm2, hp2, hh2, hl2⟩ := killNames_get _ hv
    obtain ⟨E0, h0, ht0, hm0, hp0', hh0, hl0⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
    have hd0 : d ∈ E0.vdeps := by
      unfold Entry.vdeps at hd ⊢; rwa [← hm0, ← hp0', ← hh0, ← hm2, ← hp2, ← hh2]
    have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := by rw [← ht0, ← hm0, ← ht2, ← hm2]; exact hn
    exact hns v E0 h0 (hl0 (hl2 hl).1).1 hn0 (.thru (.dir h0 hd0 hnm hko) hp0 hmp0 (hlp0 hpl) hpr')
  · obtain ⟨pa, hpa, hmo, hpv⟩ : ∃ pa ∈ fn.params.zip args, pa.1.1.moves = true ∧ pa.2 = v :=
      Classical.byContradiction fun hne => hmv fun pa hpa hmo hpv => hne ⟨pa, hpa, hmo, hpv⟩
    obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
    simp only at hmo hpv
    obtain ⟨q, Eq, hq, hqm, _, d', hd', hn', hr'⟩ := hpr'.last Ep0 hp0 hmp0 (hlp0 hpl)
    generalize hpk : fn.params[k] = p at hmo
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp => cases hmo
    | inout b =>
      exact hanc q Eq hq hqm d' hd' hn' k b t (by rw [List.getElem?_eq_getElem hk, hpk]) (hpv.trans hr'.symm)
    | sink =>
      -- a binding the call moves is dead after it
      obtain ⟨E2, h2, -, -, -, -, hl2⟩ := killNames_get _ hv
      have hak : args[k]? = some v := by
        rw [← hpv, List.getElem?_eq_getElem hka]; simp [List.getD, List.getElem?_eq_getElem hka]
      have huniq : ∀ k', k' ≠ k → args[k']? ≠ some v := by
        intro k' hk' he
        have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
        have hgd : args.getD k' 0 = v := by simp [List.getD, he]
        obtain ⟨_, _, _, _, hmvs, _⟩ := hargs k hk
        exact ((hmvs (by rw [hpk]; rfl)).2.2.2.2 k' (hlen ▸ hk'l) hk').1 (hgd.trans hpv.symm)
      have := (callPostAux_at fn.params args 0 k Γ hak huniq
        (by rw [List.getElem?_eq_getElem hk, hpk]) rfl E2 h2).2.2.2.2 (hl2 hl).1
      simp [postEnt] at this

/-- ... anchored where the call moves nothing (`RootbAnchRS`). -/
theorem callPost_noSelf {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} (hc : CallT P Γ F f args E Γ1) (hw : CtxWF Γ) (hns : NoSelf Γ)
    (hanch : RootbAnchRS Γ F args) : NoSelf Γ1 := by
  refine callPost_noSelf_of hP hc hw hns fun fn hf => ?_
  obtain ⟨fn', hf', hlen, hargs, -⟩ := hc
  rw [hf] at hf'; cases hf'
  intro q E0 h0 hm0 d hd0 hnm i b t hp hv
  have hb : d.kind.bound = .none := by
    cases hk : d.kind <;> simp_all [Kind.bound, Kind.isName]
  have hvl : i < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
  have hpv : fn.params[i] = (.inout b, t) := (List.getElem?_eq_some_iff.mp hp).2
  obtain ⟨Ea, hEa, _, hok, hmvs, _⟩ := hargs i hvl
  have hnF := (hmvs (by rw [hpv]; rfl)).1
  rcases hanch q E0 h0 hm0 d hd0 hb with hF | ⟨_, Er, hEr, hmr, _⟩ | ⟨_, hna, _⟩
  · exact hnF (hv ▸ hF)
  · rw [← hv, hEa] at hEr; cases hEr
    rw [hpv] at hok; obtain ⟨_, hcd, _⟩ := hok
    rcases hcd with h' | ⟨_, h', _⟩ <;> rw [h'] at hmr <;> cases hmr
  · exact hna (hv ▸ RSetup.getD_mem' (hlen ▸ hvl))

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

theorem _root_.A2.CallA.argE_eq (h : CallA Γ F fn args) {i : Nat} (hi : i < fn.params.length) :
    ∃ Ea, Γ (args.getD i 0) = some Ea ∧ argE Γ (args.getD i 0) = Ea := by
  obtain ⟨Ea, hEa, _⟩ := h.arg i hi; exact ⟨Ea, hEa, by unfold argE; rw [hEa]; rfl⟩

theorem lt_of_get {i : Nat} {p : PMode × Ty} (hp : fn.params[i]? = some p) : i < fn.params.length :=
  (List.getElem?_eq_some_iff.mp hp).1

theorem get_of {i : Nat} {p : PMode × Ty} (hp : fn.params[i]? = some p) :
    fn.params[i]'(lt_of_get hp) = p := (List.getElem?_eq_some_iff.mp hp).2

/-- A2-drop.2: an armed binding after the call is one before it, viewing no more. -/
theorem post_armed (h : CallH P Γ F x fn args base kv) {y : Var} {E1 : Entry}
    (hy : callPost Γ fn args y = some E1) (hd : E1.dtor = true) : ∃ E0, Γ y = some E0 ∧ E0.dtor = true ∧
      E1.mode = E0.mode ∧ E1.ty = E0.ty ∧ ∀ d ∈ E1.vdeps, d.kind.isName = false → d ∈ E0.vdeps := by
  unfold callPost at hy
  obtain ⟨E2, h2, hdt, hm, ht, hvd, _⟩ := killNames_flags _ hy
  rw [hdt] at hd
  obtain ⟨E0, h0, hd0, hm0, ht0, hs0⟩ := callPostAux_armed h.wf.arm fn.params args 0 Γ
    (fun y E1 hy hd => ⟨E1, hy, hd, rfl, rfl, fun _ h _ => h⟩)
    (fun j hj b hb Ea ha hd => absurd hd (by rw [h.dsafe.2.2 j hj b hb Ea ha]; simp)) y E2 h2 hd
  exact ⟨E0, h0, hd0, hm.trans hm0, ht.trans ht0, fun d hdd hnm => hs0 d (hvd ▸ hdd) hnm⟩

theorem post_dbind (_h : CallH P Γ F x fn args base kv) {y : Var} {E1 : Entry}
    (hy : callPost Γ fn args y = some E1) (hd : E1.dbind = true) : ∃ E0, Γ y = some E0 ∧ E0.dbind = true := by
  unfold callPost at hy
  obtain ⟨E2, h2, _, _, _, _, hb⟩ := killNames_flags _ hy
  rw [hb] at hd
  exact callPostAux_dbind fn.params args 0 Γ (fun y E1 hy hd => ⟨E1, hy, hd⟩) y E2 h2 hd

/-- A caller binding the call neither moves nor hands over keeps its flags. -/
theorem post_frame_flags (_h : CallH P Γ F x fn args base kv) {y : Var}
    (hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y) {E1 : Entry}
    (h1 : callPost Γ fn args y = some E1) : ∃ E0, Γ y = some E0 ∧ E1.dtor = E0.dtor ∧ E1.dbind = E0.dbind := by
  unfold callPost at h1
  obtain ⟨E2, h2, hdt, _, _, _, hb⟩ := killNames_flags _ h1
  obtain ⟨E0, h0, hd0, hb0⟩ := callPostAux_frame_flags fn.params args 0 Γ hmv E2 h2
  exact ⟨E0, h0, hdt.trans hd0, hb.trans hb0⟩

/-- `hitsMem` reads only memory views, by kind: fewer of them, no more hits. -/
theorem hitsMem_sub {e : Eff} {hv : Bool} {r : Var} {E E0 : Entry} (hm : E.mode = E0.mode) (ht : E.ty = E0.ty)
    (hs : ∀ d ∈ E.vdeps, d.kind.isName = false → d ∈ E0.vdeps) (h0 : hitsMem e hv r E0 = false) :
    hitsMem e hv r E = false := by
  unfold hitsMem at h0 ⊢
  rw [hm, ht]
  cases hg : (E0.ty != .int || E0.mode == .rootb) with
  | false => rfl
  | true =>
    rw [hg, Bool.true_and, List.any_eq_false] at h0
    simp only [Bool.true_and, List.any_eq_false]
    intro d hd hk
    simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_true'] at hk
    exact h0 d (hs d hd (by simpa using hk.1.2)) (by simp [hk.1.1, hk.1.2, hk.2])

/-- Roots reached from an argument are outside the callee and stay roots in the frame. -/
theorem post_root (h : CallH P Γ F x fn args base kv) {r : Var} {Er : Entry} (hr : Γ r = some Er)
    (hro : Er.mode.isRoot = true) : ∃ E', callPost Γ fn args r = some E' ∧ E'.mode.isRoot = true := by
  obtain ⟨E', h', hm⟩ := h.postdm.get hr
  exact ⟨E', h', by rw [hm]; exact hro⟩

theorem ren_inj (h : CallH P Γ F x fn args base kv) (v w : Nat)
    (he : callRen fn.params args base v = callRen fn.params args base w) : v = w := by
  rcases callRen_cases fn.params args base v with ⟨b, t, hv, hrv⟩ | ⟨hv, hrv⟩ <;>
  rcases callRen_cases fn.params args base w with ⟨b', t', hw, hrw⟩ | ⟨hw, hrw⟩ <;>
  rw [hrv, hrw] at he
  · have hvl := lt_of_get hv
    have hwl := lt_of_get hw
    exact (h.moving hwl hvl (by rw [get_of hw]; rfl) he)
  · exact absurd (he ▸ h.argLt (lt_of_get hv)) (Nat.not_lt.mpr (Nat.le_add_right _ _))
  · exact absurd (he ▸ h.argLt (lt_of_get hw)) (Nat.not_lt.mpr (Nat.le_add_right _ _))
  · exact Nat.add_left_cancel he

/-- What the callee may name through `ρ` is either fresh or an `inout` argument. -/
theorem ren_dom (_h : CallH P Γ F x fn args base kv) {v : Nat} {r : Var} (hr : callRen fn.params args base v = r)
    (hlt : r < base) : ∃ b t, fn.params[v]? = some (.inout b, t) ∧ args.getD v 0 = r := by
  rcases callRen_cases fn.params args base v with ⟨b, t, hv, hrv⟩ | ⟨_, hrv⟩
  · exact ⟨b, t, hv, hrv ▸ hr⟩
  · rw [hrv] at hr; subst hr; exact absurd hlt (Nat.not_lt.mpr (Nat.le_add_right _ _))

/-- A parameter is no ghost: the kept renaming is the plain one there. -/
theorem keptRen_param {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV} {v : Var}
    (hv : v < fn.params.length) : keptRen fn args base kv v = callRen fn.params args base v := by
  match kv with
  | none => rfl
  | some (j, u, sv) =>
    have : v ≠ keepIdx fn j := fun he => by
      have h1 := veq he; have h2 := vlt hv; unfold keepIdx at h1; omega
    simp [keptRen, this]

/-- ... nor a body variable. -/
theorem keptRen_body {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV} {v : Var}
    (hv : v < fn.nvars) : keptRen fn args base kv v = callRen fn.params args base v := by
  match kv with
  | none => rfl
  | some (j, u, sv) =>
    have : v ≠ keepIdx fn j := fun he => by
      have h1 := veq he; have h2 := vlt hv; unfold keepIdx at h1; omega
    simp [keptRen, this]

/-- The symbolic names are of parameters, which the kept renaming renames
    as the plain one. -/
theorem rds_sym {fn : Fn} {args : List Var} {base : Nat} (kv : KeptV) :
    rds (keptRen fn args base kv) (symNames fn.params) = rds (callRen fn.params args base) (symNames fn.params) := by
  unfold rds
  apply List.map_congr_left
  intro d hd
  obtain ⟨w, b, t, rfl, hp, _⟩ := mem_symNames' hd
  simp only [Dep.ren]
  rw [keptRen_param (List.getElem?_eq_some_iff.mp hp).1]

/-- AGORA-1174: what `KeptOK` says of the view a call keeps. -/
theorem kept_get (h : CallH P Γ F x fn args base kv) {j : Nat} {u : Ty} {sv : Var}
    (hk : kv = some (j, u, sv)) :
    j ∈ fn.keeps ∧ fn.params[j]? = some (.sink, .vec u) ∧ Γ sv = some (ghostE u (args.getD j 0)) ∧
      sv ∉ F ∧ sv ≠ x ∧ sv ∉ args ∧ (∀ v E, Γ v = some E → sv ∉ roots E.vdeps) ∧
      sv < base := by
  have h2 := h.keptLt j u sv hk
  have h1 := h.kept
  rw [hk] at h1
  obtain ⟨a1, a2, a3, a4, a5, a6, a7⟩ := h1
  exact ⟨a1, a2, a3, a4, a5, a6, a7, h2⟩

/-- ... it is no plain renaming's image. -/
theorem kept_notRen (h : CallH P Γ F x fn args base kv) {j : Nat} {u : Ty} {sv : Var}
    (hk : kv = some (j, u, sv)) (w : Var) : callRen fn.params args base w ≠ sv := by
  obtain ⟨_, _, _, _, _, hsa, _, hlt⟩ := h.kept_get hk
  intro he
  rcases callRen_cases fn.params args base w with ⟨b, t, hw, hr⟩ | ⟨_, hr⟩ <;> rw [hr] at he
  · have hwl : w < args.length := by rw [h.len]; exact lt_of_get hw
    apply hsa; rw [← he, List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hwl]
    exact List.getElem_mem hwl
  · have h' := hlt; rw [← he] at h'; exact absurd h' (Nat.not_lt.mpr (Nat.le_add_right _ _))

/-- The kept view is no root an argument holds memory at. -/
theorem kept_notCallR (h : CallH P Γ F x fn args base kv) {j : Nat} {u : Ty} {sv : Var}
    (hk : kv = some (j, u, sv)) : sv ∉ callR Γ args := by
  intro hm
  obtain ⟨a, _, _, hr⟩ := mem_callR.mp hm
  obtain ⟨_, _, _, _, _, _, hno, _⟩ := h.kept_get hk
  unfold argE at hr
  cases ha : Γ a with
  | none => rw [ha] at hr; simp [intE, memDeps, roots] at hr
  | some E =>
    rw [ha] at hr; simp only [Option.getD_some] at hr
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp (held_memDeps_vdeps hr)
    exact hno a E ha (List.mem_map_of_mem (f := Dep.root) (List.mem_filter.mp hd).1)

theorem kren_inj (h : CallH P Γ F x fn args base kv) (v w : Nat)
    (he : keptRen fn args base kv v = keptRen fn args base kv w) : v = w := by
  rcases keptRen_cases fn args base kv v with ⟨hv, hrv⟩ | ⟨j, u, sv, hk, rfl, hrv⟩ <;>
  rcases keptRen_cases fn args base kv w with ⟨hw, hrw⟩ | ⟨j', u', sv', hk', rfl, hrw⟩ <;>
  rw [hrv, hrw] at he
  · exact h.ren_inj v w he
  · exact absurd he (h.kept_notRen hk' v)
  · exact absurd he.symm (h.kept_notRen hk w)
  · rw [hk] at hk'; cases hk'; rfl

/-- At or past `base`, the kept renaming is the plain one. -/
theorem kren_ge (h : CallH P Γ F x fn args base kv) {v : Nat} {r : Var}
    (hr : keptRen fn args base kv v = r) (hge : base ≤ r) : callRen fn.params args base v = r := by
  rcases keptRen_cases fn args base kv v with ⟨_, hrv⟩ | ⟨j, u, sv, hk, _, hrv⟩
  · rw [← hrv]; exact hr
  · rw [hrv] at hr; subst hr
    exact absurd (h.kept_get hk).2.2.2.2.2.2.2 (Nat.not_lt.mpr hge)

/-- What the callee may name below `base` is an `inout` argument, or the
    view a call keeps (AGORA-1174). -/
theorem kren_dom (h : CallH P Γ F x fn args base kv) {v : Nat} {r : Var}
    (hr : keptRen fn args base kv v = r) (hlt : r < base) :
    (∃ b t, fn.params[v]? = some (.inout b, t) ∧ args.getD v 0 = r) ∨
      ∃ j u, kv = some (j, u, r) ∧ v = keepIdx fn j := by
  rcases keptRen_cases fn args base kv v with ⟨_, hrv⟩ | ⟨j, u, sv, hk, rfl, hrv⟩
  · exact Or.inl (h.ren_dom (hrv ▸ hr) hlt)
  · rw [hrv] at hr; subst hr; exact Or.inr ⟨j, u, hk, rfl⟩

theorem notRen_root (h : CallH P Γ F x fn args base kv) {j : Nat} (hj : j < fn.params.length) {r : Var}
    (hr : r ∈ roots (memDeps (argE Γ (args.getD j 0)).vdeps)) (hrlt : r < base) :
    ∀ w, keptRen fn args base kv w ≠ r := by
  intro w hw
  rcases h.kren_dom hw hrlt with ⟨b, t, hwp, rfl⟩ | ⟨j', u, hk, _⟩
  · exact h.moving_root (lt_of_get hwp) hj (by rw [get_of hwp]; rfl) hr
  · obtain ⟨_, _, _, _, _, _, hno, _⟩ := h.kept_get hk
    obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hj
    obtain ⟨Ea', h1, hla, _⟩ := h.arg j hj
    rw [hEa] at h1; cases h1
    rw [hae] at hr
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    exact hno _ Ea hEa (List.mem_map_of_mem (List.mem_filter.mp hd).1)

theorem frame_some (_h : CallH P Γ F x fn args base kv) {y : Var} {E : Entry}
    (hy : (callS Γ F fn args base x kv).Φ y = some E) :
    (∀ v, keptRen fn args base kv v ≠ y) ∧ ∃ E1, setE (callPost Γ fn args) x (callX fn) y = some E1 ∧
      E = E1.clean := by
  simp only [callS] at hy
  split at hy
  · cases hy
  · rename_i hn
    refine ⟨fun v hv => hn ⟨v, hv⟩, ?_⟩
    cases h1 : setE (callPost Γ fn args) x (callX fn) y with
    | none => rw [h1] at hy; cases hy
    | some E1 => rw [h1] at hy; cases hy; exact ⟨E1, rfl, rfl⟩

theorem frame_of (_h : CallH P Γ F x fn args base kv) {y : Var} (hy : ∀ v, keptRen fn args base kv v ≠ y)
    (hyx : y ≠ x) : (callS Γ F fn args base x kv).Φ y = (callPost Γ fn args y).map Entry.clean := by
  simp only [callS]
  rw [ite_eq_right (fun ⟨v, hv⟩ => hy v hv)]
  simp [setE, upd_ne _ _ hyx]

theorem post_lt (h : CallH P Γ F x fn args base kv) {y : Var} {E : Entry} (hy : callPost Γ fn args y = some E) :
    y < base := by
  have := h.postdm.1 y; rw [hy] at this
  cases h0 : Γ y with
  | none => rw [h0] at this; cases this
  | some E0 => exact h.domlt y E0 h0

theorem post_ne_x (h : CallH P Γ F x fn args base kv) {y : Var} {E : Entry} (hy : callPost Γ fn args y = some E) :
    y ≠ x := by
  intro e; subst e
  have := h.postdm.1 y; rw [hy, h.fresh] at this; cases this

/-- What a call of a function with `thru` parameters will ask of their
    arguments (`ThruArgsOK`), here of none. -/
theorem thruArgsOK (h : CallH P Γ F x fn args base kv) : ThruArgsOK Γ F fn args := h.thruCall.2

/-- ... where the call runs, each root a live owner that may undergo
    `.drop` and holds nothing (no region is bound). -/
theorem thruArgs (h : CallH P Γ F x fn args base kv) (p : Nat) (hp : p ∈ fn.thruOn) :
    ∃ Ea, Γ (argRootOf Γ (args.getD p 0)) = some Ea ∧ Ea.live = true ∧ canDo Ea.mode .drop ∧
      argRootOf Γ (args.getD p 0) ∉ F ∧ Ea.dbind = false ∧ DtorSafe Γ .drop false (argRootOf Γ (args.getD p 0)) ∧
      (∀ v E, Γ v = some E → E.live = true → (v ≠ args.getD p 0 ∨ ¬ argPart Γ (args.getD p 0)) →
        hits .drop false (argRootOf Γ (args.getD p 0)) E = false) ∧
      (∀ j < args.length, j ≠ p → ∀ Eb, Γ (args.getD j 0) = some Eb →
        argRootOf Γ (args.getD p 0) ∉ roots Eb.vdeps) ∧
      (∀ j < args.length, j ≠ p → args.getD j 0 ≠ argRootOf Γ (args.getD p 0) ∧
        args.getD j 0 ≠ args.getD p 0) ∧
      (∀ i (hi : i < fn.params.length),
        (fn.params[i].1 = .sink → hits .replace false (args.getD i 0) Ea = false) ∧
        ∀ b, fn.params[i].1 = .inout b → hits b fn.params[i].2.elem.holdsView (args.getD i 0) Ea = false) ∧
      (∀ d ∈ mutNames Γ args, hits d.kind.bound false d.root Ea = false) ∧
      argRootOf Γ (args.getD p 0) ∉ roots (argE Γ (args.getD p 0)).held ∧
      (∀ d ∈ (argE Γ (args.getD p 0)).path, d.root = argRootOf Γ (args.getD p 0) → d.kind.isName = false) ∧
      ((argRootOf Γ (args.getD p 0) = args.getD p 0 ∧ argKindOf Γ (args.getD p 0) = .self) ∨
        ∃ Eb, Γ (args.getD p 0) = some Eb ∧ Eb.live = true ∧
          (argKindOf Γ (args.getD p 0) = .self → Eb.ty = Ea.ty) ∧ memDeps Eb.held = [] ∧
          Eb.ty ≠ .int ∧ (argKindOf Γ (args.getD p 0)).viaPay ≠ true) ∧
      (argKindOf Γ (args.getD p 0) ≠ .self → p ∈ fn.thruPart) := by
  obtain ⟨Ea, hEa, hl, hc, hF, hdb, hds, hno, h8, h9, hsv, hmut, hsh, hsp, hshape, hpart, _⟩ := h.thruCall.2 p hp
  have hnr := h.noRegion _ _ hEa
  have hte : thruEff Γ (argRootOf Γ (args.getD p 0)) .drop = .drop := by
    unfold thruEff; rw [ite_eq_right]; intro ⟨hm, _⟩
    have : argE Γ (argRootOf Γ (args.getD p 0)) = Ea := by unfold argE; rw [hEa]; rfl
    rw [this] at hm; exact hnr hm
  rw [hte] at hds hno
  exact ⟨Ea, hEa, hl.live hnr, (hc.resolve_right fun ⟨hm, _⟩ => hnr hm).1, hF, hdb, hds, hno, h8, h9, hsv,
    hmut, hsh, hsp, hshape, hpart⟩

/-- ... at an owner: no region at run time, so the change at it is `.drop`. -/
theorem thruEff_root (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruOn) (e : Eff) :
    thruEff Γ (argRootOf Γ (args.getD p 0)) e = e := by
  obtain ⟨Ea, hEa, _⟩ := h.thruCall.2 p hp
  have hnr := h.noRegion _ _ hEa
  unfold thruEff; rw [ite_eq_right]; intro ⟨hm, _⟩
  have : argE Γ (argRootOf Γ (args.getD p 0)) = Ea := by unfold argE; rw [hEa]; rfl
  rw [this] at hm; exact hnr hm

/-- ... and holds nothing. -/
theorem thruRoot_held (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruOn) :
    ∃ Ea, Γ (argRootOf Γ (args.getD p 0)) = some Ea ∧ Ea.held = [] := by
  obtain ⟨Ea, hEa, _, hc, _⟩ := h.thruCall.2 p hp
  have hnr := h.noRegion _ _ hEa
  exact ⟨Ea, hEa, (hc.resolve_right fun ⟨hm, _⟩ => hnr hm).2.1⟩

/-- AGORA-1316 (stage 4b): the way a `thru` argument reaches its root is no
    name ... -/
theorem thruKind_notName (_h : CallH P Γ F x fn args base kv) {p : Nat} (_hp : p ∈ fn.thruOn) :
    (argKindOf Γ (args.getD p 0)).isName = false := by
  rcases argRootOf_cases Γ (args.getD p 0) with ⟨_, hk⟩ | ⟨_, hmd⟩
  · rw [hk]; rfl
  · have : (⟨argRootOf Γ (args.getD p 0), argKindOf Γ (args.getD p 0)⟩ : Dep) ∈
        memDeps (argE Γ (args.getD p 0)).path := by rw [hmd]; simp
    simpa using (List.mem_filter.mp this).2

/-- ... and goes through no share. -/
theorem thruKind_viaPay (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruOn) :
    (argKindOf Γ (args.getD p 0)).viaPay ≠ true := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, hshape, _⟩ := h.thruCall.2 p hp
  rcases hshape with ⟨_, hk⟩ | ⟨_, _, _, _, _, _, hkvp⟩
  · rw [hk]; simp [Kind.viaPay]
  · exact hkvp

/-- ... of a type that is no integer and holds no view. -/
theorem thruRoot_ty (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruOn) :
    ∃ Ea, Γ (argRootOf Γ (args.getD p 0)) = some Ea ∧ Ea.ty ≠ .int ∧ Ea.ty.holdsView = false := by
  obtain ⟨Ea, hEa, _, hc, _⟩ := h.thruCall.2 p hp
  have hnr := h.noRegion _ _ hEa
  obtain ⟨_, _, hvf, hne⟩ := hc.resolve_right fun ⟨hm, _⟩ => hnr hm
  exact ⟨Ea, hEa, hne, hvf⟩

/-- AGORA-1316 (stage 4b): at run time an argument that is a part
    (`argPart`) is a part-lend, of a kind other than the whole, at a part
    parameter ... -/
theorem part_kind (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruOn)
    (hpa : argPart Γ (args.getD p 0)) : argKindOf Γ (args.getD p 0) ≠ .self ∧ p ∈ fn.thruPart := by
  obtain ⟨Ea, hEa, _⟩ := h.thruCall.2 p hp
  have hk : argKindOf Γ (args.getD p 0) ≠ .self := by
    rcases hpa with hk | ⟨hm, _⟩
    · exact hk
    · exfalso
      have : argE Γ (argRootOf Γ (args.getD p 0)) = Ea := by unfold argE; rw [hEa]; rfl
      rw [this] at hm; exact h.noRegion _ _ hEa hm
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hpart⟩ := h.thruArgs p hp
  exact ⟨hk, hpart hk⟩

/-- ... so the end at its root ends it: it is dead after the call. -/
theorem part_dead (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruOn)
    (hpa : argPart Γ (args.getD p 0)) {E : Entry} (hE : callPost Γ fn args (args.getD p 0) = some E) :
    E.live = false := by
  obtain ⟨hk, hpp⟩ := h.part_kind hp hpa
  obtain ⟨Er, hEr, _, _, _, _, _, _, _, hne, _, _, _, hsp, hshape, _⟩ := h.thruArgs p hp
  obtain ⟨t, hpt⟩ := Fn.mem_thruOn hp
  have hplt : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  have hpa' : p < args.length := h.len ▸ hplt
  cases hl : E.live
  · rfl
  · exfalso
    obtain ⟨E2, h2, _, _, _, _, hl2⟩ := killNames_get _ hE
    -- the argument is moved by no other parameter
    have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ args.getD p 0 := by
      intro pa hpa0 hm he
      obtain ⟨k, hk', hka, rfl⟩ := RSetup.mem_zip_getD hpa0
      by_cases hkp : k = p
      · subst hkp
        simp only at hm; rw [List.getElem?_eq_getElem hk'] at hpt
        rw [Option.some.inj hpt] at hm; cases hm
      · exact (hne k hka hkp).2 he
    obtain ⟨E0, h0, _, hm0, hp0, _, h5⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
    have hs := (h5 (hl2 hl).1).2.2 p (args.getD p 0) t (by simp [List.getD, hpa'])
      (by simpa using hpt) (by simpa using hp) (by simpa using hpp)
    rw [h.thruEff_root hp] at hs
    -- ... but it reaches its root otherwise than whole: a `.drop` there hits it
    have hra : ¬ (argRootOf Γ (args.getD p 0) = args.getD p 0 ∧ argKindOf Γ (args.getD p 0) = .self) :=
      fun ⟨_, h2'⟩ => hk h2'
    obtain ⟨Eb, hEb, _, _, _, hntb, hkvp⟩ := hshape.resolve_left hra
    rw [hEb] at h0; cases h0
    have hae : argE Γ (args.getD p 0) = E0 := by unfold argE; rw [hEb]; rfl
    obtain ⟨hmb, hmd⟩ : E0.mode = .bor ∧
        memDeps E0.path = [⟨argRootOf Γ (args.getD p 0), argKindOf Γ (args.getD p 0)⟩] := by
      rcases argRootOf_cases Γ (args.getD p 0) with h1 | ⟨hmb, hmd⟩
      · exact absurd h1.2 hk
      · rw [hae] at hmb hmd; exact ⟨hmb, hmd⟩
    have hin : (⟨argRootOf Γ (args.getD p 0), argKindOf Γ (args.getD p 0)⟩ : Dep) ∈ E0.path :=
      (List.mem_filter.mp (by rw [hmd]; simp : _ ∈ memDeps E0.path)).1
    have hkn : (argKindOf Γ (args.getD p 0)).isName = false := by
      have := (List.mem_filter.mp (by rw [hmd]; simp :
        (⟨argRootOf Γ (args.getD p 0), argKindOf Γ (args.getD p 0)⟩ : Dep) ∈ memDeps E0.path)).2
      simpa using this
    have hhit : hits .drop false (argRootOf Γ (args.getD p 0)) E0 = true := by
      unfold hits
      simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq, List.any_eq_true]
      refine ⟨Or.inl hntb, ⟨argRootOf Γ (args.getD p 0), argKindOf Γ (args.getD p 0)⟩, ?_, rfl,
        Eff.drop_kills_of hk hkn hkvp⟩
      simp only [Entry.vdeps, hmb, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte]
      exact List.mem_append_left _ hin
    rw [hhit] at hs; cases hs

/-- A borrowed parameter's view of its argument, at a parameter that is no
    `thru` one ... -/
theorem pe_not (_h : CallH P Γ F x fn args base kv) {v : Var} (hc : fn.thruOn.contains v = false) :
    (callS Γ F fn args base x kv).pe v = callPe Γ fn.params args v := by
  show thruPe Γ fn args v = _; unfold thruPe; rw [ite_eq_right (by rw [hc]; simp)]

/-- ... and at a `thru` one, the view of nothing. -/
theorem pe_thru (_h : CallH P Γ F x fn args base kv) {v : Var} (hc : fn.thruOn.contains v = true) :
    (callS Γ F fn args base x kv).pe v = ⟨.int, .rootb, true, [], [], false, false, false, false⟩ := by
  show thruPe Γ fn args v = _; unfold thruPe; rw [ite_eq_left hc]

/-- The borrowed parameters' views, where no parameter is a `thru` one. -/
theorem pe_eq (_h : CallH P Γ F x fn args base kv) (ht : fn.thruOn = []) :
    (callS Γ F fn args base x kv).pe = callPe Γ fn.params args := thruPe_nil ht

/-- What a parameter's region stands for, at a parameter that is no `thru`
    one: what its argument holds in memory. -/
theorem σ_param (_h : CallH P Γ F x fn args base kv) {j : Nat} (hj : j < fn.params.length)
    (hnt : j ∉ fn.thruOn) :
    (callS Γ F fn args base x kv).σ (fn.nvars + j) =
      if (argE Γ (args.getD j 0)).ty = .int then [] else coarseMem (argE Γ (args.getD j 0)).held := by
  simp only [callS]
  rw [ite_eq_left ⟨Nat.le_add_right _ _, Nat.add_lt_add_left hj _⟩]
  simp [hnt, Nat.add_sub_cancel_left]

/-- The roots the call changes through `thru` regions. -/
theorem T_eq (_h : CallH P Γ F x fn args base kv) : (callS Γ F fn args base x kv).T = thruArgsL Γ fn args := rfl

/-- AGORA-1316: an argument at a `thru` parameter is renamed to by no
    callee variable (it is no `inout` argument, the identity clause of
    `ThruArgsOK`, and no kept view), and the caller binds it as a live
    root. -/
theorem thru_facts (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL Γ fn args) :
    (∀ w, keptRen fn args base kv w ≠ a) ∧ ∃ Ea, Γ a = some Ea ∧ Ea.mode.isRoot = true ∧ Ea.live = true := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨Ea, hEa, hl, hcan, _, _, _, _, _, hne, _⟩ := h.thruArgs p hp
  obtain ⟨t, hpt⟩ := Fn.mem_thruOn hp
  have hplt : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  have hro : Ea.mode.isRoot = true := by
    rcases hcan with hm | ⟨b, hm, _⟩ <;> rw [hm] <;> rfl
  refine ⟨fun w hw => ?_, Ea, hEa, hro, hl⟩
  rcases h.kren_dom hw (h.domlt _ Ea hEa) with ⟨b, t', hwp, hwe⟩ | ⟨j, u, hk, _⟩
  · have hwp' : w ≠ p := fun e => by subst e; rw [hpt] at hwp; cases hwp
    have hwl : w < args.length := by rw [h.len]; exact (List.getElem?_eq_some_iff.mp hwp).1
    exact (hne w hwl hwp').1 hwe
  · -- (a `thru` callee keeps no view, `ThruCallOK`)
    exact absurd (h.kept_get hk).1 (by
      rw [(h.thruCall.1 (fun he => by rw [he] at hp; cases hp)).2.2.1]; simp)

theorem frame_root (h : CallH P Γ F x fn args base kv) {r : Var} {Er : Entry} (hr : Γ r = some Er)
    (hro : Er.mode.isRoot = true) (hout : ∀ v, keptRen fn args base kv v ≠ r) :
    ∃ E, (callS Γ F fn args base x kv).Φ r = some E ∧ E.mode.isRoot = true := by
  obtain ⟨E', h', hm'⟩ := h.post_root hr hro
  rw [h.frame_of hout (h.post_ne_x h')]
  exact ⟨E'.clean, by rw [h']; rfl, by rw [clean_mode]; exact hm'⟩

/-- The argument roots `R`: reached from an argument, so outside the callee. -/
theorem R_facts (h : CallH P Γ F x fn args base kv) {r : Var} (hr : r ∈ callR Γ args) :
    (∀ v, keptRen fn args base kv v ≠ r) ∧ ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  obtain ⟨a, ha, hn, hrh⟩ := mem_callR.mp hr
  obtain ⟨j, hj, rfl⟩ := mem_args ha
  have hjp : j < fn.params.length := h.len ▸ hj
  obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hjp
  obtain ⟨_, _, hl, _⟩ := h.arg j hjp
  rw [hae] at hn hrh
  have hvd := held_vdeps (roots_memDeps hrh)
  obtain ⟨Er, hEr, hro⟩ := h.wf _ Ea hEa (by obtain ⟨E', h1, h2, _⟩ := h.arg j hjp; rw [hEa] at h1; cases h1; exact h2)
    (Or.inl hn) r hvd
  refine ⟨h.notRen_root hjp (by rw [hae]; exact held_memDeps_vdeps hrh) (h.domlt r Er hEr), Er, hEr, hro⟩

theorem bound_isName {k : Kind} (h : k.bound ≠ .none) : k.isName = true := by
  cases k <;> simp_all [Kind.bound, Kind.isName]

theorem hits_clean {e : Eff} {hv : Bool} {r : Var} {E : Entry} (hl : E.live = true) :
    hits e hv r E.clean = hits e hv r E := by
  unfold Entry.clean
  split
  · rename_i hc
    obtain ⟨hrb, hc⟩ := hc
    rcases hc with hi | hd
    · have hb : (E.mode == Mode.rootb) = false := by
        simp only [beq_eq_false_iff_ne, ne_eq]; exact fun e => hrb (Or.inl e)
      simp [hits, hi, hb]
    · rw [hl] at hd; cases hd
  · rfl

/-- What the arguments hold by name: names in a live, non-integer argument. -/
theorem _root_.A2.CallA.argNames_mem (h : CallA Γ F fn args) {d : Dep} (hd : d ∈ argNames Γ args) :
    ∃ j < fn.params.length, ∃ Ea, Γ (args.getD j 0) = some Ea ∧ Ea.live = true ∧ Ea.ty ≠ .int ∧
      d ∈ Ea.vdeps ∧ d.kind.isName = true := by
  simp only [argNames, List.mem_flatMap] at hd
  obtain ⟨a, ha, hda⟩ := hd
  obtain ⟨j, hj, rfl⟩ := mem_args ha
  have hjp : j < fn.params.length := h.len ▸ hj
  obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hjp
  obtain ⟨_, h1, hl, _⟩ := h.arg j hjp
  rw [hEa] at h1; cases h1
  rw [hae] at hda
  split at hda
  · simp at hda
  · rename_i hn
    obtain ⟨hdv, hdn⟩ := List.mem_filter.mp hda
    exact ⟨j, hjp, Ea, hEa, hl, hn, hdv, hdn⟩

theorem _root_.A2.CallA.argNames_named (h : CallA Γ F fn args) {d : Dep} (hd : d ∈ argNames Γ args) :
    DepsNamed Γ [d] := by
  obtain ⟨j, _, Ea, hEa, hl, hn, hdv, _⟩ := h.argNames_mem hd
  exact DepsNamed.sub (h.names _ Ea hEa hl (Or.inl hn)) (fun d' hd' => by
    simp only [List.mem_singleton] at hd'; subst hd'; exact hdv)

theorem argNames_bound (h : CallH P Γ F x fn args base kv) {d : Dep} (hd : d ∈ argNames Γ args)
    (hb : d.kind.bound ≠ .none) : d.kind.bound ≠ .replace :=
  h.norepl d (List.mem_filter.mpr ⟨hd, by simpa using hb⟩)

/-- ... at roots of the caller's. -/
theorem argNames_rootE (h : CallH P Γ F x fn args base kv) {d : Dep} (hd : d ∈ argNames Γ args) :
    ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := by
  obtain ⟨j, hj, Ea, hEa, hl, hn, hdv, _⟩ := h.argNames_mem hd
  exact h.wf _ Ea hEa hl (Or.inl hn) d.root (List.mem_map_of_mem hdv)

theorem mem_N (_h : CallH P Γ F x fn args base kv) {d : Dep} :
    d ∈ (callS Γ F fn args base x kv).N ↔ d ∈ argNames Γ args ∧ d.root ∉ inoutArgs fn.params args := by
  show d ∈ (argNames Γ args).filter _ ↔ _
  simp [List.mem_filter]

/-- What the arguments hold by name of the frame: at roots of the caller's
    the callee cannot name. -/
theorem N_root (h : CallH P Γ F x fn args base kv) {d : Dep} (hd : d ∈ (callS Γ F fn args base x kv).N) :
    (∀ w, keptRen fn args base kv w ≠ d.root) ∧ ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := by
  obtain ⟨hd, hio⟩ := (h.mem_N).mp hd
  refine ⟨fun w hw => ?_, h.argNames_rootE hd⟩
  obtain ⟨Er, hEr, _⟩ := h.argNames_rootE hd
  rcases h.kren_dom hw (h.domlt _ _ hEr) with ⟨b, t, hwp, hwe⟩ | ⟨j, u, hk, _⟩
  · exact hio (hwe ▸ mem_inoutArgs hwp)
  · -- AGORA-1174: no live binding depends on the kept view
    obtain ⟨_, _, _, _, _, _, hno, _⟩ := h.kept_get hk
    obtain ⟨_, _, Ea, hEa, hla, _, hdv, _⟩ := h.argNames_mem hd
    exact hno _ Ea hEa (List.mem_map_of_mem hdv)


/-- A caller binding the callee cannot name is in the frame, of its type and mode. -/
theorem frame_ty (h : CallH P Γ F x fn args base kv) {r : Var} {Er : Entry} (hr : Γ r = some Er)
    (hout : ∀ w, keptRen fn args base kv w ≠ r) :
    ∃ E, (callS Γ F fn args base x kv).Φ r = some E ∧ E.ty = Er.ty ∧ E.mode = Er.mode := by
  have hs := h.postdt.1 r
  rw [hr] at hs
  cases h1 : callPost Γ fn args r with
  | none => rw [h1] at hs; simp at hs
  | some E1 =>
    obtain ⟨E0, h0, hm, ht⟩ := h.postdt.2 r E1 h1
    rw [hr] at h0; cases h0
    rw [h.frame_of hout (h.post_ne_x h1), h1]
    exact ⟨E1.clean, rfl, by rw [clean_ty, ht], by rw [clean_mode, hm]⟩

/-- An argument reached by name from another (or the same) argument: of the
    frame, or an `inout` argument by the parameter's own bound, which the
    callee's symbolic name stands for. -/
theorem argName_cases (h : CallH P Γ F x fn args base kv) {j : Nat} (hj : j < fn.params.length) {Ea : Entry}
    (hEa : Γ (args.getD j 0) = some Ea) (hn : Ea.ty ≠ .int) {d : Dep} (hdv : d ∈ Ea.vdeps)
    (hname : d.kind.isName = true) :
    d ∈ (callS Γ F fn args base x kv).N ∨
      d ∈ rds (callRen fn.params args base) (symNames fn.params) := by
  have hae : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
  have hdn : d ∈ argNames Γ args := by
    simp only [argNames, List.mem_flatMap]
    refine ⟨args.getD j 0, by simp [List.getD, show j < args.length from h.len ▸ hj], ?_⟩
    rw [hae, ite_eq_right hn]; exact List.mem_filter.mpr ⟨hdv, hname⟩
  by_cases hio : d.root ∈ inoutArgs fn.params args
  · right
    obtain ⟨w, b, t, hwp, hwe⟩ := inoutArgs_mem hio
    have hwl := lt_of_get hwp
    obtain ⟨hb, hbn⟩ : d.kind.bound = b ∧ b ≠ .none := by
      by_cases hjw : j = w
      · subst hjw; exact h.moving_self hj (by rw [get_of hwp]) d (by rw [hae]; exact hdv) hwe.symm
      · exact h.moving_name hwl hj (by rw [get_of hwp]) hjw d (by rw [hae]; exact hdv) hwe.symm
    obtain ⟨r, k⟩ := d
    cases k with
    | name b0 t0 =>
      simp only [Kind.bound] at hb; subst hb
      obtain ⟨Er, hEr, _, _, ht, _, hc', hhv⟩ := h.argNames_named hdn _ (List.mem_singleton_self _) b0 t0 rfl
      have hbr : b0 ≠ .replace := h.argNames_bound hdn hbn
      obtain ⟨Ew, hEw, _, hokw, _⟩ := h.arg w hwl
      simp only at hwe; rw [hwe] at hEw
      rw [hEr] at hEw; cases hEw
      have htw : Er.ty = t := by rw [get_of hwp] at hokw; exact hokw.1
      refine RSetup.mem_rds.mpr ⟨⟨w, .name b0 t0⟩, mem_symNames.mpr ⟨?_, hhv, hbn, hbr⟩, ?_⟩
      · rw [hwp, ← ht, htw]
      · simp only [Dep.ren, callRen, hwp]; rw [hwe]
    | _ => cases hname
  · exact Or.inl ((h.mem_N).mpr ⟨hdn, hio⟩)

/-- What an `in` parameter depends on: its argument's own handle, or what
    the argument depends on. -/
theorem pe_vdeps (h : CallH P Γ F x fn args base kv) (v : Nat) {d : Dep}
    (hd : d ∈ (callPe Γ fn.params args v).vdeps) :
    ∃ Ea, v < fn.params.length ∧ Γ (args.getD v 0) = some Ea ∧ Ea.live = true ∧ Ea.ty ≠ .int ∧
      ((d.root = args.getD v 0 ∧ d.kind.isName = false ∧ Ea.mode.isRoot = true) ∨
        ∃ d0 ∈ Ea.vdeps, d = d0.coarse) ∧
      (d.kind.isName = true → Ea.ty.hasFn = true) ∧ fn.params[v]? = some (.inp, Ea.ty) := by
  unfold callPe at hd
  split at hd
  · rename_i t hv
    have hvp := lt_of_get hv
    obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hvp
    obtain ⟨_, h1, hl, hok, _⟩ := h.arg v hvp
    rw [hEa] at h1; cases h1
    have hty : Ea.ty = t := by rw [get_of hv] at hok; exact hok
    split at hd
    · simp [Entry.vdeps, Mode.ownSlot] at hd
    · rename_i hn
      rw [hae] at hn hd
      have hf : d.kind.isName = true → Ea.ty.hasFn = true := by
        simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd
        rcases hd with hd | hd <;> exact (mem_typedDeps hd).2
      refine ⟨Ea, hvp, hEa, hl, hn, ?_, hf, by rw [hty]; exact hv⟩
      simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd
      rcases hd with hd | hd
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp (mem_typedDeps hd).1
        unfold derive at hd1
        cases hrt : Ea.mode.isRoot with
        | true =>
          simp only [hrt, ↓reduceIte, List.mem_singleton] at hd1
          subst hd1
          refine Or.inl ⟨rfl, ?_, rfl⟩
          show (rootKind Ea.ty .self).coarse.isName = false
          generalize Ea.ty = t0; cases t0 <;> rfl
        | false =>
          simp only [hrt, Bool.false_eq_true, ↓reduceIte, List.mem_map] at hd1
          obtain ⟨d0, hd0, rfl⟩ := hd1
          have hos : Ea.mode.ownSlot = false := by
            cases hm : Ea.mode <;> simp_all [Mode.isRoot, Mode.ownSlot]
          have hc : (⟨d0.root, comp d0.kind .self⟩ : Dep) = d0 := by
            obtain ⟨r0, k0⟩ := d0; cases k0 <;> rfl
          rw [hc]
          refine Or.inr ⟨d0, ?_, rfl⟩
          simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]
          exact List.mem_append_left _ hd0
      · obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp (mem_typedDeps hd).1
        exact Or.inr ⟨d0, by unfold Entry.vdeps; exact List.mem_append_right _ hd0, rfl⟩
  · simp [Entry.vdeps, Mode.ownSlot] at hd

/-- ... nor any root a lent parameter's entry depends on. -/
theorem pe_notKept (h : CallH P Γ F x fn args base kv) {v : Nat} {d : Dep}
    (hd : d ∈ (callPe Γ fn.params args v).vdeps) {j : Nat} {u : Ty} {sv : Var} (hk : kv = some (j, u, sv)) :
    d.root ≠ sv := by
  obtain ⟨Ea, hvl, hEa, _, _, hc, _⟩ := h.pe_vdeps v hd
  obtain ⟨_, _, _, _, _, hsa, hno, _⟩ := h.kept_get hk
  intro he
  rcases hc with ⟨hr, _, _⟩ | ⟨d0, hd0, rfl⟩
  · have hwl : v < args.length := by rw [h.len]; exact hvl
    apply hsa; rw [← he, hr, List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hwl]
    exact List.getElem_mem hwl
  · exact hno _ Ea hEa (by rw [← he]; show d0.root ∈ _; exact List.mem_map_of_mem (f := Dep.root) hd0)

theorem pe_argNames (h : CallH P Γ F x fn args base kv) (v : Nat) {d : Dep}
    (hd : d ∈ (callPe Γ fn.params args v).vdeps) (hn : d.kind.isName = true) : d ∈ argNames Γ args := by
  obtain ⟨Ea, hvp, hEa, _, hni, hc, _⟩ := h.pe_vdeps v hd
  rcases hc with ⟨_, hnn, _⟩ | ⟨d0, hdv, hdd⟩
  · rw [hnn] at hn; cases hn
  · have := Dep.eq_of_coarse_name hdd hn; subst this
    have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
    simp only [argNames, List.mem_flatMap]
    refine ⟨args.getD v 0, by simp [List.getD, show v < args.length from h.len ▸ hvp], ?_⟩
    rw [hae, ite_eq_right hni]; exact List.mem_filter.mpr ⟨hdv, hn⟩

/-- What a borrowed parameter holds by name: of the frame, or an `inout`
    argument by the parameter's own bound — the callee's symbolic name, which
    the parameter carries only when its type may hold a closure. -/
theorem pe_names (h : CallH P Γ F x fn args base kv) (v : Nat) {d : Dep}
    (hd : d ∈ (callPe Γ fn.params args v).vdeps) (hn : d.kind.isName = true) :
    d ∈ (callS Γ F fn args base x kv).N ∨
      (d ∈ rds (callRen fn.params args base) (symNames fn.params) ∧ (callPe Γ fn.params args v).ty.hasFn = true) := by
  obtain ⟨Ea, hvp, hEa, hl, hni, hc, hf, hvi⟩ := h.pe_vdeps v hd
  have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
  rcases hc with ⟨_, hnn, _⟩ | ⟨d0, hdv, hdd⟩
  · rw [hnn] at hn; cases hn
  have := Dep.eq_of_coarse_name hdd hn; subst this
  rcases h.argName_cases hvp hEa hni hdv hn with hN | hs
  · exact Or.inl hN
  · refine Or.inr ⟨hs, ?_⟩
    show (callPe Γ fn.params args v).ty.hasFn = true
    unfold callPe; rw [hvi]; simp only
    rw [hae, ite_eq_right hni]; exact hf hn

theorem callPostAux_rootb {Γ0 : Ctx} {fn : Fn} {args : List Var} {p : Var} {Ep : Entry} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ p ∧
        ∀ d ∈ Ep.vdeps, d.root = pa.2 → d.kind.isName = true ∧ ∃ b, pa.1.1 = .inout b ∧ b ≠ .replace) →
      -- (AGORA-1316 stage 4b) nor the end at a part parameter's argument's root
      (Ep.live = true → ∀ k a t, as[k]? = some a → ps[k]? = some (.inp, t) → fn.thruOn.contains (i + k) = true →
        fn.thruPart.contains (i + k) = true →
        hits (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) Ep = false) →
      Γ p = some Ep → callPostAux Γ0 fn args ps as i Γ p = some Ep := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ _ hp; cases as <;> exact hp
  | cons q ps ih =>
    intro as i Γ hz hT hp
    obtain ⟨pm, t⟩ := q
    cases as with
    | nil => cases pm <;> exact hp
    | cons a as =>
      have hT' : Ep.live = true → ∀ k a' t', as[k]? = some a' → ps[k]? = some (.inp, t') →
          fn.thruOn.contains (i + 1 + k) = true → fn.thruPart.contains (i + 1 + k) = true →
          hits (thruEff Γ0 (argRootOf Γ0 a') .drop) false (argRootOf Γ0 a') Ep = false :=
        fun hl k a' t' h1 h2 h3 h4 => hT hl (k + 1) a' t' (by simpa using h1) (by simpa using h2)
          (by rwa [show i + (k + 1) = i + 1 + k by omega]) (by rwa [show i + (k + 1) = i + 1 + k by omega])
      have hz' : ∀ pa ∈ ps.zip as, pa.1.1.moves = true → pa.2 ≠ p ∧
          ∀ d ∈ Ep.vdeps, d.root = pa.2 → d.kind.isName = true ∧ ∃ b, pa.1.1 = .inout b ∧ b ≠ .replace :=
        fun pa hpa => hz pa (by simp [hpa])
      have hk : ∀ e hv, (∀ d ∈ Ep.vdeps, d.root = a → e.kills hv d.kind = false) →
          A2.kill e hv a Γ p = some Ep := by
        intro e hv hno
        simp [A2.kill, hp, killE, RSetup.hits_false_of hno]
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · rename_i hc
          apply ih as (i + 1) _ hz' hT'
          cases hl : Ep.live
          · simp [A2.kill, hp, killE_of_not (Or.inl hl)]
          · have hn := hT hl 0 a t rfl rfl (by simpa using hc.1) (by simpa using hc.2)
            simp [A2.kill, hp, killE, hn]
        · exact ih as (i + 1) Γ hz' hT' hp
      | sink =>
        obtain ⟨hap, hd⟩ := hz ((.sink, t), a) (by simp) rfl
        apply ih as (i + 1) _ hz' hT'
        simp only [setE, upd_ne _ _ hap.symm]
        exact hk .replace false (fun d hd' hr => by
          obtain ⟨_, b, hb, _⟩ := hd d hd' hr; cases hb)
      | inout b =>
        obtain ⟨hap, hd⟩ := hz ((.inout b, t), a) (by simp) rfl
        apply ih as (i + 1) _ hz' hT'
        simp only [setE, upd_ne _ _ hap.symm]
        exact hk _ _ (fun d hd' hr => by
          obtain ⟨hn, b', hb, hbr⟩ := hd d hd' hr
          cases hb
          exact RSetup.kills_isName hbr _ hn)

/-- A borrowed parameter of the caller is untouched by the call's context
    change: what it borrows and reads by name is lent out, what the call
    moves or changes is not, and what the call's closures change it reaches
    only by name, or (AGORA-937 B3) through a held view (`HeldAnch`) that
    the change spares (`NamesFree`'s last conjunct). That is a separate
    rule from the one that keeps an unfrozen held root out of the call's
    arguments (`CallA.anch`, `RootbAnchRS Γ F args`), which covers what the
    call moves or changes directly. -/
theorem _root_.A2.CallA.post_rootb (h : CallA Γ F fn args) {p : Var} {Ep : Entry} (hp : Γ p = some Ep)
    (hrb : Ep.mode = .rootb) : callPost Γ fn args p = some Ep := by
  have hanch := h.anch p Ep hp hrb
  have haux : callPostAux Γ fn args fn.params args 0 Γ p = some Ep := by
    refine callPostAux_rootb fn.params args 0 Γ (fun pa hpa hm => ?_)
      (fun hl k a t h1 h2 h3 _ => by
        have hk : k < args.length := (List.getElem?_eq_some_iff.mp h1).1
        have ha : args.getD k 0 = a := by simp [List.getD, h1]
        rw [← ha]; exact h.thruRb p Ep hp hrb hl k (by simpa using h3)) hp
    obtain ⟨k, hk, _, rfl⟩ := RSetup.mem_zip_getD hpa
    obtain ⟨Ea, hEa, _, hok, hmv, hpin⟩ := h.arg k hk
    simp only at hm ⊢
    obtain ⟨haF, _⟩ := hmv hm
    have hne : args.getD k 0 ≠ p := by
      intro he; rw [he, hp] at hEa; cases hEa
      generalize fn.params[k] = q at hok hm
      obtain ⟨pm, t⟩ := q
      cases pm with
      | inp => cases hm
      | sink => obtain ⟨_, hm', _⟩ := hok; rw [hrb] at hm'; cases hm'
      | inout b =>
        obtain ⟨_, hcan, _⟩ := hok
        rcases hcan with hm' | ⟨b', hm', _⟩ <;> rw [hrb] at hm' <;> cases hm'
    refine ⟨hne, fun d hd hr => ?_⟩
    by_cases hb : d.kind.bound = .none
    · rcases hanch d hd hb with h' | ⟨_, Er, hEr, hreg, _⟩ | ⟨_, harg, _⟩
      · exact absurd (hr ▸ h') haF
      rotate_right
      · -- AGORA-937 (B3): a held anchor's root is no argument
        exact absurd (hr ▸ RSetup.getD_mem' (h.len ▸ hk)) harg
      · -- AGORA-937: what the call moves or changes owns its slot, so is no region
        exfalso
        rw [hr, hEa] at hEr; cases hEr
        generalize fn.params[k] = q at hok hm
        obtain ⟨pm, t⟩ := q
        cases pm with
        | inp => cases hm
        | sink => obtain ⟨_, hm', _⟩ := hok; rw [hreg] at hm'; cases hm'
        | inout b =>
          obtain ⟨_, hcan, _⟩ := hok
          rcases hcan with hm' | ⟨b', hm', _⟩ <;> rw [hreg] at hm' <;> cases hm'
    · refine ⟨bound_isName hb, ?_⟩
      generalize fn.params[k] = q at hm hpin
      obtain ⟨pm, t⟩ := q
      cases pm with
      | inp => cases hm
      | sink => exact absurd hr ((hpin (Or.inl rfl)) p Ep hp hrb d hd hb)
      | inout b =>
        refine ⟨b, rfl, fun hbr => ?_⟩
        subst hbr
        exact (hpin (Or.inr rfl)) p Ep hp hrb d hd hb hr
  unfold callPost
  rw [RSetup.killNames_eq, haux]
  simp only [Option.map_some, Option.some.injEq]
  unfold RSetup.killAll
  rw [ite_eq_right]
  intro hany
  obtain ⟨d, hdm, hh⟩ := List.any_eq_true.mp hany
  obtain ⟨hdn, hb⟩ := List.mem_filter.mp hdm
  obtain ⟨hcanN, _, hF, _, _, hnh, hpinR⟩ := h.nfree d hdm
  have hb' : d.kind.bound ≠ .none := by simpa using hb
  have hno : hits d.kind.bound false d.root Ep = false := RSetup.hits_false_of (fun d' hd' hr => by
    by_cases hb0 : d'.kind.bound = .none
    · rcases hanch d' hd' hb0 with h' | ⟨_, Er, hEr, hreg, _⟩ | ⟨hha, _⟩
      · exact absurd (hr ▸ h') hF
      rotate_right
      · -- AGORA-937 (B3): the change by name spares a held view (`NamesFree`)
        exact hnh p Ep hp hrb d' hd' hr hha
      · -- AGORA-937: a root a call changes by name owns its slot, so is no region
        exfalso
        rw [hr] at hEr
        have hae : argE Γ d.root = Er := by unfold argE; rw [hEr]; rfl
        have := hcanN.ownSlot; rw [hae, hreg] at this; cases this
    · -- AGORA-1095: a name that replaces its binding pins no borrowed parameter
      by_cases hbr : d.kind.bound = .replace
      · exact absurd hr (hpinR hbr p Ep hp hrb d' hd' hb0)
      · exact RSetup.kills_isName hbr _ (bound_isName hb0))
  rw [hno] at hh; cases hh

theorem killNames_nil {Γ : Ctx} {p : Var} {E : Entry} (hp : Γ p = some E) (hv : E.vdeps = []) :
    ∀ ds, killNames ds Γ p = some E
  | [] => hp
  | d :: ds => by
    change (A2.kill _ _ _ (A2.killNames ds Γ)) p = some E
    simp only [A2.kill, killNames_nil hp hv ds, Option.map_some, killE_nil hv]

/-- A binding that may be held by name and that the call does not move is
    as it was. -/
theorem post_named (_h : CallH P Γ F x fn args base kv) {p : Var} {Ep : Entry} (hp : Γ p = some Ep)
    (hn : Ep.named) (hnm : ∀ k (hk : k < fn.params.length), fn.params[k].1.moves = true → args.getD k 0 ≠ p) :
    callPost Γ fn args p = some Ep := by
  have haux : callPostAux Γ fn args fn.params args 0 Γ p = some Ep := by
    refine callPostAux_rootb fn.params args 0 Γ (fun pa hpa hm => ⟨?_, fun d hd => ?_⟩)
      (fun _ k a t _ _ _ _ => by unfold hits; rw [hn.vdeps]; simp) hp
    · obtain ⟨k, hk, _, rfl⟩ := RSetup.mem_zip_getD hpa
      exact hnm k hk hm
    · rw [hn.vdeps] at hd; cases hd
  exact killNames_nil haux hn.vdeps _

theorem N_named (h : CallH P Γ F x fn args base kv) :
    DepsNamed (callS Γ F fn args base x kv).Φ (callS Γ F fn args base x kv).N := by
  intro d hdN b t hk
  obtain ⟨hd, hio⟩ := (h.mem_N).mp hdN
  obtain ⟨Er, hEr, hl, hh, ht, ho, hc, hhv⟩ := h.argNames_named hd d (List.mem_singleton_self _) b t hk
  -- no argument the call moves is it: a `sink` argument is reached by
  -- nothing, an `inout` one is no root of the frame's names
  have hnm : ∀ k (hk : k < fn.params.length), fn.params[k].1.moves = true → args.getD k 0 ≠ d.root := by
    intro k hk hm he
    obtain ⟨j, hj, Ea, hEa, _, _, hdv, _⟩ := h.argNames_mem hd
    have hr : d.root ∈ roots Ea.vdeps := List.mem_map_of_mem hdv
    have hae : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
    revert hm; generalize hq : fn.params[k] = q; obtain ⟨pm, tk⟩ := q
    cases pm with
    | inp => intro hm; cases hm
    | sink => intro _; exact h.moving_sink hk hj (by rw [hq]) (by rw [hae, he]; exact hr)
    | inout bk => intro _; exact hio (he ▸ mem_inoutArgs (List.getElem?_eq_getElem hk |>.trans (by rw [hq])))
  have hpost := h.post_named hEr ⟨hl, hh, ho, by rw [ht]; exact hhv⟩ hnm
  refine ⟨Er.clean, by rw [h.frame_of (h.N_root hdN).1 (h.post_ne_x hpost), hpost]; rfl,
    by rw [clean_live]; exact hl, by unfold Entry.clean; split <;> simp [hh, memDeps],
    by rw [clean_ty, ht], by rw [clean_mode]; exact ho, by rw [clean_mode]; exact hc, hhv⟩

theorem post_live_rootb (h : CallH P Γ F x fn args base kv) {y : Var} {E1 : Entry}
    (hy : callPost Γ fn args y = some E1) (hrb : E1.mode = .rootb) : E1.live = true := by
  obtain ⟨E0, h0, hm⟩ := h.postdm.2 y E1 hy
  rw [hrb] at hm
  have := h.post_rootb h0 hm.symm
  rw [hy] at this
  rw [Option.some.inj this]
  exact h.rbLive y E0 h0 hm.symm

/-- A frame binding the call does not move: its argument (if any) is an `inout` one, renamed. -/
theorem frame_nomove (h : CallH P Γ F x fn args base kv) {y : Var}
    (hout : ∀ v, keptRen fn args base kv v ≠ y) {E2 : Entry}
    (h2 : callPostAux Γ fn args fn.params args 0 Γ y = some E2) (hl : E2.live = true) :
    ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
  intro pa hpa hm hpy
  obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
  simp only at hm hpy
  have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
  generalize hp : fn.params[k] = p at hm hget
  obtain ⟨pm, t'⟩ := p
  cases pm with
  | inp => cases hm
  | inout b' =>
    exact hout k (by
      rw [keptRen_param hk]
      rcases callRen_cases fn.params args base k with ⟨_, _, _, hr⟩ | ⟨hk', _⟩
      · exact hr.trans hpy
      · exact absurd hget (hk' b' t'))
  | sink =>
    have hak : args[k]? = some y := by rw [← hpy]; simp [List.getD, hka]
    have hu : ∀ k', k' ≠ k → args[k']? ≠ some y := by
      intro k' hk' he
      have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
      have hge : args.getD k' 0 = args.getD k 0 := by
        rw [hpy]; simp [List.getD, he]
      exact hk' (h.moving hk (h.len ▸ hk'l) (by rw [hp]; rfl) hge)
    have := callPostAux_at fn.params args 0 k Γ hak hu hget rfl E2 h2
    simp only [postEnt] at this
    exact absurd (this.2.2.2.2 hl) (by simp)

/-- A live frame binding is a live caller binding, as it was. -/
theorem frame_src (h : CallH P Γ F x fn args base kv) {y : Var} {E : Entry}
    (hy : (callS Γ F fn args base x kv).Φ y = some E) (hl : E.live = true) :
    ∃ E0, Γ y = some E0 ∧ E0.live = true ∧ E.ty = E0.ty ∧ E.mode = E0.mode ∧
      ((E.ty ≠ .int ∨ E.mode = .rootb) → E.vdeps = E0.vdeps ∧ E.held = E0.held) := by
  obtain ⟨hout, E1, h1, rfl⟩ := h.frame_some hy
  rw [clean_live] at hl
  have hyx : y ≠ x := by
    intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; cases hl
  simp only [setE, upd_ne _ _ hyx] at h1
  obtain ⟨E2, h2, ht2, hm2, hp2, hh2, hl2⟩ := killNames_get _ h1
  have hl2' := (hl2 hl).1
  obtain ⟨E0, h0, ht0, hm0, hp0, hh0, hsv⟩ :=
    callPostAux_frame fn.params args 0 Γ (h.frame_nomove hout h2 hl2') E2 h2
  refine ⟨E0, h0, (hsv hl2').1, by rw [clean_ty, ht2, ht0], by rw [clean_mode, hm2, hm0], fun hn => ?_⟩
  rw [clean_ty, clean_mode] at hn
  rw [clean_id hn hl]
  exact ⟨by unfold Entry.vdeps; rw [hm2, hp2, hh2, hm0, hp0, hh0], by rw [hh2, hh0]⟩

/-- AGORA-1174: nothing the call leaves depends on the view it keeps. -/
theorem post_noKept (h : CallH P Γ F x fn args base kv) {y : Var} {E1 : Entry}
    (h1 : callPost Γ fn args y = some E1)
    {d : Dep} (hd : d ∈ E1.vdeps) {j : Nat} {u : Ty} {sv : Var} (hk : kv = some (j, u, sv)) : d.root ≠ sv := by
  obtain ⟨_, _, _, _, _, hsa, hno, _⟩ := h.kept_get hk
  exact fun e => callPost_noRoot h.fnok h.len hno hsa y E1 h1 (e ▸ List.mem_map_of_mem hd)

/-- AGORA-1174: no frame binding depends on the view a call keeps. -/
theorem frame_noKept (h : CallH P Γ F x fn args base kv) {y : Var} {E : Entry}
    (hy : (callS Γ F fn args base x kv).Φ y = some E)
    {d : Dep} (hd : d ∈ E.vdeps) {j : Nat} {u : Ty} {sv : Var} (hk : kv = some (j, u, sv)) : d.root ≠ sv := by
  obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
  obtain ⟨_, _, _, _, _, hsa, hno, _⟩ := h.kept_get hk
  replace hd := Entry.clean_vdeps_sub hd
  intro e
  by_cases hyx : y = x
  · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
    rw [callX_vdeps] at hd; cases hd
  · simp only [setE, upd_ne _ _ hyx] at h1
    exact callPost_noRoot h.fnok h.len hno hsa y E1 h1 (e ▸ List.mem_map_of_mem hd)

/-- What the frame depends on in the callee is an `inout` argument, whose
    bound ends none of it. -/
theorem frame_sat (h : CallH P Γ F x fn args base kv) :
    ∀ y E, (callS Γ F fn args base x kv).Φ y = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.vdeps, ∀ v, (callS Γ F fn args base x kv).ρ v = d.root →
        ∃ b hv, (callS Γ F fn args base x kv).bnd v = some (b, hv) ∧ b.kills hv d.kind = false := by
  intro y E hy hl hn d hd v hv
  obtain ⟨hout, E1, h1, rfl⟩ := h.frame_some hy
  rw [clean_live] at hl
  have hn1 : E1.ty ≠ .int ∨ E1.mode = .rootb := by rwa [clean_ty, clean_mode] at hn
  rw [clean_id hn1 hl] at hd
  have hyx : y ≠ x := by
    intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; cases hl
  simp only [setE, upd_ne _ _ hyx] at h1
  -- the root lies in the caller's context, so it is an `inout` argument
  obtain ⟨Er, hEr, _⟩ := h.postwf y E1 h1 hl hn1 d.root (List.mem_map_of_mem hd)
  obtain ⟨b, t, hvp, hav⟩ : ∃ b t, fn.params[v]? = some (.inout b, t) ∧ args.getD v 0 = d.root := by
    rcases h.kren_dom hv (h.post_lt hEr) with hio | ⟨j, u, hk, _⟩
    · exact hio
    · exact absurd rfl (h.frame_noKept hy (by rw [clean_id hn1 hl]; exact hd) hk)
  refine ⟨b, t.elem.holdsView, by simp [callS, bndOf, hvp], ?_⟩
  obtain ⟨E2, h2, ht2, hm2, hp2, hh2, hl2⟩ := killNames_get _ h1
  -- `y` is no moving argument: an `inout` one is renamed, a `sink` one is dead
  have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
    intro pa hpa hm hpy
    obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
    simp only at hm hpy
    have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
    generalize hp : fn.params[k] = p at hm hget
    obtain ⟨pm, t'⟩ := p
    cases pm with
    | inp => cases hm
    | inout b' =>
      exact hout k (by
        rw [keptRen_param hk]
        rcases callRen_cases fn.params args base k with ⟨_, _, _, hr⟩ | ⟨hk', _⟩
        · exact hr.trans hpy
        · exact absurd hget (hk' b' t'))
    | sink =>
      have hak : args[k]? = some y := by rw [← hpy]; simp [List.getD, hka]
      have hu : ∀ k', k' ≠ k → args[k']? ≠ some y := by
        intro k' hk' he
        have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
        have hge : args.getD k' 0 = args.getD k 0 := by
          rw [hpy]; simp [List.getD, he]
        exact hk' (h.moving hk (h.len ▸ hk'l) (by rw [hp]; rfl) hge)
      have := callPostAux_at fn.params args 0 k Γ hak hu hget rfl E2 h2
      simp only [postEnt] at this
      exact absurd (this.2.2.2.2 (hl2 hl).1) (by simp)
  obtain ⟨E0, h0, ht0, hm0, hp0, hh0, hsv⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
  rw [← ht2] at ht0; rw [← hm2] at hm0; rw [← hp2] at hp0; rw [← hh2] at hh0
  replace hl := (hl2 hl).1
  have hs := ((hsv hl).2.1 ((.inout b, t), args.getD v 0)
    (mem_zip_of hvp (h.len ▸ lt_of_get hvp))).2 b rfl
  have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := by rwa [← ht0, ← hm0]
  have hd0 : d ∈ E0.vdeps := by unfold Entry.vdeps at hd ⊢; rwa [← hm0, ← hp0, ← hh0]
  exact hits_false_dep hs hn0 d hd0 hav.symm

end CallH

/-- What a region of the callee stands for at the caller (`callS`'s `σ`),
    with each `thru` parameter's region standing for its argument. -/
noncomputable abbrev thruσ (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var)
    (kv : KeptV) (v : Var) : List Dep :=
  (callS Γ F fn args base x kv).σ v

/-- The setting of a call to a callee with `thru` parameters: `callS`. -/
noncomputable abbrev callST (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var)
    (kv : KeptV := none) : RSetup :=
  callS Γ F fn args base x kv

/-- What a region stands for: a `thru` region its argument's root; any
    other what the arguments hold in memory. -/
theorem CallH.mem_thruσ (h : CallH P Γ F x fn args base kv) {v : Var} {d : Dep}
    (hd : d ∈ thruσ Γ F fn args base x kv v) :
    (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn ∧
      d = ⟨argRootOf Γ (args.getD (v - fn.nvars) 0), (argKindOf Γ (args.getD (v - fn.nvars) 0)).coarse⟩) ∨
      (¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn) ∧
        ∃ a ∈ args, (argE Γ a).ty ≠ .int ∧ d ∈ coarseMem (argE Γ a).held) := by
  simp only [thruσ, callS] at hd
  split at hd
  · rename_i hv
    obtain ⟨hv1, hv2⟩ := hv
    have hlt : v - fn.nvars < args.length := by
      rw [h.len]; exact Nat.sub_lt_left_of_lt_add hv1 hv2
    have ha : args.getD (v - fn.nvars) 0 ∈ args := by simp [List.getD, List.getElem?_eq_getElem hlt]
    split at hd
    · rename_i hc
      simp only [List.mem_singleton] at hd
      exact Or.inl ⟨hv1, by simpa using hc, hd⟩
    · rename_i hc
      split at hd
      · cases hd
      · rename_i hint
        exact Or.inr ⟨fun ⟨_, hm⟩ => hc (by simpa using hm), _, ha, hint, hd⟩
  · cases hd

/-- A `thru` index's argument's root is a root the call changes. -/
theorem thruArgsL_of {p : Nat} (hp : p ∈ fn.thruOn) : argRootOf Γ (args.getD p 0) ∈ thruArgsL Γ fn args :=
  List.mem_map.mpr ⟨p, hp, rfl⟩

theorem allKinds_self {rs : List Var} {r : Var} (hr : r ∈ rs) : (⟨r, .self⟩ : Dep) ∈ allKinds rs := by
  unfold allKinds; exact List.mem_flatMap.mpr ⟨r, hr, by simp⟩

theorem allKinds_append_left {rs ts : List Var} {d : Dep} (h : d ∈ allKinds rs) : d ∈ allKinds (rs ++ ts) := by
  unfold allKinds at h ⊢; rw [List.flatMap_append]; exact List.mem_append_left _ h

theorem allKinds_append_right {rs ts : List Var} {d : Dep} (h : d ∈ allKinds ts) : d ∈ allKinds (rs ++ ts) := by
  unfold allKinds at h ⊢; rw [List.flatMap_append]; exact List.mem_append_right _ h


theorem thruPe_thru {v : Var} (hc : fn.thruOn.contains v = true) :
    thruPe Γ fn args v = ⟨.int, .rootb, true, [], [], false, false, false, false⟩ := by
  unfold thruPe; rw [ite_eq_left hc]

theorem thruPe_not {v : Var} (hc : fn.thruOn.contains v = false) :
    thruPe Γ fn args v = callPe Γ fn.params args v := by
  unfold thruPe; rw [ite_eq_right (by rw [hc]; simp)]

namespace CallH

/-- A root the call changes through a `thru` region is held by no argument,
    and reached by none but by its handle (`ThruArgsOK`: by the borrow of the
    whole of it that hands it over, stage 4a). -/
theorem thru_free (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL Γ fn args) :
    ∀ j < args.length, ∀ Eb, Γ (args.getD j 0) = some Eb →
      a ∉ roots Eb.held ∧ ∀ d ∈ Eb.vdeps, d.root = a → d.kind.isName = false := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨_, _, _, _, _, _, _, _, hargs, _, _, _, hsh, hsp, _⟩ := h.thruArgs p hp
  intro j hj Eb hEb
  by_cases hjp : j = p
  · subst hjp
    have hae : argE Γ (args.getD j 0) = Eb := by unfold argE; rw [hEb]; rfl
    rw [hae] at hsh hsp
    refine ⟨hsh, fun d hd hdr => ?_⟩
    unfold Entry.vdeps at hd
    rcases List.mem_append.mp hd with hd | hd
    · split at hd
      · cases hd
      · exact hsp d hd hdr
    · exact absurd (hdr ▸ List.mem_map_of_mem hd) hsh
  · have hn := hargs j hj hjp Eb hEb
    exact ⟨fun hr => hn (held_vdeps hr), fun d hd hdr => absurd (hdr ▸ List.mem_map_of_mem hd) hn⟩

/-- ... so it is no root an argument lends (`R`) ... -/
theorem thru_notR (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL Γ fn args) :
    a ∉ callR Γ args := fun hr => by
  obtain ⟨b, hb, _, hrh⟩ := mem_callR.mp hr
  obtain ⟨j, hj, rfl⟩ := mem_args hb
  have hjp : j < fn.params.length := h.len ▸ hj
  obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq hjp
  obtain ⟨_, h1, hl, _⟩ := h.arg j hjp
  rw [hEb] at h1; cases h1
  rw [hae] at hrh
  exact (h.thru_free ha j hj Eb hEb).1 (roots_memDeps hrh)

/-- ... no frozen binding (`Fc`) ... -/
theorem thru_notFc (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ thruArgsL Γ fn args) :
    a ∉ F ++ zNk Γ fn args base kv := fun hm => by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨_, _, _, _, hF, _⟩ := h.thruArgs p hp
  rcases List.mem_append.mp hm with hm | hm
  · exact hF hm
  · have hz : argRootOf Γ (args.getD p 0) ∈ zN Γ fn args base := by
      cases kv with
      | none => exact hm
      | some k => obtain ⟨_, _, sv⟩ := k; exact (List.mem_filter.mp hm).1
    exact (mem_zN.mp hz).2.2 (List.mem_append_right _ ha)

/-- ... and no root of a name an argument holds (`N`). -/
theorem thru_notN (h : CallH P Γ F x fn args base kv) {d : Dep} (hd : d ∈ argNames Γ args) :
    d.root ∉ thruArgsL Γ fn args := fun ha => by
  obtain ⟨j, hj, Ea, hEa, _, _, hdv, hnm⟩ := h.toCallA.argNames_mem hd
  have := (h.thru_free ha j (by rw [h.len]; exact hj) Ea hEa).2 d hdv rfl
  rw [this] at hnm; cases hnm

/-- What a region stands for in `callST`: a `thru` region its argument's
    root alone. -/
theorem thruσ_T (h : CallH P Γ F x fn args base kv) {v : Var} {d : Dep}
    (hd : d ∈ thruσ Γ F fn args base x kv v) (hT : d.root ∈ thruArgsL Γ fn args) :
    fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn ∧ thruσ Γ F fn args base x kv v = [d] ∧
      d.root = argRootOf Γ (args.getD (v - fn.nvars) 0) ∧
      d.kind = (argKindOf Γ (args.getD (v - fn.nvars) 0)).coarse := by
  rcases h.mem_thruσ hd with ⟨hv, hp, rfl⟩ | ⟨_, a, ha, _, hd⟩
  · obtain ⟨t, ht⟩ := Fn.mem_thruOn hp
    have hlt : v - fn.nvars < fn.params.length := (List.getElem?_eq_some_iff.mp ht).1
    refine ⟨hv, hp, ?_, rfl, rfl⟩
    have hc : fn.nvars ≤ v ∧ v < fn.nvars + fn.params.length :=
      ⟨hv, by have h2 := Nat.add_lt_add_left hlt fn.nvars; rwa [Nat.add_sub_cancel' hv] at h2⟩
    simp only [thruσ, callS]
    rw [ite_eq_left hc, ite_eq_left (by simpa using hp)]
  · exact absurd (mem_callR.mpr ⟨a, ha, by assumption, coarseMem_roots hd⟩) (fun hr => h.thru_notR hT hr)

/-- What a borrowed parameter that is no `thru` parameter sees of its
    argument reaches no `thru` argument: it is another binding (`ThruArgsOK`),
    and depends on none (`thru_free`). -/
theorem pe_notT (h : CallH P Γ F x fn args base kv) {v : Var} (hc : fn.thruOn.contains v = false) {d : Dep}
    (hd : d ∈ (callPe Γ fn.params args v).vdeps) : d.root ∉ thruArgsL Γ fn args := fun hT => by
  obtain ⟨p, hp, hpe⟩ := List.mem_map.mp hT
  unfold callPe at hd
  split at hd
  · rename_i t hv
    have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hv).1
    obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq hvl
    obtain ⟨_, h1, hl, _⟩ := h.arg v hvl
    rw [hEb] at h1; cases h1
    rw [hae] at hd
    have hvp : v ≠ p := fun e => by subst e; simp [List.contains_eq_mem, hp] at hc
    obtain ⟨_, _, _, _, _, _, _, _, hargs, hne, _⟩ := h.thruArgs p hp
    have hfree := hargs v (by rw [h.len]; exact hvl) hvp
    split at hd
    · simp [Entry.vdeps, Mode.ownSlot] at hd
    · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd
      rcases hd with hd | hd
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ hd)
        rw [Dep.coarse_root] at hpe
        rcases roots_derive (List.mem_map_of_mem (f := Dep.root) hd1) with ⟨_, hb⟩ | ⟨ho, hr⟩
        · -- the argument itself: another than the `thru` one's root
          exact (hne v (by rw [h.len]; exact hvl) hvp).1 (hb.symm.trans hpe.symm)
        · refine hfree Eb hEb ?_
          have h1 : d1.root ∈ roots Eb.vdeps := by
            unfold Entry.vdeps; rw [ho]
            simp only [Bool.false_eq_true, ↓reduceIte, roots, List.map_append, List.mem_append]
            exact Or.inl hr
          rw [hpe]; exact h1
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ hd)
        rw [Dep.coarse_root] at hpe
        have h1 : d1.root ∈ roots Eb.vdeps := held_vdeps (List.mem_map_of_mem hd1)
        exact hfree Eb hEb (by rw [hpe]; exact h1)
  · simp [Entry.vdeps, Mode.ownSlot] at hd

/-- A `thru` argument's root, in the frame the call places the body in:
    bound, of the parameter's type. -/
theorem thru_frame (h : CallH P Γ F x fn args base kv) {p : Nat} {t : Ty}
    (hpt : fn.params[p]? = some (.inp, t)) (hp : p ∈ fn.thruOn) (hk : argKindOf Γ (args.getD p 0) = .self) :
    ∃ Ea, (callS Γ F fn args base x kv).Φ (argRootOf Γ (args.getD p 0)) = some Ea ∧ Ea.ty = t := by
  have ha : argRootOf Γ (args.getD p 0) ∈ thruArgsL Γ fn args := thruArgsL_of hp
  obtain ⟨hout, Ea0, hEa0, _, _⟩ := h.thru_facts ha
  have hax : argRootOf Γ (args.getD p 0) ≠ x := fun e => by rw [e, h.fresh] at hEa0; cases hEa0
  have hplt : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg p hplt
  rw [List.getElem?_eq_getElem hplt] at hpt
  have hok1 : Ea.ty = t := by
    have := Option.some.inj hpt
    rw [this] at hok; exact hok
  -- (the argument is the root, or a borrow of the whole of it, of its type)
  have hok' : Ea0.ty = t := by
    obtain ⟨Er, hEr, _, _, _, _, _, _, _, _, _, _, _, _, hshape⟩ := h.thruArgs p hp
    rw [hEa0] at hEr; cases hEr
    rcases hshape with he | ⟨Eb, hEb, _, htb, _⟩
    · rw [he.1] at hEa0; rw [hEa0] at hEa; cases hEa; exact hok1
    · rw [hEb] at hEa; cases hEa; rw [← htb hk]; exact hok1
  obtain ⟨E1, h1⟩ : ∃ E1, callPost Γ fn args (argRootOf Γ (args.getD p 0)) = some E1 := by
    have := h.postdt.1 (argRootOf Γ (args.getD p 0)); rw [hEa0] at this
    exact Option.isSome_iff_exists.mp this
  obtain ⟨E0, h0, _, ht⟩ := h.postdt.2 _ E1 h1
  rw [hEa0] at h0; cases h0
  exact ⟨E1.clean, by rw [h.frame_of hout hax, h1]; rfl, by rw [clean_ty, ht, hok']⟩

/-- What a binding is after the call (`callPost`): the binding it was, only
    ended (an argument the callee may not move or change, or no argument), or
    what the callee made of an argument it moves or changes (`postEnt`). -/
theorem post_src (h : CallH P Γ F x fn args base kv) {y : Var} {E1 : Entry}
    (h1 : callPost Γ fn args y = some E1) :
    (∃ E0, Γ y = some E0 ∧ E1.mode = E0.mode ∧ E1.path = E0.path ∧ E1.held = E0.held ∧
      E1.dtor = E0.dtor ∧ (E1.live = true → E0.live = true) ∧
      ∀ i (hi : i < fn.params.length), fn.params[i].1.moves = true → args.getD i 0 ≠ y) ∨
    (∃ k, ∃ hk : k < fn.params.length, fn.params[k].1.moves = true ∧ args.getD k 0 = y ∧
      E1.mode = (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).mode ∧
      E1.path = (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).path ∧
      E1.held = (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).held ∧
      (E1.live = true → (postEnt Γ fn args k y fn.params[k].2 fn.params[k].1).live = true)) := by
  unfold callPost at h1
  rw [RSetup.killNames_eq] at h1
  obtain ⟨E2, h2, rfl⟩ := Option.map_eq_some_iff.mp h1
  have hka : ∀ ds : List Dep, (RSetup.killAll ds E2).mode = E2.mode ∧ (RSetup.killAll ds E2).path = E2.path ∧
      (RSetup.killAll ds E2).held = E2.held ∧ (RSetup.killAll ds E2).dtor = E2.dtor ∧
      ((RSetup.killAll ds E2).live = true → E2.live = true) := fun ds => by
    unfold RSetup.killAll; split
    · exact ⟨rfl, rfl, rfl, rfl, fun h' => by cases h'⟩
    · exact ⟨rfl, rfl, rfl, rfl, id⟩
  obtain ⟨km, kp, kh, kd, kl⟩ := hka (mutNames Γ args)
  by_cases hmv : ∃ k, ∃ hk : k < fn.params.length, fn.params[k].1.moves = true ∧ args.getD k 0 = y
  · obtain ⟨k, hk, hm, rfl⟩ := hmv
    have hka' : k < args.length := by rw [h.len]; exact hk
    have has : args[k]? = some (args.getD k 0) := by simp [List.getD, hka']
    have huniq : ∀ k', k' ≠ k → args[k']? ≠ some (args.getD k 0) := fun k' hne he => by
      have hk' : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
      have := h.moving hk (h.len ▸ hk') hm (by simp [List.getD, hk', (List.getElem?_eq_some_iff.mp he).2])
      exact hne this
    have hps : fn.params[k]? = some (fn.params[k].1, fn.params[k].2) := by simp [hk]
    obtain ⟨_, hm2, hp2, hh2, hl2⟩ := callPostAux_at fn.params args 0 k Γ has huniq hps hm E2 h2
    simp only [Nat.zero_add] at hm2 hp2 hh2 hl2
    exact Or.inr ⟨k, hk, hm, rfl, km.trans hm2, kp.trans hp2, kh.trans hh2, fun hl => hl2 (kl hl)⟩
  · have hnm : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
      intro pa hpa hm he
      obtain ⟨i, hi⟩ := List.getElem_of_mem hpa
      obtain ⟨hi', rfl⟩ := hi
      have hil : i < fn.params.length := by simp at hi'; omega
      have hia : i < args.length := by simp at hi'; omega
      exact hmv ⟨i, hil, by simpa using hm, by simpa [List.getD, hia] using he⟩
    obtain ⟨E0, h0, _, hm0, hp0, hh0, hl0⟩ := callPostAux_frame fn.params args 0 Γ hnm E2 h2
    obtain ⟨E0', h0', hd0, _⟩ := callPostAux_frame_flags fn.params args 0 Γ hnm E2 h2
    rw [h0] at h0'; cases h0'
    refine Or.inl ⟨E0, h0, km.trans hm0, kp.trans hp0, kh.trans hh0, kd.trans hd0,
      fun hl => (hl0 (kl hl)).1, fun i hi hm he => hmv ⟨i, hi, hm, he⟩⟩

/-- AGORA-1316 (stage 4b): a root the call changes, in the frame, is of a
    type that holds no view and is no integer. -/
theorem thru_vf (h : CallH P Γ F x fn args base kv) {r : Var} (hr : r ∈ thruArgsL Γ fn args) :
    ∀ E, (callS Γ F fn args base x kv).Φ r = some E → E.ty.holdsView = false ∧ E.ty ≠ .int := by
  intro E hE
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hr
  obtain ⟨Ea, hEa, hne, hvf⟩ := h.thruRoot_ty hp
  obtain ⟨_, E2, h2, rfl⟩ := h.frame_some hE
  have hax : argRootOf Γ (args.getD p 0) ≠ x := fun e => by rw [e, h.fresh] at hEa; cases hEa
  simp only [setE, upd_ne _ _ hax] at h2
  obtain ⟨E0, h0, _, ht⟩ := h.postdt.2 _ E2 h2
  rw [hEa] at h0; cases h0
  rw [clean_ty, ht]; exact ⟨hvf, hne⟩

/-- AGORA-1316 (stage 4a): a root the call changes through a `thru` region
    is bound in the frame, holding nothing, unarmed (`ThruArgsOK`), as it
    was before the call. -/
theorem thru_held (h : CallH P Γ F x fn args base kv) {r : Var} (hr : r ∈ thruArgsL Γ fn args) :
    ∃ E, (callS Γ F fn args base x kv).Φ r = some E ∧ E.held = [] ∧ E.dbind = false := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hr
  obtain ⟨Ea, hEa, _, _, _, hdb, _, _, _, hne, _⟩ := h.thruArgs p hp
  obtain ⟨Ea', hEa', hh⟩ := h.thruRoot_held hp
  rw [hEa] at hEa'; cases hEa'
  have hout := (h.thru_facts hr).1
  have hax : argRootOf Γ (args.getD p 0) ≠ x := fun e => by rw [e, h.fresh] at hEa; cases hEa
  obtain ⟨E1, h1⟩ : ∃ E1, callPost Γ fn args (argRootOf Γ (args.getD p 0)) = some E1 := by
    have := h.postdt.1 (argRootOf Γ (args.getD p 0)); rw [hEa] at this
    exact Option.isSome_iff_exists.mp this
  have hh1 : E1.held = [] := by
    rcases h.post_src h1 with ⟨E0, h0, _, _, hh0, _⟩ | ⟨k, hk, hmv, hka, _⟩
    · rw [hEa] at h0; cases h0; rw [hh0]; exact hh
    · exfalso
      obtain ⟨t, hpt⟩ := Fn.mem_thruOn hp
      by_cases hkp : k = p
      · subst hkp; rw [List.getElem?_eq_getElem hk] at hpt
        rw [Option.some.inj hpt] at hmv; cases hmv
      · exact (hne k (by rw [h.len]; exact hk) hkp).1 hka
  have hd1 : E1.dbind = false := by
    cases hd : E1.dbind
    · rfl
    · obtain ⟨E0, h0, hd0⟩ := h.post_dbind h1 hd
      rw [hEa] at h0; cases h0; rw [hdb] at hd0; cases hd0
  refine ⟨E1.clean, by rw [h.frame_of hout hax, h1]; rfl, by unfold Entry.clean; split <;> simp [hh1, memDeps], by rw [Entry.clean_dbind]; exact hd1⟩

/-- **A `thru` argument in the frame the call places the body in**
    (`RSetup.OK.T_ent`): live, allowing `.drop`, holding no view of its own
    tree, and no live binding a `.drop` of it hits.
    What `CallH.sOK` will give for a call that reaches a `thru` parameter
    (`thruArgs`, `thruOK`). -/
theorem thru_ent (h : CallH P Γ F x fn args base kv) (hthr : thruOK fn) {r : Var}
    (hr : r ∈ thruArgsL Γ fn args) :
    ∃ E, (callS Γ F fn args base x kv).Φ r = some E ∧ E.live = true ∧ canDo E.mode .drop ∧
      OwnFree r E ∧ DtorSafe (callS Γ F fn args base x kv).Φ .drop false r ∧
      HeldOK (callS Γ F fn args base x kv).Φ .drop r ∧
      ∀ y E', (callS Γ F fn args base x kv).Φ y = some E' → E'.live = true → hits .drop false r E' = false := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hr
  obtain ⟨Ea, hEa, hl, hcan, _, _, hds, hno, hargs, hne, hsurv, hmut, _, _, hshape⟩ := h.thruArgs p hp
  have hpthru : p ∈ fn.thru := (List.mem_filter.mp hp).1
  obtain ⟨t, hpt⟩ := Fn.mem_thruOn hp
  have hplt : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  have hrT : argRootOf Γ (args.getD p 0) ∈ thruArgsL Γ fn args := thruArgsL_of hp
  generalize ha : argRootOf Γ (args.getD p 0) = a at hEa hds hno hargs hne hshape hrT ⊢
  have hfnok := h.fnok
  obtain ⟨_, _, _, _, _, _, _, _, _, houts, _⟩ := hfnok
  -- an argument the call hands reaches `a` in no way but by being it
  have hargNo : ∀ j (hj : j < fn.params.length), j ≠ p → ∀ Eb, Γ (args.getD j 0) = some Eb →
      args.getD j 0 ≠ a ∧ a ∉ roots Eb.vdeps := fun j hj hjp Eb hEb => by
    exact ⟨(hne j (by rw [h.len]; exact hj) hjp).1, hargs j (by rw [h.len]; exact hj) hjp Eb hEb⟩
  -- what the call adds to an argument it changes reaches no `thru` argument
  have hextra : ∀ k d, d ∈ outHeld Γ fn args k ++ heldOfArgs Γ args → d.root ≠ a := by
    intro k d hd hda
    rcases List.mem_append.mp hd with hd | hd
    · obtain ⟨o, ho, hdo⟩ := List.mem_flatMap.mp hd
      have hoo := (List.mem_filter.mp ho).1
      obtain ⟨⟨hjl, _⟩, _, _⟩ := houts o hoo
      have hjp : o.2.1 ≠ p := fun e => hthr.2.1 o hoo (e ▸ hpthru)
      unfold argDeps at hdo
      split at hdo
      · cases hdo
      · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp hdo
        obtain ⟨Eb, hEb, _⟩ := h.arg o.2.1 hjl
        have hae : argE Γ (args.getD o.2.1 0) = Eb := by unfold argE; rw [hEb]; rfl
        rw [hae] at hd1
        obtain ⟨hn1, hn2⟩ := hargNo o.2.1 hjl hjp Eb hEb
        rcases roots_derive (List.mem_map_of_mem (f := Dep.root) hd1) with ⟨_, hb⟩ | ⟨ho', hr'⟩
        · exact hn1 (hb.symm.trans (by simpa using hda))
        · refine hn2 ?_
          have : d1.root ∈ roots Eb.vdeps := by
            unfold Entry.vdeps; rw [ho']
            simp only [Bool.false_eq_true, ↓reduceIte, roots, List.map_append, List.mem_append]
            exact Or.inl hr'
          rw [← hda]; simpa using this
    · unfold heldOfArgs at hd
      rcases List.mem_append.mp hd with hd | hd
      · obtain ⟨e, he, _, _, rfl⟩ := mem_compAll.mp hd
        obtain ⟨b, hb, _, hhe⟩ := mem_argMem.mp he
        obtain ⟨j, hj, rfl⟩ := mem_args hb
        have hjp : j < fn.params.length := h.len ▸ hj
        obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq hjp
        rw [hae] at hhe
        have := roots_memDeps (coarseMem_roots hhe)
        exact (h.thru_free hrT j hj Eb hEb).1 (by rw [← hda]; simpa using this)
      · obtain ⟨j, hj, Eb, hEb, _, _, hdv, hnm⟩ := h.toCallA.argNames_mem hd
        have := (h.thru_free hrT j (by rw [h.len]; exact hj) Eb hEb).2 _ hdv hda
        rw [this] at hnm; cases hnm
  -- after the call, a binding that reaches `a` is one of the frame's, as it was
  have hpostT : ∀ y E1, callPost Γ fn args y = some E1 → a ∈ roots E1.vdeps →
      ∃ E0, Γ y = some E0 ∧ (E1.live = true → E0.live = true) ∧ E1.vdeps = E0.vdeps ∧
        E1.dtor = E0.dtor ∧ E1.mode = E0.mode := by
    intro y E1 h1 hra
    rcases h.post_src h1 with ⟨E0, h0, hm, hpa, hh, hd, hl0, _⟩ | ⟨k, hk, hmv, rfl, hm, hpa, hh, hl0⟩
    · have hv : E1.vdeps = E0.vdeps := by unfold Entry.vdeps; rw [hm, hpa, hh]
      exact ⟨E0, h0, hl0, hv, hd, hm⟩
    · exfalso
      have hkp : k ≠ p := fun e => by
        subst e; rw [List.getElem?_eq_getElem hk] at hpt
        rw [Option.some.inj hpt] at hmv; cases hmv
      obtain ⟨Eb, hEb, hlb, _⟩ := h.arg k hk
      obtain ⟨_, hn2⟩ := hargNo k hk hkp Eb hEb
      have hae : argE Γ (args.getD k 0) = Eb := by unfold argE; rw [hEb]; rfl
      have hv : E1.vdeps ⊆ Eb.vdeps ++ outHeld Γ fn args k ++ heldOfArgs Γ args := by
        intro d hd
        unfold Entry.vdeps at hd; rw [hm, hpa, hh] at hd
        generalize hq : fn.params[k] = q at hd hmv
        obtain ⟨pm, t'⟩ := q
        have hvE : ∀ d, d ∈ (if Eb.mode.ownSlot then [] else Eb.path) ++ Eb.held → d ∈ Eb.vdeps :=
          fun d h => h
        cases pm with
        | inp => simp [PMode.moves] at hmv
        | sink =>
          simp only [postEnt, hae] at hd
          exact List.mem_append_left _ (List.mem_append_left _ (hvE d hd))
        | inout b =>
          simp only [postEnt, hae] at hd
          rcases List.mem_append.mp hd with hd | hd
          · exact List.mem_append_left _ (List.mem_append_left _ (hvE d (List.mem_append_left _ hd)))
          · split at hd
            · rcases List.mem_append.mp hd with hd | hd
              · rcases List.mem_append.mp hd with hd | hd
                · exact List.mem_append_left _ (List.mem_append_left _ (hvE d (List.mem_append_right _ hd)))
                · exact List.mem_append_left _ (List.mem_append_right _ hd)
              · exact List.mem_append_right _ hd
            · exact List.mem_append_left _ (List.mem_append_left _ (hvE d (List.mem_append_right _ hd)))
      obtain ⟨d, hd, hda⟩ := List.mem_map.mp hra
      rcases List.mem_append.mp (hv hd) with hd | hd
      · rcases List.mem_append.mp hd with hd | hd
        · exact hn2 (hda ▸ List.mem_map_of_mem hd)
        · exact hextra k d (List.mem_append_left _ hd) hda
      · exact hextra k d (List.mem_append_right _ hd) hda
  -- `a` itself, after the call: what it was, live
  have hout : ∀ v, keptRen fn args base kv v ≠ a := by
    have := (h.thru_facts (thruArgsL_of (args := args) hp)).1; rw [ha] at this; exact this
  have hax : a ≠ x := fun e => by rw [e, h.fresh] at hEa; cases hEa
  obtain ⟨E1, h1⟩ : ∃ E1, callPost Γ fn args a = some E1 := by
    have := h.postdt.1 a; rw [hEa] at this; exact Option.isSome_iff_exists.mp this
  -- (`ThruArgsOK`: no kill of the call's hits it)
  have hl1 : E1.live = true := by
    have hnm : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ a := by
      intro pa hpa hm he
      obtain ⟨i, hi⟩ := List.getElem_of_mem hpa
      obtain ⟨hi', rfl⟩ := hi
      have hil : i < fn.params.length := by simp at hi'; omega
      have hia : i < args.length := by simp at hi'; omega
      have hip : i ≠ p := fun e => by
        subst e
        have hz : ((fn.params.zip args)[i]'hi').1 = fn.params[i] := by simp
        rw [hz] at hm
        rw [List.getElem?_eq_getElem hil] at hpt
        rw [Option.some.inj hpt] at hm; cases hm
      exact (hne i hia hip).1 (by simpa [List.getD, hia] using he)
    have hsv : Survives Γ fn fn.params args 0 Ea := by
      refine ⟨fun pa hpa => ?_, fun k a' t' _ _ _ _ => ?_⟩
      · obtain ⟨i, hi⟩ := List.getElem_of_mem hpa
        obtain ⟨hi', rfl⟩ := hi
        have hil : i < fn.params.length := by simp at hi'; omega
        have hia : i < args.length := by simp at hi'; omega
        obtain ⟨h1', h2'⟩ := hsurv i hil
        simp only [List.getElem_zip]
        have hg : args[i] = args.getD i 0 := by simp [List.getD, hia]
        rw [hg]; exact ⟨h1', h2'⟩
      · -- (the root holds nothing, and owns its slot: it depends on nothing)
        obtain ⟨Ea', hEa', hh'⟩ := h.thruRoot_held hp
        rw [ha, hEa] at hEa'; cases hEa'
        unfold hits; rw [show Ea.vdeps = [] by simp [Entry.vdeps, hcan.ownSlot, hh']]; simp
    obtain ⟨E2, h2, hl2, hv2⟩ := callPostAux_frame_live (Γ0 := Γ) (fn := fn) (args := args) fn.params args 0 Γ
      hnm Ea hEa hl hsv
    obtain ⟨E2', h2', ht2, hm2, _, _, _⟩ := callPostAux_frame (Γ0 := Γ) (fn := fn) (args := args) fn.params args 0 Γ
      hnm E2 h2
    rw [hEa] at h2'; cases h2'
    unfold callPost at h1; rw [RSetup.killNames_eq, h2] at h1
    simp only [Option.map_some, Option.some.injEq] at h1; subst h1
    unfold RSetup.killAll
    rw [ite_eq_right]
    · exact hl2
    · simp only [List.any_eq_true, not_exists, not_and, Bool.not_eq_true]
      intro d hd
      have := hmut d hd
      unfold hits at this ⊢; rw [ht2, hm2, hv2]; exact this
  obtain ⟨E0, h0, _, ht0⟩ := h.postdt.2 _ E1 h1
  rw [hEa] at h0; cases h0
  have hm1 : E1.mode = Ea.mode ∧ E1.held = Ea.held := by
    rcases h.post_src h1 with ⟨E0, h0, hm, _, hh, _⟩ | ⟨k, hk, hmv, hka, _⟩
    · rw [hEa] at h0; cases h0; exact ⟨hm, hh⟩
    · exfalso
      by_cases hkp : k = p
      · subst hkp; rw [List.getElem?_eq_getElem hk] at hpt
        rw [Option.some.inj hpt] at hmv; cases hmv
      · exact (hne k (by rw [h.len]; exact hk) hkp).1 hka
  -- (the root's type is no integer, `ThruRootDo`)
  have hnintA : Ea.ty ≠ .int := by
    obtain ⟨Ea', hEa', hne', _⟩ := h.thruRoot_ty hp
    rw [ha, hEa] at hEa'; cases hEa'; exact hne'
  have hnint : E1.ty ≠ .int := by rw [ht0]; exact hnintA
  have hΦa : (callS Γ F fn args base x kv).Φ a = some E1 := by
    rw [h.frame_of hout hax, h1]; simp [clean_id (Or.inl hnint) hl1]
  -- no live binding of the frame is hit by a `.drop` of `a`: as it was
  -- before the call (`ThruArgsOK`)
  have hfree : ∀ y E', (callS Γ F fn args base x kv).Φ y = some E' → E'.live = true →
      hits .drop false a E' = false := by
    intro y E' hy hl'
    obtain ⟨_, E2, h2, rfl⟩ := h.frame_some hy
    rw [clean_live] at hl'
    rw [CallH.hits_clean hl']
    by_cases hra : a ∈ roots E2.vdeps
    · by_cases hyx : y = x
      · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h2; subst h2
        rw [callX_vdeps] at hra; cases hra
      · simp only [setE, upd_ne _ _ hyx] at h2
        obtain ⟨E0, h0, hl0, hv, _, hm⟩ := hpostT y E2 h2 hra
        obtain ⟨E0', h0', _, ht0'⟩ := h.postdt.2 _ E2 h2
        rw [h0] at h0'; cases h0'
        have := hno y E0 h0 (hl0 hl') (by
          by_cases hpa : argPart Γ (args.getD p 0)
          · refine Or.inl fun he => ?_
            rw [he] at h2
            have := h.part_dead hp hpa h2
            rw [this] at hl'; cases hl'
          · exact Or.inr hpa)
        unfold hits at this ⊢; rw [ht0', hm, hv]; exact this
    · cases hh : hits .drop false a E2
      · rfl
      · exfalso; unfold hits at hh
        simp only [Bool.and_eq_true, List.any_eq_true, beq_iff_eq] at hh
        obtain ⟨_, d, hd, hdr, _⟩ := hh
        exact hra (hdr ▸ List.mem_map_of_mem hd)
  refine ⟨E1, hΦa, hl1, by rw [hm1.1]; exact hcan, fun d hd _ hdr => ?_, fun y E hy hdt hos => ?_,
    fun q E hq hrb d hd hdr _ => ?_, hfree⟩
  · -- (no view of its own tree: a `.drop` of it would end one, `ThruArgsOK`)
    rw [hm1.2] at hd
    have hh := hno a Ea hEa hl (by
      by_cases hpa : argPart Γ (args.getD p 0)
      · refine Or.inl fun he => ?_
        have hm := argPart_mode hpa
        rw [← he] at hm; unfold argE at hm; rw [hEa] at hm
        simp only [Option.getD_some] at hm
        rcases hcan with hc | ⟨_, hc, _⟩ <;> rw [hc] at hm <;> simp at hm
      · exact Or.inr hpa)
    have hos : Ea.mode.ownSlot = true := hcan.ownSlot
    unfold hits at hh
    simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq, not_and] at hh
    rcases hh with hg | hn
    · simp [hnintA] at hg
    · exact hn d (by simp [Entry.vdeps, hos, hd]) hdr (by rw [‹d.kind = .own›]; rfl)
  · obtain ⟨_, E2, h2, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dtor] at hdt
    rw [clean_mode] at hos
    cases hm : hitsMem .drop false a E2.clean
    · rfl
    · exfalso
      unfold hitsMem at hm
      simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq, List.any_eq_true,
        Bool.not_eq_true'] at hm
      obtain ⟨hg, d, hd, ⟨hdr, hnm⟩, hk⟩ := hm
      have hd2 := Entry.clean_vdeps_sub hd
      by_cases hyx : y = x
      · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h2; subst h2
        rw [callX_vdeps] at hd2; cases hd2
      · simp only [setE, upd_ne _ _ hyx] at h2
        obtain ⟨E0, h0, _, hv, hdt0, hm0⟩ := hpostT y E2 h2 (hdr ▸ List.mem_map_of_mem hd2)
        obtain ⟨E0', h0', _, ht0'⟩ := h.postdt.2 _ E2 h2
        rw [h0] at h0'; cases h0'
        have := hds y E0 h0 (hdt0 ▸ hdt) (hm0 ▸ hos)
        unfold hitsMem at this
        simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq,
          Bool.not_eq_true', not_and] at this
        rcases this with hg0 | hn0
        · rw [clean_ty, clean_mode] at hg
          rcases hg with hg | hg
          · exact (by simpa [ht0'] using hg0 : ¬ (E0.ty ≠ .int ∨ E0.mode = .rootb)) (Or.inl (ht0' ▸ hg))
          · exact (by simpa [ht0'] using hg0 : ¬ (E0.ty ≠ .int ∨ E0.mode = .rootb)) (Or.inr (hm0 ▸ hg))
        · exact hn0 d (hv ▸ hd2) ⟨hdr, hnm⟩ hk
  · have hl' : E.live = true := by
      obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hq
      rw [clean_mode] at hrb
      have hyx : q ≠ x := by
        intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
        exact resMode_ne' fn hrb
      simp only [setE, upd_ne _ _ hyx] at h1
      rw [clean_live]; exact h.post_live_rootb h1 hrb
    cases hk : Eff.drop.kills false d.kind
    · rfl
    · have hh := hfree q E hq hl'
      have : hits .drop false a E = true := by
        unfold hits; rw [hrb]
        simp only [beq_self_eq_true, Bool.or_true, Bool.true_and, List.any_eq_true, Bool.and_eq_true, beq_iff_eq]
        exact ⟨d, List.mem_append_right _ hd, hdr, hk⟩
      rw [hh] at this; cases this

end CallH

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

theorem sOK (h : CallH P Γ F x fn args base kv) : (callS Γ F fn args base x kv).OK where
  inj := h.kren_inj
  σ_sub v d hd := by
    show d ∈ allKinds (callR Γ args ++ thruArgsL Γ fn args)
    rcases h.mem_thruσ hd with ⟨_, hp, rfl⟩ | ⟨_, a, ha, hint, hd'⟩
    · -- (AGORA-1316: a `thru` region stands for its argument's root, a root
      -- of `T`, by the argument's way to it, coarse)
      refine allKinds_append_right (RSetup.mem_allKinds_iff.mpr ⟨thruArgsL_of hp, ?_, Kind.coarse_isIdx _⟩)
      rw [Kind.coarse_isName]; exact h.thruKind_notName hp
    · exact allKinds_append_left (RSetup.mem_allKinds_iff.mpr
        ⟨mem_callR.mpr ⟨a, ha, hint, coarseMem_roots hd'⟩, coarseMem_notName hd', coarseMem_notIdx hd'⟩)
  σ_mem v d hd := by
    rcases h.mem_thruσ hd with ⟨_, hp, rfl⟩ | ⟨_, _, _, _, hd'⟩
    · show (argKindOf Γ _).coarse.isName = false
      rw [Kind.coarse_isName]; exact h.thruKind_notName hp
    · exact coarseMem_notName hd'
  Rd_sub d hd := by
    obtain ⟨a, ha, hni, hm⟩ := mem_argMem.mp hd
    exact ⟨mem_callR.mpr ⟨a, ha, hni, coarseMem_roots hm⟩, coarseMem_notName hm⟩
  Rd_idx d hd := by
    obtain ⟨_, _, _, hm⟩ := mem_argMem.mp hd
    exact coarseMem_notIdx hm
  σ_Rd v d hd := by
    show d ∈ argMem Γ args ++ allKinds (thruArgsL Γ fn args)
    rcases h.mem_thruσ hd with ⟨_, hp, rfl⟩ | ⟨_, a, ha, hint, hd'⟩
    · refine List.mem_append_right _ (RSetup.mem_allKinds_iff.mpr ⟨thruArgsL_of hp, ?_, Kind.coarse_isIdx _⟩)
      rw [Kind.coarse_isName]; exact h.thruKind_notName hp
    · exact List.mem_append_left _ (mem_argMem.mpr ⟨a, ha, hint, hd'⟩)
  Rf_sub _ hd := argMemF_sub hd
  Rout r hr := by
    rcases List.mem_append.mp hr with hr | hr
    · exact (h.R_facts hr).1
    · exact (h.thru_facts hr).1
  Rroot r hr := by
    rcases List.mem_append.mp hr with hr | hr
    · obtain ⟨hout, Er, hEr, hro⟩ := h.R_facts hr
      exact h.frame_root hEr hro hout
    · obtain ⟨hout, Ea, hEa, hro, _⟩ := h.thru_facts hr
      exact h.frame_root hEa hro hout
  Fcout v := by
    show keptRen fn args base kv v ∉ F ++ zNk Γ fn args base kv
    intro hm
    rcases keptRen_cases fn args base kv v with ⟨_, hkr⟩ | ⟨j, u, sv, hk, rfl, hkr⟩
    case inr =>
      -- AGORA-1174: the kept view is neither lent nor in the frame list
      rw [hkr] at hm
      obtain ⟨_, _, _, hsF, _⟩ := h.kept_get hk
      subst hk
      rcases List.mem_append.mp hm with hm | hm
      · exact hsF hm
      · simp [zNk] at hm
    rw [hkr] at hm
    replace hm : callRen fn.params args base v ∈ F ++ zN Γ fn args base := by
      rcases List.mem_append.mp hm with hm | hm
      · exact List.mem_append_left _ hm
      · exact List.mem_append_right _ (zNk_sub hm)
    rcases callRen_cases fn.params args base v with ⟨b, t, hv, hrv⟩ | ⟨_, hrv⟩ <;> rw [hrv] at hm
    · rcases List.mem_append.mp hm with hm | hm
      · obtain ⟨_, _, _, _, hmv, _⟩ := h.arg v (lt_of_get hv)
        exact (hmv (by rw [get_of hv]; rfl)).1 hm
      · replace hm := zN_sub _ hm
        simp only [zOf, List.mem_filter, Bool.not_eq_eq_eq_not, Bool.not_true,
          List.contains_eq_mem, decide_eq_false_iff_not] at hm
        exact hm.2 (List.mem_append_left _ (mem_inoutArgs hv))
    · rcases List.mem_append.mp hm with hm | hm
      · exact absurd (h.Flt _ hm) (Nat.not_lt.mpr (Nat.le_add_right _ _))
      · replace hm := zN_sub _ hm
        simp only [zOf, List.mem_filter, List.mem_range] at hm
        exact absurd hm.1 (Nat.not_lt.mpr (Nat.le_add_right _ _))
  pe_rb v := by
    cases hc : fn.thruOn.contains v
    case true => rw [h.pe_thru hc] at *
    rw [h.pe_not hc] at *
    show (callPe Γ fn.params args v).mode = .rootb
    unfold callPe; split
    · split <;> rfl
    · rfl
  pe_out v d hd hn := by
    cases hc : fn.thruOn.contains v
    case true => rw [h.pe_thru hc] at *; simp [Entry.vdeps, Mode.ownSlot] at hd
    rw [h.pe_not hc] at *
    obtain ⟨Ea, hvp, hEa, hl, hni, hc, _, hvi⟩ := h.pe_vdeps v hd
    have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
    rcases hc with ⟨he, _, hro⟩ | ⟨d0, hdv, rfl⟩
    · rw [he]
      have hout : ∀ w, keptRen fn args base kv w ≠ args.getD v 0 := by
        intro w hw
        rcases h.kren_dom hw (h.argLt hvp) with ⟨b, t', hwp, hwe⟩ | ⟨j, u, hk, _⟩
        · have := h.moving (lt_of_get hwp) hvp (by rw [get_of hwp]; rfl) hwe.symm
          subst this; rw [hvi] at hwp; cases hwp
        · obtain ⟨_, _, _, _, _, hsa, _⟩ := h.kept_get hk
          apply hsa
          rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (h.len ▸ hvp)]
          exact List.getElem_mem _
      exact ⟨hout, h.frame_root hEa hro hout⟩
    · have hrv : d0.root ∈ roots (memDeps Ea.vdeps) :=
        List.mem_map_of_mem (List.mem_filter.mpr ⟨hdv, by simpa using hn⟩)
      obtain ⟨Er, hEr, hro⟩ := h.wf _ Ea hEa hl (Or.inl hni) d0.root (List.mem_map_of_mem hdv)
      have hout := h.notRen_root hvp (by rw [hae]; exact hrv) (h.domlt _ Er hEr)
      exact ⟨hout, h.frame_root hEr hro hout⟩
  Φsat := h.frame_sat
  Φwf y E hy hl hn r hr hout := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_live] at hl
    have hn1 : E1.ty ≠ .int ∨ E1.mode = .rootb := by rwa [clean_ty, clean_mode] at hn
    rw [clean_id hn1 hl] at hr
    have hyx : y ≠ x := by
      intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; cases hl
    simp only [setE, upd_ne _ _ hyx] at h1
    obtain ⟨Er, hEr, hro⟩ := h.postwf y E1 h1 hl hn1 r hr
    rw [h.frame_of hout (h.post_ne_x hEr)]
    exact ⟨Er.clean, by rw [hEr]; rfl, by rw [clean_mode]; exact hro⟩
  Φρ v := by simp only [callS]; rw [ite_eq_left ⟨v, rfl⟩]
  pe_held v d hd := by
    cases hc : fn.thruOn.contains v
    case true => rw [h.pe_thru hc] at *; cases hd
    rw [h.pe_not hc] at *
    cases hk : d.kind.isName with
    | false =>
      -- in memory: what the argument holds, a root the arguments hold views of
      have hdv : d ∈ (callPe Γ fn.params args v).vdeps := by
        unfold Entry.vdeps; exact List.mem_append_right _ hd
      obtain ⟨Ea, hvp, hEa, _, hn, _, _, hvi⟩ := h.pe_vdeps v hdv
      have hmem : args.getD v 0 ∈ args := by simp [List.getD, show v < args.length from h.len ▸ hvp]
      have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
      have hd' : d ∈ Ea.held.map Dep.coarse := by
        revert hd; show d ∈ (callPe Γ fn.params args v).held → _
        unfold callPe; rw [hvi]; simp only; rw [ite_eq_right (by rw [hae]; exact hn)]
        intro hd; rw [hae] at hd; exact (mem_typedDeps hd).1
      obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp hd'
      -- AGORA-937 (3d): a regioned parameter's argument's memory is its region's;
      -- with no region, the call freezes it
      cases hreg : (fn.params[v]?.map regioned).getD false
      · left
        refine List.mem_append_left _ (mem_compAll.mpr ⟨d0.coarse, mem_argMemF.mpr ⟨v, h.len ▸ hvp, hreg,
          by rw [hae]; exact hn,
          by rw [hae]; exact (mem_coarseMem.mpr ⟨d0, List.mem_filter.mpr ⟨hd0, by simpa using hk⟩, rfl⟩)⟩,
          .self, Or.inl rfl, ?_⟩)
        rw [comp_self_r]
      · exact Or.inr (Or.inr ⟨rfl, hreg⟩)
    | true =>
      have hdv : d ∈ (callPe Γ fn.params args v).vdeps := by
        unfold Entry.vdeps; exact List.mem_append_right _ hd
      rcases h.pe_names v hdv hk with hN | hs
      · exact Or.inl (List.mem_append_right _ hN)
      · refine Or.inr (Or.inl ⟨?_, hs.2⟩)
        show d ∈ rds (keptRen fn args base kv) (symNames fn.params)
        rw [rds_sym]; exact hs.1
  pe_names v d hd hn := by
    cases hc : fn.thruOn.contains v
    case true => rw [h.pe_thru hc] at hd; simp [Entry.vdeps, Mode.ownSlot] at hd
    rw [h.pe_not hc] at *
    exact (h.pe_names v hd hn).imp id fun hs => ⟨by
      show d ∈ rds (keptRen fn args base kv) (symNames fn.params)
      rw [rds_sym]; exact hs.1, hs.2⟩
  sym_ok d hd := by
    obtain ⟨w, b, t, rfl, hp, hhv, hbn, hbr⟩ := mem_symNames' hd
    refine ⟨w, b, t, rfl, ?_, ?_, hbn, hbr⟩
    · show bndOf fn.params w = _
      unfold bndOf; rw [hp]; simp [elem_holdsView, hhv]
    · show ((fn.params[w]?).map (·.2)).getD .int = t
      rw [hp]; rfl
  sym_of w b t hb ht hbn hbr := by
    change bndOf fn.params w = some (b, false) at hb
    change ((fn.params[w]?).map (·.2)).getD .int = t at ht
    unfold bndOf at hb
    split at hb
    · rename_i b' t' hp
      simp only [Option.some.injEq, Prod.mk.injEq] at hb
      obtain ⟨rfl, hhv⟩ := hb
      rw [hp] at ht; simp only [Option.map_some, Option.getD_some] at ht; subst ht
      exact mem_symNames.mpr ⟨hp, by rw [← elem_holdsView]; exact hhv, hbn, hbr⟩
    · cases hb
  Φio y E b hy := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_mode]
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      exact resMode_inout fn b
    · simp only [setE, upd_ne _ _ hyx] at h1
      obtain ⟨E0, h0, hm, _⟩ := h.postdt.2 y E1 h1
      rw [hm]; exact h.noio y E0 b h0
  pe_dtor v := by
    cases hc : fn.thruOn.contains v
    case true => rw [h.pe_thru hc] at *
    rw [h.pe_not hc] at *
    show (callPe Γ fn.params args v).dtor = false
    unfold callPe; split
    · split <;> rfl
    · rfl
  pe_dbind v := by
    cases hc : fn.thruOn.contains v
    case true => rw [h.pe_thru hc] at *
    rw [h.pe_not hc] at *
    show (callPe Γ fn.params args v).dbind = false
    unfold callPe; split
    · split <;> rfl
    · rfl
  Φarm y E hy ha := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dtor] at ha
    rw [Entry.clean_dbind]
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      simp [callX] at ha
    · simp only [setE, upd_ne _ _ hyx] at h1
      exact h.postwf.arm y E1 h1 ha
  Φview y E hy hd := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dbind] at hd
    rw [clean_ty]
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      simp [callX] at hd
    · simp only [setE, upd_ne _ _ hyx] at h1
      exact h.postwf.view y E1 h1 hd
  Φdead y E hy hl hdb := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_live] at hl
    rw [Entry.clean_dbind] at hdb
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      unfold Entry.clean; split
      · unfold Entry.vdeps; simp only [callX]
        by_cases ho : (resMode fn).ownSlot = true <;> simp [ho]
      · exact callX_vdeps fn
    · simp only [setE, upd_ne _ _ hyx] at h1
      have hnf : ¬ E1.fixed := by
        rintro (hrb | ⟨b, hio, _⟩)
        · rw [h.post_live_rootb h1 hrb] at hl; cases hl
        · obtain ⟨E0, h0, hm, _⟩ := h.postdt.2 y E1 h1
          exact h.noio y E0 b h0 (hm ▸ hio)
      unfold Entry.clean; rw [ite_eq_left ⟨hnf, Or.inr hl⟩]
      unfold Entry.vdeps; simp [hdb]
  Φdn y E hy hl d hd := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_live] at hl
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      have := Entry.clean_vdeps_sub hd; rw [callX_vdeps] at this; cases this
    · simp only [setE, upd_ne _ _ hyx] at h1
      have hnf : ¬ E1.fixed := by
        rintro (hrb | ⟨b, hio, _⟩)
        · rw [h.post_live_rootb h1 hrb] at hl; cases hl
        · obtain ⟨E0, h0, hm, _⟩ := h.postdt.2 y E1 h1
          exact h.noio y E0 b h0 (hm ▸ hio)
      unfold Entry.clean at hd; rw [ite_eq_left ⟨hnf, Or.inr hl⟩] at hd
      unfold Entry.vdeps at hd
      split at hd
      all_goals (simp only at hd; split at hd)
      all_goals first | (simp [memDeps] at hd; simp [hd.2]) | cases hd
  Φclean y E hy hnf hc hnd := by
    obtain ⟨_, E1, _, rfl⟩ := h.frame_some hy
    have hnf1 : ¬ E1.fixed := fun hf => hnf (by rw [clean_fixed hf]; exact hf)
    rw [clean_ty, clean_live] at hc
    rw [Entry.clean_dbind, clean_mode, clean_ty] at hnd
    unfold Entry.clean; rw [ite_eq_left ⟨hnf1, hc⟩]
    unfold Entry.vdeps; rw [ite_eq_right hnd]; split <;> rfl
  Φdb y E hy hd hos hg d hdd hnm := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dbind] at hd
    rw [clean_mode] at hos; rw [clean_ty, clean_mode] at hg
    replace hdd := Entry.clean_vdeps_sub hdd
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; simp [callX] at hd
    · simp only [setE, upd_ne _ _ hyx] at h1
      obtain ⟨Er, hEr, hro⟩ := h.postwf.dtor y E1 h1 hd hos hg d hdd hnm
      obtain ⟨Er0, hEr0, hm0⟩ := h.postdm.2 d.root Er hEr
      by_cases hρ : ∃ v, keptRen fn args base kv v = d.root
      · obtain ⟨v, hv⟩ := hρ
        rcases h.kren_dom hv (h.domlt _ _ hEr0) with ⟨b, t, hp, _⟩ | ⟨j, u, hk, _⟩
        · exact Or.inl ⟨v, (b, t.elem.holdsView), hv, by simp [callS, bndOf, hp]⟩
        · exact absurd rfl (h.post_noKept h1 hdd hk)
      · have hout : ∀ v, keptRen fn args base kv v ≠ d.root := fun v hv => hρ ⟨v, hv⟩
        exact Or.inr ⟨hout, h.frame_root hEr0 (by rw [← hm0]; exact hro) hout⟩
  Φdt y E hy hd hos hg d hdd hnm v hv := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dtor] at hd
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; simp [callX] at hd
    · simp only [setE, upd_ne _ _ hyx] at h1
      rw [clean_mode] at hos; rw [clean_ty, clean_mode] at hg
      replace hdd := Entry.clean_vdeps_sub hdd
      obtain ⟨E0, h0, hd0, hm0, ht0, hs0⟩ := h.post_armed h1 hd
      have hos0 : E0.mode.ownSlot = true := by rw [← hm0]; exact hos
      have hg0 : E0.ty ≠ .int ∨ E0.mode = .rootb := by rw [← ht0, ← hm0]; exact hg
      have hdd0 := hs0 d hdd hnm
      obtain ⟨Er, hEr, _⟩ := h.wf.dtor y E0 h0 (h.wf.arm y E0 h0 hd0) hos0 hg0 d hdd0 hnm
      obtain ⟨b, t, hp, harg⟩ : ∃ b t, fn.params[v]? = some (.inout b, t) ∧ args.getD v 0 = d.root := by
        rcases h.kren_dom hv (h.domlt _ _ hEr) with hio | ⟨j, u, hk, _⟩
        · exact hio
        · obtain ⟨_, _, _, _, _, _, hno, _⟩ := h.kept_get hk
          exact absurd (List.mem_map_of_mem (f := Dep.root) hdd0) (hno y E0 h0)
      have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
      have hpv : fn.params[v] = (.inout b, t) := (List.getElem?_eq_some_iff.mp hp).2
      have hds := (h.dsafe.1 v hvl).2 b (by simp [hpv])
      simp only [hpv] at hds
      refine ⟨b, t.elem.holdsView, by simp [callS, bndOf, hp], ?_⟩
      exact hitsMem_kills (hds y E0 h0 hd0 hos0) hg0 hdd0 harg.symm hnm
  ΦN y E hy hd hos d hdN hb := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [Entry.clean_dtor] at hd
    by_cases hyx : y = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; simp [callX] at hd
    · simp only [setE, upd_ne _ _ hyx] at h1
      rw [clean_mode] at hos
      refine hitsMem_sub (clean_mode _) (clean_ty _) (fun d hd _ => Entry.clean_vdeps_sub hd) ?_
      obtain ⟨E0, h0, hd0, hm0, ht0, hs0⟩ := h.post_armed h1 hd
      have hmut : d ∈ mutNames Γ args := by
        simp only [callS, List.mem_filter] at hdN
        simp only [mutNames, List.mem_filter]
        exact ⟨hdN.1, by simpa using hb⟩
      exact hitsMem_sub hm0 ht0 hs0 (h.dsafe.2.1 d hmut y E0 h0 hd0 (by rw [← hm0]; exact hos))
  N_name d hd := by
    obtain ⟨_, _, _, _, _, _, _, hn⟩ := h.argNames_mem ((h.mem_N).mp hd).1; exact hn
  N_out d hd := by
    obtain ⟨hout, Er, hEr, hro⟩ := h.N_root hd
    exact ⟨hout, h.frame_root hEr hro hout⟩
  N_named := h.N_named
  N_repl d hdN hb := h.argNames_bound ((h.mem_N).mp hdN).1 hb
  N_mut d hdN hb := by
    obtain ⟨hout, Er, hEr, _⟩ := h.N_root hdN
    obtain ⟨hd, _⟩ := (h.mem_N).mp hdN
    have hdm : d ∈ mutNames Γ args := List.mem_filter.mpr ⟨hd, by simpa using hb⟩
    obtain ⟨hcan, ⟨s, hts, hsv⟩, hF, hna, hoth, _⟩ := h.nfree d hdm
    have hae : argE Γ d.root = Er := by unfold argE; rw [hEr]; rfl
    rw [hae] at hcan hts
    refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
    · show d.root ∉ F ++ zNk Γ fn args base kv
      intro hm
      rcases List.mem_append.mp hm with hm | hm
      · exact hF hm
      · have := (List.mem_filter.mp (zNk_sub hm)).2
        have hin : d.root ∈ roots (mutNames Γ args) := List.mem_map_of_mem hdm
        simp [hin] at this
    · show d.root ∉ callR Γ args ++ thruArgsL Γ fn args
      intro hm
      rcases List.mem_append.mp hm with hm | hm
      case inr => exact h.thru_notN hd hm
      obtain ⟨a, ha, hn, hrh⟩ := mem_callR.mp hm
      obtain ⟨d', hd', hr'⟩ := List.mem_map.mp hrh
      obtain ⟨hd'h, hd'n⟩ := List.mem_filter.mp hd'
      have := hoth a ha (Or.inl hn) d' (by unfold Entry.vdeps; exact List.mem_append_right _ hd'h) hr'
      rw [bound_isName (by rw [this]; exact hb)] at hd'n; cases hd'n
    · obtain ⟨E, hE, hte, hme⟩ := h.frame_ty hEr hout
      exact ⟨E, hE, by rw [hme]; exact hcan, s, by rw [hte]; exact hts, hsv⟩
    · intro v d' hd' hr'
      cases hc0 : fn.thruOn.contains v
      case true => rw [h.pe_thru hc0] at hd'; simp [Entry.vdeps, Mode.ownSlot] at hd'
      rw [h.pe_not hc0] at hd'
      obtain ⟨Ea, hvp, hEa, _, hni, hc, _⟩ := h.pe_vdeps v hd'
      have hmem : args.getD v 0 ∈ args := by simp [List.getD, show v < args.length from h.len ▸ hvp]
      have hae' : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
      rcases hc with ⟨he, _, _⟩ | ⟨d0, hdv, rfl⟩
      · have hre : d.root = args.getD v 0 := hr'.symm.trans he
        rcases hna with hna | ⟨i, t, hai, hpi⟩
        · exact absurd (hre ▸ hmem) hna
        · have hai' : args.getD i 0 = d.root := by simp [List.getD_eq_getElem?_getD, hai]
          exact absurd (hai' ▸ mem_inoutArgs hpi) ((h.mem_N).mp hdN).2
      · simpa using hoth _ hmem (Or.inl (by rw [hae']; exact hni)) d0 (by rw [hae']; exact hdv) hr'
    · intro d' hd' hr'
      obtain ⟨j, hj, Ea, hEa, _, hni, hdv, _⟩ := h.argNames_mem ((h.mem_N).mp hd').1
      have hmem : args.getD j 0 ∈ args := by simp [List.getD, show j < args.length from h.len ▸ hj]
      have hae' : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
      exact hoth _ hmem (Or.inl (by rw [hae']; exact hni)) d' (by rw [hae']; exact hdv) hr'
    · intro y E hy hl
      obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
      rw [clean_live] at hl
      have hyx : y ≠ x := by
        intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; cases hl
      simp only [setE, upd_ne _ _ hyx] at h1
      obtain ⟨E2, h2, ht2, hm2, hp2, hh2, hl2⟩ := killNames_get _ h1
      rw [hits_clean hl]
      have hv : E1.vdeps = E2.vdeps := by unfold Entry.vdeps; rw [hm2, hp2, hh2]
      have := (hl2 hl).2 d hdm
      unfold hits at this ⊢; rw [ht2, hm2, hv]; exact this
  Φrb y E hy hm := by
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_mode] at hm
    have hyx : y ≠ x := by
      intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      exact resMode_ne' fn hm
    simp only [setE, upd_ne _ _ hyx] at h1
    rw [clean_live]; exact h.post_live_rootb h1 hm
  Φrbρ y E hy hm d hd hnm v := by
    -- AGORA-1077: a borrowed parameter's anchors are frozen (`F`), views of
    -- a region, or held at no argument (`RootbAnch`): no argument the
    -- call may change, and no slot it makes
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_mode] at hm
    have hd1 := Entry.clean_vdeps_sub hd
    have hyx : y ≠ x := by
      intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1
      exact resMode_ne' fn hm
    simp only [setE, upd_ne _ _ hyx] at h1
    obtain ⟨E2, h2, -, hm2, hp2, hh2, -⟩ := killNames_get _ h1
    -- a borrowed parameter is passed to no parameter that moves or changes it
    obtain ⟨Ey, hEy, hmy⟩ := h.postdm.2 y E1 h1
    have hmy' : Ey.mode = .rootb := by rw [← hmy]; exact hm
    have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
      intro pa hpa hmo hpy
      obtain ⟨k, hk, _, rfl⟩ := RSetup.mem_zip_getD hpa
      simp only at hmo hpy
      obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg k hk
      rw [hpy, hEy] at hEa; cases hEa
      generalize hp : fn.params[k] = p at hmo hok
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp => cases hmo
      | sink => obtain ⟨_, hmo', _⟩ := hok; rw [hmy'] at hmo'; cases hmo'
      | inout b => obtain ⟨_, hcd, _⟩ := hok; exact hcd.not_rootb hmy'
    obtain ⟨E0, h0, -, hm0, hp0, hh0, -⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
    have hm0' : E0.mode = .rootb := by rw [← hm0, ← hm2]; exact hm
    have hd0 : d ∈ E0.vdeps := by unfold Entry.vdeps at hd1 ⊢; rwa [← hm0, ← hp0, ← hh0, ← hm2, ← hp2, ← hh2]
    have hb : d.kind.bound = .none := by
      cases hk : d.kind <;> simp_all [Kind.bound, Kind.isName]
    intro hv
    change keptRen fn args base kv v = d.root at hv
    rcases keptRen_cases fn args base kv v with ⟨_, hkr⟩ | ⟨j, u, sv, hk, _, hkr⟩
    rotate_left
    · rw [hkr] at hv
      obtain ⟨_, _, _, _, _, _, hno, _⟩ := h.kept_get hk
      exact hno y E0 h0 (by rw [hv]; exact List.mem_map_of_mem (f := Dep.root) hd0)
    rw [hkr] at hv
    rcases callRen_cases fn.params args base v with ⟨b, t, hp, hr⟩ | ⟨_, hr⟩
    · rw [hr] at hv
      have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
      have hpv : fn.params[v] = (.inout b, t) := (List.getElem?_eq_some_iff.mp hp).2
      obtain ⟨Ea, hEa, _, hok, hmvs, _⟩ := h.arg v hvl
      have hnF := (hmvs (by rw [hpv]; rfl)).1
      rcases h.anch y E0 h0 hm0' d hd0 hb with hF | ⟨_, Er, hEr, hmr, _⟩ | ⟨_, hna, _⟩
      · exact hnF (hv ▸ hF)
      · rw [← hv, hEa] at hEr; cases hEr
        rw [hpv] at hok; obtain ⟨_, hcd, _⟩ := hok
        rcases hcd with h' | ⟨_, h', _⟩ <;> rw [h'] at hmr <;> cases hmr
      · exact hna (hv ▸ RSetup.getD_mem' (h.len ▸ hvl))
    · rw [hr] at hv
      have hlt : d.root < base := by
        rcases h.anch y E0 h0 hm0' d hd0 hb with hF | ⟨_, Er, hEr, _⟩ | ⟨_, _, Er, hEr, _⟩
        · exact h.Flt _ hF
        · exact h.domlt _ _ hEr
        · exact h.domlt _ _ hEr
      exact absurd hlt (by rw [← hv]; exact Nat.not_lt.mpr (Nat.le_add_right _ _))
  Φnamed y E hy hl hn d hd b t hk := by
    have hsat := h.frame_sat y E hy hl hn d hd
    obtain ⟨hout, E1, h1, rfl⟩ := h.frame_some hy
    rw [clean_live] at hl
    have hn1 : E1.ty ≠ .int ∨ E1.mode = .rootb := by rwa [clean_ty, clean_mode] at hn
    rw [clean_id hn1 hl] at hd
    have hyx : y ≠ x := by
      intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; cases hl
    have h1' : callPost Γ fn args y = some E1 := by simpa [setE, upd_ne _ _ hyx] using h1
    -- after the call, what `y` holds by name is bound, live and holds nothing
    obtain ⟨Er0, hEr0, _⟩ := h.postwf y E1 h1' hl hn1 d.root (List.mem_map_of_mem hd)
    have hrx : d.root ≠ x := h.post_ne_x hEr0
    obtain ⟨Er, hEr, hlr, hhr, htr, hor, hcr, hhv⟩ :=
      h.resnames y E1 (by simp [setE, upd_ne _ _ hyx, h1']) hl hn1 d hd b t hk
    simp only [setE, upd_ne _ _ hrx] at hEr
    by_cases hρ : ∃ v, keptRen fn args base kv v = d.root
    · obtain ⟨v, hv⟩ := hρ
      obtain ⟨b', t', hvp, hav⟩ : ∃ b t, fn.params[v]? = some (.inout b, t) ∧ args.getD v 0 = d.root := by
        rcases h.kren_dom hv (h.post_lt hEr) with hio | ⟨j, u, hk, _⟩
        · exact hio
        · exact absurd rfl (h.post_noKept h1' hd hk)
      have hbe : (callS Γ F fn args base x kv).bnd v = some (b', t'.elem.holdsView) := by
        simp [callS, bndOf, hvp]
      obtain ⟨b'', hv'', hbnd, hkill⟩ := hsat v hv
      rw [hbe] at hbnd
      simp only [Option.some.injEq, Prod.mk.injEq] at hbnd
      obtain ⟨rfl, rfl⟩ := hbnd
      have hbr : b' ≠ .replace := fun e => by rw [e, hk] at hkill; simp [Eff.kills] at hkill
      refine Or.inl ⟨v, (b', t'.elem.holdsView), hv, hbe, ?_, hbr, hhv⟩
      show ((fn.params[v]?).map (·.2)).getD .int = t
      rw [hvp]; simp only [Option.map_some, Option.getD_some]
      obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg v (lt_of_get hvp)
      rw [get_of hvp] at hok
      obtain ⟨hty, _⟩ := hok
      obtain ⟨E0, h0, _, ht0⟩ := h.postdt.2 _ Er hEr
      rw [hav, h0] at hEa; cases hEa
      exact hty.symm.trans (ht0.symm.trans htr)
    · have hout' : ∀ v, keptRen fn args base kv v ≠ d.root := fun v hv => hρ ⟨v, hv⟩
      exact Or.inr ⟨hout', Er.clean, by rw [h.frame_of hout' hrx, hEr]; rfl,
        by rw [clean_live]; exact hlr, by unfold Entry.clean; split <;> simp [hhr, memDeps],
        by rw [clean_ty]; exact htr, by rw [clean_mode]; exact hor, by rw [clean_mode]; exact hcr, hhv⟩
  -- (AGORA-1316: no root is changed through a `thru` region here, `T = []`)
  T_R r hr := h.thru_notR hr
  T_Fc r hr := h.thru_notFc hr
  T_N d hd := h.thru_notN (List.mem_filter.mp hd).1
  pe_T v d hd hT := by
    cases hc : fn.thruOn.contains v
    · rw [h.pe_not hc] at hd; exact h.pe_notT hc hd hT
    · rw [h.pe_thru hc] at hd; simp [Entry.vdeps, Mode.ownSlot] at hd
  σ_T v d hd hT := (h.thruσ_T hd hT).2.2.1
  σ_T_inj v w a b hv hw hab hT := by
    have hdv : a ∈ thruσ Γ F fn args base x kv v := by
      have := List.mem_singleton_self a; rw [← hv] at this; exact this
    have hdw : b ∈ thruσ Γ F fn args base x kv w := by
      have := List.mem_singleton_self b; rw [← hw] at this; exact this
    obtain ⟨hv1, hpv, _, hrv, _⟩ := h.thruσ_T hdv hT
    obtain ⟨hw1, hpw, _, hrw, _⟩ := h.thruσ_T hdw (hab ▸ hT)
    obtain ⟨_, _, _, _, _, _, _, _, hargs, hne, _⟩ := h.thruArgs _ hpv
    obtain ⟨tw, htw⟩ := Fn.mem_thruOn hpw
    have hwl : w - fn.nvars < args.length := by
      rw [h.len]; exact (List.getElem?_eq_some_iff.mp htw).1
    by_cases he : w - fn.nvars = v - fn.nvars
    · exact (Nat.sub_add_cancel hv1).symm.trans (by rw [← he]; exact Nat.sub_add_cancel hw1)
    · -- (two `thru` arguments share no root: an owner is no other argument,
      -- and a borrow depends on its root, which no other argument does)
      exfalso
      have hrr : argRootOf Γ (args.getD (w - fn.nvars) 0) = argRootOf Γ (args.getD (v - fn.nvars) 0) :=
        hrw.symm.trans (hab.symm.trans hrv)
      rcases argRootOf_cases Γ (args.getD (w - fn.nvars) 0) with h1 | ⟨hmb, hmd⟩
      · exact (hne _ hwl he).1 (h1.1.symm.trans hrr)
      · obtain ⟨Eb, hEb, hae⟩ := h.toCallA.argE_eq (h.len ▸ hwl)
        rw [hae] at hmb hmd
        refine hargs _ hwl he Eb hEb ?_
        rw [← hrr]
        have hm : (⟨argRootOf Γ (args.getD (w - fn.nvars) 0), argKindOf Γ (args.getD (w - fn.nvars) 0)⟩ : Dep) ∈
            memDeps Eb.path := by
          rw [hmd]; simp
        have : (⟨argRootOf Γ (args.getD (w - fn.nvars) 0), argKindOf Γ (args.getD (w - fn.nvars) 0)⟩ : Dep) ∈
            Eb.vdeps := by
          unfold Entry.vdeps; rw [hmb]
          exact List.mem_append_left _ (List.mem_filter.mp hm).1
        exact List.mem_map_of_mem (f := Dep.root) this
  σ_T_pay v a hv hT := by
    have hdv : a ∈ thruσ Γ F fn args base x kv v := by
      have := List.mem_singleton_self a; rw [← hv] at this; exact this
    obtain ⟨_, hp, _, _, hk⟩ := h.thruσ_T hdv hT
    rw [hk, Kind.coarse_isName]
    exact ⟨coarse_viaPay (h.thruKind_viaPay hp), h.thruKind_notName hp⟩
  T_vf r hr := h.thru_vf hr
  T_held r hr := h.thru_held hr
  T_ent r hr := by
    -- (AGORA-1316: the call's `thru` premises, `ThruCallOK`)
    have hne : fn.thruOn ≠ [] := fun he => by
      obtain ⟨p, hp, _⟩ := List.mem_map.mp hr; rw [he] at hp; cases hp
    exact h.thru_ent (h.thruCall.1 hne).1 hr

/-- AGORA-937: a parameter, or the result slot, is at no region's index
    (`FnOK`: the parameters and the result slot lie below `fn.nvars`). -/
theorem isPi_sig (h : CallH P Γ F x fn args base kv) {v : Var} (hv : v ≤ fn.params.length) :
    (callS Γ F fn args base x kv).isPi v = false :=
  callS_isPi_lt (Nat.lt_of_le_of_lt hv h.fnok.2.1)

/-- AGORA-937: ... so is an `inout` parameter a symbolic name names. -/
theorem isPi_sym (h : CallH P Γ F x fn args base kv) :
    ∀ d ∈ (callS Γ F fn args base x kv).sym, (callS Γ F fn args base x kv).isPi d.root = false := by
  intro d hd
  obtain ⟨w, b, t, rfl, _⟩ := h.sOK.sym_ok d hd
  have hw : (⟨w, .name b t⟩ : Dep) ∈ symNames fn.params := hd
  exact h.isPi_sig (Nat.le_of_lt (lt_of_get (mem_symNames.mp hw).1))

end CallH

/-! ### The exits of the parameters' scopes -/

/-- The context after the parameters' scopes end, innermost first. -/
def exitsP : List (PMode × Ty) → Nat → Nat → (Var → Entry) → Ctx → Ctx
  | [], _, _, _, Δ => Δ
  | (.inp, _) :: ps, base, i, pe, Δ => exitRoot (base + i) ((pe i).path ++ (pe i).held) (exitsP ps base (i + 1) pe Δ)
  | (.sink, _) :: ps, base, i, pe, Δ => exitScope (base + i) (exitsP ps base (i + 1) pe Δ)
  | (.inout _, _) :: ps, base, i, pe, Δ => exitsP ps base (i + 1) pe Δ

/-- What the exits make of a list of dependencies. -/
def rrL : List (PMode × Ty) → Nat → Nat → (Var → Entry) → List Dep → List Dep
  | [], _, _, _, L => L
  | (.inp, _) :: ps, base, i, pe, L => reroot (base + i) ((pe i).path ++ (pe i).held) (rrL ps base (i + 1) pe L)
  | _ :: ps, base, i, pe, L => rrL ps base (i + 1) pe L

def rrE (ps : List (PMode × Ty)) (base i : Nat) (pe : Var → Entry) (E : Entry) : Entry :=
  { E with path := rrL ps base i pe E.path, held := rrL ps base i pe E.held }

/-- The condition for binding the parameters' scopes. A lent parameter's
    anchors are lent out (`Fc`), or (AGORA-937, route U) held views of a root
    none of the body's killable names `V` (`AnchoredS`). -/
def WrapCond (Γ : Ctx) (Fc : List Var) (base : Nat) (pe : Var → Entry) (V : List Var) (j : Nat) :
    PMode × Ty → Prop
  | (.inp, _) => ∃ E, Γ (base + j) = some E ∧ E.mode = .rootb ∧ E.live = true ∧
      AnchoredS Γ E Fc V ∧ base + j ∉ Fc ∧ E.path ++ E.held = (pe j).path ++ (pe j).held
  | (.sink, _) => (∃ E, Γ (base + j) = some E ∧ E.mode ≠ .rootb) ∧ base + j ∉ Fc
  | (.inout _, _) => True

/-! AGORA-1316: contexts that agree but in owners' paths, which nothing
weakening reads (an owner's `vdeps` leave its path out). -/

/-- An entry with an owner's path forgotten. -/
def normE (E : Entry) : Entry := if E.mode.ownSlot then { E with path := [] } else E

/-- Two contexts that agree but in owners' paths. -/
def PathEq (Γ Γ' : Ctx) : Prop := ∀ v, (Γ v).map normE = (Γ' v).map normE

@[simp] theorem normE_mode (E : Entry) : (normE E).mode = E.mode := by unfold normE; split <;> rfl
@[simp] theorem normE_ty (E : Entry) : (normE E).ty = E.ty := by unfold normE; split <;> rfl

theorem normE_vdeps (E : Entry) : (normE E).vdeps = E.vdeps := by
  unfold normE; split
  · rename_i ho; simp [Entry.vdeps, ho]
  · rfl

theorem killE_normE (e : Eff) (hv : Bool) (x : Var) (E : Entry) :
    normE (killE e hv x E) = killE e hv x (normE E) := by
  have hh : hits e hv x (normE E) = hits e hv x E := by unfold hits; rw [normE_vdeps, normE_ty, normE_mode]
  unfold killE; rw [hh]
  by_cases ho : E.mode.ownSlot = true <;> split <;> simp [normE, ho]

theorem PathEq.kill {Γ Γ' : Ctx} (h : PathEq Γ Γ') (e : Eff) (hv : Bool) (x : Var) :
    PathEq (A2.kill e hv x Γ) (A2.kill e hv x Γ') := fun v => by
  have := congrArg (Option.map (killE e hv x)) (h v)
  simp only [A2.kill, Option.map_map] at this ⊢
  simpa [Function.comp_def, killE_normE] using this

theorem PathEq.upd {Γ Γ' : Ctx} (h : PathEq Γ Γ') (y : Var) (o : Option Entry) :
    PathEq (A2.upd Γ y o) (A2.upd Γ' y o) := fun v => by
  by_cases hv : v = y
  · subst hv; simp [A2.upd]
  · simp only [A2.upd, ite_eq_right hv]; exact h v

/-- A weaker entry than an owner's is one whatever its path. -/
theorem EntryWeaker.normE {E E' ET : Entry} (h : EntryWeaker E ET) (hn : normE E = normE E')
    (hio : ∀ b, E'.mode ≠ .inout b) : EntryWeaker E' ET := by
  have hm : E'.mode = E.mode := by have := congrArg Entry.mode hn; simpa using this.symm
  by_cases ho : E.mode.ownSlot = true
  · have ho' : E'.mode.ownSlot = true := by rw [hm]; exact ho
    obtain ⟨t, m, l, pa, he, dt, db, fr, hf⟩ := E
    obtain ⟨t', m', l', pa', he', dt', db', fr', hf'⟩ := E'
    simp only [A2.normE, ho, ho', ↓reduceIte, Entry.mk.injEq] at hn
    obtain ⟨rfl, rfl, rfl, -, rfl, rfl, rfl, rfl, rfl⟩ := hn
    obtain ⟨hty, hmo, hfix, hlive, hdt, hdb, hra, hdh, hfr, hhf⟩ := h
    refine ⟨hty, hmo, fun hfx => ?_, fun hl => ?_, hdt, hdb, hra, hdh, fun hl hi hb => ?_, hhf⟩
    · rcases hfx with hr | ⟨b, hb, _⟩
      · simp only at hr; rw [hr] at ho; cases ho
      · exact absurd hb (hio b)
    · obtain ⟨h1, _, h3⟩ := hlive hl
      exact ⟨h1, (fun hf => by simp only at hf ho; rw [hf] at ho; cases ho), h3⟩
    · rw [hmo] at hb; simp only at hb; rw [hb] at ho; cases ho
  · have h1 : A2.normE E = E := by simp [A2.normE, ho]
    have h2 : A2.normE E' = E' := by simp [A2.normE, hm, ho]
    rw [h1, h2] at hn; subst hn; exact h

theorem Weaker.pathEq {Γ Γ' T : Ctx} (h : Weaker Γ T) (hp : PathEq Γ Γ')
    (hio : ∀ v E b, Γ' v = some E → E.mode ≠ .inout b) : Weaker Γ' T := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  have hdom : ∀ v, Γ' v = none ↔ Γ v = none := fun v => by
    have := hp v
    cases hΓ : Γ v <;> cases hΓ' : Γ' v <;> simp_all
  refine ⟨fun v => ⟨(hdom v).trans (h1 v).1, fun E' ET hE' hT => ?_⟩, h2, h3,
    fun v ET hT hl hg d hd hn hk => ?_⟩
  · cases hΓ : Γ v with
    | none => rw [(hdom v).mpr hΓ] at hE'; cases hE'
    | some E =>
      have := hp v; rw [hΓ, hE'] at this
      simp only [Option.map_some, Option.some.injEq] at this
      exact ((h1 v).2 E ET hΓ hT).normE this (hio v E' · hE')
  · rcases h4 v ET hT hl hg d hd hn hk with ⟨E, hE, hdE⟩ | hr
    · cases hΓ' : Γ' v with
      | none => rw [(hdom v).mp hΓ'] at hE; cases hE
      | some E' =>
        have := hp v; rw [hE, hΓ'] at this
        simp only [Option.map_some, Option.some.injEq] at this
        refine Or.inl ⟨E', rfl, ?_⟩
        rw [← normE_vdeps E', ← this, normE_vdeps]; exact hdE
    · exact Or.inr hr

/-- The exits keep the caller's bindings and their modes. -/
theorem exitsP_mode {base : Nat} {pe : Var → Entry} : ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx)
    {y : Var}, y < base → (exitsP ps base i pe Δ y).map Entry.mode = (Δ y).map Entry.mode
  | [], _, _, _, _ => rfl
  | (pm, t) :: ps, i, Δ, y, hy => by
    have hne : y ≠ base + i := fun e => by have := vlt hy; have := veq e; omega
    have ih := exitsP_mode (pe := pe) ps (i + 1) Δ hy
    cases pm with
    | inp =>
      simp only [exitsP, exitRoot, upd_ne _ _ hne]; rw [← ih]
      cases exitsP ps base (i + 1) pe Δ y <;> rfl
    | sink =>
      simp only [exitsP, A2.exitScope, upd_ne _ _ hne, A2.kill]; rw [← ih]
      cases exitsP ps base (i + 1) pe Δ y <;> simp [killE_mode]
    | inout b => exact ih

theorem reroot_lt {p base : Var} {D L : List Dep} (hL : ∀ d ∈ L, d.root < base) (hD : ∀ d ∈ D, d.root < base) :
    ∀ d ∈ reroot p D L, d.root < base := by
  intro d hd
  rcases mem_reroot hd with ⟨hin, _⟩ | ⟨k, d', _, hd', rfl⟩
  · exact hL d hin
  · exact hD d' hd'

/-- What every borrowed parameter's dependencies satisfy. -/
def RbQ (Q : Var → Prop) (Γ : Ctx) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, Q d.root

theorem RbQ.kill {Q : Var → Prop} {Γ : Ctx} (h : RbQ Q Γ) (e : Eff) (hv : Bool) (x : Var) :
    RbQ Q (A2.kill e hv x Γ) := by
  intro p E hp hm d hd
  simp only [A2.kill] at hp
  cases h0 : Γ p with
  | none => rw [h0] at hp; cases hp
  | some E0 =>
    rw [h0] at hp; simp only [Option.map_some, Option.some.injEq] at hp; subst hp
    rw [killE_mode] at hm; rw [killE_vdeps] at hd
    exact h p E0 h0 hm d hd

theorem RbQ.setE {Q : Var → Prop} {Γ : Ctx} (h : RbQ Q Γ) {x : Var} {E : Entry} (hE : E.mode ≠ .rootb) :
    RbQ Q (A2.setE Γ x E) := by
  intro p E' hp hm d hd
  by_cases hpx : p = x
  · subst hpx; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp; exact absurd hm hE
  · simp only [A2.setE, upd_ne _ _ hpx] at hp; exact h p E' hp hm d hd

theorem RbQ.noPin {Q : Var → Prop} {Γ : Ctx} (h : RbQ Q Γ) {x : Var} (hx : ¬ Q x) : NoPin Γ x :=
  fun p E hp hm d hd _ he => hx (he ▸ h p E hp hm d hd)

/-- A borrowed parameter depends on nothing of the callee's, before the exits
    and after. -/
theorem exitsP_rblt {base : Nat} {pe : Var → Entry} {Q : Var → Prop}
    (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, Q d.root) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx), RbQ Q Δ → RbQ Q (exitsP ps base i pe Δ)
  | [], _, _, h => h
  | (pm, t) :: ps, i, Δ, h => by
    have ih := exitsP_rblt (base := base) hpe ps (i + 1) Δ h
    intro p E hp hm d hd
    cases pm with
    | inp =>
      simp only [exitsP, exitRoot] at hp
      by_cases hpi : p = base + i
      · subst hpi; simp [upd] at hp
      · rw [upd_ne _ _ hpi] at hp
        cases h0 : exitsP ps base (i + 1) pe Δ p with
        | none => rw [h0] at hp; cases hp
        | some E0 =>
          rw [h0] at hp; simp only [Option.map_some, Option.some.injEq] at hp; subst hp
          have hm0 : E0.mode = .rootb := hm
          have hall : ∀ d ∈ E0.path ++ E0.held, Q d.root := by
            have := ih p E0 h0 hm0; simpa [Entry.vdeps, hm0, Mode.ownSlot] using this
          simp only [Entry.vdeps, rerootE, hm0, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte,
            List.mem_append] at hd
          have hq : ∀ L, (∀ d ∈ L, Q d.root) → ∀ d ∈ reroot (base + i) ((pe i).path ++ (pe i).held) L,
              Q d.root := by
            intro L hL d hd
            rcases mem_reroot hd with ⟨hin, _⟩ | ⟨k, d', _, hd', rfl⟩
            · exact hL d hin
            · exact hpe i d' hd'
          rcases hd with hd | hd
          · exact hq _ (fun d' h' => hall d' (List.mem_append_left _ h')) d hd
          · exact hq _ (fun d' h' => hall d' (List.mem_append_right _ h')) d hd
    | sink =>
      simp only [exitsP, A2.exitScope] at hp
      by_cases hpi : p = base + i
      · subst hpi; simp [upd] at hp
      · rw [upd_ne _ _ hpi] at hp
        exact (RbQ.kill ih .replace false (base + i)) p E hp hm d hd
    | inout b => exact ih p E hp hm d hd

/-- A2-drop.2: what every binding that may run a destructor depends on
    satisfies `Q` (as `RbQ` for the borrowed parameters). -/
def DtQ (Q : Var → Prop) (Γ : Ctx) : Prop :=
  ∀ p E, Γ p = some E → E.dtor = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → Q d.root

theorem DtQ.kill {Q : Var → Prop} {Γ : Ctx} (h : DtQ Q Γ) (e : Eff) (hv : Bool) (x : Var) :
    DtQ Q (A2.kill e hv x Γ) := by
  intro p E hp hd hos hg d hdd hnm
  simp only [A2.kill] at hp
  obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
  rw [killE_dtor] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hg; rw [killE_vdeps] at hdd
  exact h p E0 h0 hd hos hg d hdd hnm

/-- An effect on a binding no destructor binding depends on is safe. -/
theorem DtQ.dtorSafe {Q : Var → Prop} {Γ : Ctx} (h : DtQ Q Γ) {x : Var} (hx : ¬ Q x) (e : Eff)
    (hv : Bool) : DtorSafe Γ e hv x := by
  intro v E hE hd hos
  unfold hitsMem
  cases hg : (E.ty != .int || E.mode == .rootb) with
  | false => rfl
  | true =>
    have hg' : E.ty ≠ .int ∨ E.mode = .rootb := by
      simpa only [Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq] using hg
    simp only [Bool.true_and, List.any_eq_false, Bool.and_eq_true, beq_iff_eq, not_and]
    intro d hdd hr _
    exact absurd (hr.1 ▸ h v E hE hd hos hg' d hdd (by simpa using hr.2)) hx

theorem exitsP_dtq {base : Nat} {pe : Var → Entry} {Q : Var → Prop}
    (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, Q d.root) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx), DtQ Q Δ → DtQ Q (exitsP ps base i pe Δ)
  | [], _, _, h => h
  | (pm, t) :: ps, i, Δ, h => by
    have ih := exitsP_dtq (base := base) hpe ps (i + 1) Δ h
    intro p E hp hd hos hg d hdd hnm
    cases pm with
    | inp =>
      simp only [exitsP, exitRoot] at hp
      by_cases hpi : p = base + i
      · subst hpi; simp [upd] at hp
      · rw [upd_ne _ _ hpi] at hp
        obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
        have hos0 : E0.mode.ownSlot = true := hos
        simp only [Entry.vdeps, rerootE, hos0, ↓reduceIte, List.nil_append] at hdd
        rcases mem_reroot hdd with ⟨hin, _⟩ | ⟨k, d', _, hd', rfl⟩
        · exact ih p E0 h0 hd hos0 hg d
            (by simp only [Entry.vdeps, hos0, ↓reduceIte, List.nil_append]; exact hin) hnm
        · exact hpe i d' hd'
    | sink =>
      simp only [exitsP, A2.exitScope] at hp
      by_cases hpi : p = base + i
      · subst hpi; simp [upd] at hp
      · rw [upd_ne _ _ hpi] at hp
        exact (DtQ.kill ih .replace false (base + i)) p E hp hd hos hg d hdd hnm
    | inout b => exact ih p E hp hd hos hg d hdd hnm

theorem DtQ.mono {Q Q' : Var → Prop} {Γ : Ctx} (h : DtQ Q Γ) (hq : ∀ r, Q r → Q' r) : DtQ Q' Γ :=
  fun p E hp hd hos hg d hdd hnm => hq _ (h p E hp hd hos hg d hdd hnm)

theorem DtQ.setE_off {Q : Var → Prop} {Γ : Ctx} (h : DtQ Q Γ) {y : Var} {E : Entry} (hE : E.dtor = false) :
    DtQ Q (A2.setE Γ y E) := by
  intro p E' hp hd hos hg d hdd hnm
  by_cases hpy : p = y
  · subst hpy; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp; rw [hE] at hd; cases hd
  · simp only [A2.setE, upd_ne _ _ hpy] at hp; exact h p E' hp hd hos hg d hdd hnm

/-- A2-drop.2: what the bindings `letd` made view in memory, as `DtQ` says
    for the armed ones. -/
def DbQ (Q : Var → Prop) (Γ : Ctx) : Prop :=
  ∀ p E, Γ p = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → Q d.root

theorem DbQ.kill {Q : Var → Prop} {Γ : Ctx} (h : DbQ Q Γ) (e : Eff) (hv : Bool) (x : Var) :
    DbQ Q (A2.kill e hv x Γ) := by
  intro p E hp hd hos hg d hdd hnm
  simp only [A2.kill] at hp
  obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
  rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty, killE_mode] at hg; rw [killE_vdeps] at hdd
  exact h p E0 h0 hd hos hg d hdd hnm

theorem DbQ.setE_off {Q : Var → Prop} {Γ : Ctx} (h : DbQ Q Γ) {y : Var} {E : Entry} (hE : E.dbind = false) :
    DbQ Q (A2.setE Γ y E) := by
  intro p E' hp hd hos hg d hdd hnm
  by_cases hpy : p = y
  · subst hpy; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp; rw [hE] at hd; cases hd
  · simp only [A2.setE, upd_ne _ _ hpy] at hp; exact h p E' hp hd hos hg d hdd hnm

theorem DbQ.mono {Q Q' : Var → Prop} {Γ : Ctx} (h : DbQ Q Γ) (hq : ∀ r, Q r → Q' r) : DbQ Q' Γ :=
  fun p E hp hd hos hg d hdd hnm => hq _ (h p E hp hd hos hg d hdd hnm)

theorem DbQ.setE_of {Q : Var → Prop} {Γ : Ctx} (h : DbQ Q Γ) {y : Var} {E : Entry}
    (hE : E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.vdeps, d.kind.isName = false → Q d.root) : DbQ Q (A2.setE Γ y E) := by
  intro p E' hp hd hos hg d hdd hnm
  by_cases hpy : p = y
  · subst hpy; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp; exact hE hd hos hg d hdd hnm
  · simp only [A2.setE, upd_ne _ _ hpy] at hp; exact h p E' hp hd hos hg d hdd hnm

theorem DbQ.dbindSafe {Q : Var → Prop} {Γ : Ctx} (h : DbQ Q Γ) {x : Var} (hx : ¬ Q x) : DbindSafe Γ x :=
  fun v E hE hd hos hn d hdd hnm hr => hx (hr ▸ h v E hE hd hos hn d hdd hnm)

theorem exitsP_dbq {base : Nat} {pe : Var → Entry} {Q : Var → Prop}
    (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, Q d.root) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx), DbQ Q Δ → DbQ Q (exitsP ps base i pe Δ)
  | [], _, _, h => h
  | (pm, t) :: ps, i, Δ, h => by
    have ih := exitsP_dbq (base := base) hpe ps (i + 1) Δ h
    intro p E hp hd hos hg d hdd hnm
    cases pm with
    | inp =>
      simp only [exitsP, exitRoot] at hp
      by_cases hpi : p = base + i
      · subst hpi; simp [upd] at hp
      · rw [upd_ne _ _ hpi] at hp
        obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
        have hos0 : E0.mode.ownSlot = true := hos
        simp only [Entry.vdeps, rerootE, hos0, ↓reduceIte, List.nil_append] at hdd
        rcases mem_reroot hdd with ⟨hin, _⟩ | ⟨k, d', _, hd', rfl⟩
        · exact ih p E0 h0 hd hos0 hg d
            (by simp only [Entry.vdeps, hos0, ↓reduceIte, List.nil_append]; exact hin) hnm
        · exact hpe i d' hd'
    | sink =>
      simp only [exitsP, A2.exitScope] at hp
      by_cases hpi : p = base + i
      · subst hpi; simp [upd] at hp
      · rw [upd_ne _ _ hpi] at hp
        exact (DbQ.kill ih .replace false (base + i)) p E hp hd hos hg d hdd hnm
    | inout b => exact ih p E hp hd hos hg d hdd hnm

theorem wrap_typed {P : Prog} {Γ : Ctx} {Fc : List Var} {base : Nat} {pe : Var → Entry} {s : Stmt}
    {Δ : Ctx} {V : List Var} (hs : StmtT P .none Γ Fc s Δ) (hsV : ∀ v ∈ s.killVars, v ∈ V)
    (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, d.root < base)
    -- what a borrowed parameter may change by name stays bound to the end
    (hpw : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, d.kind.bound ≠ .none →
      ∃ Er, Δ d.root = some Er ∧ Er.mode.isRoot = true)
    (hΔrb : RbQ (· < base) Δ) (hΔdt : DtQ (· < base) Δ) (hΔdb : DbQ (· < base) Δ) :
    ∀ (ps : List (PMode × Ty)) (i : Nat), (∀ k p, ps[k]? = some p → WrapCond Γ Fc base pe V (i + k) p) →
      StmtT P .none Γ Fc (wrapParams ps base i s) (exitsP ps base i pe Δ) := by
  intro ps
  induction ps with
  | nil => intro i _; exact hs
  | cons p ps ih =>
    intro i hc
    have hc' : ∀ k p, ps[k]? = some p → WrapCond Γ Fc base pe V (i + 1 + k) p := by
      intro k p hp; have := hc (k + 1) p (by simpa using hp); rwa [show i + (k + 1) = i + 1 + k by omega] at this
    have h0 := hc 0 p (by simp)
    simp only [Nat.add_zero] at h0
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp =>
      obtain ⟨E, hE, hm, hl, hr, hF, hp⟩ := h0
      have hvd : E.vdeps = (pe i).path ++ (pe i).held := by
        rw [← hp]; simp [Entry.vdeps, hm, Mode.ownSlot]
      -- a held anchor is older than the frame, so none of the parameters'
      -- scopes (`killVars_wrap`)
      have hr' : AnchoredS Γ E Fc ((base + i) :: (wrapParams ps base (i + 1) s).killVars) := fun d hd hb =>
        (hr d hd hb).imp id fun ⟨hh, hv, he⟩ => ⟨hh, fun hk => by
          have hlt := hpe i d (by rw [← hvd]; exact hd)
          rcases List.mem_cons.mp hk with h | hk
          · exact absurd (h ▸ Nat.le_add_right base i) (Nat.not_le.mpr hlt)
          rcases killVars_wrap ps base (i + 1) s d.root hk with h | h
          · exact absurd h (Nat.not_le.mpr hlt)
          · exact hv (hsV _ h), he⟩
      have := StmtT.rbind (P := P) (ξ := .none) hE hm hl hr' hF (ih (i + 1) hc') (fun d hd hb => by
        rw [hvd] at hd
        obtain ⟨Er, hEr, hro⟩ := hpw i d hd hb
        have hlt := hpe i d hd
        refine ⟨fun e => by have := vlt hlt; have := veq e; omega, ?_⟩
        have hmode := exitsP_mode (pe := pe) ps (i + 1) Δ hlt
        rw [hEr] at hmode
        cases hx : exitsP ps base (i + 1) pe Δ d.root with
        | none => rw [hx] at hmode; cases hmode
        | some Er' =>
          rw [hx] at hmode; simp only [Option.map_some, Option.some.injEq] at hmode
          exact ⟨Er', rfl, by rw [hmode]; exact hro⟩)
      rw [hp] at this; exact this
    | sink =>
      obtain ⟨hE, hF⟩ := h0
      have hge : ¬ base + i < base := Nat.not_lt.mpr (Nat.le_add_right _ _)
      exact StmtT.scope hE hF (ih (i + 1) hc').ofNone ⟨fun p E hp hm d hd _ he => by
        have := vlt (exitsP_rblt (Q := (· < base)) hpe ps (i + 1) Δ hΔrb p E hp hm d hd)
        have := veq he
        omega, (exitsP_dtq hpe ps (i + 1) Δ hΔdt).dtorSafe hge _ _,
        (exitsP_dbq hpe ps (i + 1) Δ hΔdb).dbindSafe hge⟩
    | inout b => exact ih (i + 1) hc'

theorem mem_rrL {base : Nat} {pe : Var → Entry} (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, d.root < base) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (L : List Dep) {d' : Dep}, d' ∈ rrL ps base i pe L →
      (d' ∈ L ∧ ∀ k t, ps[k]? = some (.inp, t) → d'.root ≠ base + i + k) ∨
      (∃ k t, ps[k]? = some (.inp, t) ∧ ∃ kd, (⟨base + i + k, kd⟩ : Dep) ∈ L ∧
        ∃ d'' ∈ (pe (i + k)).path ++ (pe (i + k)).held, d' = ⟨d''.root, comp d''.kind kd⟩) := by
  intro ps
  induction ps with
  | nil => intro i L d' h; exact Or.inl ⟨h, fun k t hk => by simp at hk⟩
  | cons p ps ih =>
    intro i L d' h
    obtain ⟨pm, t⟩ := p
    have shift : ∀ k (q : PMode × Ty), ps[k]? = some q → ((pm, t) :: ps)[k + 1]? = some q := by
      intro k q hk; simpa using hk
    have liftOr : (d' ∈ L ∧ ∀ k t, ps[k]? = some (.inp, t) → d'.root ≠ base + (i + 1) + k) ∨
        (∃ k t, ps[k]? = some (.inp, t) ∧ ∃ kd, (⟨base + (i + 1) + k, kd⟩ : Dep) ∈ L ∧
          ∃ d'' ∈ (pe (i + 1 + k)).path ++ (pe (i + 1 + k)).held, d' = ⟨d''.root, comp d''.kind kd⟩) →
        (d'.root ≠ base + i ∨ pm ≠ .inp) →
        (d' ∈ L ∧ ∀ k t', ((pm, t) :: ps)[k]? = some (.inp, t') → d'.root ≠ base + i + k) ∨
        (∃ k t', ((pm, t) :: ps)[k]? = some (.inp, t') ∧ ∃ kd, (⟨base + i + k, kd⟩ : Dep) ∈ L ∧
          ∃ d'' ∈ (pe (i + k)).path ++ (pe (i + k)).held, d' = ⟨d''.root, comp d''.kind kd⟩) := by
      intro hh hne
      rcases hh with ⟨hL, hk⟩ | ⟨k, t', hk, kd, hkd, d'', hd'', rfl⟩
      · refine Or.inl ⟨hL, fun k t' hk' => ?_⟩
        cases k with
        | zero =>
          simp only [List.getElem?_cons_zero, Option.some.injEq, Prod.mk.injEq] at hk'
          rcases hne with hne | hne
          · simpa using hne
          · exact absurd hk'.1 hne
        | succ k =>
          have := hk k t' (by simpa using hk')
          rwa [show base + (i + 1) + k = base + i + (k + 1) by omega] at this
      · refine Or.inr ⟨k + 1, t', shift k _ hk, kd, ?_, d'', ?_, rfl⟩
        · rwa [show base + i + (k + 1) = base + (i + 1) + k by omega]
        · rwa [show i + (k + 1) = i + 1 + k by omega]
    cases pm with
    | inp =>
      simp only [rrL] at h
      rcases mem_reroot h with ⟨hin, hne⟩ | ⟨kd, d'', hin, hd'', rfl⟩
      · exact liftOr (ih (i + 1) L hin) (Or.inl hne)
      · rcases ih (i + 1) L hin with ⟨hL, _⟩ | ⟨k, t', _, kd', _, d3, hd3, he⟩
        · exact Or.inr ⟨0, t, by simp, kd, by simpa using hL, d'', by simpa using hd'', rfl⟩
        · exfalso
          have := hpe _ d3 hd3
          have he' : base + i = d3.root := congrArg Dep.root he
          rw [← he'] at this
          exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
    | sink => exact liftOr (ih (i + 1) L h) (Or.inr (by simp))
    | inout b => exact liftOr (ih (i + 1) L h) (Or.inr (by simp))

theorem exits_at {base : Nat} {pe : Var → Entry} (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, d.root < base) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx) {y : Var} {E : Entry}, Δ y = some E →
      (∀ k p, ps[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + i + k) →
      (∀ d ∈ E.vdeps, ∀ k t, ps[k]? = some (.sink, t) → d.root ≠ base + i + k) →
      exitsP ps base i pe Δ y = some (rrE ps base i pe E) := by
  intro ps
  induction ps with
  | nil => intro i Δ y E hE _ _; simp [exitsP, rrE, rrL, hE]
  | cons p ps ih =>
    intro i Δ y E hE hy hd
    obtain ⟨pm, t⟩ := p
    have hy' : ∀ k p, ps[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + (i + 1) + k := by
      intro k p hk hp
      have := hy (k + 1) p (by simpa using hk) hp
      rwa [show base + i + (k + 1) = base + (i + 1) + k by omega] at this
    have hd' : ∀ d ∈ E.vdeps, ∀ k t, ps[k]? = some (.sink, t) → d.root ≠ base + (i + 1) + k := by
      intro d hd0 k t hk
      have := hd d hd0 (k + 1) t (by simpa using hk)
      rwa [show base + i + (k + 1) = base + (i + 1) + k by omega] at this
    have hin := ih (i + 1) Δ hE hy' hd'
    cases pm with
    | inp =>
      have hne : y ≠ base + i := by have := hy 0 (.inp, t) (by simp) (fun b h => by cases h); simpa using this
      simp only [exitsP, exitRoot, upd_ne _ _ hne, hin, Option.map_some]
      rfl
    | sink =>
      have hne : y ≠ base + i := by have := hy 0 (.sink, t) (by simp) (fun b h => by cases h); simpa using this
      simp only [exitsP, A2.exitScope, upd_ne _ _ hne, A2.kill, hin, Option.map_some]
      congr 1
      unfold killE
      rw [ite_eq_right]
      · rfl
      · intro hh
        unfold hits at hh
        simp only [Bool.and_eq_true, List.any_eq_true, beq_iff_eq] at hh
        obtain ⟨_, d, hdv, hdr, _⟩ := hh
        have hsk := hd d
        have hL : ∀ L' : List Dep, (∀ d0 ∈ L', d0 ∈ E.vdeps) → d ∈ rrL ps base (i + 1) pe L' → False := by
          intro L' hL' hdL
          rcases mem_rrL hpe ps (i + 1) L' hdL with ⟨hin', _⟩ | ⟨k, t', _, kd, _, d'', hd'', rfl⟩
          · exact hd d (hL' d hin') 0 t (by simp) (by simpa using hdr)
          · have := hpe _ d'' hd''
            simp only at hdr
            rw [hdr] at this
            exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
        unfold Entry.vdeps at hdv
        simp only [rrE] at hdv
        rcases List.mem_append.mp hdv with h1 | h1
        · have hm : (rrE ps base (i + 1) pe E).mode = E.mode := rfl
          cases ho : E.mode.ownSlot
          · simp only [ho, Bool.false_eq_true, ↓reduceIte] at h1
            exact hL E.path (fun d0 h0 => by simp [Entry.vdeps, ho, h0]) h1
          · simp [ho] at h1
        · exact hL E.held (fun d0 h0 => by simp [Entry.vdeps, h0]) h1
    | inout b =>
      simp only [exitsP]; rw [hin]; rfl

theorem exits_none {base : Nat} {pe : Var → Entry} :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx) {y : Var}, Δ y = none →
      exitsP ps base i pe Δ y = none := by
  intro ps
  induction ps with
  | nil => intro i Δ y h; exact h
  | cons p ps ih =>
    intro i Δ y h
    obtain ⟨pm, t⟩ := p
    have hin := ih (i + 1) Δ h
    cases pm with
    | inp =>
      simp only [exitsP, exitRoot]
      by_cases hy : y = base + i
      · subst hy; simp
      · simp [upd_ne _ _ hy, hin]
    | sink =>
      simp only [exitsP, A2.exitScope]
      by_cases hy : y = base + i
      · subst hy; simp
      · simp [upd_ne _ _ hy, A2.kill, hin]
    | inout b => exact hin

/-- The exits make no binding: what they leave is a binding of the context,
    of its mode. -/
theorem exits_src {base : Nat} {pe : Var → Entry} :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx) {y : Var} {E : Entry}, exitsP ps base i pe Δ y = some E →
      ∃ E0, Δ y = some E0 ∧ E.mode = E0.mode := by
  intro ps
  induction ps with
  | nil => intro i Δ y E h; exact ⟨E, h, rfl⟩
  | cons p ps ih =>
    intro i Δ y E h
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp =>
      simp only [exitsP, exitRoot, upd] at h
      split at h
      · cases h
      · obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp h
        obtain ⟨E0, h0, hm⟩ := ih (i + 1) Δ h1
        exact ⟨E0, h0, by simp [rerootE, hm]⟩
    | sink =>
      simp only [exitsP, exitScope, upd, A2.kill] at h
      split at h
      · cases h
      · obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp h
        obtain ⟨E0, h0, hm⟩ := ih (i + 1) Δ h1
        refine ⟨E0, h0, ?_⟩
        unfold killE; split <;> simp [hm]
    | inout b => exact ih (i + 1) Δ h

theorem exits_slot {base : Nat} {pe : Var → Entry} :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx) (k : Nat) (p : PMode × Ty), ps[k]? = some p →
      (∀ b, p.1 ≠ .inout b) → exitsP ps base i pe Δ (base + i + k) = none := by
  intro ps
  induction ps with
  | nil => intro i Δ k p hk; simp at hk
  | cons q ps ih =>
    intro i Δ k p hk hp
    obtain ⟨pm, t⟩ := q
    cases k with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at hk
      subst hk
      cases pm with
      | inp => simp [exitsP, exitRoot]
      | sink => simp [exitsP, A2.exitScope]
      | inout b => exact absurd rfl (hp b)
    | succ k =>
      have hin := ih (i + 1) Δ k p (by simpa using hk) hp
      rw [show base + (i + 1) + k = base + i + (k + 1) by omega] at hin
      cases pm with
      | inp =>
        simp only [exitsP, exitRoot]
        by_cases hy : base + i + (k + 1) = base + i
        · omega
        · simp [hin]
      | sink =>
        simp only [exitsP, A2.exitScope]
        by_cases hy : base + i + (k + 1) = base + i
        · omega
        · simp [A2.kill, hin]
      | inout b => exact hin

theorem rrL_id {base : Nat} {pe : Var → Entry} :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (L : List Dep), (∀ d ∈ L, d.root < base + i) →
      rrL ps base i pe L = L := by
  intro ps
  induction ps with
  | nil => intro i L _; rfl
  | cons p ps ih =>
    intro i L hL
    obtain ⟨pm, t⟩ := p
    have hL' : ∀ d ∈ L, d.root < base + (i + 1) := fun d hd => Nat.lt_of_lt_of_le (hL d hd) (by omega)
    cases pm with
    | inp =>
      simp only [rrL, ih (i + 1) L hL']
      exact reroot_id (fun d hd he => absurd (he ▸ hL d hd) (Nat.lt_irrefl _))
    | sink => exact ih (i + 1) L hL'
    | inout b => exact ih (i + 1) L hL'

theorem rrL_nil {base i : Nat} {pe : Var → Entry} (ps : List (PMode × Ty)) : rrL ps base i pe [] = [] :=
  rrL_id ps i [] (fun d hd => by simp at hd)

theorem killE_dead {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : E.live = false) : killE e hv x E = E := by
  unfold killE; split
  · cases E; simp_all
  · rfl

theorem killE_nohit {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : ∀ d ∈ E.vdeps, d.root ≠ x) :
    killE e hv x E = E := by
  unfold killE; rw [ite_eq_right]
  intro hh; unfold hits at hh
  simp only [Bool.and_eq_true, List.any_eq_true, beq_iff_eq] at hh
  obtain ⟨_, d, hd, hr, _⟩ := hh
  exact h d hd hr

/-! ### The write-back (AGORA-1528) -/

/-- A statement and the stores of slots' values into the borrows they were
    copied from: each slot `q.2` is the live borrow `e q.1`, which nothing
    bound depends on. -/
theorem backS_typed {P : Prog} {Γi : Ctx} {Fc : List Var} {e : Var → Entry} : ∀ (l : List (Var × Var)) {s : Stmt} {Δ : Ctx},
    StmtT P .none Γi Fc s Δ →
    (∀ q ∈ l, q.1 ∉ Fc ∧ (∃ Ex, Δ q.1 = some Ex ∧ Ex.mode = .bor ∧ Ex.dbind = false ∧ Ex.ty = (e q.1).ty) ∧
      Δ q.2 = some (e q.1) ∧ (e q.1).mode = .bor ∧ (e q.1).live = true ∧ (e q.1).dtor = false ∧ (e q.1).dbind = false) →
    (∀ q ∈ l, (∀ q' ∈ l, q.1 ≠ q'.2 ∧ q.1 ∉ roots (e q'.1).vdeps) ∧ ∀ v E, Δ v = some E → q.1 ∉ roots E.vdeps) →
    StmtT P .none Γi Fc (backS l s) (setAll e (l.map (·.1)) Δ)
  | [], _, _, hs, _, _ => hs
  | (a, p) :: l, s, Δ, hs, h1, h2 => by
    obtain ⟨haF, ⟨Ex, hEx, hmx, hdx, htx⟩, hp, hm, hl, hdt, hdb⟩ := h1 _ List.mem_cons_self
    obtain ⟨h3, h4⟩ := h2 _ List.mem_cons_self
    simp only at haF hEx htx hp hm hl hdt hdb h3 h4
    have hnr : ∀ v E, Δ v = some E → ∀ d ∈ E.vdeps, d.root ≠ a := fun v E hv d hd he =>
      h4 v E hv (he ▸ List.mem_map_of_mem hd)
    have hk : A2.kill .replace false a Δ = Δ := by
      funext v; unfold A2.kill
      cases hv : Δ v with
      | none => rfl
      | some E => simp [killE_nohit (hnr v E hv)]
    have hcp : ({ e a with dtor := false, dbind := false } : Entry) = e a := by
      generalize e a = E at hdt hdb; cases E; simp_all
    have ha := StmtT.assign (P := P) (ξ := .none) (E := e a) hEx haF (Or.inr (Or.inr ⟨hmx, hm⟩))
      (by have := RhsT.copyBor (F := Fc) hp hl hm; rwa [hcp] at this) htx.symm
      (fun hr => by
        obtain ⟨d, hd, he⟩ := List.mem_map.mp hr; exact hnr _ _ hp d hd he)
      (by simp [hEx]) (fun q E hq _ d hd _ => hnr q E hq d hd)
      (fun q E hq _ _ => by
        unfold hitsMem
        rw [Bool.and_eq_false_iff]; right
        rw [List.any_eq_false]; intro d hd; simp [hnr q E hq d hd]) hdx
    rw [Rhs.bindE_var_not (by simp [hm]), hk, hmx, show ({ e a with mode := .bor } : Entry) = e a by generalize e a = E at hm; cases E; simp_all] at ha
    refine backS_typed l (StmtT.seq rfl hs ha) (fun q hq => ?_) (fun q hq => ⟨fun q' hq' => ?_, fun v E hv => ?_⟩)
    · obtain ⟨h5, ⟨Ey, hEy, h6⟩, h7, h8⟩ := h1 q (List.mem_cons_of_mem _ hq)
      refine ⟨h5, ?_, ?_, h8⟩
      · by_cases hqa : q.1 = a
        · exact ⟨e a, by simp [A2.setE, hqa], hm, hdb, by rw [hqa]⟩
        · exact ⟨Ey, by simp [A2.setE, upd_ne _ _ hqa, hEy], h6⟩
      · have : q.2 ≠ a := fun he => (h3 q (List.mem_cons_of_mem _ hq)).1 he.symm
        simp [A2.setE, upd_ne _ _ this, h7]
    · exact (h2 q (List.mem_cons_of_mem _ hq)).1 q' (List.mem_cons_of_mem _ hq')
    · by_cases hva : v = a
      · subst hva; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
        exact ((h2 q (List.mem_cons_of_mem _ hq)).1 _ List.mem_cons_self).2
      · simp only [A2.setE, upd_ne _ _ hva] at hv
        exact (h2 q (List.mem_cons_of_mem _ hq)).2 v E hv

/-- What the exits make of a binding depends on its entry alone. -/
theorem exitsP_congr {base : Nat} {pe : Var → Entry} : ∀ (ps : List (PMode × Ty)) (i : Nat) {Δ Δ' : Ctx} {y : Var},
    Δ y = Δ' y → exitsP ps base i pe Δ y = exitsP ps base i pe Δ' y
  | [], _, _, _, _, h => h
  | (.inp, _) :: ps, i, _, _, y, h => by
    simp only [exitsP, A2.exitRoot, upd]; rw [exitsP_congr ps (i + 1) h]
  | (.sink, _) :: ps, i, _, _, y, h => by
    simp only [exitsP, A2.exitScope, upd, A2.kill]; rw [exitsP_congr ps (i + 1) h]
  | (.inout _, _) :: ps, i, _, _, y, h => exitsP_congr ps (i + 1) h

/-! ### What the parameters' frames keep (`KeepOut`)

A call's result frame may be a destructor frame (`resFrame`), whose typing
asks what its body keeps of the bindings outside it (`StmtT.scopeD`'s
`KeepOut`).  The body is the callee's, inside its parameters' frames: each
frame's end keeps the mode and type of every other binding, and leaves a
borrowed parameter as it was, since none depends on a binding of the call. -/

theorem reroot_of_ne {p : Var} {D ds : List Dep} (h : ∀ d ∈ ds, d.root ≠ p) : reroot p D ds = ds := by
  unfold reroot
  induction ds with
  | nil => rfl
  | cons d ds ih =>
    simp only [List.flatMap_cons]
    rw [ite_eq_right (h d (by simp)), ih (fun d' hd' => h d' (by simp [hd']))]; rfl

/-- AGORA-1316: the exits' rerooting over parameters some of whose lent
    ones are scoped plainly instead (`Fn.wps`): the same, where nothing
    depends on those slots. -/
theorem rrL_mapIdx {base : Nat} {pe1 pe2 : Var → Entry} {X : List Nat}
    (hpe2 : ∀ j, ∀ d ∈ (pe2 j).path ++ (pe2 j).held, d.root < base) :
    ∀ (ps : List (PMode × Ty)) (f : Nat → PMode × Ty → PMode × Ty) (i : Nat) (L : List Dep),
      (∀ j p, (f j p = p ∧ (∀ t, p = (.inp, t) → pe1 (i + j) = pe2 (i + j))) ∨
        (∃ t, p = (.inp, t) ∧ f j p = (.sink, t) ∧ i + j ∈ X)) →
      (∀ d ∈ L, ∀ k ∈ X, d.root ≠ base + k) →
      rrL (ps.mapIdx f) base i pe1 L = rrL ps base i pe2 L
  | [], _, _, _, _, _ => rfl
  | p :: ps, f, i, L, hf, hL => by
    rw [List.mapIdx_cons]
    have ih := rrL_mapIdx hpe2 ps (fun j => f (j + 1)) (i + 1) L (fun j q => by
      have := hf (j + 1) q; rwa [show i + (j + 1) = i + 1 + j by omega] at this) hL
    rcases hf 0 p with ⟨hfp, hpe⟩ | ⟨t, rfl, hfp, hX⟩
    · rw [hfp]
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp =>
        have he : pe1 i = pe2 i := by simpa using hpe t rfl
        simp only [rrL]; rw [ih, he]
      | sink => simp only [rrL]; exact ih
      | inout b => simp only [rrL]; exact ih
    · rw [hfp]; simp only [rrL]; rw [ih]
      symm; apply reroot_of_ne
      intro d hd he
      rcases mem_rrL hpe2 ps (i + 1) L hd with ⟨hin, _⟩ | ⟨k, t', _, kd, _, d'', hd'', rfl⟩
      · exact hL d hin i (by simpa using hX) he
      · have h1 := vlt (hpe2 _ d'' hd''); have h2 := veq he; simp at h2; omega

theorem rerootE_nodep {p : Var} {D : List Dep} {E : Entry} (hm : E.mode = .rootb)
    (h : ∀ d ∈ E.vdeps, d.root ≠ p) : rerootE p D E = E := by
  have hv : E.vdeps = E.path ++ E.held := by simp [Entry.vdeps, hm, Mode.ownSlot]
  rw [hv] at h
  unfold rerootE
  rw [reroot_of_ne (fun d hd => h d (List.mem_append_left _ hd)),
    reroot_of_ne (fun d hd => h d (List.mem_append_right _ hd))]

theorem KeepOut.exitRoot {Γ Δ : Ctx} {sp : List Var} (h : KeepOut Γ Δ sp) {p : Var} (D : List Dep)
    (hrb : ∀ q E, Δ q = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.root ≠ p) :
    KeepOut Γ (A2.exitRoot p D Δ) (p :: sp) := by
  refine ⟨fun v E hv hvs => ?_, fun v E' hv => ?_⟩
  · simp only [List.mem_cons, not_or] at hvs
    obtain ⟨E1, h1, hm1, ht1, hr1⟩ := h.1 v E hv hvs.2
    refine ⟨rerootE p D E1, by simp [A2.exitRoot, upd_ne _ _ hvs.1, h1], hm1, ht1, fun hr => ?_⟩
    have he := hr1 hr
    rw [he]; exact rerootE_nodep hr (by rw [← he]; exact hrb v E1 h1 (by rw [hm1]; exact hr))
  · have hvp : v ≠ p := fun e => by subst e; simp [A2.exitRoot] at hv
    simp only [A2.exitRoot, upd_ne _ _ hvp] at hv
    obtain ⟨E1, h1, _⟩ := Option.map_eq_some_iff.mp hv
    obtain ⟨hs, hE⟩ := h.2 v E1 h1
    exact ⟨by simp [hvp, hs], hE⟩

theorem KeepOut.kill {Γ Δ : Ctx} {sp : List Var} (h : KeepOut Γ Δ sp) (e : Eff) (hv : Bool) {x : Var}
    (hrb : ∀ q E, Δ q = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.root ≠ x) :
    KeepOut Γ (A2.kill e hv x Δ) sp := by
  refine ⟨fun v E hE hvs => ?_, fun v E' hE' => ?_⟩
  · obtain ⟨E1, h1, hm1, ht1, hr1⟩ := h.1 v E hE hvs
    refine ⟨killE e hv x E1, by simp [A2.kill, h1], by rw [killE_mode]; exact hm1,
      by rw [killE_ty]; exact ht1, fun hr => ?_⟩
    have he := hr1 hr
    rw [he]; exact killE_nohit (by rw [← he]; exact hrb v E1 h1 (by rw [hm1]; exact hr))
  · simp only [A2.kill] at hE'
    obtain ⟨E1, h1, _⟩ := Option.map_eq_some_iff.mp hE'
    exact h.2 v E1 h1

theorem KeepOut.exitScope {Γ Δ : Ctx} {sp : List Var} (h : KeepOut Γ Δ sp) {x : Var}
    (hrb : ∀ q E, Δ q = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.root ≠ x) :
    KeepOut Γ (A2.exitScope x Δ) (x :: sp) := by
  have hk := h.kill .replace false hrb
  refine ⟨fun v E hE hvs => ?_, fun v E' hE' => ?_⟩
  · simp only [List.mem_cons, not_or] at hvs
    obtain ⟨E1, h1, rest⟩ := hk.1 v E hE hvs.2
    exact ⟨E1, by simp [A2.exitScope, upd_ne _ _ hvs.1, h1], rest⟩
  · have hvx : v ≠ x := fun e => by subst e; simp [A2.exitScope] at hE'
    simp only [A2.exitScope, upd_ne _ _ hvx] at hE'
    obtain ⟨hs, hE⟩ := hk.2 v E' hE'
    exact ⟨by simp [hvx, hs], hE⟩

theorem KeepOut.setE {Γ Δ : Ctx} {sp : List Var} (h : KeepOut Γ Δ sp) {x : Var} {E Ex : Entry}
    (hx : Δ x = some Ex) (hm : E.mode = Ex.mode) (ht : E.ty = Ex.ty) (hnr : Ex.mode ≠ .rootb) :
    KeepOut Γ (A2.setE Δ x E) sp := by
  refine ⟨fun v Ev hv hvs => ?_, fun v E' hE' => ?_⟩
  · obtain ⟨E1, h1, hm1, ht1, hr1⟩ := h.1 v Ev hv hvs
    by_cases hvx : v = x
    · subst hvx; rw [hx] at h1; cases h1
      exact ⟨E, by simp [A2.setE], hm.trans hm1, ht.trans ht1, fun hr => absurd (hm1.trans hr) hnr⟩
    · exact ⟨E1, by simp [A2.setE, upd_ne _ _ hvx, h1], hm1, ht1, hr1⟩
  · by_cases hvx : v = x
    · subst hvx; exact h.2 v Ex hx
    · simp only [A2.setE, upd_ne _ _ hvx] at hE'; exact h.2 v E' hE'

theorem KeepOut.weaker {Γ Δ Δ' : Ctx} {sp : List Var} (h : KeepOut Γ Δ sp) (hw : Weaker Δ Δ') :
    KeepOut Γ Δ' sp := by
  refine ⟨fun v E hv hvs => ?_, fun v E' hE' => ?_⟩
  · obtain ⟨E1, h1, hm1, ht1, hr1⟩ := h.1 v E hv hvs
    cases h' : Δ' v with
    | none => rw [← (hw.1 v).1] at h'; rw [h1] at h'; cases h'
    | some E' =>
      have hew := (hw.1 v).2 E1 E' h1 h'
      refine ⟨E', rfl, hew.mode.trans hm1, hew.ty.trans ht1, fun hr => ?_⟩
      have he := hr1 hr
      rw [← he]; exact hew.fixed (Or.inl (by rw [hm1]; exact hr))
  · cases h1 : Δ v with
    | none => rw [(hw.1 v).1] at h1; rw [hE'] at h1; cases h1
    | some E1 => exact h.2 v E1 h1

/-- AGORA-1100: the exits of a call's parameter scopes keep a caller
    binding live, at its mode, when none of what it depends on is a `sink`
    parameter's slot: an `in` parameter's exit reroots (`exitRoot`, which
    ends nothing), a `sink` parameter's ends only what depends on its slot.
    What the binding depends on after them is what it did, or the caller's. -/
theorem exitsP_live {base : Nat} {pe : Var → Entry}
    (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, d.root < base) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx) {y : Var} {E : Entry}, y < base → Δ y = some E →
      E.live = true → E.mode.ownSlot = true →
      (∀ d ∈ E.held, ∀ k (hk : k < ps.length), ps[k].1 = .sink → d.root ≠ base + i + k) →
      ∃ E', exitsP ps base i pe Δ y = some E' ∧ E'.mode = E.mode ∧ E'.live = true ∧
        ∀ d ∈ E'.held, d ∈ E.held ∨ d.root < base
  | [], _, _, _, E, _, hE, hl, _, _ => ⟨E, hE, rfl, hl, fun d hd => Or.inl hd⟩
  | (pm, t) :: ps, i, Δ, y, E, hy, hE, hl, ho, hS => by
    have hS' : ∀ d ∈ E.held, ∀ k (hk : k < ps.length), ps[k].1 = .sink →
        d.root ≠ base + (i + 1) + k := by
      intro d hd k hk hs
      have := hS d hd (k + 1) (by simp; omega) (by simpa using hs)
      rwa [show base + i + (k + 1) = base + (i + 1) + k by omega] at this
    obtain ⟨E1, h1, hm1, hl1, hd1⟩ := exitsP_live hpe ps (i + 1) Δ hy hE hl ho hS'
    have hne : y ≠ base + i := fun e => by have := vlt hy; have := veq e; omega
    cases pm with
    | inp =>
      refine ⟨rerootE (base + i) ((pe i).path ++ (pe i).held) E1, ?_, hm1, hl1, ?_⟩
      · simp only [exitsP, exitRoot, upd_ne _ _ hne, h1]; rfl
      · intro d hd
        simp only [rerootE] at hd
        rcases mem_reroot hd with ⟨hin, _⟩ | ⟨k, d', _, hd', rfl⟩
        · exact hd1 d hin
        · exact Or.inr (hpe i d' hd')
    | sink =>
      have hnh : hits .replace false (base + i) E1 = false := by
        unfold hits
        simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq, not_and]
        refine Or.inr fun d hd he => ?_
        have hd' : d ∈ E1.held := by
          unfold Entry.vdeps at hd; rw [hm1, ho] at hd; simpa using hd
        rcases hd1 d hd' with h | h
        · exact (hS d h 0 (by simp) rfl (by rw [he]; rfl)).elim
        · have := vlt h; rw [he] at this; omega
      refine ⟨killE .replace false (base + i) E1, ?_, by rw [killE_mode, hm1], ?_, ?_⟩
      · simp only [exitsP, A2.exitScope, upd_ne _ _ hne, A2.kill, h1]; rfl
      · rw [killE_live, hnh, hl1]; rfl
      · intro d hd; rw [killE_held] at hd; exact hd1 d hd
    | inout b => exact ⟨E1, h1, hm1, hl1, hd1⟩

/-- The exits of the parameters' frames keep what is outside them. -/
theorem exitsP_keepOut {base : Nat} {pe : Var → Entry} {Γ : Ctx}
    (hpe : ∀ j, ∀ d ∈ (pe j).path ++ (pe j).held, d.root < base) :
    ∀ (ps : List (PMode × Ty)) (i : Nat) (Δ : Ctx) (sp : List Var), RbQ (· < base) Δ → KeepOut Γ Δ sp →
      KeepOut Γ (exitsP ps base i pe Δ) (wrapSpine ps base i ++ sp)
  | [], _, _, _, _, h => h
  | (pm, t) :: ps, i, Δ, sp, hq, h => by
    have ih := exitsP_keepOut hpe ps (i + 1) Δ sp hq h
    have hq' := exitsP_rblt (base := base) (Q := (· < base)) hpe ps (i + 1) Δ hq
    have hne : ∀ q E, exitsP ps base (i + 1) pe Δ q = some E → E.mode = .rootb →
        ∀ d ∈ E.vdeps, d.root ≠ base + i := fun q E hE hm d hd he => by
      have := vlt (hq' q E hE hm d hd); have := veq he; omega
    cases pm with
    | inp => exact ih.exitRoot _ hne
    | sink => exact ih.exitScope hne
    | inout b => exact ih

/-! ### The callee's starting context, as the caller sees it -/

/-- AGORA-937: a parameter's entry, with its region: a regioned parameter
    also holds its region `π v`, by its handle (`.self`: composed with
    what the region stands for, the lift gives each dependency of the
    argument's in its own way, `comp a .self = a`). -/
theorem regionP_of {fn : Fn} {v : Nat} {p : PMode × Ty} (hp : fn.params[v]? = some p) (E : Entry) :
    regionP fn v E = if regioned p then { E with held := ⟨fn.nvars + v, .self⟩ :: E.held } else E := by
  have hv : v < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
  simp [regionP, hv, (List.getElem?_eq_some_iff.mp hp).2]

/-- ... and a parameter with no region is its plain entry. -/
theorem regionP_plain {fn : Fn} {v : Nat} {p : PMode × Ty} (hp : fn.params[v]? = some p)
    (hr : regioned p = false) (E : Entry) : regionP fn v E = E := by
  rw [regionP_of hp, hr]; rfl

/-- ... what it holds: what the plain entry holds, and, for a regioned
    parameter, its region by its handle. -/
theorem mem_regionP_held {fn : Fn} {v : Nat} {E : Entry} {d : Dep} (hd : d ∈ (regionP fn v E).held) :
    d ∈ E.held ∨ (d = ⟨fn.nvars + v, .self⟩ ∧ ∃ h : v < fn.params.length, regioned fn.params[v] = true) := by
  unfold regionP at hd
  split at hd
  · rename_i hv
    split at hd
    · rename_i hr
      rcases List.mem_cons.mp hd with rfl | hd
      · exact Or.inr ⟨rfl, hv, hr⟩
      · exact Or.inl hd
    · exact Or.inl hd
  · exact Or.inl hd

theorem mem_regionP_vdeps {fn : Fn} {v : Nat} {E : Entry} {d : Dep} (hd : d ∈ (regionP fn v E).vdeps) :
    d ∈ E.vdeps ∨ (d = ⟨fn.nvars + v, .self⟩ ∧ ∃ h : v < fn.params.length, regioned fn.params[v] = true) := by
  unfold Entry.vdeps at hd ⊢
  rw [regionP_mode, regionP_path] at hd
  rcases List.mem_append.mp hd with hd | hd
  · exact Or.inl (List.mem_append_left _ hd)
  · rcases mem_regionP_held hd with hd | hd
    · exact Or.inl (List.mem_append_right _ hd)
    · exact Or.inr hd

theorem sigCtx_of {fn : Fn} {v : Nat} {p : PMode × Ty} (hp : fn.params[v]? = some p) :
    sigCtx fn v = some (regionP fn v (paramE fn.params p)) := by
  have hv : v < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
  simp [sigCtx, hv, (List.getElem?_eq_some_iff.mp hp).2]

/-- A parameter with no region is bound to its plain entry. -/
theorem sigCtx_of_plain {fn : Fn} {v : Nat} {p : PMode × Ty} (hp : fn.params[v]? = some p)
    (hr : regioned p = false) : sigCtx fn v = some (paramE fn.params p) := by
  rw [sigCtx_of hp, regionP_plain hp hr]

theorem sigCtx_res (fn : Fn) : sigCtx fn fn.params.length = some ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩ := by
  simp [sigCtx]

/-- AGORA-937: past the result slot, the signature binds exactly the
    regions, at `fn.nvars + p` for each regioned parameter `p`. -/
theorem sigCtx_gt {fn : Fn} {v : Nat} (hv : fn.params.length < v) :
    sigCtx fn v = if isRegionIdx fn v = true then some regionE else none := by
  have h1 : ¬ v < fn.params.length := Nat.not_lt.mpr (Nat.le_of_lt hv)
  have h2 : v ≠ fn.params.length := Nat.ne_of_gt hv
  unfold sigCtx
  simp only [h1, h2, ↓reduceDIte, ↓reduceIte]

theorem sigCtx_none {fn : Fn} {v : Nat} (hv : fn.params.length < v) (hlt : v < fn.nvars) :
    sigCtx fn v = none := by
  rw [sigCtx_gt hv]; simp [isRegionIdx, Fn.thruOn, Nat.not_le.mpr hlt]

/-- AGORA-937: the signature's three kinds of binding: a parameter (with its
    region, if any), the result slot, and a region. -/
theorem sigCtx_cases {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtx fn v = some E) :
    (∃ h : v < fn.params.length, E = regionP fn v (paramE fn.params fn.params[v])) ∨
    (v = fn.params.length ∧ E = ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩) ∨
    (fn.params.length < v ∧ fn.nvars ≤ v ∧
      ∃ h : v - fn.nvars < fn.params.length,
        (regioned fn.params[v - fn.nvars] = true ∨ v - fn.nvars ∈ fn.thruOn) ∧ E = regionE) := by
  by_cases h1 : v < fn.params.length
  · rw [sigCtx_of (List.getElem?_eq_getElem h1)] at hv
    exact Or.inl ⟨h1, (Option.some.inj hv).symm⟩
  by_cases h2 : v = fn.params.length
  · subst h2; rw [sigCtx_res] at hv
    exact Or.inr (Or.inl ⟨rfl, (Option.some.inj hv).symm⟩)
  have hgt : fn.params.length < v := by omega
  rw [sigCtx_gt hgt] at hv
  unfold isRegionIdx at hv
  by_cases h3 : fn.nvars ≤ v <;> by_cases h4 : v - fn.nvars < fn.params.length <;>
    simp only [h3, h4, decide_true, decide_false, Bool.true_and, Bool.false_and, dite_true, dite_false,
      Bool.false_eq_true, ↓reduceIte] at hv
  · split at hv
    · rename_i h5
      simp only [Bool.or_eq_true, List.contains_iff_mem] at h5
      exact Or.inr (Or.inr ⟨hgt, h3, h4, h5, (Option.some.inj hv).symm⟩)
    · cases hv
  all_goals cases hv

/-- A symbolic name's target in the callee's own context: an `inout`
    parameter that holds no views, so holds nothing. -/
theorem sigCtx_sym {fn : Fn} {w : Var} {b : Eff} {t : Ty} (hp : fn.params[w]? = some (.inout b, t))
    (hhv : t.holdsView = false) : sigCtx fn w = some ⟨t, .inout b, true, [], [], false, false, false, false⟩ := by
  rw [sigCtx_of_plain hp (by simp [regioned, hhv])]
  have hf : t.hasFn = false := by
    cases h : t.hasFn
    · rfl
    · rw [hasFn_holdsView h] at hhv; cases hhv
  simp [paramE, hf]

/-- Every parameter's symbolic names (if any) are what `symNames` says. -/
theorem paramE_vdeps (ps : List (PMode × Ty)) (p : PMode × Ty) :
    (paramE ps p).vdeps = if p.2.hasFn then symNames ps else [] := by
  obtain ⟨pm, t⟩ := p
  cases pm <;> simp [paramE, Entry.vdeps, Mode.ownSlot]

/-- The callee's symbolic names are valid in its own context: an `inout`
    parameter that holds no views and is not replaced owns its slot, holds
    nothing and allows its own bound. A view of a region is no name. -/
theorem sigCtx_names (fn : Fn) : NameWF (sigCtx fn) := by
  intro v E hv _ _ d hd b t hk
  rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · rcases mem_regionP_vdeps hd with hd | ⟨rfl, _⟩
    · rw [paramE_vdeps] at hd
      split at hd
      · obtain ⟨w, b', t'', rfl, hp, hhv, _, hbr⟩ := mem_symNames' hd
        simp only [Kind.name.injEq] at hk
        obtain ⟨hb1, ht1⟩ := hk
        subst hb1 ht1
        exact ⟨⟨t'', .inout b', true, [], [], false, false, false, false⟩, sigCtx_sym hp hhv, rfl, rfl, rfl, rfl,
          Or.inr (Or.inr ⟨b', rfl, Eff.le_refl _⟩), hhv⟩
      · cases hd
    · cases hk
  · simp [Entry.vdeps] at hd
  · simp [regionE, Entry.vdeps, Mode.ownSlot] at hd

/-- AGORA-1077: a signature's context holds nothing in memory rooted at the
    binding that holds it: a parameter holds names, and its region's view,
    rooted past the variables. -/
theorem sigCtx_noSelfDep (fn : Fn) (hn : fn.params.length < fn.nvars) : NoSelfDep (sigCtx fn) := by
  intro v E hv _ _ d hd hnm
  rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · rcases mem_regionP_vdeps hd with hd | ⟨rfl, _⟩
    · rw [paramE_vdeps] at hd
      split at hd
      · obtain ⟨w, b', t'', rfl, _⟩ := mem_symNames' hd
        simp [Kind.isName] at hnm
      · cases hd
    · intro _ he
      have he' : fn.nvars + v = 0 + v := by rw [Nat.zero_add]; exact he
      have h0 := Nat.add_right_cancel he'
      have hvl' : v < fn.params.length := hvl
      omega
  · simp [Entry.vdeps] at hd
  · simp [regionE, Entry.vdeps, Mode.ownSlot] at hd

/-- No parameter, no result slot and no region runs a destructor. -/
theorem sigCtx_flags {fn : Fn} {v : Var} {E : Entry} (hv : sigCtx fn v = some E) :
    E.dtor = false ∧ E.dbind = false := by
  rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · rw [regionP_dtor, regionP_dbind]
    obtain ⟨pm, t⟩ := fn.params[v]
    cases pm <;> simp [paramE]
  · simp
  · simp [regionE]

/-- A callee's borrowed parameters depend on nothing but, by name, its
    `inout` parameters: they are anchored in nothing. -/
theorem sigCtx_anch (fn : Fn) (hn : fn.params.length < fn.nvars) : RootbAnchR (sigCtx fn) [] := by
  intro p E hp hm d hd hb
  rcases sigCtx_cases hp with ⟨h, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · rw [regionP_mode] at hm
    rcases mem_regionP_vdeps hd with hd | ⟨rfl, hpv, hreg⟩
    · generalize hpt : fn.params[p] = pt at hm hd
      obtain ⟨pm, t⟩ := pt
      cases pm with
      | inp =>
        simp only [paramE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.nil_append] at hd
        split at hd
        · obtain ⟨w, b, t', rfl, _, _, hbn, _⟩ := mem_symNames' hd
          exact absurd hb hbn
        · cases hd
      | inout b => simp [paramE] at hm
      | sink => simp [paramE] at hm
    · -- AGORA-937: a lent parameter's view of its region is anchored by the region
      right
      refine ⟨rfl, regionE, ?_, rfl, rfl⟩
      have hreg' : isRegionIdx fn (fn.nvars + p) = true :=
        isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hpv, Or.inl (by simpa using hreg)⟩
      rw [sigCtx_gt (v := fn.nvars + p) (by omega)]; simp [hreg']
  · unfold resMode at hm; split at hm <;> cases hm
  · simp [regionE] at hm

/-- AGORA-937: with the regions past the result slot (`FnOK`), every root
    the signature depends on is bound. -/
theorem sigCtx_wf (fn : Fn) (hn : fn.params.length < fn.nvars) : CtxWF (sigCtx fn) := by
  refine ⟨?_, fun v E hv hd => absurd hd (by simp [(sigCtx_flags hv).2]),
    fun v E hv hd => absurd hd (by simp [(sigCtx_flags hv).1]),
    fun v E hv hd => absurd hd (by simp [(sigCtx_flags hv).2])⟩
  intro v E hv _ _ r hr
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  rcases sigCtx_cases hv with ⟨h, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · rcases mem_regionP_vdeps hd with hd | ⟨rfl, hvl, hrg⟩
    · rw [paramE_vdeps] at hd
      split at hd
      · obtain ⟨w, b, t', rfl, hp, _⟩ := mem_symNames' hd
        exact ⟨_, sigCtx_of hp, by simp [paramE, Mode.isRoot]⟩
      · cases hd
    · -- the parameter's region, bound past the result slot
      refine ⟨regionE, ?_, rfl⟩
      rw [sigCtx_gt (show fn.params.length < fn.nvars + v by omega)]
      simp [isRegionIdx, Fn.thruOn, hvl, hrg]
  · simp [Entry.vdeps] at hd
  · simp [regionE, Entry.vdeps, Mode.ownSlot] at hd

/-! AGORA-1174: the signature with a kept parameter's ghost beside it. -/

/-- The ghost's index is no region's ... -/
theorem isRegionIdx_keep (fn : Fn) (j : Nat) : isRegionIdx fn (keepIdx fn j) = false := by
  unfold isRegionIdx keepIdx
  have : ¬ (fn.nvars + fn.params.length + j - fn.nvars < fn.params.length) := by omega
  simp [this]

/-- ... and is bound by no signature. -/
theorem sigCtx_keep {fn : Fn} (hn : fn.params.length < fn.nvars) (j : Nat) : sigCtx fn (keepIdx fn j) = none := by
  have hgt : fn.params.length < keepIdx fn j := by unfold keepIdx; omega
  rw [sigCtx_gt hgt]
  simp [isRegionIdx_keep]

/-- A borrow added where nothing was bound keeps a callee context's shape. -/
theorem absOK_setE_bor {S : RSetup} {Γa : Ctx} (hab : S.AbsOK Γa) {y : Var} {E : Entry} (hy : Γa y = none)
    (hm : E.mode = .bor) (hr : S.isReg y = false) : S.AbsOK (setE Γa y E) := by
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := hab
  refine ⟨fun v E' hv hm' => ?_, fun v E' b hv hm' => ?_, fun v bh hb => ?_, fun v E' hv => ?_,
    fun v hv => ?_, h6⟩
  · by_cases hvy : v = y
    · subst hvy; simp [setE] at hv; subst hv; rw [hm] at hm'; cases hm'
    · simp only [setE, upd_ne _ _ hvy] at hv; exact h1 v E' hv hm'
  · by_cases hvy : v = y
    · subst hvy; simp [setE] at hv; subst hv; rw [hm] at hm'; cases hm'
    · simp only [setE, upd_ne _ _ hvy] at hv; exact h2 v E' b hv hm'
  · obtain ⟨E', hE', rest⟩ := h3 v bh hb
    have hvy : v ≠ y := by rintro rfl; rw [hy] at hE'; cases hE'
    exact ⟨E', by simp only [setE, upd_ne _ _ hvy]; exact hE', rest⟩
  · by_cases hvy : v = y
    · subst hvy; simp [setE] at hv; subst hv
      exact ⟨⟨fun hr' => (by rw [hm] at hr'; cases hr'), fun hp => (by rw [hr] at hp; cases hp)⟩,
        fun hr' => (by rw [hm] at hr'; cases hr')⟩
    · simp only [setE, upd_ne _ _ hvy] at hv; exact h4 v E' hv
  · obtain ⟨E', hE', hmr⟩ := h5 v hv
    have hvy : v ≠ y := by rintro rfl; rw [hy] at hE'; cases hE'
    exact ⟨E', by simp only [setE, upd_ne _ _ hvy]; exact hE', hmr⟩

theorem sigCtx_ne_keep {fn : Fn} (hn : fn.params.length < fn.nvars) {j v : Nat} {E : Entry}
    (hv : sigCtx fn v = some E) : v ≠ keepIdx fn j := by
  rintro rfl; rw [sigCtx_keep hn] at hv; cases hv

theorem sigCtxK_eq (fn : Fn) (j : Nat) (u : Ty) : sigCtxK fn j u = setE (sigCtx fn) (keepIdx fn j) (ghostE u j) := rfl

theorem sigCtxK_of {fn : Fn} (hn : fn.params.length < fn.nvars) {j : Nat} {u : Ty} {v : Nat} {E : Entry}
    (hv : sigCtx fn v = some E) : sigCtxK fn j u v = some E := by
  rw [sigCtxK_eq]; simp [setE, upd_ne _ _ (sigCtx_ne_keep hn hv), hv]

theorem sigCtxK_cases {fn : Fn} {j : Nat} {u : Ty} {v : Nat} {E : Entry} (hv : sigCtxK fn j u v = some E) :
    (v = keepIdx fn j ∧ E = ghostE u j) ∨ (v ≠ keepIdx fn j ∧ sigCtx fn v = some E) := by
  by_cases hk : v = keepIdx fn j
  · subst hk; simp [sigCtxK] at hv; exact Or.inl ⟨rfl, hv.symm⟩
  · simp only [sigCtxK, upd_ne _ _ hk] at hv; exact Or.inr ⟨hk, hv⟩

/-- A kept parameter is a `sink` one of a `Vec`: an owner in the signature. -/
theorem sigCtx_kept {fn : Fn} {j : Nat} {u : Ty} (hj : fn.params[j]? = some (.sink, .vec u)) :
    ∃ E, sigCtx fn j = some E ∧ E.mode = .own := by
  rw [sigCtx_of hj]; exact ⟨_, rfl, by simp [paramE]⟩

theorem sigCtxK_wf {fn : Fn} {j : Nat} {u : Ty} (hn : fn.params.length < fn.nvars)
    (hj : fn.params[j]? = some (.sink, .vec u)) : CtxWF (sigCtxK fn j u) := by
  rw [sigCtxK_eq]
  refine (sigCtx_wf fn hn).add (sigCtx_keep hn j) (fun _ _ r hr => ?_) (fun h => by simp [ghostE] at h)
    (fun h => by simp [ghostE] at h) (fun h => by simp [ghostE] at h)
  simp [ghostE, roots, Entry.vdeps, Mode.ownSlot] at hr; subst hr
  obtain ⟨E, hE, hm⟩ := sigCtx_kept hj
  exact ⟨E, hE, by rw [hm]; rfl⟩

theorem sigCtxK_names {fn : Fn} (hn : fn.params.length < fn.nvars) (j : Nat) (u : Ty) : NameWF (sigCtxK fn j u) := by
  rw [sigCtxK_eq]
  refine (sigCtx_names fn).setE (fun Ex h => by rw [sigCtx_keep hn] at h; cases h)
    (fun Ex h => by rw [sigCtx_keep hn] at h; cases h) (fun _ _ d hd b t hk => ?_)
  simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; cases hk

theorem sigCtxK_noSelfDep {fn : Fn} {j : Nat} {u : Ty} (hn : fn.params.length < fn.nvars)
    (hj : fn.params[j]? = some (.sink, .vec u)) : NoSelfDep (sigCtxK fn j u) := by
  rw [sigCtxK_eq]
  refine (sigCtx_noSelfDep fn hn).add (sigCtx_keep hn j) (fun _ _ r hr => ?_)
  simp [ghostE, roots, Entry.vdeps, Mode.ownSlot] at hr; subst hr
  obtain ⟨E, hE, hm⟩ := sigCtx_kept hj
  exact ⟨E, hE, by rw [hm]; rfl⟩

theorem sigCtxK_freshOK {fn : Fn} (hn : fn.params.length < fn.nvars) {j : Nat} {u : Ty}
    (hj : fn.params[j]? = some (.sink, .vec u)) : FreshOK (sigCtxK fn j u) := by
  rw [sigCtxK_eq]
  refine (sigCtx_freshOK fn).bind (sigCtx_keep hn j) (fun _ _ _ _ => ⟨by simp [ghostE], fun d hd => ?_⟩)
  simp [ghostE] at hd; subst hd
  obtain ⟨E, hE, hm⟩ := sigCtx_kept hj
  exact ⟨Or.inr (Or.inr (Or.inl rfl)), E, hE, Or.inl hm⟩

theorem sigCtxK_flags {fn : Fn} {j : Nat} {u : Ty} {v : Var} {E : Entry} (hv : sigCtxK fn j u v = some E) :
    E.dtor = false ∧ E.dbind = false := by
  rcases sigCtxK_cases hv with ⟨_, rfl⟩ | ⟨_, hv⟩
  · simp [ghostE]
  · exact sigCtx_flags hv

theorem sigCtxK_anch (fn : Fn) (j : Nat) (u : Ty) (hn : fn.params.length < fn.nvars) :
    RootbAnchR (sigCtxK fn j u) [] := by
  intro p E hp hm
  rcases sigCtxK_cases hp with ⟨_, rfl⟩ | ⟨_, hp⟩
  · simp [ghostE] at hm
  · exact (sigCtx_anch fn hn p E hp hm).of_regions fun v Er hv hr ht => ⟨Er, sigCtxK_of hn hv, hr, ht⟩

/-! ... and either signature, as the call's kept view says. -/

theorem sigOf_cases {fn : Fn} {kv : KeptV} {v : Var} {E : Entry} (hv : sigOf fn kv v = some E) :
    sigCtx fn v = some E ∨ ∃ j u sv, kv = some (j, u, sv) ∧ v = keepIdx fn j ∧ E = ghostE u j := by
  match kv, hv with
  | none, hv => exact Or.inl hv
  | some (j, u, sv), hv =>
    rcases sigCtxK_cases hv with ⟨h1, h2⟩ | ⟨_, h⟩
    · exact Or.inr ⟨j, u, sv, rfl, h1, h2⟩
    · exact Or.inl h

theorem sigOf_flags {fn : Fn} {kv : KeptV} {v : Var} {E : Entry} (hv : sigOf fn kv v = some E) :
    E.dtor = false ∧ E.dbind = false := by
  rcases sigOf_cases hv with h | ⟨_, _, _, _, _, rfl⟩
  · exact sigCtx_flags h
  · simp [ghostE]

theorem sigOf_of {fn : Fn} (hn : fn.params.length < fn.nvars) {kv : KeptV} {v : Var} {E : Entry}
    (hv : sigCtx fn v = some E) : sigOf fn kv v = some E := by
  match kv with
  | none => exact hv
  | some (_, _, _) => exact sigCtxK_of hn hv

/-! AGORA-1316 stage 3b: the callee's view with `thru` parameters
(`sigCtxT`), what it binds. -/

/-- A binding of the callee's view: `sigCtx`'s, or a `thru` parameter, a
    borrow of its region, or that region, of the parameter's type, or, beside
    one, a sealed region. -/
theorem sigCtxT_cases {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtxT fn v = some E) :
    (sigCtx fn v = some E ∧ (v < fn.params.length → v ∉ fn.thruOn) ∧
      (fn.params.length ≤ v → fn.nvars ≤ v → v - fn.nvars ∉ fn.thruOn)) ∨
    (∃ h : v < fn.params.length, v ∈ fn.thruOn ∧
      E = ⟨fn.params[v].2, .bor, true, [⟨fn.nvars + v, .self⟩], [], false, false, false, false⟩) ∨
    (fn.params.length ≤ v ∧ ∃ h : fn.nvars ≤ v ∧ v - fn.nvars < fn.params.length, v - fn.nvars ∈ fn.thruOn ∧
      E = ⟨(fn.params[v - fn.nvars]'h.2).2, .region, false, [], [], false, false, false, false⟩) ∨
    (fn.params.length ≤ v ∧ fn.nvars ≤ v ∧ v - fn.nvars ∉ fn.thruOn ∧ fn.thruOn ≠ [] ∧ isRegionIdx fn v = true ∧
      E = regionS) := by
  unfold sigCtxT at hv
  split at hv
  · rename_i ht
    refine Or.inl ⟨hv, fun _ hm => (by rw [ht] at hm; cases hm), fun _ _ hm => (by rw [ht] at hm; cases hm)⟩
  · dsimp only at hv
    split at hv
    · rename_i hvl
      split at hv
      · rename_i hc
        exact Or.inr (Or.inl ⟨hvl, by simpa using hc, (Option.some.inj hv).symm⟩)
      · rename_i hc
        exact Or.inl ⟨hv, fun _ hm => hc (by simpa using hm), fun hle => absurd hvl (Nat.not_lt.mpr hle)⟩
    · rename_i hvl
      split at hv
      · rename_i h'
        split at hv
        · rename_i hc
          exact Or.inr (Or.inr (Or.inl ⟨Nat.le_of_not_lt hvl, h', by simpa using hc, (Option.some.inj hv).symm⟩))
        · rename_i hc
          split at hv
          · rename_i hrg
            exact Or.inr (Or.inr (Or.inr ⟨Nat.le_of_not_lt hvl, h'.1, by simpa using hc, by assumption, hrg,
              (Option.some.inj hv).symm⟩))
          · cases hv
      · rename_i h'
        exact Or.inl ⟨hv, fun h => absurd h hvl, fun _ hle hm => h' ⟨hle,
          (List.getElem?_eq_some_iff.mp (Fn.mem_thruOn hm).choose_spec).1⟩⟩

/-- Where `sigCtxT` is `sigCtx`: at a parameter that is no `thru` one. -/
theorem sigCtxT_param {fn : Fn} {w : Nat} (hw : w < fn.params.length) (hnt : w ∉ fn.thruOn) :
    sigCtxT fn w = sigCtx fn w := by
  unfold sigCtxT
  split
  · rfl
  · dsimp only; rw [dite_eq_left hw, ite_eq_right (by simpa using hnt)]

/-- ... and at the region of one: ordinary, and sealed beside a `thru`
    parameter. -/
theorem sigCtxT_region {fn : Fn} {v : Nat} (hn : fn.params.length < fn.nvars) (hvl : v < fn.params.length)
    (hnt : v ∉ fn.thruOn) : sigCtxT fn (fn.nvars + v) =
      if isRegionIdx fn (fn.nvars + v) then some (if fn.thruOn = [] then regionE else regionS) else none := by
  have hgt : fn.params.length < fn.nvars + v := Nat.lt_of_lt_of_le hn (Nat.le_add_right _ _)
  unfold sigCtxT
  split
  · rename_i h0; rw [sigCtx_gt hgt]
  · dsimp only
    have hge : ¬ (fn.nvars + v < fn.params.length) :=
      Nat.not_lt.mpr (Nat.le_of_lt (Nat.lt_of_lt_of_le hn (Nat.le_add_right _ _)))
    rw [dite_eq_right hge, dite_eq_left ⟨Nat.le_add_right _ _, by simpa using hvl⟩, ite_eq_right (by simpa using hnt)]

/-- A `thru` parameter: a borrow of its region. -/
theorem sigCtxT_thru {fn : Fn} {v : Nat} (hvl : v < fn.params.length) (hv : v ∈ fn.thruOn) :
    sigCtxT fn v = some ⟨fn.params[v].2, .bor, true, [⟨fn.nvars + v, .self⟩], [], false, false, false, false⟩ := by
  unfold sigCtxT
  have hne : fn.thruOn ≠ [] := fun h => by rw [h] at hv; cases hv
  rw [ite_eq_right hne]
  rw [dite_eq_left hvl, ite_eq_left (by simpa using hv)]

/-- Off the `thru` parameters and the regions, `sigCtxT` is `sigCtx`. -/
theorem sigCtxT_off {fn : Fn} {v : Nat} (hv : v < fn.params.length → v ∉ fn.thruOn)
    (hr : isRegionIdx fn v = false) (hn : fn.params.length < fn.nvars) :
    sigCtxT fn v = sigCtx fn v := by
  unfold sigCtxT
  split
  · rfl
  · dsimp only
    by_cases hvl : v < fn.params.length
    · rw [dite_eq_left hvl, ite_eq_right (by simpa using hv hvl)]
    · rw [dite_eq_right hvl]
      split
      · rename_i h'
        have hnt : v - fn.nvars ∉ fn.thruOn := fun hm => by
          have := isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hm⟩; rw [hr] at this; cases this
        have hne : v ≠ fn.params.length := fun he =>
          Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hn (he ▸ h'.1))
        rw [ite_eq_right (by simpa using hnt), ite_eq_right (by simp [hr])]
        simp [sigCtx, hvl, hne, hr]
      · rfl

/-- A `thru` parameter's region, of the parameter's type. -/
theorem sigCtxT_thruRegion {fn : Fn} {v : Nat} (hn : fn.params.length < fn.nvars) (hvl : v < fn.params.length)
    (hv : v ∈ fn.thruOn) :
    sigCtxT fn (fn.nvars + v) = some ⟨fn.params[v].2, .region, false, [], [], false, false, false, false⟩ := by
  unfold sigCtxT
  have hne : fn.thruOn ≠ [] := fun h => by rw [h] at hv; cases hv
  have hge : ¬ (fn.nvars + v < fn.params.length) :=
    Nat.not_lt.mpr (Nat.le_of_lt (Nat.lt_of_lt_of_le hn (Nat.le_add_right _ _)))
  have hin : fn.nvars ≤ fn.nvars + v ∧ fn.nvars + v - fn.nvars < fn.params.length :=
    ⟨Nat.le_add_right _ _, by rw [Nat.add_sub_cancel_left]; exact hvl⟩
  rw [ite_eq_right hne]
  simp only [dite_eq_right hge, Nat.add_sub_cancel_left]
  rw [dite_eq_left ⟨Nat.le_add_right _ _, hvl⟩, ite_eq_left (by simpa using hv)]

/-- What a `sigCtxT` binding sets is never a destructor's. -/
theorem sigCtxT_flags {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtxT fn v = some E) :
    E.dtor = false ∧ E.dbind = false := by
  rcases sigCtxT_cases hv with ⟨h, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
  · exact sigCtx_flags h
  · exact ⟨rfl, rfl⟩
  · exact ⟨rfl, rfl⟩
  · exact ⟨rfl, rfl⟩

/-- **The callee's view is well formed**: what a live binding depends on is
    bound as a root. -/
theorem sigCtxT_wf (fn : Fn) (hn : fn.params.length < fn.nvars) : CtxWF (sigCtxT fn) := by
  refine ⟨?_, fun v E hv hd => absurd hd (by simp [(sigCtxT_flags hv).2]),
    fun v E hv hd => absurd hd (by simp [(sigCtxT_flags hv).1]),
    fun v E hv hd => absurd hd (by simp [(sigCtxT_flags hv).2])⟩
  intro v E hv hl _ r hr
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨hvl, hvt, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
  · rcases sigCtx_cases hs with ⟨h, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · rcases mem_regionP_vdeps hd with hd | ⟨rfl, hvl, hrg⟩
      · rw [paramE_vdeps] at hd
        split at hd
        · obtain ⟨w, b, t', rfl, hp, _⟩ := mem_symNames' hd
          have hwl : w < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
          have hwt : w ∉ fn.thruOn := fun hm => by
            obtain ⟨t, ht⟩ := Fn.mem_thruOn hm; rw [hp] at ht; cases ht
          exact ⟨_, by rw [sigCtxT_param hwl hwt]; exact sigCtx_of hp, by simp [paramE, Mode.isRoot]⟩
        · cases hd
      · by_cases ht : v ∈ fn.thruOn
        · exact ⟨_, sigCtxT_thruRegion hn hvl ht, rfl⟩
        · refine ⟨if fn.thruOn = [] then regionE else regionS, ?_, by split <;> rfl⟩
          rw [sigCtxT_region hn hvl ht]
          exact ite_eq_left (by simp [isRegionIdx, Fn.thruOn, hvl, hrg])
    · simp [Entry.vdeps] at hd
    · simp [regionE, Entry.vdeps, Mode.ownSlot] at hd
  · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.append_nil,
      List.mem_singleton] at hd
    subst hd
    exact ⟨_, sigCtxT_thruRegion hn hvl hvt, rfl⟩
  · cases hl
  · cases hl


/-- What a live binding of the callee's view holds by name is an `inout`
    parameter's symbolic name, bound and live. -/
theorem sigCtxT_names (fn : Fn) : NameWF (sigCtxT fn) := by
  intro v E hv hl hn d hd b t hk
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
  · obtain ⟨Er, hEr, h1, h2, h3, h4, h5, h6⟩ := sigCtx_names fn v E hs hl hn d hd b t hk
    -- (what is named is an `inout` parameter, no `thru` one)
    rcases sigCtx_cases hEr with ⟨hwl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hwt : d.root ∉ fn.thruOn := fun hm => by
        obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm
        rw [List.getElem?_eq_getElem hwl] at ht'
        rw [regionP_mode, Option.some.inj ht'] at h4
        simp [paramE, Mode.ownSlot] at h4
      exact ⟨_, by rw [sigCtxT_param hwl hwt]; exact hEr, h1, h2, h3, h4, h5, h6⟩
    · simp at h1
    · simp [regionE, Mode.ownSlot] at h4
  · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.append_nil,
      List.mem_singleton] at hd
    subst hd; cases hk
  · cases hl
  · cases hl

theorem sigCtx_fresh {fn : Fn} {v : Nat} {E : Entry} (hv : sigCtx fn v = some E) : E.fresh = false := by
  unfold sigCtx at hv
  split at hv
  · simp only [Option.some.injEq] at hv; subst hv
    rw [regionP_fresh]; unfold paramE; split <;> (try split) <;> rfl
  · split at hv
    · simp only [Option.some.injEq] at hv; subst hv; rfl
    · split at hv
      · simp only [Option.some.injEq] at hv; subst hv; rfl
      · cases hv

/-- No binding of the callee's view is fresh. -/
theorem sigCtxT_freshOK (fn : Fn) : FreshOK (sigCtxT fn) := by
  refine FreshOK.of_none fun v E hv => ?_
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
  · exact sigCtx_fresh hs
  · rfl
  · rfl
  · rfl

/-- The callee's view holds nothing in memory rooted at the binding that
    holds it: a `thru` parameter holds its region, past the variables. -/
theorem sigCtxT_noSelfDep (fn : Fn) (hn : fn.params.length < fn.nvars) : NoSelfDep (sigCtxT fn) := by
  intro v E hv hl hne d hd hnm hno
  rcases sigCtxT_cases hv with ⟨hs, _, _⟩ | ⟨hvl, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
  · exact sigCtx_noSelfDep fn hn v E hs hl hne d hd hnm hno
  · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.append_nil,
      List.mem_singleton] at hd
    subst hd
    intro he
    have h1 : fn.nvars + v = 0 + v := by rw [Nat.zero_add]; exact he
    have h2 := Nat.add_right_cancel h1
    have hvl' : v < fn.params.length := hvl
    omega
  · cases hl
  · cases hl

/-- AGORA-1316: `sigCtx_anch`, with `thru` parameters: their borrowed
    parameters are `sigCtx`'s, anchored as there (a `thru` parameter is a
    borrow, its region no borrowed parameter). -/
theorem sigCtxT_anch (fn : Fn) (hn : fn.params.length < fn.nvars) : RootbAnchR (sigCtxT fn) [] := by
  intro p E hp hm d hd hb
  rcases sigCtxT_cases hp with ⟨hp, hpt, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
  case inr.inl => cases hm
  case inr.inr.inl => cases hm
  case inr.inr.inr => cases hm
  rcases sigCtx_cases hp with ⟨h, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
  · rw [regionP_mode] at hm
    rcases mem_regionP_vdeps hd with hd | ⟨rfl, hpv, hreg⟩
    · generalize hpt' : fn.params[p] = pt at hm hd
      obtain ⟨pm, t⟩ := pt
      cases pm with
      | inp =>
        simp only [paramE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.nil_append] at hd
        split at hd
        · obtain ⟨w, b, t', rfl, _, _, hbn, _⟩ := mem_symNames' hd
          exact absurd hb hbn
        · cases hd
      | inout b => simp [paramE] at hm
      | sink => simp [paramE] at hm
    · right
      refine ⟨rfl, if fn.thruOn = [] then regionE else regionS, ?_, by split <;> rfl, by split <;> rfl⟩
      have hreg' : isRegionIdx fn (fn.nvars + p) = true :=
        isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hpv, Or.inl (by simpa using hreg)⟩
      rw [sigCtxT_region hn h (hpt h)]; exact ite_eq_left hreg'
  · unfold resMode at hm; split at hm <;> cases hm
  · simp [regionE] at hm


namespace CallH

variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat}
  {kv : KeptV}

end CallH

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

/-- AGORA-937: past the result slot, the signature binds exactly the call's
    regions. -/
theorem sigCtx_pi (_h : CallH P Γ F x fn args base kv) {v : Var} (hgt : fn.params.length < v) :
    sigCtx fn v = if (callS Γ F fn args base x kv).isPi v then some regionE else none := by
  rw [sigCtx_gt hgt]; rfl

/-- AGORA-937: a binding of the callee's starting context at a parameter's
    index or the result slot is lifted where the call places it, and
    substituted: a regioned parameter's view of its region becomes what the
    region stands for at the caller. -/
theorem canon_sigR (h : CallH P Γ F x fn args base kv) {v : Var} {E : Entry} (hE : sigCtx fn v = some E)
    (hv : v ≤ fn.params.length) :
    (callS Γ F fn args base x kv).canon (sigCtx fn) ((callS Γ F fn args base x kv).ρ v) =
      some ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v E)) :=
  RSetup.canon_some h.sOK hE (h.isPi_sig hv)

/-- AGORA-937: a binding of the callee's starting context with no region is
    lifted where the call places it, and the substitution keeps it: it is at
    no region's index (`isPi_sig`), and depends on nothing but names
    (`symNames`). -/
theorem canon_sig (h : CallH P Γ F x fn args base kv) {v : Var} {E : Entry} (hE : sigCtx fn v = some E)
    (hv : v ≤ fn.params.length) (hpl : ∀ hvl : v < fn.params.length, regioned fn.params[v] = false) :
    (callS Γ F fn args base x kv).canon (sigCtx fn) ((callS Γ F fn args base x kv).ρ v) =
      some ((callS Γ F fn args base x kv).liftE v E) := by
  have key : ∀ d ∈ E.path ++ E.held, (callS Γ F fn args base x kv).isPi d.root = false := by
    intro d hd
    have hsym : d ∈ symNames fn.params := by
      rcases sigCtx_cases hE with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨hgt, _⟩
      · rw [regionP_plain (List.getElem?_eq_getElem hvl) (hpl hvl)] at hd
        generalize fn.params[v] = p at hd
        obtain ⟨pm, t⟩ := p
        cases pm <;> simp only [paramE, List.nil_append] at hd <;> split at hd <;>
          first | exact hd | cases hd
      · cases hd
      · exact absurd hv (Nat.not_le.mpr hgt)
    exact h.isPi_sym d hsym
  rw [h.canon_sigR hE hv, RSetup.subE_liftE_fix h.sOK (fun _ d hd => key d hd)
    (fun _ d hd => key d (List.mem_append_right _ hd)) h.isPi_sym]

/-- AGORA-937: a callee entry that also holds a view of a region is lifted
    and substituted to the plain entry's, also holding what the region
    stands for at the caller. -/
theorem _root_.A2.RSetup.subE_liftE_cons {S : RSetup} (hS : S.OK) {v w : Var} {E : Entry}
    (hm : E.mode ≠ .rootb) (hw : S.isPi w = true) :
    S.subE (S.liftE v { E with held := ⟨w, .self⟩ :: E.held }) =
      { S.subE (S.liftE v E) with held := (S.σ w).map (fun e => ⟨e.root, A2.comp e.kind .self⟩) ++
        (S.subE (S.liftE v E)).held } := by
  have hd : S.subD ⟨S.ρ w, .self⟩ = (S.σ w).map (fun e => ⟨e.root, A2.comp e.kind .self⟩) := by
    simp [RSetup.subD, RSetup.inv_ρ hS, hw, Kind.isName, Kind.coarse]
  simp [RSetup.liftE, hm, RSetup.subE, rds, Dep.ren, List.flatMap_cons, hd, RSetup.heldA]

/-- AGORA-937 (3d): ... and a lent parameter holding nothing in memory of
    its own, with its region: what the region stands for, and the
    argument's names. -/
theorem _root_.A2.RSetup.subE_liftE_cons_rootb {S : RSetup} (hS : S.OK) {v w : Var} {E : Entry}
    (hm : E.mode = .rootb) (hE : memDeps E.held = []) (hp : S.peReg v = true) (hw : S.isPi w = true) :
    S.subE (S.liftE v { E with held := ⟨w, .self⟩ :: E.held }) =
      { S.subE (S.liftE v E) with held := (S.σ w).map (fun e => ⟨e.root, A2.comp e.kind .self⟩) ++
        (nameDeps (S.pe v).held).flatMap S.subD } := by
  have hd : S.subD ⟨S.ρ w, .self⟩ = (S.σ w).map (fun e => ⟨e.root, A2.comp e.kind .self⟩) := by
    simp [RSetup.subD, RSetup.inv_ρ hS, hw, Kind.isName, Kind.coarse]
  have hm1 : memDeps (⟨w, .self⟩ :: E.held) = [⟨w, .self⟩] := by
    show List.filter _ (_ :: _) = _
    rw [List.filter_cons]; simp only [Kind.isName, Bool.not_false, ↓reduceIte]
    exact congrArg _ hE
  simp only [RSetup.liftE, hm, ↓reduceIte, RSetup.subE, rds, hm1, hp]
  simp [Dep.ren, hd]

/-- AGORA-937 (3d): the substitution keeps what a lent parameter's
    argument holds by name: the frame's, or an `inout` parameter's symbolic
    name, on no region. -/
theorem subD_names_pe (h : CallH P Γ F x fn args base kv) (v : Var) :
    (nameDeps ((callS Γ F fn args base x kv).pe v).held).flatMap (callS Γ F fn args base x kv).subD =
      nameDeps ((callS Γ F fn args base x kv).pe v).held := by
  refine RSetup.flatMap_subD_fix (S := callS Γ F fn args base x kv) (fun d hd => ?_)
  obtain ⟨hd, hn⟩ := List.mem_filter.mp hd
  have hdv : d ∈ ((callS Γ F fn args base x kv).pe v).vdeps := by
    unfold Entry.vdeps; exact List.mem_append_right _ hd
  rcases RSetup.pe_dep h.sOK hdv with ⟨hout, _⟩ | ⟨hs, _⟩
  · exact (callS Γ F fn args base x kv).subD_frameRoot hout
  · obtain ⟨d0, hd0, rfl⟩ := RSetup.mem_rds.mp hs
    exact (callS Γ F fn args base x kv).subD_keep h.sOK (Or.inr ⟨d0.root, rfl, h.isPi_sym d0 hd0⟩)

/-- AGORA-937: a parameter where the call places it: its plain entry,
    lifted, and, for a regioned parameter, also holding what its region
    stands for at the caller. -/
theorem canon_param (h : CallH P Γ F x fn args base kv) {k : Nat} {p : PMode × Ty}
    (hk : fn.params[k]? = some p) :
    (callS Γ F fn args base x kv).canon (sigCtx fn) ((callS Γ F fn args base x kv).ρ k) =
      some { (callS Γ F fn args base x kv).liftE k (paramE fn.params p) with
        held := (if regioned p then ((callS Γ F fn args base x kv).σ (fn.nvars + k)).map
            (fun e => ⟨e.root, A2.comp e.kind .self⟩) else []) ++
          (if regioned p && p.1.isInp then nameDeps ((callS Γ F fn args base x kv).pe k).held
            else ((callS Γ F fn args base x kv).liftE k (paramE fn.params p)).held) } := by
  have hkl : k < fn.params.length := lt_of_get hk
  rw [h.canon_sigR (sigCtx_of hk) (Nat.le_of_lt hkl), regionP_of hk]
  have hfix : (callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE k (paramE fn.params p)) =
      (callS Γ F fn args base x kv).liftE k (paramE fn.params p) := by
    refine RSetup.subE_liftE_fix h.sOK (fun _ d hd => h.isPi_sym d ?_) (fun _ d hd => h.isPi_sym d ?_)
      h.isPi_sym
    all_goals
      obtain ⟨pm, t⟩ := p
      cases pm <;> simp only [paramE, List.nil_append] at hd <;> (try split at hd) <;>
        first | exact hd | cases hd
  cases hr : regioned p
  · simp only [Bool.false_eq_true, Bool.false_and, ↓reduceIte, List.nil_append, hfix]
  · -- AGORA-937 (3d): in every mode, a regioned parameter also holds what its region
    -- stands for; a lent one, then, its argument's names
    have hw : (callS Γ F fn args base x kv).isPi (fn.nvars + k) = true := by
      simp [callS, isRegionIdx, Fn.thruOn, hkl, get_of hk, hr]
    have hp : (callS Γ F fn args base x kv).peReg k = true := by
      show (fn.params[k]?.map regioned).getD false = true
      rw [hk]; simpa using hr
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp =>
      have hm : (paramE fn.params (.inp, t)).mode = .rootb := by simp [paramE]
      have hE : memDeps (paramE fn.params (.inp, t)).held = [] := by
        simp only [paramE]; split
        · exact List.filter_eq_nil_iff.mpr fun d hd => by
            obtain ⟨w, b, t', rfl, _⟩ := mem_symNames' hd; simp [Kind.isName]
        · rfl
      simp only [↓reduceIte, PMode.isInp, Bool.and_self]
      rw [RSetup.subE_liftE_cons_rootb h.sOK hm hE hp hw, h.subD_names_pe, hfix]
    | sink =>
      have hm : (paramE fn.params (.sink, t)).mode ≠ .rootb := by simp [paramE]
      simp only [↓reduceIte, PMode.isInp, Bool.and_false, Bool.false_eq_true]
      rw [RSetup.subE_liftE_cons h.sOK hm hw, hfix]
    | inout b =>
      have hm : (paramE fn.params (.inout b, t)).mode ≠ .rootb := by simp [paramE]
      simp only [↓reduceIte, PMode.isInp, Bool.and_false, Bool.false_eq_true]
      rw [RSetup.subE_liftE_cons h.sOK hm hw, hfix]

/-- AGORA-937 (3d): a lent parameter where the call places it is its
    argument's entry, dependency for dependency: its region, substituted,
    gives back what the argument holds in memory (`comp a .self = a`), and
    the lift keeps the argument's names (`typedDeps`: memory, then names). -/
theorem canon_inp (h : CallH P Γ F x fn args base kv) {k : Nat} {t : Ty}
    (hk : fn.params[k]? = some (.inp, t)) (hkt : k ∉ fn.thruOn) :
    ∃ E, (callS Γ F fn args base x kv).canon (sigCtx fn) ((callS Γ F fn args base x kv).ρ k) = some E ∧
      E.mode = .rootb ∧ E.live = true ∧
      E.path ++ E.held = (callPe Γ fn.params args k).path ++ (callPe Γ fn.params args k).held := by
  have hkl : k < fn.params.length := lt_of_get hk
  refine ⟨_, h.canon_param hk, ?_, ?_, ?_⟩
  · simp [RSetup.liftE, paramE, callS]; exact h.sOK.pe_rb k
  · simp [RSetup.liftE, paramE]
  · have hpe : (callS Γ F fn args base x kv).pe k = callPe Γ fn.params args k := by rw [h.pe_not (by simpa [List.contains_eq_mem] using hkt)]
    have hσ : (callS Γ F fn args base x kv).σ (fn.nvars + k) =
        (if (argE Γ (args.getD k 0)).ty = .int then [] else coarseMem (argE Γ (args.getD k 0)).held) := by
      simp [callS, hkl, List.contains_eq_mem, hkt]
    have hcs : ∀ L : List Dep, L.map (fun e => (⟨e.root, A2.comp e.kind .self⟩ : Dep)) = L := by
      intro L
      induction L with
      | nil => rfl
      | cons e L ih => rw [List.map_cons, comp_self_r, ih]
    have hpr : (callS Γ F fn args base x kv).peReg k = regioned (PMode.inp, t) := by simp [callS, hk]
    have hlh : regioned (PMode.inp, t) = false →
        ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).held =
        (callPe Γ fn.params args k).held := fun hr => by
      have hE : memDeps (paramE fn.params (.inp, t)).held = [] := by
        simp only [paramE]; split
        · exact List.filter_eq_nil_iff.mpr fun d hd => by
            obtain ⟨w, b, t', rfl, _⟩ := mem_symNames' hd; simp [Kind.isName]
        · rfl
      have hE' : memDeps (if t.hasFn = true then symNames fn.params else []) = [] := by
        simpa [paramE] using hE
      simp [RSetup.liftE, paramE, hE', rds, hpe, hpr, hr]
    dsimp only
    rw [hσ, hcs]
    simp only [PMode.isInp, Bool.and_true]
    have hlp : ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).path =
        (callPe Γ fn.params args k).path := by simp [RSetup.liftE, paramE, hpe]
    rw [hlp]
    cases hr : regioned (PMode.inp, t)
    · simp only [Bool.false_eq_true, ↓reduceIte, List.nil_append]; rw [hlh hr]
    · rw [hpe]; unfold callPe; rw [hk]
      simp only [↓reduceIte]
      split
      · simp [nameDeps]
      · rename_i hint
        congr 1
        dsimp only
        generalize argE Γ (args.getD k 0) = A
        cases hf : A.ty.hasFn
        · rw [typedDeps_noFn hf]; simp [← memDeps_map_coarse, nameDeps, memDeps, List.filter_filter]
        · rw [typedDeps_hasFn hf]
          simp [← memDeps_map_coarse, nameDeps, memDeps, List.filter_append, List.filter_filter]

/-- With no `thru` root in the setting (`T = []`), what a region stands for
    is frozen memory, as before AGORA-1316. -/
theorem callS_σ_Rd (h : CallH P Γ F x fn args base kv) (v : Var)
    (hv : ¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn)) :
    (callS Γ F fn args base x kv).σ v ⊆ (callS Γ F fn args base x kv).Rd := fun d hd => by
  rcases h.mem_thruσ hd with ⟨h1, h2, _⟩ | ⟨_, a, ha, hint, hd'⟩
  · exact absurd ⟨h1, h2⟩ hv
  · exact mem_argMem.mpr ⟨a, ha, hint, hd'⟩

/-- AGORA-1316 (stage 4c): ... what its own argument holds. -/
theorem callS_σ_arg (_h : CallH P Γ F x fn args base kv) (v : Var)
    (hv : ¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn)) {d : Dep} (hd : d ∈ (callS Γ F fn args base x kv).σ v) :
    (argE Γ (args.getD (v - fn.nvars) 0)).ty ≠ .int ∧ d ∈ coarseMem (argE Γ (args.getD (v - fn.nvars) 0)).held := by
  simp only [callS] at hd
  split at hd
  · rename_i hr
    split at hd
    · rename_i ht
      exact absurd ⟨hr.1, by simpa using ht⟩ hv
    · split at hd
      · cases hd
      · rename_i hn; exact ⟨hn, hd⟩
  · cases hd

theorem callS_σ_sub (h : CallH P Γ F x fn args base kv) (v : Var)
    (hv : ¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn)) :
    (callS Γ F fn args base x kv).σ v ⊆ allKinds (callR Γ args) := fun d hd => by
  rcases h.mem_thruσ hd with ⟨h1, h2, _⟩ | ⟨_, a, ha, hint, hd'⟩
  · exact absurd ⟨h1, h2⟩ hv
  · exact RSetup.mem_allKinds_iff.mpr
      ⟨mem_callR.mpr ⟨a, ha, hint, coarseMem_roots hd'⟩, coarseMem_notName hd', coarseMem_notIdx hd'⟩

/-- A region a view may leave the call through is no `thru` one. -/
theorem _root_.A2.isOutRegion.notThru {fn : Fn} {r : Nat} (h : isOutRegion fn r = true) :
    ¬ (fn.nvars ≤ r ∧ r - fn.nvars ∈ fn.thruOn) := fun ⟨_, hm⟩ => by
  unfold isOutRegion at h; simp only [Bool.and_eq_true, Bool.not_eq_true'] at h
  rw [List.contains_eq_mem, decide_eq_false_iff_not] at h; exact h.2 hm

theorem sig_abs (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = []) : (callS Γ F fn args base x kv).AbsOK (sigCtx fn) := by
  obtain ⟨_, hnv, _, _, _, _, hpar, _⟩ := h.fnok
  -- AGORA-937: a region's index lies past the result slot, where the
  -- signature binds exactly the regions
  have hreg : ∀ v, (callS Γ F fn args base x kv).isPi v = true → sigCtx fn v = some regionE := by
    intro v hp
    have hle : fn.nvars ≤ v := isRegionIdx_ge (by rw [callS_isPi] at hp; exact hp)
    rw [h.sigCtx_pi (by omega), hp]; rfl
  refine ⟨fun v E hv hm => ?_, fun v E b hv hm => ?_, fun v bh hb => ?_, fun v E hv =>
    ⟨⟨fun hr => ?_, fun hp => by rw [hreg v hp] at hv; cases hv; rfl⟩, fun hr => ?_⟩,
    fun v hp => ⟨regionE, hreg v hp, rfl⟩, fun v => by simp [callS]⟩
  · rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hvl
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg v hvl
      rw [regionP_mode] at hm
      generalize hp : fn.params[v] = p at hget hok hm
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp =>
        have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
        simp only [paramOK] at hok
        -- AGORA-937 (item 2): a lent parameter holding views holds its region's view
        have hheld : (regionP fn v (paramE fn.params (.inp, t))).held =
            (if regioned (PMode.inp, t) then [⟨fn.nvars + v, .self⟩] else []) ++
              (paramE fn.params (.inp, t)).held := by
          unfold regionP; simp only [hvl, ↓reduceDIte]; rw [hp]; split <;> rfl
        refine ⟨?_, by rw [regionP_path]; rfl, _, ?_, by rw [hheld, regionP_ty]; rfl⟩
        · rw [regionP_ty]
          rw [(h.pe_eq hton)]; show t = (callPe Γ fn.params args v).ty
          unfold callPe; rw [hget]; simp only [hae]
          split
          · rename_i hi; rw [← hok, hi]
          · exact hok.symm
        · intro d hd
          split at hd
          · rename_i hr
            simp only [List.mem_singleton] at hd; subst hd
            refine ⟨rfl, ?_⟩
            show isRegionIdx fn (fn.nvars + v) = true
            exact isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hvl, Or.inl (by simpa [hp] using hr)⟩
          · cases hd
      | sink => simp [paramE] at hm
      | inout b => simp [paramE] at hm
    · exact absurd hm (resMode_ne' fn)
    · simp [regionE] at hm
  · rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hvl
      have hmem : fn.params[v] ∈ fn.params := List.getElem_mem hvl
      rw [regionP_mode] at hm
      rw [regionP_ty]
      generalize hp : fn.params[v] = p at hget hm hmem
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inout b' =>
        simp only [paramE, Mode.inout.injEq] at hm; subst hm
        obtain ⟨_, _, hvec⟩ := hpar _ hmem
        exact ⟨hvec b' rfl, by simp [callS, bndOf, hget, paramE]⟩
      | inp => simp [paramE] at hm
      | sink => simp [paramE] at hm
    · exact absurd hm (resMode_inout fn b)
    · simp [regionE] at hm
  · simp only [callS, bndOf] at hb
    split at hb
    · rename_i b t hget
      simp only [Option.some.injEq] at hb; subst hb
      refine ⟨_, sigCtx_of hget, by simp [paramE], by simp [callS, paramE, hget], fun hfx => ⟨by simp [paramE], ?_⟩⟩
      -- fixed: it holds no views, so no region, no closure, so no symbolic names
      rcases hfx with hfx | ⟨_, _, _, hhv⟩
      · simp [paramE] at hfx
      · simp only [regionP_ty, paramE] at hhv
        have hf : t.hasFn = false := by
          cases h' : t.hasFn
          · rfl
          · rw [hasFn_holdsView h'] at hhv; cases hhv
        rw [regionP_plain hget (by simp [regioned, hhv])]
        simp [paramE, hf]
    · cases hb
  · rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨hgt, hle, hvl, hrg, rfl⟩
    · rw [regionP_mode] at hr
      generalize fn.params[v] = pt at hr; obtain ⟨pm, t⟩ := pt; cases pm <;> simp [paramE] at hr
    · exact absurd hr (resMode_region fn)
    · rcases hrg with hrg | hrg <;> simp [callS, isRegionIdx, hle, hvl, hrg]
  · -- AGORA-937 stage 3: a region binding is `regionE`, an integer's place
    rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · rw [regionP_mode] at hr
      generalize fn.params[v] = pt at hr; obtain ⟨pm, t⟩ := pt; cases pm <;> simp [paramE] at hr
    · exact absurd hr (resMode_region fn)
    · have hT0 : (callS Γ F fn args base x kv).T = [] := by simp [callS, thruArgsL, hton]
      exact Or.inl ⟨rfl, fun d _ h' => (by rw [hT0] at h'; cases h'), ⟨fun _ => hT0, fun _ => rfl⟩,
        fun hne => absurd rfl hne⟩

/-- **The callee's view with `thru` parameters is a callee context as the
    call sets it up** (`sig_abs`, where each `thru` region stands for its
    argument, of the parameter's type). -/
theorem sigT_abs (h : CallH P Γ F x fn args base kv) : (callS Γ F fn args base x kv).AbsOK (sigCtxT fn) := by
  obtain ⟨_, hnv, _, _, _, _, hpar, _⟩ := h.fnok
  have hn : fn.params.length < fn.nvars := hnv
  have hlt : ∀ {v}, v ∈ fn.thruOn → v < fn.params.length := fun hm =>
    (List.getElem?_eq_some_iff.mp (Fn.mem_thruOn hm).choose_spec).1
  -- a region's index: a `thru` parameter's region, or an ordinary one
  have hreg : ∀ v, (callS Γ F fn args base x kv).isPi v = true → ∃ E, sigCtxT fn v = some E ∧ E.mode = .region := by
    intro v hp
    obtain ⟨hle, hvl, _⟩ := isRegionIdx_iff.mp (by rw [callS_isPi] at hp; exact hp)
    by_cases hvt : v - fn.nvars ∈ fn.thruOn
    · have := sigCtxT_thruRegion hn hvl hvt
      rw [Nat.add_sub_cancel' hle] at this
      exact ⟨_, this, rfl⟩
    · have := sigCtxT_region hn hvl hvt
      rw [Nat.add_sub_cancel' hle] at this
      exact ⟨_, by rw [this]; exact ite_eq_left (by rwa [callS_isPi] at hp), by split <;> rfl⟩
  refine ⟨fun v E hv hm => ?_, fun v E b hv hm => ?_, fun v bh hb => ?_, fun v E hv => ?_,
    fun v hp => hreg v hp, fun v => by simp [callS]⟩
  · rcases sigCtxT_cases hv with ⟨hv, hp1, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
    case inr.inl => simp at hm
    case inr.inr.inl => simp at hm
    case inr.inr.inr => cases hm
    rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hvl
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg v hvl
      rw [regionP_mode] at hm
      generalize hp : fn.params[v] = p at hget hok hm
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp =>
        have hae : argE Γ (args.getD v 0) = Ea := by unfold argE; rw [hEa]; rfl
        simp only [paramOK] at hok
        have hheld : (regionP fn v (paramE fn.params (.inp, t))).held =
            (if regioned (PMode.inp, t) then [⟨fn.nvars + v, .self⟩] else []) ++
              (paramE fn.params (.inp, t)).held := by
          unfold regionP; simp only [hvl, ↓reduceDIte]; rw [hp]; split <;> rfl
        refine ⟨?_, by rw [regionP_path]; rfl, _, ?_, by rw [hheld, regionP_ty]; rfl⟩
        · rw [regionP_ty]
          rw [h.pe_not (by simpa using hp1 hvl)]; show t = (callPe Γ fn.params args v).ty
          unfold callPe; rw [hget]; simp only [hae]
          split
          · rename_i hi; rw [← hok, hi]
          · exact hok.symm
        · intro d hd
          split at hd
          · rename_i hr
            simp only [List.mem_singleton] at hd; subst hd
            refine ⟨rfl, ?_⟩
            show isRegionIdx fn (fn.nvars + v) = true
            exact isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hvl, Or.inl (by simpa [hp] using hr)⟩
          · cases hd
      | sink => simp [paramE] at hm
      | inout b => simp [paramE] at hm
    · exact absurd hm (resMode_ne' fn)
    · simp [regionE] at hm
  · rcases sigCtxT_cases hv with ⟨hv, _, _⟩ | ⟨_, _, rfl⟩ | ⟨_, _, _, rfl⟩ | ⟨_, _, _, _, _, rfl⟩
    case inr.inl => simp at hm
    case inr.inr.inl => simp at hm
    case inr.inr.inr => cases hm
    rcases sigCtx_cases hv with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, _, _, rfl⟩
    · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hvl
      have hmem : fn.params[v] ∈ fn.params := List.getElem_mem hvl
      rw [regionP_mode] at hm
      rw [regionP_ty]
      generalize hp : fn.params[v] = p at hget hm hmem
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inout b' =>
        simp only [paramE, Mode.inout.injEq] at hm; subst hm
        obtain ⟨_, _, hvec⟩ := hpar _ hmem
        exact ⟨hvec b' rfl, by simp [callS, bndOf, hget, paramE]⟩
      | inp => simp [paramE] at hm
      | sink => simp [paramE] at hm
    · exact absurd hm (resMode_inout fn b)
    · simp [regionE] at hm
  · simp only [callS, bndOf] at hb
    split at hb
    · rename_i b t hget
      simp only [Option.some.injEq] at hb; subst hb
      have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hget).1
      have hnt : v ∉ fn.thruOn := fun hm' => by
        obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm'; rw [hget] at ht'; cases ht'
      refine ⟨_, by rw [sigCtxT_param hvl hnt]; exact sigCtx_of hget, by simp [paramE], by simp [callS, paramE, hget],
        fun hfx => ⟨by simp [paramE], ?_⟩⟩
      rcases hfx with hfx | ⟨_, _, _, hhv⟩
      · simp [paramE] at hfx
      · simp only [regionP_ty, paramE] at hhv
        have hf : t.hasFn = false := by
          cases h' : t.hasFn
          · rfl
          · rw [hasFn_holdsView h'] at hhv; cases hhv
        rw [regionP_plain hget (by simp [regioned, hhv])]
        simp [paramE, hf]
    · cases hb
  · have hTn : (callS Γ F fn args base x kv).T = [] ↔ fn.thruOn = [] := by
      simp [callS, thruArgsL]
    -- an ordinary region's memory: none of the roots the call changes
    have hmiss : (v - fn.nvars ∉ fn.thruOn) → ∀ d ∈ (callS Γ F fn args base x kv).σ v,
        d.root ∉ (callS Γ F fn args base x kv).T := fun h2 d hd hT => by
      rcases h.mem_thruσ hd with ⟨_, hp, _⟩ | ⟨_, a, ha, hint, hd'⟩
      · exact h2 hp
      · exact h.thru_notR hT (mem_callR.mpr ⟨a, ha, hint, coarseMem_roots hd'⟩)
    rcases sigCtxT_cases hv with ⟨hs, _, h2⟩ | ⟨hvl, _, rfl⟩ | ⟨hle, h', hvt, rfl⟩ | ⟨_, _, h2, hne, hrg, rfl⟩
    · -- `sigCtx`'s binding, at no `thru` parameter or region
      have hreg0 : E.mode = .region → fn.params.length < v ∧ E = regionE := fun hr => by
        rcases sigCtx_cases hs with ⟨hvl, rfl⟩ | ⟨_, rfl⟩ | ⟨hgt, _, _, _, rfl⟩
        · rw [regionP_mode] at hr
          generalize fn.params[v] = pt at hr; obtain ⟨pm, t⟩ := pt; cases pm <;> simp [paramE] at hr
        · exact absurd hr (resMode_region fn)
        · exact ⟨hgt, rfl⟩
      refine ⟨⟨fun hr => ?_, fun hp => ?_⟩, fun hr => Or.inl ?_⟩
      · obtain ⟨hgt, rfl⟩ := hreg0 hr
        rcases sigCtx_cases hs with ⟨hvl, h0⟩ | ⟨_, h0⟩ | ⟨_, hle, hvl, hrg, _⟩
        · omega
        · omega
        · rcases hrg with hrg | hrg <;> simp [callS, isRegionIdx, hle, hvl, hrg]
      · have hp' : (callS Γ F fn args base x kv).isPi v = true := hp
        obtain ⟨hle, hvl, hrg⟩ := isRegionIdx_iff.mp (hp : isRegionIdx fn v = true)
        have hgt : fn.params.length < v := Nat.lt_of_lt_of_le hn hle
        rw [h.sigCtx_pi hgt, hp'] at hs; cases hs; rfl
      · obtain ⟨hgt, rfl⟩ := hreg0 hr
        -- (here the call changes no root: a region beside a `thru` one is sealed)
        obtain ⟨_, h0⟩ | ⟨_, h0⟩ | ⟨_, hle, hvl, hrg, _⟩ := sigCtx_cases hs
        · omega
        · omega
        have hnt := h2 (Nat.le_of_lt hgt) hle
        have h0 : fn.thruOn = [] := Classical.byContradiction fun hne => by
          have := sigCtxT_region hn hvl hnt
          rw [Nat.add_sub_cancel' hle, hv, ite_eq_right hne] at this
          split at this
          · cases this
          · cases this
        exact ⟨rfl, hmiss hnt, ⟨fun _ => hTn.mpr h0, fun _ => rfl⟩, fun hne => absurd rfl hne⟩
    · -- a `thru` parameter: a borrow of its region
      refine ⟨⟨fun hr => (by cases hr), fun hp => ?_⟩, RSetup.RegOK.of_ne (by simp)⟩
      obtain ⟨hle, _⟩ := isRegionIdx_iff.mp (hp : isRegionIdx fn v = true)
      exact absurd (Nat.lt_of_lt_of_le hvl (Nat.le_trans (Nat.le_of_lt hn) hle)) (Nat.lt_irrefl _)
    · -- a `thru` parameter's region: it stands for its argument's root, of its type
      refine ⟨⟨fun _ => isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hvt⟩, fun _ => rfl⟩, fun _ => Or.inr ?_⟩
      obtain ⟨t, hpt⟩ := Fn.mem_thruOn hvt
      have hpt0 := hpt
      have hte : (fn.params[v - fn.nvars]'h'.2).2 = t := by
        rw [List.getElem?_eq_getElem h'.2] at hpt; rw [Option.some.inj hpt]
      have hthr : thruOK fn := (h.thruCall.1 (fun he => by rw [he] at hvt; cases hvt)).1
      obtain ⟨t', ht', hown, _⟩ := hthr.1 _ (List.mem_filter.mp hvt).1
      rw [ht'] at hpt; cases hpt
      refine ⟨isRegionIdx_iff.mpr ⟨h'.1, h'.2, Or.inr hvt⟩,
        ⟨argRootOf Γ (args.getD (v - fn.nvars) 0), (argKindOf Γ (args.getD (v - fn.nvars) 0)).coarse⟩, ?_,
        thruArgsL_of hvt, ?_, fun hk => ?_⟩
      · show (callS Γ F fn args base x kv).σ v = _
        simp only [callS]
        rw [ite_eq_left ⟨h'.1, by have := Nat.add_lt_add_left h'.2 fn.nvars; rwa [Nat.add_sub_cancel' h'.1] at this⟩,
          ite_eq_left (by simpa using hvt)]
      · show (fn.params[v - fn.nvars]'h'.2).2.owning = true
        rw [hte]; exact hown
      · -- (the whole of its argument's root: of its type)
        have hk' : argKindOf Γ (args.getD (v - fn.nvars) 0) = .self := by
          revert hk; cases argKindOf Γ (args.getD (v - fn.nvars) 0) <;> simp [Kind.coarse]
        obtain ⟨Ea, hEa, hEt⟩ := h.thru_frame hpt0 hvt hk'
        exact ⟨Ea, hEa, by rw [hEt]; exact hte.symm⟩
    · -- a sealed region: the call changes no root it stands for
      exact ⟨⟨fun _ => hrg, fun _ => rfl⟩, fun _ => Or.inl ⟨rfl, hmiss h2,
        ⟨fun he => (by cases he), fun h0 => absurd (hTn.mp h0) hne⟩, fun _ => hrg⟩⟩

/-- AGORA-1316: where the call places the body, the callee's view with
    `thru` parameters is the plain one but at the `thru` parameters' slots. -/
theorem canonT_off (h : CallH P Γ F x fn args base kv) {y : Var}
    (hy : ∀ p ∈ fn.thruOn, (callS Γ F fn args base x kv).ρ p ≠ y) :
    (callS Γ F fn args base x kv).canon (sigCtxT fn) y = (callS Γ F fn args base x kv).canon (sigCtx fn) y := by
  rcases RSetup.canon_cases_sub h.sOK (sigCtxT fn) y with ⟨v, rfl, hp, hc⟩ | ⟨v, rfl, hp, hc⟩ | ⟨hfr, hc⟩
  · rw [hc, RSetup.canon_ρs h.sOK _ hp]
    congr 1
    exact sigCtxT_off (fun _ hm => hy v hm rfl) (by rwa [callS_isPi] at hp) h.fnok.2.1
  · rw [hc, RSetup.canon_ρ_sub h.sOK, hp]; rfl
  · rw [hc, RSetup.canon_frame _ hfr]

/-- ... and at a `thru` parameter's slot, a live borrow of the argument
    itself, its region substituted (`callS`'s `σ`), of the parameter's type. -/
theorem canonT_thru (h : CallH P Γ F x fn args base kv) {p : Nat} {t : Ty} (hp : p ∈ fn.thruOn)
    (hpt : fn.params[p]? = some (.inp, t)) :
    ∃ E, (callS Γ F fn args base x kv).canon (sigCtxT fn) ((callS Γ F fn args base x kv).ρ p) = some E ∧
      E.mode = .bor ∧ E.live = true ∧ E.ty = t ∧ ⟨argRootOf Γ (args.getD p 0), (argKindOf Γ (args.getD p 0)).coarse⟩ ∈ E.path := by
  have hpl : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  have hte : fn.params[p].2 = t := by rw [List.getElem?_eq_getElem hpl] at hpt; rw [Option.some.inj hpt]
  refine ⟨_, RSetup.canon_some h.sOK (sigCtxT_thru hpl hp) (h.isPi_sig (Nat.le_of_lt hpl)),
    by simp [RSetup.liftE, liftMode], by simp [RSetup.liftE], by simp [RSetup.liftE, hte], ?_⟩
  have hpi : (callS Γ F fn args base x kv).isPi (fn.nvars + p) = true := by
    rw [callS_isPi]; exact isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hpl, Or.inr (by simpa using hp)⟩
  have hσ : (callS Γ F fn args base x kv).σ (fn.nvars + p) = [⟨argRootOf Γ (args.getD p 0), (argKindOf Γ (args.getD p 0)).coarse⟩] := by
    simp only [callS]
    rw [ite_eq_left ⟨Nat.le_add_right _ _, Nat.add_lt_add_left hpl _⟩, ite_eq_left (by simpa using hp)]
    simp
  have hd : (⟨(callS Γ F fn args base x kv).ρ (fn.nvars + p), .self⟩ : Dep) ∈
      ((callS Γ F fn args base x kv).liftE p
        ⟨fn.params[p].2, .bor, true, [⟨fn.nvars + p, .self⟩], [], false, false, false, false⟩).path := by
    simp [RSetup.liftE, rds, Dep.ren]
  have he : (⟨argRootOf Γ (args.getD p 0), (argKindOf Γ (args.getD p 0)).coarse⟩ : Dep) ∈
      (callS Γ F fn args base x kv).subD ⟨(callS Γ F fn args base x kv).ρ (fn.nvars + p), .self⟩ := by
    unfold RSetup.subD
    simp only [RSetup.inv_ρ h.sOK, hpi, ↓reduceIte, Kind.isName, Bool.false_eq_true, hσ, List.map_cons, List.map_nil,
      List.mem_singleton]
    simp [Kind.coarse, comp_self_r]
  rw [RSetup.subE_path]
  exact List.mem_flatMap.mpr ⟨_, hd, he⟩

/-- ... exactly: a live borrow of the argument itself and of what the
    arguments hold (a borrow the callee did not make), holding that. -/
theorem canonT_thru_eq (h : CallH P Γ F x fn args base kv) {p : Nat} {t : Ty} (hp : p ∈ fn.thruOn)
    (hpt : fn.params[p]? = some (.inp, t)) :
    (callS Γ F fn args base x kv).canon (sigCtxT fn) ((callS Γ F fn args base x kv).ρ p) =
      some ⟨t, .bor, true, ⟨argRootOf Γ (args.getD p 0), (argKindOf Γ (args.getD p 0)).coarse⟩ :: (callS Γ F fn args base x kv).A,
        (callS Γ F fn args base x kv).A, false, false, false, false⟩ := by
  have hpl : p < fn.params.length := (List.getElem?_eq_some_iff.mp hpt).1
  have hte : fn.params[p].2 = t := by rw [List.getElem?_eq_getElem hpl] at hpt; rw [Option.some.inj hpt]
  rw [RSetup.canon_some h.sOK (sigCtxT_thru hpl hp) (h.isPi_sig (Nat.le_of_lt hpl))]
  have hpi : (callS Γ F fn args base x kv).isPi (fn.nvars + p) = true := by
    rw [callS_isPi]; exact isRegionIdx_iff.mpr ⟨Nat.le_add_right _ _, by simpa using hpl, Or.inr (by simpa using hp)⟩
  have hσ : (callS Γ F fn args base x kv).σ (fn.nvars + p) = [⟨argRootOf Γ (args.getD p 0), (argKindOf Γ (args.getD p 0)).coarse⟩] := by
    simp only [callS]
    rw [ite_eq_left ⟨Nat.le_add_right _ _, Nat.add_lt_add_left hpl _⟩, ite_eq_left (by simpa using hp)]
    simp
  have hreg : (callS Γ F fn args base x kv).subD ⟨(callS Γ F fn args base x kv).ρ (fn.nvars + p), .self⟩ =
      [⟨argRootOf Γ (args.getD p 0), (argKindOf Γ (args.getD p 0)).coarse⟩] := by
    unfold RSetup.subD
    simp only [RSetup.inv_ρ h.sOK, hpi, ↓reduceIte, Kind.isName, Bool.false_eq_true, hσ, List.map_cons, List.map_nil]
    simp only [Kind.coarse, comp_self_r]
  have hA : ∀ L : List Dep, L ⊆ (callS Γ F fn args base x kv).A → L.flatMap (callS Γ F fn args base x kv).subD = L := by
    intro L hL
    induction L with
    | nil => rfl
    | cons d L ih =>
      rw [List.flatMap_cons, RSetup.subD_keep h.sOK (Or.inl (RSetup.A_out h.sOK (hL List.mem_cons_self))),
        ih (fun e he => hL (List.mem_cons_of_mem _ he))]
      rfl
  simp only [RSetup.liftE, rds, Dep.ren, List.map_cons, List.map_nil, RSetup.subE, hte]
  simp [Mode.ownSlot, RSetup.heldA, ownHeld, hreg, hA _ (List.Subset.refl _), liftMode]

/-- AGORA-1174: the kept signature is a callee context as the call sets it up. -/
theorem sigOf_abs (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = []) : (callS Γ F fn args base x kv).AbsOK (sigOf fn kv) := by
  rcases kv with _ | ⟨j, u, sv⟩
  · exact (h.sig_abs hton)
  · exact absOK_setE_bor (h.sig_abs hton) (sigCtx_keep h.fnok.2.1 j) rfl (by simp [callS, isRegionIdx_keep])

theorem sigOf_wf (h : CallH P Γ F x fn args base kv) : CtxWF (sigOf fn kv) := by
  rcases kv with _ | ⟨j, u, sv⟩
  · exact sigCtx_wf fn h.fnok.2.1
  · exact sigCtxK_wf h.fnok.2.1 (h.kept_get rfl).2.1

theorem sigOf_names (h : CallH P Γ F x fn args base kv) : NameWF (sigOf fn kv) := by
  rcases kv with _ | ⟨j, u, sv⟩
  · exact sigCtx_names fn
  · exact sigCtxK_names h.fnok.2.1 j u

theorem sigOf_noSelfDep (h : CallH P Γ F x fn args base kv) : NoSelfDep (sigOf fn kv) := by
  rcases kv with _ | ⟨j, u, sv⟩
  · exact sigCtx_noSelfDep fn h.fnok.2.1
  · exact sigCtxK_noSelfDep h.fnok.2.1 (h.kept_get rfl).2.1

theorem sigOf_freshOK (h : CallH P Γ F x fn args base kv) : FreshOK (sigOf fn kv) := by
  rcases kv with _ | ⟨j, u, sv⟩
  · exact sigCtx_freshOK fn
  · exact sigCtxK_freshOK h.fnok.2.1 (h.kept_get rfl).2.1

theorem sigOf_anch (h : CallH P Γ F x fn args base kv) : RootbAnchR (sigOf fn kv) [] := by
  rcases kv with _ | ⟨j, u, sv⟩
  · exact sigCtx_anch fn h.fnok.2.1
  · exact sigCtxK_anch fn j u h.fnok.2.1

/-- The call places a parameter or its result where the plain renaming does. -/
theorem ρ_le (h : CallH P Γ F x fn args base kv) {v : Var} (hv : v ≤ fn.params.length) :
    (callS Γ F fn args base x kv).ρ v = callRen fn.params args base v :=
  keptRen_body (Nat.lt_of_le_of_lt hv h.fnok.2.1)

/-- A root at or past `base` is no kept view. -/
theorem ge_notKept (h : CallH P Γ F x fn args base kv) {y : Var} (hy : base ≤ y) :
    ∀ j u sv, kv = some (j, u, sv) → y ≠ sv := fun _ _ _ hk he => by
  have := (h.kept_get hk).2.2.2.2.2.2.2; rw [← he] at this; exact absurd this (Nat.not_lt.mpr hy)

/-- Away from the kept view, the kept signature's canonical context is the
    plain one's. -/
theorem canon_sigOf (h : CallH P Γ F x fn args base kv) {y : Var}
    (hy : ∀ j u sv, kv = some (j, u, sv) → y ≠ sv) :
    (callS Γ F fn args base x kv).canon (sigOf fn kv) y = (callS Γ F fn args base x kv).canon (sigCtx fn) y := by
  rcases kv with _ | ⟨j, u, sv⟩
  · rfl
  · show (callS Γ F fn args base x _).canon (sigCtxK fn j u) y = _
    rw [sigCtxK_eq, setE, RSetup.canon_upds h.sOK _ (by simp [callS, isRegionIdx_keep])]
    have : (callS Γ F fn args base x (some (j, u, sv))).ρ (keepIdx fn j) = sv := keptRen_ghost fn args base j u sv
    rw [this, upd_ne _ _ (hy j u sv rfl)]

/-- AGORA-1316: a callee with `thru` parameters keeps no view. -/
theorem kv_none (h : CallH P Γ F x fn args base kv) (hne : fn.thruOn ≠ []) : kv = none := by
  rcases kv with _ | ⟨j, u, sv⟩
  · rfl
  · have hk := (h.thruCall.1 hne).2.2.1
    have hj := (h.kept_get rfl).1
    rw [hk] at hj; cases hj

theorem canon_sigOfT (h : CallH P Γ F x fn args base kv) {y : Var}
    (hy : ∀ j u sv, kv = some (j, u, sv) → y ≠ sv) :
    (callS Γ F fn args base x kv).canon (sigOfT fn kv) y = (callS Γ F fn args base x kv).canon (sigCtxT fn) y := by
  by_cases hton : fn.thruOn = []
  · rw [sigOfT_nil hton, sigCtxT_nil hton]; exact h.canon_sigOf hy
  · rw [h.kv_none hton]; rfl

theorem sigOfT_abs (h : CallH P Γ F x fn args base kv) : (callS Γ F fn args base x kv).AbsOK (sigOfT fn kv) := by
  by_cases hton : fn.thruOn = []
  · rw [sigOfT_nil hton]; exact h.sigOf_abs hton
  · have hk := h.kv_none hton; subst hk; exact h.sigT_abs

theorem sigOfT_wf (h : CallH P Γ F x fn args base kv) : CtxWF (sigOfT fn kv) := by
  by_cases hton : fn.thruOn = []
  · rw [sigOfT_nil hton]; exact h.sigOf_wf
  · rw [h.kv_none hton]; exact sigCtxT_wf fn h.fnok.2.1

theorem sigOfT_names (h : CallH P Γ F x fn args base kv) : NameWF (sigOfT fn kv) := by
  by_cases hton : fn.thruOn = []
  · rw [sigOfT_nil hton]; exact h.sigOf_names
  · rw [h.kv_none hton]; exact sigCtxT_names fn

theorem x_notRen (h : CallH P Γ F x fn args base kv) (v : Nat) : keptRen fn args base kv v ≠ x := by
  intro hv
  rcases h.kren_dom hv h.xlt with ⟨b, t, hvp, hav⟩ | ⟨j, u, hk, _⟩
  · obtain ⟨Ea, hEa, _⟩ := h.arg v (lt_of_get hvp)
    rw [hav, h.fresh] at hEa; cases hEa
  · exact (h.kept_get hk).2.2.2.2.1 rfl

theorem canon_x (h : CallH P Γ F x fn args base kv) (Γa : Ctx) :
    (callS Γ F fn args base x kv).canon Γa x = some (callX fn) := by
  rw [RSetup.canon_frame Γa (fun v => h.x_notRen v)]
  simp only [callS]
  rw [ite_eq_right (fun ⟨v, hv⟩ => h.x_notRen v hv)]
  simp [setE, Entry.clean, callX]

theorem ren_res (fn : Fn) (args : List Var) (base : Nat) :
    callRen fn.params args base fn.params.length = base + fn.params.length := by
  unfold callRen; simp

theorem pe_lt (h : CallH P Γ F x fn args base kv) (j : Nat) :
    ∀ d ∈ (callPe Γ fn.params args j).path ++ (callPe Γ fn.params args j).held, d.root < base := by
  intro d hd
  unfold callPe at hd
  split at hd
  · rename_i t hj
    split at hd
    · simp at hd
    · rename_i hn
      have hjl := lt_of_get hj
      obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hjl
      obtain ⟨_, h1, hl, _⟩ := h.arg j hjl
      rw [hEa] at h1; cases h1
      simp only at hd
      rw [hae] at hd hn
      rcases List.mem_append.mp hd with hd | hd
      · rcases derive_roots_cases (typedDeps_coarse_roots hd) with
          ⟨hr, _⟩ | ⟨_, hrv⟩
        · rw [hr]; exact h.argLt hjl
        · obtain ⟨Er, hEr, _⟩ := h.wf _ Ea hEa hl (Or.inl hn) _ hrv
          exact h.domlt _ _ hEr
      · obtain ⟨Er, hEr, _⟩ := h.wf _ Ea hEa hl (Or.inl hn) _
          (held_vdeps (typedDeps_coarse_roots hd))
        exact h.domlt _ _ hEr
  · simp at hd

theorem frame_lt (h : CallH P Γ F x fn args base kv) {r : Var} {E : Entry}
    (hr : (callS Γ F fn args base x kv).Φ r = some E) : r < base := by
  obtain ⟨_, E1, h1, _⟩ := h.frame_some hr
  by_cases hrx : r = x
  · rw [hrx]; exact h.xlt
  · simp only [setE, upd_ne _ _ hrx] at h1; exact h.post_lt h1

/-- AGORA-1316: where the setting names an `inout` parameter, the call
    names its argument, the caller's. -/
theorem bnd_lt (h : CallH P Γ F x fn args base kv) {v : Var} {bh : Eff × Bool}
    (hb : (callS Γ F fn args base x kv).bnd v = some bh) : (callS Γ F fn args base x kv).ρ v < base := by
  simp only [callS, bndOf] at hb
  split at hb
  · rename_i b t hget
    have hvl : v < fn.params.length := (List.getElem?_eq_some_iff.mp hget).1
    show keptRen fn args base kv v < base
    rw [keptRen_param hvl]
    unfold callRen; rw [hget]; exact h.argLt hvl
  · cases hb

/-- AGORA-1316: a binding of the frame depends on nothing past it. -/
theorem Φ_dep_lt (h : CallH P Γ F x fn args base kv) {y : Var} {E : Entry}
    (hy : (callS Γ F fn args base x kv).Φ y = some E) : ∀ d ∈ E.vdeps, d.root < base := by
  intro d hd
  have hroot : ∀ r, ((∀ v, (callS Γ F fn args base x kv).ρ v ≠ r) ∧ ∃ Er, (callS Γ F fn args base x kv).Φ r = some Er) ∨
      (∃ v bh, (callS Γ F fn args base x kv).ρ v = r ∧ (callS Γ F fn args base x kv).bnd v = some bh) → r < base := by
    rintro r (⟨_, Er, hEr⟩ | ⟨v, bh, rfl, hb⟩)
    · exact h.frame_lt hEr
    · exact h.bnd_lt hb
  by_cases hg : E.live = true ∧ (E.ty ≠ .int ∨ E.mode = .rootb)
  · -- live: what it depends on is the frame's, or an `inout` argument (`Φsat`)
    by_cases hρ : ∃ v, (callS Γ F fn args base x kv).ρ v = d.root
    · obtain ⟨v, hv⟩ := hρ
      obtain ⟨b, hv', hb, _⟩ := h.sOK.Φsat y E hy hg.1 hg.2 d hd v hv
      exact hroot _ (Or.inr ⟨v, _, hv, hb⟩)
    · have hn : ∀ v, (callS Γ F fn args base x kv).ρ v ≠ d.root := fun v he => hρ ⟨v, he⟩
      obtain ⟨Er, hEr, _⟩ := h.sOK.Φwf y E hy hg.1 hg.2 d.root (List.mem_map_of_mem hd) hn
      exact hroot _ (Or.inl ⟨hn, Er, hEr⟩)
  · have hfx : ¬ E.fixed := by
      rintro (hm | ⟨b, hm, _⟩)
      · exact hg ⟨h.sOK.Φrb y E hy hm, Or.inr hm⟩
      · exact h.sOK.Φio y E b hy hm
    have hil : E.ty = .int ∨ E.live = false := by
      cases hl : E.live
      · exact Or.inr rfl
      · left
        by_cases ht : E.ty = .int
        · exact ht
        · exact absurd ⟨hl, Or.inl ht⟩ hg
    by_cases hdk : E.dbind = true ∧ E.mode.ownSlot = true ∧ E.ty ≠ .int
    · -- a binding `letd` made: what it views in memory (`Φdb`), nothing by name
      have hdead : E.live = false := by
        rcases hil with hi | hi
        · exact absurd hi hdk.2.2
        · exact hi
      have hnm := h.sOK.Φdn y E hy hdead d hd
      rcases h.sOK.Φdb y E hy hdk.1 hdk.2.1 (Or.inl hdk.2.2) d hd hnm with ⟨v, bh, hv, hb⟩ | ⟨hn, Er, hEr, _⟩
      · exact hroot _ (Or.inr ⟨v, bh, hv, hb⟩)
      · exact hroot _ (Or.inl ⟨hn, Er, hEr⟩)
    · rw [h.sOK.Φclean y E hy hfx hil hdk] at hd; cases hd

/-- AGORA-1528: an argument a call writes back: a live borrow of another
    binding, at a part parameter. -/
theorem bkA (h : CallH P Γ F x fn args base kv) {p : Nat} (hp : p ∈ fn.thruBk) :
    ∃ t Ea Er, fn.params[p]? = some (.inp, t) ∧ p < fn.params.length ∧ p ∈ fn.thruOn ∧
      Γ (args.getD p 0) = some Ea ∧ Ea.live = true ∧ Ea.mode = .bor ∧ Ea.ty = t ∧ t.holdsView = false ∧
      args.getD p 0 ∉ F ∧ Γ (argRootOf Γ (args.getD p 0)) = some Er ∧ Er.mode.isRoot = true ∧
      argRootOf Γ (args.getD p 0) ≠ args.getD p 0 := by
  have hon := (Fn.mem_thruBk.mp hp).1
  obtain ⟨t, ht⟩ := Fn.mem_thruOn hon
  obtain ⟨hlt, hget⟩ := List.getElem?_eq_some_iff.mp ht
  obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg p hlt
  rw [hget] at hok
  obtain ⟨hmb, hnF⟩ := h.back _ (List.mem_map.mpr ⟨p, hp, rfl⟩)
  have hm : Ea.mode = .bor := by rwa [show argE Γ (args.getD p 0) = Ea by unfold argE; rw [hEa]; rfl] at hmb
  obtain ⟨hthru, _⟩ := (h.thruCall.1 (List.ne_nil_of_mem hon)).1
  obtain ⟨t', ht', _, hv, _⟩ := hthru p (List.mem_filter.mp hon).1
  rw [ht] at ht'; cases ht'
  obtain ⟨_, Er, hEr, hrt, _⟩ := h.thru_facts (List.mem_map.mpr ⟨p, hon, rfl⟩)
  exact ⟨t, Ea, Er, ht, hlt, hon, hEa, hl, hm, hok, hv, hnF, hEr, hrt,
    fun he => by rw [he, hEa] at hEr; cases hEr; rw [hm] at hrt; cases hrt⟩

/-- ... the callee has no name for it. -/
theorem bk_out (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) :
    ∀ w, keptRen fn args base kv w ≠ a := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨t, Ea, Er, hpt, hlt, hon, hEa, _⟩ := h.bkA hp
  intro w hw
  rcases h.kren_dom hw (h.domlt _ _ hEa) with ⟨b, t', hwp, hwe⟩ | ⟨j, u, hk, _⟩
  · obtain ⟨hwl, hwg⟩ := List.getElem?_eq_some_iff.mp hwp
    have := h.moving hwl hlt (by rw [hwg]; rfl) hwe.symm
    subst this; rw [hpt] at hwp; cases hwp
  · rw [h.kv_none (List.ne_nil_of_mem hon)] at hk; cases hk

/-- ... and it is a borrow in the frame, no root. -/
theorem bk_not_root (h : CallH P Γ F x fn args base kv) {r : Var} {Er : Entry}
    (hEr : (callS Γ F fn args base x kv).Φ r = some Er) (hro : Er.mode.isRoot = true) : r ∉ fn.bkArgs args := by
  intro ha
  have hout := h.bk_out ha
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨t, Ea, _, _, _, _, hEa, _, hm, _⟩ := h.bkA hp
  obtain ⟨E, hE, _, hmE⟩ := h.frame_ty hEa hout
  rw [hEr] at hE; cases hE
  rw [hmE, hm] at hro; cases hro

theorem notRen_z (_h : CallH P Γ F x fn args base kv) {r : Var} (hout : ∀ w, keptRen fn args base kv w ≠ r)
    (hbk : r ∉ fn.bkArgs args) (hlt : r < base) : r ∈ zOf fn args base := by
  simp only [zOf, List.mem_filter, List.mem_range, Bool.not_eq_eq_eq_not, Bool.not_true,
    List.contains_eq_mem, decide_eq_false_iff_not]
  refine ⟨hlt, fun hm => ?_⟩
  replace hm := (List.mem_append.mp hm).resolve_right hbk
  unfold inoutArgs at hm
  obtain ⟨w, hw, rfl⟩ := List.mem_map.mp hm
  obtain ⟨hwr, hwi⟩ := List.mem_filter.mp hw
  split at hwi
  · rename_i b t hwp
    exact hout w (by rw [keptRen_param (lt_of_get hwp)]; unfold callRen; rw [hwp])
  · cases hwi

/-- What an `in` parameter's entry borrows or reads by name is lent out for
    the call: no closure handed to it may change it (§2.11). -/
theorem pe_Fc (h : CallH P Γ F x fn args base kv) (j : Nat) (hjt : fn.thruOn.contains j = false) :
    ∀ d ∈ (callPe Γ fn.params args j).vdeps, d.kind.bound = .none → d.root ∉ thruW Γ fn args →
      d.root ∈ F ++ zN Γ fn args base := by
  intro d hd hb hwt
  -- a reader is of the frame: a symbolic name's image changes its binding
  have hfr : (∀ w, keptRen fn args base kv w ≠ d.root) ∧
      ∃ Er, (callS Γ F fn args base x kv).Φ d.root = some Er ∧ Er.mode.isRoot = true := by
    rcases RSetup.pe_dep h.sOK (by rw [(h.pe_not hjt)]; exact hd) with hfr | ⟨hs, _⟩
    · exact hfr
    · obtain ⟨_, b, _, rfl, _, _, hbn, _⟩ := RSetup.sym_ren h.sOK hs
      exact absurd hb hbn
  obtain ⟨hout, Er, hEr, hro⟩ := hfr
  refine List.mem_append_right _ (mem_zN.mpr ⟨h.notRen_z hout (h.bk_not_root hEr hro) (h.frame_lt hEr), ?_, hwt⟩)
  show d.root ∉ roots (mutNames Γ args)
  intro hm
  obtain ⟨dm, hdm, hr⟩ := List.mem_map.mp hm
  obtain ⟨_, _, _, hna, hoth, _⟩ := h.nfree dm hdm
  obtain ⟨Ea, hvp, hEa, _, hni, hc, _⟩ := h.pe_vdeps j hd
  have hmem : args.getD j 0 ∈ args := by simp [List.getD, show j < args.length from h.len ▸ hvp]
  have hae' : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
  rcases hc with ⟨he, _, _⟩ | ⟨d0, hdv, rfl⟩
  · rcases hna with hna | ⟨i, t, hai, hpi⟩
    · exact hna (by rw [hr, he]; exact hmem)
    · -- `dm` changes an `inout` argument, which the callee can name
      have hai' : args.getD i 0 = dm.root := by simp [List.getD_eq_getElem?_getD, hai]
      exact hout i (by rw [keptRen_param (lt_of_get hpi)]; simp only [callRen, hpi]; rw [hai', hr, he])
  · have := hoth _ hmem (Or.inl (by rw [hae']; exact hni)) d0 (by rw [hae']; exact hdv) hr.symm
    simp only [Dep.coarse_kind, Kind.coarse_bound] at hb
    rw [hb] at this
    exact (by simpa using (List.mem_filter.mp hdm).2 : dm.kind.bound ≠ .none) this.symm

/-- AGORA-937 (3d, route U): what a lent parameter, lifted, holds of a root
    the callee changes inside is a held anchor (`HeldAnch`): a view of a
    `Vec` it holds, of a root that is none of the body's killable names and
    whose elements hold no views (`CallThruOK`). -/
theorem held_anch (h : CallH P Γ F x fn args base kv) {k : Nat} {t : Ty}
    (hk : fn.params[k]? = some (.inp, t)) {E0 : Entry}
    (hci : (callS Γ F fn args base x kv).canon (sigCtx fn) ((callS Γ F fn args base x kv).ρ k) = some E0)
    (hc : CallThruOK P Γ F fn args) {d : Dep} (hd : d ∈ E0.vdeps) (hwR : d.root ∈ callR Γ args) :
    HeldAnch E0 d ∧ d.root ∉ (fn.body.rename (callRen fn.params args base)).killVars ∧
      ∃ Er, (callS Γ F fn args base x kv).canon (sigCtx fn) d.root = some Er ∧ Er.ty.holdsView = false := by
  have hton : fn.thruOn = [] := hc.2.2.2.2.2.2
  have hkl : k < fn.params.length := lt_of_get hk
  have hpk : fn.params[k] = (.inp, t) := by simpa [List.getElem?_eq_getElem hkl] using hk
  rw [h.canon_param hk] at hci
  cases hci
  obtain ⟨-, -, hnr, -, -, hw, -⟩ := hc
  obtain ⟨hna, hkind, hpath, hvec, -, -, -, ⟨Er, tw, hEr, -, -, hty, hhv⟩⟩ := hw d.root hwR
  have hak : args.getD k 0 ∈ args := by simp [List.getD, show k < args.length from h.len ▸ hkl]
  -- what the parameter lifts to: its argument's path, and what it holds
  have hlp : ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).path =
      (callPe Γ fn.params args k).path := by simp [RSetup.liftE, paramE, callS, thruPe_nil hton]
  obtain ⟨Ea, hEa, -, hok, -⟩ := h.arg k hkl
  have hae : argE Γ (args.getD k 0) = Ea := by unfold argE; rw [hEa]; rfl
  have hEat : Ea.ty = t := by rw [hpk] at hok; exact hok
  have hlt : ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).ty = t := by
    have : ((callS Γ F fn args base x kv).pe k).ty = t := by
      rw [(h.pe_eq hton)]; show (callPe Γ fn.params args k).ty = t
      unfold callPe; rw [hk]; simp only
      split
      · rename_i hi; rw [hae, hEat] at hi; rw [hi]
      · rw [hae, hEat]
    simpa [RSetup.liftE, paramE] using this
  -- the argument's path does not reach `w`
  have hnp : ∀ e ∈ (callPe Γ fn.params args k).path, e.root ≠ d.root := by
    intro e he
    unfold callPe at he; rw [hk] at he
    simp only at he
    split at he
    · cases he
    · obtain ⟨e1, he1, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ he)
      show e1.root ≠ d.root
      unfold derive at he1
      split at he1
      · simp only [List.mem_singleton] at he1; subst he1
        exact fun e => hna (e ▸ hak)
      · obtain ⟨e0, he0, rfl⟩ := List.mem_map.mp he1
        exact hpath _ hak e0 he0
  have hkd : ∀ d' ∈ Ea.held, d'.root = d.root → d'.kind = .view ∨ d'.kind = .self :=
    fun d' hd' hr => hkind _ hak d' (by
      rw [hae]; unfold Entry.vdeps; exact List.mem_append_right _ hd') hr
  have hmode : ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).mode = .rootb := by
    simp [RSetup.liftE, paramE, callS]; exact h.sOK.pe_rb k
  -- `d` is held, not on the path
  have hdp : d ∉ ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).path :=
    fun hdp => hnp d (hlp ▸ hdp) rfl
  have hσk : (callS Γ F fn args base x kv).σ (fn.nvars + k) =
      (if Ea.ty = .int then [] else coarseMem Ea.held) := by
    have hc : fn.nvars ≤ fn.nvars + k ∧ fn.nvars + k < fn.nvars + fn.params.length :=
      ⟨Nat.le_add_right _ _, Nat.add_lt_add_left hkl _⟩
    simp only [callS, hc, and_self, ↓reduceIte, hton, List.contains_nil, Bool.false_eq_true]
    rw [Nat.add_sub_cancel_left, hae]
  -- a view of `w` the parameter holds is one its argument holds in memory
  have hdh : d ∈ (if regioned (.inp, t) = true then ((callS Γ F fn args base x kv).σ (fn.nvars + k)).map
        (fun e => (⟨e.root, A2.comp e.kind .self⟩ : Dep)) else []) ∧ regioned (.inp, t) = true ∧
      Ea.ty ≠ .int ∧ d ∈ memDeps Ea.held := by
    have hd2 : d ∈ (if regioned (.inp, t) = true then ((callS Γ F fn args base x kv).σ (fn.nvars + k)).map
        (fun e => (⟨e.root, A2.comp e.kind .self⟩ : Dep)) else []) ++
        (if (regioned (.inp, t) && PMode.isInp .inp) = true then nameDeps ((callS Γ F fn args base x kv).pe k).held
          else ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).held) := by
      unfold Entry.vdeps at hd
      simp only [hmode, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte] at hd
      rcases List.mem_append.mp hd with hd | hd
      · exact absurd hd hdp
      · exact hd
    -- what the argument holds at `w` is a view or a handle, so no name
    have hnn : ∀ d' ∈ Ea.held, d'.root = d.root → d'.kind.isName = false := fun d' hd' hr => by
      rcases hkd d' hd' hr with h' | h' <;> rw [h'] <;> rfl
    -- (AGORA-374: the parameter holds its argument's dependencies coarsened,
    -- and one at `w` is a view or a handle, its own coarse image)
    have hcw : ∀ e0 ∈ Ea.held, e0.root = d.root → e0.coarse = e0 := fun e0 he0 hr =>
      Dep.coarse_eq (by rcases hkd e0 he0 hr with h' | h' <;> rw [h'] <;> rfl)
    have hpeh : ∀ e ∈ ((callS Γ F fn args base x kv).pe k).held, e.root = d.root → e ∈ Ea.held := by
      intro e he hr
      rw [(h.pe_eq hton)] at he
      unfold callPe at he; rw [hk] at he; simp only at he
      split at he
      · cases he
      · rw [hae] at he
        obtain ⟨e0, he0, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ he)
        rw [hcw e0 he0 hr]; exact he0
    rcases List.mem_append.mp hd2 with hd2 | hd2
    · cases hreg : regioned (.inp, t)
      · rw [hreg] at hd2; cases hd2
      · rw [hreg] at hd2; simp only [↓reduceIte] at hd2; rw [hσk] at hd2
        obtain ⟨e, he, rfl⟩ := List.mem_map.mp hd2
        split at he
        · cases he
        · rename_i hint
          simp only [↓reduceIte]; rw [hσk]; simp only [hint, ↓reduceIte]
          refine ⟨List.mem_map_of_mem he, trivial, hint, ?_⟩
          rw [comp_self_r]
          obtain ⟨e0, he0, rfl⟩ := mem_coarseMem.mp he
          rw [hcw e0 (List.mem_filter.mp he0).1 rfl]; exact he0
    · exfalso
      cases hreg : regioned (.inp, t)
      · -- no region: the parameter holds its argument's dependencies, and
        -- an argument to a parameter with no region holds no memory
        rw [hreg] at hd2
        simp only [Bool.false_and, Bool.false_eq_true, ↓reduceIte] at hd2
        have hlh : ((callS Γ F fn args base x kv).liftE k (paramE fn.params (.inp, t))).held =
            (callPe Γ fn.params args k).held := by
          have hpe : (callS Γ F fn args base x kv).pe k = callPe Γ fn.params args k := by rw [(h.pe_eq hton)]
          have hpr : (callS Γ F fn args base x kv).peReg k = regioned (PMode.inp, t) := by simp [callS, hk]
          have hE : memDeps (paramE fn.params (.inp, t)).held = [] := by
            simp only [paramE]; split
            · exact List.filter_eq_nil_iff.mpr fun d hd => by
                obtain ⟨w, b, t', rfl, _⟩ := mem_symNames' hd; simp [Kind.isName]
            · rfl
          have hE' : memDeps (if t.hasFn = true then symNames fn.params else []) = [] := by
            simpa [paramE] using hE
          simp [RSetup.liftE, paramE, hE', rds, hpe, hpr, hreg]
        have hdpe : d ∈ (callPe Γ fn.params args k).held := hlh ▸ hd2
        have hd3 := hpeh d (by rw [(h.pe_eq hton)]; exact hdpe) rfl
        rcases hnr k hkl (by rw [hpk]; exact hreg) with hi | hm
        · unfold callPe at hdpe; rw [hk] at hdpe; simp only at hdpe
          rw [hi] at hdpe; simp at hdpe
        · rw [hae] at hm
          have : d ∈ memDeps Ea.held := List.mem_filter.mpr ⟨hd3, by simp [hnn d hd3 rfl]⟩
          rw [hm] at this; cases this
      · rw [hreg] at hd2
        simp only [PMode.isInp, Bool.and_true, ↓reduceIte] at hd2
        have hd3 := hpeh d (List.mem_filter.mp hd2).1 rfl
        have := (List.mem_filter.mp hd2).2
        rw [hnn d hd3 rfl] at this; cases this
  obtain ⟨hdh, hreg, hint, hdm⟩ := hdh
  -- `w` is a frame binding, below the frame and no argument
  have hwΓ : (Γ d.root).isSome := by rw [← h.postdm.1 d.root, hEr]; rfl
  obtain ⟨Ew, hEw⟩ := Option.isSome_iff_exists.mp hwΓ
  have hwb : d.root < base := h.domlt _ _ hEw
  have hnρc : ∀ v, callRen fn.params args base v ≠ d.root := by
    intro v hv
    rcases callRen_mem fn.params args base v with hge | hio
    · rw [hv] at hge; exact absurd hge (Nat.not_le.mpr hwb)
    · rw [hv] at hio; exact hna (inoutArgs_sub _ _ h.len _ hio)
  have hnρ : ∀ v, keptRen fn args base kv v ≠ d.root := by
    intro v hv
    rcases keptRen_cases fn args base kv v with ⟨_, hkr⟩ | ⟨j, u, sv, hkv, _, hkr⟩
    · rw [hkr] at hv; exact hnρc v hv
    · rw [hkr] at hv; exact h.kept_notCallR hkv (hv ▸ hwR)
  refine ⟨⟨hdp, List.mem_append_left _ hdh, ?_, ?_⟩, fun hkv => ?_, ?_⟩
  · obtain ⟨tv, htv⟩ := hvec k hkl (by rw [hpk]) (by
      rw [hae]; exact List.mem_map_of_mem hdm)
    rw [hpk] at htv
    exact ⟨tv, by rw [hlt]; exact htv⟩
  · exact hkd d (List.mem_filter.mp hdm).1 rfl
  · rw [Stmt.killVars_rename] at hkv
    obtain ⟨v, -, hv⟩ := List.mem_map.mp hkv
    exact hnρc v hv
  · have hxw : d.root ≠ x := fun e => by rw [e, h.fresh] at hEw; cases hEw
    refine ⟨Er.clean, ?_, by rw [clean_ty, hty]; exact hhv.1⟩
    rw [RSetup.canon_frame _ hnρ]
    simp [callS, hnρ, setE, upd_ne _ _ hxw, hEr]

theorem wrapCond (h : CallH P Γ F x fn args base kv) :
    ∀ k p, fn.wps[k]? = some p →
      WrapCond ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) (F ++ zNk Γ fn args base kv) base
        (callS Γ F fn args base x kv).pe (fn.inB args base).killVars (0 + k) p := by
  intro k p hkw
  rw [Nat.zero_add]
  -- AGORA-1316: a `thru` parameter's slot, a plain scope of a borrow
  by_cases hkt : k ∈ fn.thruOn
  · obtain ⟨t, hpt⟩ := Fn.mem_thruOn hkt
    rw [Fn.wps_thru hkt hpt] at hkw; cases hkw
    have hkv := h.kv_none (fun he => by rw [he] at hkt; cases hkt)
    subst hkv
    have hkl : k < fn.params.length := lt_of_get hpt
    have hρ : (callS Γ F fn args base x none).ρ k = base + k := by
      rw [h.ρ_le (Nat.le_of_lt hkl)]; unfold callRen; rw [hpt]
    obtain ⟨E, hE, hm, -⟩ := h.canonT_thru hkt hpt
    refine ⟨⟨E, ?_, by rw [hm]; simp⟩, ?_⟩
    · rw [← hρ]; exact hE
    · have := h.sOK.Fcout k; rwa [hρ] at this
  have hk : fn.params[k]? = some p := by rw [← Fn.wps_not hkt]; exact hkw
  have hc' : fn.thruOn.contains k = false := by simpa [List.contains_eq_mem] using hkt
  -- the slot is no `thru` parameter's
  have hoff : ∀ q ∈ fn.thruOn, (callS Γ F fn args base x kv).ρ q ≠ base + k := fun q hq he => by
    obtain ⟨tq, hqt⟩ := Fn.mem_thruOn hq
    have hql : q < fn.params.length := lt_of_get hqt
    rw [h.ρ_le (Nat.le_of_lt hql)] at he; unfold callRen at he; rw [hqt] at he
    have : q = k := Nat.add_left_cancel (show base + q = base + k from he)
    subst this; exact hkt hq
  have hcs : ∀ y, base ≤ y → (∀ q ∈ fn.thruOn, (callS Γ F fn args base x kv).ρ q ≠ y) →
      (callS Γ F fn args base x kv).canon (sigOfT fn kv) y =
      (callS Γ F fn args base x kv).canon (sigCtx fn) y := fun y hy hq => by
    rw [h.canon_sigOfT (h.ge_notKept hy), h.canonT_off hq]
  obtain ⟨pm, t⟩ := p
  have hρ : (∀ b' t', (pm, t) ≠ (.inout b', t')) → callRen fn.params args base k = base + k := by
    intro hne
    unfold callRen; rw [hk]
    cases pm with
    | inout b => exact absurd rfl (hne b t)
    | _ => rfl
  have hkl : k ≤ fn.params.length := Nat.le_of_lt (lt_of_get hk)
  have hcR : (∀ b' t', (pm, t) ≠ (.inout b', t')) →
      (callS Γ F fn args base x kv).canon (sigOfT fn kv) (base + k) =
        some ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE k
          (regionP fn k (paramE fn.params (pm, t))))) := by
    intro hne
    rw [hcs _ (Nat.le_add_right _ _) hoff, ← hρ hne, ← h.ρ_le hkl]
    exact h.canon_sigR (sigCtx_of hk) hkl
  have hc : (∀ b' t', (pm, t) ≠ (.inout b', t')) → regioned (pm, t) = false →
      (callS Γ F fn args base x kv).canon (sigOfT fn kv) (base + k) =
        some ((callS Γ F fn args base x kv).liftE k (paramE fn.params (pm, t))) := by
    intro hne hpl
    rw [hcs _ (Nat.le_add_right _ _) hoff, ← hρ hne, ← h.ρ_le hkl]
    exact h.canon_sig (sigCtx_of_plain hk hpl) hkl (fun hvl => by rw [get_of hk]; exact hpl)
  have hF : (∀ b' t', (pm, t) ≠ (.inout b', t')) → base + k ∉ F ++ zNk Γ fn args base kv := by
    intro hne
    have := h.sOK.Fcout k
    change keptRen fn args base kv k ∉ F ++ zNk Γ fn args base kv at this
    rwa [keptRen_param (lt_of_get hk), hρ hne] at this
  cases pm with
  | inp =>
    have hne : ∀ b' t', (PMode.inp, t) ≠ (.inout b', t') := fun _ _ h => by cases h
    -- AGORA-937 (3d): regioned or not, a lent parameter lifts to its argument's entry:
    -- its region stands for the argument's memory, then come the argument's names
    obtain ⟨E0, hci0, hm0, hl0, hvd0⟩ := h.canon_inp hk hkt
    have hci : (callS Γ F fn args base x kv).canon (sigOfT fn kv) (base + k) = some E0 := by
      rw [hcs _ (Nat.le_add_right _ _) hoff, ← hρ hne, ← h.ρ_le hkl]; exact hci0
    refine ⟨_, hci, hm0, hl0, ?_, hF hne, by rw [h.pe_not hc']; exact hvd0⟩
    intro d hd hb
    have hd' : d ∈ (callPe Γ fn.params args k).vdeps := by
      have hpv : (callPe Γ fn.params args k).vdeps =
          (callPe Γ fn.params args k).path ++ (callPe Γ fn.params args k).held := by
        unfold Entry.vdeps; rw [show (callPe Γ fn.params args k).mode = .rootb from by rw [← h.pe_not hc']; exact h.sOK.pe_rb k]; rfl
      rw [hpv, ← hvd0]; simpa [Entry.vdeps, hm0, Mode.ownSlot] using hd
    by_cases hwt : d.root ∈ thruW Γ fn args
    · -- route U: the body changes through a borrow and the call passes views
      by_cases hta : d.root ∈ thruArgsL Γ fn args
      · exact absurd hta (h.pe_notT hc' hd')
      have hwt' : d.root ∈ (if fn.body.hasThru && fn.thruOn.isEmpty then callR Γ args else []) := by
        unfold thruW at hwt; rcases List.mem_append.mp hwt with h' | h'
        · exact h'
        · exact absurd h' hta
      obtain ⟨hht, hton0, hwR⟩ : fn.body.hasThru = true ∧ fn.thruOn = [] ∧ d.root ∈ callR Γ args := by
        split at hwt'
        · rename_i hb
          rw [Bool.and_eq_true, List.isEmpty_iff] at hb; exact ⟨hb.1, hb.2, hwt'⟩
        · cases hwt'
      rcases h.thru (Or.inl hht) with hR | hc | hne
      · rw [hR] at hwR; cases hwR
      rotate_left
      · exact absurd hton0 hne
      · obtain ⟨h1, h2, Er, hEr, hv⟩ := h.held_anch hk hci0 hc hd hwR
        have hton : fn.thruOn = [] := hc.2.2.2.2.2.2
        exact Or.inr ⟨h1, by rw [Fn.inB_nil hton]; exact h2, Er, by
          rw [sigOfT_nil hton, h.canon_sigOf (fun _ _ _ hkv he => h.kept_notCallR hkv (he ▸ hwR))]; exact hEr, hv⟩
    · exact Or.inl (mem_Fc_zNk (h.pe_Fc k (by simpa [List.contains_eq_mem] using hkt) d hd' hb hwt) (fun _ _ _ hkv => h.pe_notKept hd' hkv))
  | sink =>
    have hne : ∀ b' t', (PMode.sink, t) ≠ (.inout b', t') := fun _ _ h => by cases h
    exact ⟨⟨_, hcR hne, by simp [RSetup.liftE, paramE, liftMode]⟩, hF hne⟩
  | inout b => trivial

/-- The inside of the call is well-typed, given what its parameters' exits
    leave (`hfin`). -/
theorem pe_vd (j : Nat) : (callPe Γ fn.params args j).vdeps =
    (callPe Γ fn.params args j).path ++ (callPe Γ fn.params args j).held := by
  have hm : (callPe Γ fn.params args j).mode = .rootb := by
    unfold callPe; split
    · split <;> rfl
    · rfl
  unfold Entry.vdeps; rw [hm]; rfl

/-- What an `in` parameter depends on lies in the caller's context. -/
theorem pe_q (h : CallH P Γ F x fn args base kv) (j : Nat) :
    ∀ d ∈ (callPe Γ fn.params args j).path ++ (callPe Γ fn.params args j).held,
      d.root < base ∧ (Γ d.root).isSome := by
  intro d hd
  refine ⟨h.pe_lt j d hd, ?_⟩
  obtain ⟨Ea, _, hEa, hl, hni, hc, _⟩ := h.pe_vdeps j (by rw [pe_vd]; exact hd)
  rcases hc with ⟨he, _, _⟩ | ⟨d0, hdv, rfl⟩
  · rw [he, hEa]; rfl
  · obtain ⟨Er, hEr, _⟩ := h.wf _ Ea hEa hl (Or.inl hni) d0.root (List.mem_map_of_mem hdv)
    show (Γ d0.root).isSome = true
    rw [hEr]; rfl


/-- AGORA-1316: the setting's view of a borrowed parameter (`callS`'s `pe`):
    `callPe`'s, but the view of nothing at a `thru` parameter. -/
theorem peS_vd (h : CallH P Γ F x fn args base kv) (j : Nat) :
    ((callS Γ F fn args base x kv).pe j).vdeps =
      ((callS Γ F fn args base x kv).pe j).path ++ ((callS Γ F fn args base x kv).pe j).held := by
  unfold Entry.vdeps; rw [h.sOK.pe_rb j]; rfl

theorem peS_lt (h : CallH P Γ F x fn args base kv) (j : Nat) :
    ∀ d ∈ ((callS Γ F fn args base x kv).pe j).path ++ ((callS Γ F fn args base x kv).pe j).held, d.root < base := by
  cases hc : fn.thruOn.contains j
  · rw [h.pe_not hc]; exact h.pe_lt j
  · rw [h.pe_thru hc]; simp

theorem peS_q (h : CallH P Γ F x fn args base kv) (j : Nat) :
    ∀ d ∈ ((callS Γ F fn args base x kv).pe j).path ++ ((callS Γ F fn args base x kv).pe j).held,
      d.root < base ∧ (Γ d.root).isSome := by
  cases hc : fn.thruOn.contains j
  · rw [h.pe_not hc]; exact h.pe_q j
  · rw [h.pe_thru hc]; simp
/-- Every borrowed parameter where the call places the callee depends on
    the caller's context only. -/
theorem canon_rbq (h : CallH P Γ F x fn args base kv) {Δa : Ctx} (habΔ : (callS Γ F fn args base x kv).AbsOK Δa) :
    RbQ (fun r => r < base ∧ (Γ r).isSome) ((callS Γ F fn args base x kv).canon Δa) := by
  intro p E hp hm d hd
  rcases RSetup.canon_cases_sub h.sOK Δa p with ⟨v, rfl, _, hc⟩ | ⟨v, rfl, _, hc⟩ | ⟨_, hc⟩
  · rw [hc] at hp
    cases hE : Δa v with
    | none => rw [hE] at hp; cases hp
    | some E0 =>
      rw [hE] at hp; simp only [Option.map_some, Option.some.injEq, Function.comp] at hp; subst hp
      rw [RSetup.subE_mode] at hm
      have hrb : E0.mode = .rootb := (RSetup.liftE_rootb h.sOK).mp hm
      -- AGORA-937 (3d): the argument's (the caller's), or its region's: the argument's roots
      rw [RSetup.subE_vdeps] at hd
      obtain ⟨e, he, hde⟩ := List.mem_flatMap.mp hd
      rcases RSetup.liftE_rootb_dep h.sOK habΔ hE hrb he with he | ⟨u, rfl, hreg, _⟩
      · -- the argument's own: the frame's, or a symbolic name, kept by the substitution
        -- (a `thru` parameter's view is of nothing, AGORA-1316)
        cases hcv : fn.thruOn.contains v
        case true => rw [h.pe_thru hcv] at he; simp [Entry.vdeps] at he
        have hq := h.pe_q v e (by rw [← pe_vd]; rw [h.pe_not hcv] at he; exact he)
        have hkeep : (callS Γ F fn args base x kv).subD e = [e] := by
          rcases RSetup.pe_dep h.sOK he with ⟨hout, _⟩ | ⟨hs, _⟩
          · exact (callS Γ F fn args base x kv).subD_frameRoot hout
          · obtain ⟨d0, hd0, rfl⟩ := RSetup.mem_rds.mp hs
            exact (callS Γ F fn args base x kv).subD_keep h.sOK (Or.inr ⟨d0.root, rfl, h.isPi_sym d0 hd0⟩)
        rw [hkeep, List.mem_singleton] at hde; subst hde; exact hq
      · -- its region: what the argument holds in memory, the caller's roots
        rcases (callS Γ F fn args base x kv).mem_subD hde with rfl | ⟨w, _, _, hσ⟩
        · have hp := (callS Γ F fn args base x kv).subD_kept h.sOK hde rfl
          rw [habΔ.2.2.2.2.2, hreg] at hp; simp [callS] at hp
        · rcases List.mem_append.mp (RSetup.mem_allKinds (hσ.sub h.sOK)) with hR | hT
          · obtain ⟨_, Er, hEr, _⟩ := h.R_facts hR
            exact ⟨h.domlt _ _ hEr, by rw [hEr]; rfl⟩
          · -- (AGORA-1316: or a `thru` argument, the caller's root)
            obtain ⟨_, Ea, hEa, _⟩ := h.thru_facts hT
            exact ⟨h.domlt _ _ hEa, by rw [hEa]; rfl⟩
  · rw [hc] at hp; cases hp
  · rw [hc] at hp
    have hl := h.sOK.Φrb p E hp hm
    obtain ⟨E0, h0, hl0, _, hm0, hvd⟩ := h.frame_src hp hl
    rw [(hvd (Or.inr hm)).1] at hd
    obtain ⟨Er, hEr, _⟩ := h.wf p E0 h0 hl0 (Or.inr (by rw [← hm0]; exact hm)) d.root
      (List.mem_map_of_mem hd)
    exact ⟨h.domlt _ _ hEr, by rw [hEr]; rfl⟩

/-- AGORA-1316: what the exits make of an entry that depends on no `thru`
    parameter's slot is what they made before: a `thru` slot ends as a plain
    scope, the others as they did. -/
theorem rrL_wps (h : CallH P Γ F x fn args base kv) {L : List Dep}
    (hL : ∀ d ∈ L, ∀ p ∈ fn.thruOn, d.root ≠ base + p) :
    rrL fn.wps base 0 (callS Γ F fn args base x kv).pe L = rrL fn.params base 0 (callPe Γ fn.params args) L := by
  unfold Fn.wps
  refine rrL_mapIdx (X := fn.thruOn) h.pe_lt fn.params _ 0 L (fun j p => ?_) hL
  obtain ⟨pm, t⟩ := p
  cases hc : fn.thruOn.contains j
  · left
    refine ⟨by cases pm <;> simp, fun t' _ => by rw [Nat.zero_add]; exact h.pe_not hc⟩
  · cases pm with
    | inp => exact Or.inr ⟨t, rfl, by simp, by simpa [List.contains_eq_mem] using hc⟩
    | sink => exact Or.inl ⟨rfl, fun _ h => by cases h⟩
    | inout b => exact Or.inl ⟨rfl, fun _ h => by cases h⟩

theorem rrE_wps (h : CallH P Γ F x fn args base kv) {E : Entry}
    (hE : ∀ d ∈ E.path ++ E.held, ∀ p ∈ fn.thruOn, d.root ≠ base + p) :
    rrE fn.wps base 0 (callS Γ F fn args base x kv).pe E = rrE fn.params base 0 (callPe Γ fn.params args) E := by
  unfold rrE
  rw [h.rrL_wps (fun d hd => hE d (List.mem_append_left _ hd)),
    h.rrL_wps (fun d hd => hE d (List.mem_append_right _ hd))]

/-- A2-drop.2: inside a call, a binding that may run a destructor is the
    frame's, and depends only on the frame: the callee's own end with none
    (`FnOK`), and a borrowed parameter runs none. -/
theorem canon_dtq (h : CallH P Γ F x fn args base kv) {Δa : Ctx}
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false) :
    DtQ (fun r => r < base ∧ (Γ r).isSome) ((callS Γ F fn args base x kv).canon Δa) := by
  intro p E hp hd hos hg d hdd hnm
  rcases RSetup.canon_cases_sub h.sOK Δa p with ⟨v, rfl, _, hc⟩ | ⟨v, rfl, _, hc⟩ | ⟨_, hc⟩
  · rw [hc] at hp
    cases hE : Δa v with
    | none => rw [hE] at hp; cases hp
    | some E0 =>
      rw [hE] at hp; simp only [Option.map_some, Option.some.injEq, Function.comp] at hp; subst hp
      exfalso
      rw [RSetup.subE_dtor] at hd
      by_cases hrb : E0.mode = .rootb
      · have := h.sOK.pe_dtor v
        simp only [RSetup.liftE, hrb, ↓reduceIte] at hd; rw [this] at hd; cases hd
      · simp only [RSetup.liftE, hrb, ↓reduceIte] at hd; rw [hΔd v E0 hE] at hd; cases hd
  · rw [hc] at hp; cases hp
  · -- a frame binding: armed after the call, it was before, viewing no more
    rw [hc] at hp
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hp
    rw [Entry.clean_dtor] at hd
    by_cases hyx : p = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; simp [callX] at hd
    · simp only [setE, upd_ne _ _ hyx] at h1
      rw [clean_mode] at hos; rw [clean_ty, clean_mode] at hg
      replace hdd := Entry.clean_vdeps_sub hdd
      obtain ⟨E0, h0, hd0, hm0, ht0, hs0⟩ := h.post_armed h1 hd
      obtain ⟨Er, hEr, _⟩ := h.wf.dtor p E0 h0 (h.wf.arm p E0 h0 hd0) (by rw [← hm0]; exact hos)
        (by rw [← ht0, ← hm0]; exact hg) d (hs0 d hdd hnm) hnm
      exact ⟨h.domlt _ _ hEr, by rw [hEr]; rfl⟩

/-- A2-drop.2: the callee's body ends with no binding `letd` made of its
    own, and the frame's view only what the caller had bound. -/
theorem canon_dbq (h : CallH P Γ F x fn args base kv) {Δa : Ctx}
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False) :
    DbQ (fun r => r < base ∧ (Γ r).isSome) ((callS Γ F fn args base x kv).canon Δa) := by
  intro p E hp hd hos hg d hdd hnm
  rcases RSetup.canon_cases_sub h.sOK Δa p with ⟨v, rfl, _, hc⟩ | ⟨v, rfl, _, hc⟩ | ⟨_, hc⟩
  · rw [hc] at hp
    cases hE : Δa v with
    | none => rw [hE] at hp; cases hp
    | some E0 =>
      rw [hE] at hp; simp only [Option.map_some, Option.some.injEq, Function.comp] at hp; subst hp
      exfalso
      rw [RSetup.subE_dbind] at hd; rw [RSetup.subE_mode] at hos
      simp only [RSetup.subE_ty, RSetup.subE_mode] at hg
      by_cases hrb : E0.mode = .rootb
      · rw [RSetup.liftE_dbind h.sOK, ite_eq_left hrb] at hd; cases hd
      · rw [RSetup.liftE_dbind h.sOK, ite_eq_right hrb] at hd
        refine hΔb v E0 hE hd ?_ ?_
        · rwa [RSetup.liftE_mode _ hrb, RSetup.liftMode_ownSlot] at hos
        · rcases hg with h' | h'
          · rw [RSetup.liftE_ty _ hrb] at h'; exact Or.inl h'
          · rw [RSetup.liftE_rootb h.sOK] at h'; exact absurd h' hrb
  · rw [hc] at hp; cases hp
  · -- a frame binding `letd` made: what it views is bound in the caller
    rw [hc] at hp
    obtain ⟨_, E1, h1, rfl⟩ := h.frame_some hp
    rw [Entry.clean_dbind] at hd
    rw [clean_mode] at hos; rw [clean_ty, clean_mode] at hg
    replace hdd := Entry.clean_vdeps_sub hdd
    by_cases hyx : p = x
    · subst hyx; simp only [setE, upd_same, Option.some.injEq] at h1; subst h1; simp [callX] at hd
    · simp only [setE, upd_ne _ _ hyx] at h1
      obtain ⟨Er, hEr, _⟩ := h.postwf.dtor p E1 h1 hd hos hg d hdd hnm
      have hs : (Γ d.root).isSome := by rw [← h.postdm.1 d.root, hEr]; rfl
      obtain ⟨E0, hE0⟩ := Option.isSome_iff_exists.mp hs
      exact ⟨h.domlt _ _ hE0, hs⟩

/-- What an `inout` parameter holds where the call places it: below the
    frame, or an `in` parameter's slot that is no `thru` one. -/
theorem inout_held (h : CallH P Γ F x fn args base kv) {i : Nat} {Ei : Entry} (hrb : Ei.mode ≠ .rootb)
    (hheld : ∀ d ∈ Ei.held, isOutRegion fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) :
    ∀ d ∈ (callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE i Ei) |>.held,
      d.root < base ∨ ∃ r, ∃ hr : r < fn.params.length, fn.params[r].1 = .inp ∧ r ∉ fn.thruOn ∧ d.root = base + r := by
  -- (AGORA-1316: an `inout` parameter holds no view of a `thru` one, `thruOK`)
  have hnt : ∀ r k0, (i, r, k0) ∈ fn.outHolds → r ∉ fn.thruOn := fun r k0 ho hr => by
    have hne : fn.thruOn ≠ [] := fun he => by rw [he] at hr; cases hr
    exact (h.thruCall.1 hne).1.2.1 _ ho (List.mem_filter.mp hr).1
  intro d hd
  have hRlt : ∀ r ∈ callR Γ args, r < base := fun r hr => by
    obtain ⟨_, Er, hEr, _⟩ := h.R_facts hr; exact h.domlt _ _ hEr
  simp only [RSetup.subE_held, RSetup.liftE, hrb, ↓reduceIte] at hd
  obtain ⟨d0, hd0, hdd⟩ := List.mem_flatMap.mp hd
  rcases (callS Γ F fn args base x kv).mem_subD hdd with rfl | ⟨w, _, _, e0, he0, he, _⟩
  · rcases List.mem_append.mp hd0 with hd0 | hd0
    · obtain ⟨⟨r, k0⟩, hrk, rfl⟩ := List.mem_map.mp hd0
      rcases hheld _ hrk with hreg | hout
      · have hnp' := RSetup.subD_kept h.sOK hdd rfl
        simp only [callS] at hnp'
        have hreg' := isOutRegion.reg hreg; simp only at hreg'; rw [hnp'] at hreg'; cases hreg'
      · obtain ⟨⟨hrl, hrm⟩, _⟩ := (h.fnok.2.2.2.2.2.2.2.2.2.1 _ hout)
        simp only [Dep.ren, callS]
        rw [keptRen_param hrl]
        rcases hrm with hrm | ⟨b', hrm⟩
        · right
          refine ⟨r, hrl, hrm, hnt r k0 hout, ?_⟩
          rcases callRen_cases fn.params args base r with ⟨b'', t'', hg, _⟩ | ⟨_, he⟩
          · rw [List.getElem?_eq_getElem hrl, Option.some.injEq] at hg; rw [hg] at hrm; cases hrm
          · exact he
        · left
          rcases callRen_cases fn.params args base r with ⟨_, _, _, he⟩ | ⟨hn, _⟩
          · rw [he]; exact h.argLt hrl
          · have hg : fn.params[r]? = some (.inout b', fn.params[r].2) := by
              rw [List.getElem?_eq_getElem hrl, ← hrm]
            exact absurd hg (hn b' fn.params[r].2)
    · left
      have hA : d ∈ (callS Γ F fn args base x kv).A := by
        unfold ownHeld at hd0; split at hd0
        · cases hd0
        · exact (callS Γ F fn args base x kv).heldA_sub Ei hd0
      rcases List.mem_append.mp hA with hA | hA
      · obtain ⟨d1, hd1, k1, _, rfl⟩ := mem_compAll.mp hA
        exact hRlt _ (h.sOK.Rd_sub d1 (h.sOK.Rf_sub d1 hd1)).1
      · obtain ⟨_, Er, hEr, _⟩ := h.N_root hA; exact h.domlt _ _ hEr
  · left
    rw [he]
    rcases List.mem_append.mp (RSetup.mem_allKinds (h.sOK.σ_sub w he0)) with hr | hr
    · exact hRlt _ hr
    · obtain ⟨_, Ea, hEa, _⟩ := h.thru_facts hr; exact h.domlt _ _ hEa

/-- AGORA-1100: **a call's `inout` arguments end owning and live**, at the
    end of its frozen body: the callee's body ends with each `inout`
    parameter live (`FnOK`), lifted to the caller's argument as an owner,
    and the exits of the parameters' frames end none of them, since none
    depends on a `sink` parameter's slot (what it holds is a region's, which
    the caller's arguments stand for, or a lendable parameter's: an `in`
    one's slot or an `inout` one's argument, `exitsP_live`). -/
theorem inout_end_live (h : CallH P Γ F x fn args base kv) {Δa : Ctx}
    (habΔ : (callS Γ F fn args base x kv).AbsOK Δa)
    (hio : ∀ i (hi : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δa i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isOutRegion fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = [])) :
    ∀ v ∈ inoutArgs fn.params args, ∃ E,
      exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe ((callS Γ F fn args base x kv).canon Δa) v = some E ∧
        E.mode.ownSlot = true ∧ E.live = true := by
  intro v hv
  obtain ⟨i, b, t, hpi, rfl⟩ := inoutArgs_mem hv
  obtain ⟨hil, hpi'⟩ := List.getElem?_eq_some_iff.mp hpi
  obtain ⟨Ei, hEi, hl, hheld, _⟩ := hio i hil b (by rw [hpi'])
  -- (AGORA-1316: an `inout` parameter holds no view of a `thru` one, `thruOK`)
  have hnt : ∀ r k0, (i, r, k0) ∈ fn.outHolds → r ∉ fn.thruOn := fun r k0 ho hr => by
    have hne : fn.thruOn ≠ [] := fun he => by rw [he] at hr; cases hr
    exact (h.thruCall.1 hne).1.2.1 _ ho (List.mem_filter.mp hr).1
  have hbnd : (callS Γ F fn args base x kv).bnd i = some (b, t.elem.holdsView) := by
    simp [callS, bndOf, hpi]
  obtain ⟨E2, hE2, hm2, _⟩ := habΔ.2.2.1 i _ hbnd
  rw [hEi] at hE2; cases hE2
  have hrb : Ei.mode ≠ .rootb := by rw [hm2]; simp
  have hnp := habΔ.notPi hEi (by rw [hm2]; simp)
  have hc := RSetup.canon_some h.sOK hEi hnp
  have hρ : (callS Γ F fn args base x kv).ρ i = args.getD i 0 := by
    show keptRen fn args base kv i = _
    rw [keptRen_param hil]
    rcases callRen_cases fn.params args base i with ⟨b', t', _, he⟩ | ⟨hn, _⟩
    · exact he
    · exact absurd hpi (hn b t)
  rw [hρ] at hc
  have hm0 : ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE i Ei)).mode = .own := by
    rw [RSetup.subE_mode, RSetup.liftE_mode _ hrb, hm2]; rfl
  have hl0 : ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE i Ei)).live = true := by
    rw [RSetup.subE_live, RSetup.liftE_live]; exact hl
  have hcl := h.inout_held hrb hheld
  have hS : ∀ d ∈ ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE i Ei)).held,
      ∀ k (hk : k < fn.wps.length), fn.wps[k].1 = .sink → d.root ≠ base + 0 + k := by
    intro d hd k hk hks he
    rcases hcl d hd with hlt | ⟨r, hr, hri, hrt, hre⟩
    · have := vlt hlt; have := veq he; omega
    · have : r = k := by have := veq hre; have := veq he; omega
      subst this
      have hw : fn.wps[r] = fn.params[r] := by
        have := Fn.wps_not hrt
        rw [List.getElem?_eq_getElem hk, List.getElem?_eq_getElem hr] at this
        exact Option.some.inj this
      rw [hw, hri] at hks; cases hks
  obtain ⟨E', h', hm', hl', _⟩ := exitsP_live h.peS_lt fn.wps 0 _ (h.argLt hil) hc hl0
    (by rw [hm0]; rfl) hS
  exact ⟨E', h', by rw [hm', hm0]; rfl, hl'⟩

/-- AGORA-1528: a binding the body's end depends on is the callee's, or a
    root of the frame. -/
theorem canon_dep (h : CallH P Γ F x fn args base kv) {Δ : Ctx} {y : Var} {E : Entry}
    (hy : (callS Γ F fn args base x kv).canon Δ y = some E) {d : Dep} (hd : d ∈ E.vdeps) :
    (∃ w, keptRen fn args base kv w = d.root) ∨
      ∃ Er, (callS Γ F fn args base x kv).Φ d.root = some Er ∧ Er.mode.isRoot = true := by
  by_cases hρ : ∃ w, keptRen fn args base kv w = d.root
  · exact Or.inl hρ
  right
  have hn : ∀ w, (callS Γ F fn args base x kv).ρ w ≠ d.root := fun w he => hρ ⟨w, he⟩
  have hB : ∀ d ∈ (callS Γ F fn args base x kv).B,
      ∃ Er, (callS Γ F fn args base x kv).Φ d.root = some Er ∧ Er.mode.isRoot = true := by
    intro d hd
    rcases RSetup.mem_B.mp hd with hd | hd | hd
    · obtain ⟨d0, h0, hr⟩ := List.mem_map.mp (roots_compAll (List.mem_map_of_mem (f := Dep.root) hd))
      exact hr ▸ h.sOK.Rroot _ (List.mem_append_left _ (h.sOK.Rd_sub d0 h0).1)
    · exact (h.sOK.N_out d hd).2
    · exact h.sOK.Rroot _ (List.mem_append_right _ (RSetup.mem_allKinds hd))
  have hA : ∀ d ∈ (callS Γ F fn args base x kv).A, d ∈ (callS Γ F fn args base x kv).B := fun d hd =>
    RSetup.mem_B.mpr (RSetup.mem_A.mp hd |>.imp (RSetup.compAll_Rf h.sOK) Or.inl)
  rcases RSetup.canon_cases_sub h.sOK Δ y with ⟨v, rfl, _, hc⟩ | ⟨v, rfl, _, hc⟩ | ⟨_, hc⟩
  · rw [hc] at hy
    obtain ⟨E0, _, rfl⟩ := Option.map_eq_some_iff.mp hy
    rcases RSetup.mem_subE_vdeps_A h.sOK hd with hd | hd
    · by_cases hrb : E0.mode = .rootb
      · have hd' : (∃ d0 ∈ E0.held, d = d0.ren (callS Γ F fn args base x kv).ρ) ∨
            d ∈ ((callS Γ F fn args base x kv).pe v).vdeps := by
          have hpm := h.sOK.pe_rb v
          simp only [RSetup.liftE, hrb, ↓reduceIte, Entry.vdeps, hpm, Mode.ownSlot, Bool.false_eq_true,
            List.mem_append] at hd ⊢
          rcases hd with hd | hd | hd
          · exact Or.inr (Or.inl hd)
          · obtain ⟨d0, h0, rfl⟩ := RSetup.mem_rds.mp hd
            exact Or.inl ⟨d0, (List.mem_filter.mp h0).1, rfl⟩
          · split at hd
            · exact Or.inr (Or.inr (List.mem_filter.mp hd).1)
            · exact Or.inr (Or.inr hd)
        rcases hd' with ⟨d0, _, rfl⟩ | hd'
        · exact absurd rfl (hn d0.root)
        · rcases RSetup.pe_dep h.sOK hd' with ⟨_, hr⟩ | ⟨hs, _⟩
          · exact hr
          · obtain ⟨d0, _, rfl⟩ := RSetup.mem_rds.mp hs; exact absurd rfl (hn d0.root)
      · rcases RSetup.liftE_vdeps_cases hrb hd with ⟨d0, _, rfl⟩ | hd
        · exact absurd rfl (hn d0.root)
        · exact hB d (hA d hd)
    · exact hB d hd
  · rw [hc] at hy; cases hy
  · rw [hc] at hy
    by_cases hg : E.live = true ∧ (E.ty ≠ .int ∨ E.mode = .rootb)
    · exact h.sOK.Φwf y E hy hg.1 hg.2 d.root (List.mem_map_of_mem hd) hn
    · have hfx : ¬ E.fixed := by
        rintro (hm | ⟨b, hm, _⟩)
        · exact hg ⟨h.sOK.Φrb y E hy hm, Or.inr hm⟩
        · exact h.sOK.Φio y E b hy hm
      have hil : E.ty = .int ∨ E.live = false := by
        cases hl : E.live
        · exact Or.inr rfl
        · left
          by_cases ht : E.ty = .int
          · exact ht
          · exact absurd ⟨hl, Or.inl ht⟩ hg
      by_cases hdk : E.dbind = true ∧ E.mode.ownSlot = true ∧ E.ty ≠ .int
      · have hdead : E.live = false := hil.resolve_left hdk.2.2
        rcases h.sOK.Φdb y E hy hdk.1 hdk.2.1 (Or.inl hdk.2.2) d hd (h.sOK.Φdn y E hy hdead d hd) with
            ⟨v, _, hv, _⟩ | ⟨_, hr⟩
        · exact absurd hv (hn v)
        · exact hr
      · rw [h.sOK.Φclean y E hy hfx hil hdk] at hd; cases hd

/-- So none depends on an argument the call writes back. -/
theorem canon_dep_bk (h : CallH P Γ F x fn args base kv) {Δ : Ctx} {y : Var} {E : Entry}
    (hy : (callS Γ F fn args base x kv).canon Δ y = some E) {d : Dep} (hd : d ∈ E.vdeps) :
    d.root ∉ fn.bkArgs args := fun ha => by
  rcases h.canon_dep hy hd with ⟨w, hw⟩ | ⟨Er, hEr, hro⟩
  · exact h.bk_out ha w hw
  · exact h.bk_not_root hEr hro ha

end CallH

/-- The entry a part parameter's slot has all through the body, and the
    write-back gives its argument. -/
noncomputable def bkS (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var) (kv : KeptV) (a : Var) : Entry :=
  ⟨(argE Γ a).ty, .bor, true, ⟨argRootOf Γ a, (argKindOf Γ a).coarse⟩ :: (callS Γ F fn args base x kv).A,
    (callS Γ F fn args base x kv).A, false, false, false, false⟩

/-- The body's end, with the arguments written back. -/
noncomputable def bkCtx (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (base : Nat) (x : Var) (kv : KeptV) (Δ : Ctx) : Ctx :=
  setAll (bkS Γ F fn args base x kv) (fn.bkArgs args) Δ

theorem bkCtx_nil {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} {base : Nat} {x : Var} {kv : KeptV} {Δ : Ctx}
    (h : fn.thruOn = []) : bkCtx Γ F fn args base x kv Δ = Δ := by
  simp [bkCtx, Fn.bkArgs_nil h, setAll]

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

/-- **The body with the write-back is typed**, to its end with the arguments
    live again: each part parameter is the borrow it began as (`PartEnd`). -/
theorem inB_typed (h : CallH P Γ F x fn args base kv) {Δa : Ctx}
    (hbody : StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) (F ++ zNk Γ fn args base kv)
      (fn.body.rename (callRen fn.params args base)) ((callS Γ F fn args base x kv).canon Δa))
    (hpe : ∀ p ∈ fn.thruBk, PartEnd fn Δa p) :
    StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) (F ++ zNk Γ fn args base kv)
      (fn.inB args base) (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa)) := by
  have hmap : (fn.bks args base).map (·.1) = fn.bkArgs args := by simp [Fn.bks, Fn.bkArgs, Function.comp_def]
  have hge : ∀ {a : Var} {p : Nat}, a ∈ fn.bkArgs args → a ≠ base + p := fun {a p} ha he => by
    obtain ⟨p', hp', rfl⟩ := List.mem_map.mp ha
    obtain ⟨_, _, _, _, _, _, hEa, _⟩ := h.bkA hp'
    have := vlt (h.domlt _ _ hEa); have := veq he; omega
  have hAr : ∀ d ∈ (callS Γ F fn args base x kv).A, d.root ∉ fn.bkArgs args := fun d hd ha => by
    rcases RSetup.mem_A.mp hd with hd | hd
    · obtain ⟨d0, h0, hr⟩ := List.mem_map.mp (roots_compAll (List.mem_map_of_mem (f := Dep.root) (RSetup.compAll_Rf h.sOK hd)))
      obtain ⟨Er, hEr, hro⟩ := h.sOK.Rroot _ (List.mem_append_left _ (h.sOK.Rd_sub d0 h0).1)
      exact h.bk_not_root hEr hro (hr ▸ ha)
    · obtain ⟨_, Er, hEr, hro⟩ := h.sOK.N_out d hd
      exact h.bk_not_root hEr hro ha
  unfold Fn.inB bkCtx
  rw [← hmap]
  refine backS_typed _ hbody (fun q hq => ?_) (fun q hq => ?_)
  · obtain ⟨p, hp, rfl⟩ := Fn.mem_bks.mp hq
    have ha : args.getD p 0 ∈ fn.bkArgs args := List.mem_map.mpr ⟨p, hp, rfl⟩
    obtain ⟨t, Ea, Er, hpt, hlt, hon, hEa, hl, hm, hty, hhv, hnF, _⟩ := h.bkA hp
    have hae : argE Γ (args.getD p 0) = Ea := by unfold argE; rw [hEa]; rfl
    refine ⟨fun hF => ?_, ?_, ?_, rfl, rfl, rfl, rfl⟩
    · rcases List.mem_append.mp hF with hF | hF
      · exact hnF hF
      · have := (mem_zN.mp (zNk_sub hF)).1
        simp only [zOf, List.mem_filter, Bool.not_eq_eq_eq_not, Bool.not_true, List.contains_eq_mem,
          decide_eq_false_iff_not] at this
        exact this.2 (List.mem_append_right _ ha)
    · obtain ⟨E, hE, htE, hmE⟩ := h.frame_ty hEa (h.bk_out ha)
      refine ⟨E, by rw [RSetup.canon_frame _ (h.bk_out ha)]; exact hE, by rw [hmE, hm], ?_, by rw [htE]; show _ = (argE Γ (args.getD p 0)).ty; rw [hae]⟩
      cases hd : E.dbind with
      | false => rfl
      | true => have := h.sOK.Φview _ E hE hd; rw [htE, hty, hhv] at this; cases this
    · have hρ : (callS Γ F fn args base x kv).ρ p = base + p := by
        rw [h.ρ_le (Nat.le_of_lt hlt)]; unfold callRen; rw [hpt]
      have hsl : (callS Γ F fn args base x kv).canon Δa ((callS Γ F fn args base x kv).ρ p) =
          (callS Γ F fn args base x kv).canon (sigCtxT fn) ((callS Γ F fn args base x kv).ρ p) := by
        rw [RSetup.canon_ρs h.sOK _ (h.isPi_sig (Nat.le_of_lt hlt)), RSetup.canon_ρs h.sOK _ (h.isPi_sig (Nat.le_of_lt hlt)),
          hpe p hp]
      rw [show (args.getD p 0, base + p).2 = (callS Γ F fn args base x kv).ρ p from hρ.symm, hsl, h.canonT_thru_eq hon hpt]
      unfold bkS; simp only [hae, hty]
  · obtain ⟨p, hp, rfl⟩ := Fn.mem_bks.mp hq
    have ha : args.getD p 0 ∈ fn.bkArgs args := List.mem_map.mpr ⟨p, hp, rfl⟩
    refine ⟨fun q' hq' => ?_, fun v E hv hr => ?_⟩
    · obtain ⟨p', hp', rfl⟩ := Fn.mem_bks.mp hq'
      refine ⟨hge ha, fun hr => ?_⟩
      obtain ⟨d, hd, he⟩ := List.mem_map.mp hr
      obtain ⟨_, _, Er, _, _, hon', _, _, _, _, _, _, hEr, hrt, _⟩ := h.bkA hp'
      simp only [bkS, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.cons_append, List.mem_cons,
        List.mem_append, or_self] at hd
      rcases hd with rfl | hd
      · obtain ⟨_, _, _, _, _, _, hEa, _, hm, _⟩ := h.bkA hp
        simp only at he
        rw [he, hEa] at hEr; cases hEr; rw [hm] at hrt; cases hrt
      · exact hAr d hd (he ▸ ha)
    · obtain ⟨d, hd, he⟩ := List.mem_map.mp hr
      exact h.canon_dep_bk hv hd (he ▸ ha)

/-- An argument written back is no `inout` argument, not the call's own
    binding, and no root at the body's end. -/
theorem bk_not_inout (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) :
    a ∉ inoutArgs fn.params args := fun hm => by
  obtain ⟨v, b, t, hv, hva⟩ := inoutArgs_mem hm
  exact h.bk_out ha v (by rw [keptRen_param (lt_of_get hv)]; simp only [callRen, hv]; exact hva)

theorem bk_bound (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) :
    ∃ Ea, Γ a = some Ea ∧ Ea.mode = .bor ∧ Ea.ty.holdsView = false := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨t, Ea, _, _, _, _, hEa, _, hm, hty, hv, _⟩ := h.bkA hp
  exact ⟨Ea, hEa, hm, by rw [hty]; exact hv⟩

theorem bk_ne_x (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) : a ≠ x := fun he => by
  obtain ⟨Ea, hEa, _⟩ := h.bk_bound ha; rw [he, h.fresh] at hEa; cases hEa

theorem bk_canon (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) (Δ : Ctx) :
    ∃ E, (callS Γ F fn args base x kv).canon Δ a = some E ∧ E.mode = .bor ∧ E.ty = (argE Γ a).ty := by
  obtain ⟨Ea, hEa, hm, _⟩ := h.bk_bound ha
  obtain ⟨E, hE, ht, hmE⟩ := h.frame_ty hEa (h.bk_out ha)
  exact ⟨E, by rw [RSetup.canon_frame _ (h.bk_out ha)]; exact hE, by rw [hmE, hm], by rw [ht]; simp [argE, hEa]⟩

theorem bk_no_canon_root (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) {Δ : Ctx} {E : Entry}
    (hE : (callS Γ F fn args base x kv).canon Δ a = some E) (hro : E.mode.isRoot = true) : False := by
  obtain ⟨E', hE', hm, _⟩ := h.bk_canon ha Δ
  rw [hE] at hE'; cases hE'; rw [hm] at hro; cases hro

/-- The write-back keeps what the call's exits ask of the body's end. -/
theorem bkCtx_keeps (h : CallH P Γ F x fn args base kv) {Δa : Ctx}
    (habΔ : (callS Γ F fn args base x kv).AbsOK Δa)
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false)
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False)
    (hko : KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) ((callS Γ F fn args base x kv).canon Δa) []) :
    let Δw := bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa)
    RbQ (fun r => r < base ∧ (Γ r).isSome) Δw ∧ DtQ (fun r => r < base ∧ (Γ r).isSome) Δw ∧
      DbQ (fun r => r < base ∧ (Γ r).isSome) Δw ∧
      KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) Δw [] ∧
      ∀ v, v ∉ fn.bkArgs args → Δw v = (callS Γ F fn args base x kv).canon Δa v := by
  refine ⟨setAll_ind (h.canon_rbq habΔ) fun a _ _ h2 => h2.setE (by simp [bkS]),
    setAll_ind (h.canon_dtq hΔd) fun a _ _ h2 => h2.setE_off rfl,
    setAll_ind (h.canon_dbq hΔb) fun a _ _ h2 => h2.setE_off rfl, ?_, fun v hv => setAll_of_not hv⟩
  refine (setAll_ind (e := bkS Γ F fn args base x kv) (l := fn.bkArgs args)
    (Q := fun Γ2 => KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) Γ2 [] ∧
      ∀ a ∈ fn.bkArgs args, ∃ Ex, Γ2 a = some Ex ∧ Ex.mode = .bor ∧ Ex.ty = (argE Γ a).ty)
    ⟨hko, fun a ha => h.bk_canon ha Δa⟩ fun a ha Γ2 ⟨h2, h3⟩ => ?_).1
  obtain ⟨Ex, hEx, hm, ht⟩ := h3 a ha
  refine ⟨h2.setE hEx (by rw [hm]; rfl) (by rw [ht]; rfl) (by rw [hm]; simp), fun b hb => ?_⟩
  by_cases hba : b = a
  · subst hba; exact ⟨bkS Γ F fn args base x kv b, by simp [A2.setE], rfl, rfl⟩
  · obtain ⟨Ey, hEy, h'⟩ := h3 b hb
    exact ⟨Ey, by simp [A2.setE, upd_ne _ _ hba, hEy], h'⟩

/-- AGORA-1174: the call's body, wrapped in its parameters' exits and the
    frame's freeze, either signature: what the plain and the kept call share. -/
theorem typedIn_wrap (h : CallH P Γ F x fn args base kv)
    {Δa : Ctx} (habΔ : (callS Γ F fn args base x kv).AbsOK Δa)
    (hioΔ : ∀ v ∈ inoutArgs fn.params args, ∃ E,
      exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe ((callS Γ F fn args base x kv).canon Δa) v = some E ∧
        E.mode.ownSlot = true ∧ E.live = true)
    (hbody : StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) (F ++ zNk Γ fn args base kv)
      (fn.body.rename (callRen fn.params args base)) ((callS Γ F fn args base x kv).canon Δa))
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false)
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False)
    (hko : KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) ((callS Γ F fn args base x kv).canon Δa) [])
    (hpt : ∀ p ∈ fn.thruBk, PartEnd fn Δa p) :
    StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) F
      (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.wps base 0 (fn.inB args base)))
      (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))) ∧
    RbQ (fun r => r < base ∧ (Γ r).isSome) (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))) ∧
    DtQ (fun r => r < base ∧ (Γ r).isSome) (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))) ∧
    DbQ (fun r => r < base ∧ (Γ r).isSome) (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))) ∧
    KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv))
      (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))) (wrapSpine fn.params base 0) ∧
    exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa)) x = some (callX fn) := by
  have hbk := h.inB_typed hbody hpt
  obtain ⟨hrbq, hdtq, hdbq, hko, hnb⟩ := h.bkCtx_keeps habΔ hΔd hΔb hko
  generalize hΔw : bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa) = Δw at hbk hrbq hdtq hdbq hko hnb ⊢
  -- (what the write-back sets is no root)
  have hrt : ∀ {r Er}, (callS Γ F fn args base x kv).canon Δa r = some Er → Er.mode.isRoot = true → Δw r = some Er := by
    intro r Er hr hro
    rw [hnb r (fun ha => h.bk_no_canon_root ha hr hro)]; exact hr
  have hpw : ∀ j, ∀ d ∈ ((callS Γ F fn args base x kv).pe j).path ++ ((callS Γ F fn args base x kv).pe j).held,
      d.kind.bound ≠ .none →
      ∃ Er, Δw d.root = some Er ∧ Er.mode.isRoot = true := by
    intro j d hd hb
    have hdv : d ∈ ((callS Γ F fn args base x kv).pe j).vdeps := by rw [h.peS_vd]; exact hd
    rcases h.sOK.pe_names j d hdv (bound_isName hb) with hN | ⟨hs, _⟩
    · -- a binding of the frame that allows the change
      obtain ⟨_, _, ⟨Er, hEr, hcan, _⟩, _⟩ := h.sOK.N_mut d hN hb
      have hro : Er.mode.isRoot = true := by rcases hcan with hm | ⟨_, hm, _⟩ <;> rw [hm] <;> rfl
      exact ⟨Er, hrt (by rw [RSetup.canon_frame _ (h.sOK.N_out d hN).1]; exact hEr) hro, hro⟩
    · -- an `inout` argument: the parameter's binding at the end, lifted
      obtain ⟨w, b, t, rfl, hbw, _, _, _⟩ := RSetup.sym_ren h.sOK hs
      obtain ⟨Ew, hEw, hm, _⟩ := habΔ.2.2.1 w (b, false) hbw
      have hro : ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE w Ew)).mode.isRoot = true := by
        rw [RSetup.subE_mode, RSetup.liftE_mode _ (by rw [hm]; simp), hm]; rfl
      exact ⟨_, hrt (RSetup.canon_some h.sOK hEw (habΔ.notPi hEw (by rw [hm]; simp))) hro, hro⟩
  have hwrap := wrap_typed (pe := (callS Γ F fn args base x kv).pe) (base := base) hbk (fun _ h => h) h.peS_lt hpw
    (fun p E hp hm d hd => (hrbq p E hp hm d hd).1)
    ((hdtq).mono fun _ h => h.1) ((hdbq).mono fun _ h => h.1) fn.wps 0 h.wrapCond
  have hfz := StmtT.frozen (ξ := .none) (z := zOf fn args base) hwrap (fun v hv => zN_sub v (zNk_sub hv))
    (fun v hv => by
      obtain ⟨E, hE, h'⟩ := hioΔ v hv
      exact ⟨E, by rw [exitsP_congr fn.wps 0 (hnb v fun ha => h.bk_not_inout ha hv)]; exact hE, h'⟩) h.toCallA.inout_notF
  have hQb := exitsP_rblt (base := base) (Q := fun r => r < base ∧ (Γ r).isSome) h.peS_q fn.wps 0 _
    (hrbq)
  have hDb := exitsP_dtq (base := base) (Q := fun r => r < base ∧ (Γ r).isSome) h.peS_q fn.wps 0 _
    (hdtq)
  have hBb := exitsP_dbq (base := base) (Q := fun r => r < base ∧ (Γ r).isSome) h.peS_q fn.wps 0 _
    (hdbq)
  have hKOb := exitsP_keepOut (Γ := (callS Γ F fn args base x kv).canon (sigOfT fn kv))
    (pe := (callS Γ F fn args base x kv).pe) (base := base) h.peS_lt fn.wps 0 _ []
    (fun p E hp hm d hd => (hrbq p E hp hm d hd).1) hko
  rw [List.append_nil, Fn.wrapSpine_wps] at hKOb
  refine ⟨hfz, hQb, hDb, hBb, hKOb, ?_⟩
  have := exits_at (pe := (callS Γ F fn args base x kv).pe) (base := base) h.peS_lt fn.wps 0
    Δw (by rw [hnb x fun ha => h.bk_ne_x ha rfl]; exact h.canon_x Δa)
    (fun k p hkp _ he => by have := vlt h.xlt; have := veq he; omega)
    (fun d hd => by rw [callX_vdeps] at hd; cases hd)
  rw [this]; simp [rrE, rrL_nil, callX]

/-- ... where no parameter is a `thru` one, as before AGORA-1316. -/
theorem typedIn_wrap_nil (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = [])
    {Δa : Ctx} (habΔ : (callS Γ F fn args base x kv).AbsOK Δa)
    (hioΔ : ∀ v ∈ inoutArgs fn.params args, ∃ E,
      exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) v = some E ∧
        E.mode.ownSlot = true ∧ E.live = true)
    (hbody : StmtT P .none ((callS Γ F fn args base x kv).canon (sigOf fn kv)) (F ++ zNk Γ fn args base kv)
      (fn.body.rename (callRen fn.params args base)) ((callS Γ F fn args base x kv).canon Δa))
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false)
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False)
    (hko : KeepOut ((callS Γ F fn args base x kv).canon (sigOf fn kv)) ((callS Γ F fn args base x kv).canon Δa) []) :
    StmtT P .none ((callS Γ F fn args base x kv).canon (sigOf fn kv)) F
      (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base))))
      (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)) ∧
    RbQ (fun r => r < base ∧ (Γ r).isSome) (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)) ∧
    DtQ (fun r => r < base ∧ (Γ r).isSome) (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)) ∧
    DbQ (fun r => r < base ∧ (Γ r).isSome) (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)) ∧
    KeepOut ((callS Γ F fn args base x kv).canon (sigOf fn kv))
      (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)) (wrapSpine fn.params base 0) ∧
    exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) x = some (callX fn) := by
  have := h.typedIn_wrap habΔ (by rw [Fn.wps_nil hton, h.pe_eq hton]; exact hioΔ) (by rw [sigOfT_nil hton]; exact hbody)
    hΔd hΔb (by rw [sigOfT_nil hton]; exact hko) (by rw [Fn.thruBk_nil hton]; intro p hp; cases hp)
  rw [Fn.wps_nil hton, h.pe_eq hton, sigOfT_nil hton, bkCtx_nil hton, Fn.inB_nil hton] at this
  exact this

theorem reswfB (h : CallH P Γ F x fn args base kv) :
    ∀ r ∈ roots (callRes Γ fn args).vdeps, ∃ Er, callPostB Γ fn args r = some Er ∧ Er.mode.isRoot = true := by
  intro r hr
  obtain ⟨E1, h1, hr1⟩ := h.reswf r hr
  obtain ⟨E0, h0, hm0⟩ := h.postdm.2 r E1 h1
  obtain ⟨E2, h2, hm2⟩ := h.postB.dm.get h0
  exact ⟨E2, h2, by rw [hm2, ← hm0]; exact hr1⟩

theorem typedIn_of (h : CallH P Γ F x fn args base kv)
    {Δa : Ctx} (habΔ : (callS Γ F fn args base x kv).AbsOK Δa)
    (hioΔ : ∀ v ∈ inoutArgs fn.params args, ∃ E,
      exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe ((callS Γ F fn args base x kv).canon Δa) v = some E ∧
        E.mode.ownSlot = true ∧ E.live = true)
    (hbody : StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) (F ++ zNk Γ fn args base kv)
      (fn.body.rename (callRen fn.params args base)) ((callS Γ F fn args base x kv).canon Δa))
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false)
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False)
    -- (the body keeps what is outside it: for the result's destructor frame)
    (hko : KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) ((callS Γ F fn args base x kv).canon Δa) [])
    (hpt : ∀ p ∈ fn.thruBk, PartEnd fn Δa p)
    {Er' : Entry}
    (hr : exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))
      (base + fn.params.length) = some Er')
    (hrl : Er'.live = true) (hrm : Er'.mode = resMode fn) (hrt : Er'.ty = fn.resTy)
    (hxr : x ∉ roots Er'.vdeps)
    -- (S2b: the result holds nothing rooted at its own slot, so the move into
    -- `x` moves no dependency, `Rhs.bindE_of_not`)
    (hrr : ∀ d ∈ Er'.held, d.root ≠ base + fn.params.length)
    (hfin : ∀ Γ3, (Γ3 = setE (A2.kill .replace false x
          (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length)
              (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))))
            (base + fn.params.length) { Er' with live := false, dtor := false }
           else exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa))))
          x (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
             else { Er' with mode := resMode fn, dtor := false, dbind := false })) →
      Weaker (exitScope (base + fn.params.length) Γ3) (setE (callPostB Γ fn args) x (callRes Γ fn args))) :
    StmtT P ξ ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) F (callIn fn args base x)
      (setE (callPostB Γ fn args) x (callRes Γ fn args)) := by
  obtain ⟨hfz, hQb, hDb, hBb, hKOb, hbx⟩ := h.typedIn_wrap habΔ hioΔ hbody hΔd hΔb hko hpt
  generalize hΓb : exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe (bkCtx Γ F fn args base x kv ((callS Γ F fn args base x kv).canon Δa)) = Γb
    at hfz hr hfin hQb hDb hBb hKOb hbx
  have hge : ¬ (base + fn.params.length < base ∧ (Γ (base + fn.params.length)).isSome) :=
    fun hq => absurd hq.1 (Nat.not_lt.mpr (Nat.le_add_right _ _))
  have hxq : ¬ (x < base ∧ (Γ x).isSome) := fun hq => by simp [h.fresh] at hq
  have hrF : base + fn.params.length ∉ F := fun hm => by have := vlt (h.Flt _ hm); omega
  have hxr' : x ≠ base + fn.params.length := by
    intro he; have := vlt h.xlt; have := veq he; omega
  have hseq : StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) F
      (.seq (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.wps base 0 (fn.inB args base)))
        (.assign x (.var (base + fn.params.length))))
      (setE (A2.kill .replace false x
          (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length) Γb)
            (base + fn.params.length) { Er' with live := false, dtor := false } else Γb))
        x (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
           else { Er' with mode := resMode fn, dtor := false, dbind := false })) := by
    cases ho : fn.resOwn with
    | true =>
      have hm : Er'.mode = .own := by rw [hrm]; simp [resMode, ho]
      have hrhs := RhsT.moveOwn (F := F) hr hrl (Or.inl hm) hrF
        (hQb.noPin fun hq => absurd hq.1 (Nat.not_lt.mpr (Nat.le_add_right _ _)))
        (hDb.dtorSafe hge _ _)
      have hX : (callX fn).mode = .own := by simp [callX, resMode, ho]
      rw [← Rhs.bindE_of_not (x := x) (E := (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry)) hrr]
      refine StmtT.seq rfl hfz.ofNone (StmtT.assign hbx h.xF (Or.inl ⟨hX, rfl⟩) hrhs
        (by simp [callX, hrt]) ?_ (by simp [setE, upd_ne _ _ hxr', A2.kill, hbx])
        (hQb.noPin fun hq => by simp [h.fresh] at hq) (((hDb.kill _ _ _).setE_off rfl).dtorSafe hxq _ _)
        (by simp [callX]))
      have hv : (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry).vdeps = Er'.vdeps := by
        simp [Entry.vdeps, hm, Mode.ownSlot]
      rw [hv]; exact hxr
    | false =>
      have hm : Er'.mode = .bor := by rw [hrm]; simp [resMode, ho]
      have hrhs := RhsT.copyBor (F := F) hr hrl hm
      have hX : (callX fn).mode = .bor := by simp [callX, resMode, ho]
      have ha := StmtT.assign (P := P) (ξ := .none) (E := { Er' with dtor := false, dbind := false }) hbx h.xF
        (Or.inr (Or.inr ⟨hX, hm⟩)) hrhs
        (by simp [callX, hrt]) hxr (by simp [hbx]) (hQb.noPin fun hq => by simp [h.fresh] at hq)
        (hDb.dtorSafe hxq _ _) (by simp [callX])
      rw [Rhs.bindE_var_not (by simp [hm])] at ha
      exact StmtT.seq rfl hfz.ofNone ha
  have hEinr : (callS Γ F fn args base x kv).canon (sigOfT fn kv) (base + fn.params.length) =
      some ((callS Γ F fn args base x kv).liftE fn.params.length
        ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩) := by
    rw [h.canon_sigOfT (h.ge_notKept (Nat.le_add_right _ _)), h.canonT_off (fun q hq he => by
      obtain ⟨tq, hqt⟩ := Fn.mem_thruOn hq
      have hql : q < fn.params.length := lt_of_get hqt
      rw [h.ρ_le (Nat.le_of_lt hql)] at he; unfold callRen at he; rw [hqt] at he
      exact absurd (Nat.add_left_cancel (show base + q = base + fn.params.length from he) ▸ hql) (Nat.lt_irrefl _))]
    rw [show base + fn.params.length = callRen fn.params args base fn.params.length from
      (ren_res fn args base).symm, ← h.ρ_le (Nat.le_refl _)]
    exact h.canon_sig (sigCtx_res fn) (Nat.le_refl _) (fun hvl => absurd hvl (Nat.lt_irrefl _))
  have hEinm : ((callS Γ F fn args base x kv).liftE fn.params.length
      ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩).mode = resMode fn := by
    rw [RSetup.liftE_mode _ (resMode_ne' fn), RSetup.liftMode_resMode]
  obtain ⟨Γ3, hΓ3, hseq3⟩ : ∃ Γ3, Γ3 = _ ∧ StmtT P .none ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) F
      (.seq (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.wps base 0 (fn.inB args base)))
        (.assign x (.var (base + fn.params.length)))) Γ3 := ⟨_, rfl, hseq⟩
  have hRb3 : RbQ (fun r => r < base ∧ (Γ r).isSome) Γ3 := by
    rw [hΓ3]
    refine RbQ.setE (RbQ.kill ?_ _ _ _) ?_
    · split
      · exact (hQb.kill _ _ _).setE (show Er'.mode ≠ .rootb by rw [hrm]; exact resMode_ne' fn)
      · exact hQb
    · split <;> exact resMode_ne' fn
  -- A2-drop.2: the result slot's end ends no destructor's view
  have hDt3 : DtQ (fun r => r < base ∧ (Γ r).isSome) Γ3 := by
    rw [hΓ3]
    refine DtQ.setE_off (DtQ.kill ?_ _ _ _) ?_
    · split
      · exact (hDb.kill _ _ _).setE_off rfl
      · exact hDb
    · split <;> rfl
  have hDb3 : DbQ (fun r => r < base ∧ (Γ r).isSome) Γ3 := by
    rw [hΓ3]
    refine DbQ.setE_off (DbQ.kill ?_ _ _ _) ?_
    · split
      · exact (hBb.kill _ _ _).setE_of fun hd hos hg d hdd hnm => hBb _ Er' hr hd hos hg d hdd hnm
      · exact hBb
    · split <;> rfl
  have hend : EndOK Γ3 (base + fn.params.length) :=
    ⟨hRb3.noPin hge, hDt3.dtorSafe hge _ _, hDb3.dbindSafe hge⟩
  have hW := hfin Γ3 hΓ3
  have hwfin := RSetup.canon_wf_sub h.sOK h.sigOfT_abs h.sigOfT_wf h.sigOfT_names
  have hnmin := RSetup.canon_names_sub h.sOK h.sigOfT_abs h.sigOfT_names
  have hci : callIn fn args base x = resFrame fn (base + fn.params.length)
      (.seq (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.wps base 0 (fn.inB args base)))
        (.assign x (.var (base + fn.params.length)))) := rfl
  rw [hci]
  rcases resFrame_cases fn (base + fn.params.length)
      (.seq (.frozen (zOf fn args base) (inoutArgs fn.params args) (wrapParams fn.wps base 0 (fn.inB args base)))
        (.assign x (.var (base + fn.params.length)))) with hrf | ⟨g, t, ho, hty, hrf⟩
  · rw [hrf]
    exact StmtT.weakenOut hwfin hnmin
      (StmtT.scope ⟨_, hEinr, by rw [hEinm]; exact resMode_ne' fn⟩ hrF hseq3.ofNone hend) (Or.inr hW)
  -- A2-drop: an owned result of a destructor type: its frame is a destructor
  -- frame's.  The body is typed against the call's final context with the
  -- (moved-out) result slot added, whose well-formedness is the final one's.
  rw [hrf]
  obtain ⟨_, g', t', hty', htv, htf, hdok⟩ :=
    h.fnok.2.2.2.2.2.2.2.2.2.2.2.2.1.2.2 ho hty.holdsDtor
  obtain ⟨hg, ht⟩ : g = g' ∧ t = t' := hty.inj hty'
  subst hg; subst ht
  have hstr : t.isStruct = true := by
    have hok := h.fnok.2.2.2.1
    have hdok : (Ty.dtor g t).ok = true := by
      rcases hty with h1 | ⟨n, h1⟩ <;> rw [h1] at hok
      · exact hok
      · exact Ty.ok_of_nest (Ty.ok_vec_elem hok)
    simp only [Ty.ok, Bool.and_eq_true] at hdok; exact hdok.1
  have hsdt : ScopeDTy g t fn.resTy := by
    rcases hty with h1 | ⟨n, h1⟩
    · exact Or.inl h1
    · exact Or.inr ⟨n, h1⟩
  have hown : resMode fn = .own := by simp [resMode, ho]
  have hsrcR : (fn.body.rename (callRen fn.params args base)).src = true := by
    rw [RSetup.src_rename]; exact h.fnok.1
  have hsp : (Stmt.seq (.frozen (zOf fn args base) (inoutArgs fn.params args)
      (wrapParams fn.wps base 0 (fn.inB args base)))
      (.assign x (.var (base + fn.params.length)))).spine = wrapSpine fn.params base 0 := by
    simp [Stmt.spine, spine_wrap, src_spine hsrcR, Fn.wrapSpine_wps, Fn.spine_inB]
  -- the result slot after the move, and the final context
  have hwfb : CtxWF Γb := StmtT.wf h.prog hfz hwfin
  have hdb' : Er'.dbind = false := by
    cases hd : Er'.dbind with
    | false => rfl
    | true =>
      have := hwfb.view _ Er' hr hd
      rw [hrt, hsdt.holdsView, htv] at this; cases this
  have h3r : Γ3 (base + fn.params.length) = some { Er' with live := false, dtor := false } := by
    rw [hΓ3]; simp only [ho, ↓reduceIte, setE, upd_ne _ _ (Ne.symm hxr'), A2.kill, upd_same, Option.map_some,
      Option.some.injEq]
    unfold killE; split <;> rfl
  have hfr : setE (callPostB Γ fn args) x (callRes Γ fn args) (base + fn.params.length) = none := by
    simp only [setE, upd_ne _ _ (Ne.symm hxr')]
    have hd := h.postB.dm.1 (base + fn.params.length)
    cases hg : Γ (base + fn.params.length) with
    | some E0 => have := vlt (h.domlt _ _ hg); omega
    | none => rw [hg] at hd; cases hc : callPostB Γ fn args (base + fn.params.length) <;> simp_all
  have hne3 : ∀ v, v ≠ base + fn.params.length →
      exitScope (base + fn.params.length) Γ3 v = (Γ3 v).map (killE .replace false (base + fn.params.length)) :=
    fun v hv => by simp [exitScope, upd_ne _ _ hv, A2.kill]
  -- an entry of the final context is the body's, ended at most
  have hfix : ∀ v E, v ≠ base + fn.params.length → Γ3 v = some E → E.fixed →
      killE .replace false (base + fn.params.length) E = E := by
    intro v E hv hE hf
    rcases hf with hm | ⟨b, hm, _⟩
    · exact killE_nohit fun d hd he => hge (he ▸ hRb3 v E hE hm d hd)
    · exfalso
      cases hE' : setE (callPostB Γ fn args) x (callRes Γ fn args) v with
      | none =>
        have := (hW.1 v).1.mpr hE'; rw [hne3 v hv, hE] at this; cases this
      | some E' =>
        have hew := (hW.1 v).2 _ E' (by rw [hne3 v hv, hE]; rfl) hE'
        have hm' : E'.mode = .inout b := by rw [hew.mode, killE_mode]; exact hm
        by_cases hvx : v = x
        · subst hvx; simp only [setE, upd_same, Option.some.injEq] at hE'; subst hE'
          simp [callRes, resMode] at hm'; split at hm' <;> cases hm'
        · simp only [setE, upd_ne _ _ hvx] at hE'
          obtain ⟨E0, h0, hm0⟩ := h.postB.dm.2 v E' hE'
          exact h.noio v E0 b h0 (hm0 ▸ hm')
  have hwfF := hW.2.1
  have hnmF := hW.2.2.1
  have hW3 : Weaker Γ3 (setE (setE (callPostB Γ fn args) x (callRes Γ fn args)) (base + fn.params.length)
      { Er' with live := false, dtor := false }) := by
    refine ⟨fun v => ?_, hwfF.add hfr (fun hl => by simp at hl) (fun hd => by simp [hdb'] at hd)
      (fun hd => by simp at hd) (fun hd => by simp [hdb'] at hd),
      NameWF.setE hnmF (fun Ex hEx => by rw [hfr] at hEx; cases hEx)
        (fun Ex hEx => by rw [hfr] at hEx; cases hEx) (fun hl => by simp at hl),
      hW.2.2.2.of_exitScope.setE_dead rfl⟩
    by_cases hv : v = base + fn.params.length
    · subst hv
      refine ⟨by simp [setE, h3r], fun E E' hE hE' => ?_⟩
      rw [h3r] at hE; simp only [setE, upd_same, Option.some.injEq] at hE'; cases hE; subst hE'
      exact EntryWeaker.refl _
    · simp only [setE, upd_ne _ _ hv]
      refine ⟨?_, fun E E' hE hE' => ?_⟩
      · have := (hW.1 v).1; rw [hne3 v hv] at this
        simp only [setE, Option.map_eq_none_iff] at this; exact this
      · have hew := (hW.1 v).2 _ E' (by rw [hne3 v hv, hE]; rfl) (by simpa [setE] using hE')
        exact (entryWeaker_killE (hfix v E hv hE)).trans hew
  -- what the body keeps
  have hKO3 : KeepOut ((callS Γ F fn args base x kv).canon (sigOfT fn kv)) Γ3 (wrapSpine fn.params base 0) := by
    have h1 := hKOb.kill .replace false (x := base + fn.params.length)
      (fun q E hE hm d hd he => hge (he ▸ hQb q E hE hm d hd))
    have h2 := h1.setE (x := base + fn.params.length) (E := { Er' with live := false, dtor := false })
      (Ex := killE .replace false (base + fn.params.length) Er') (by simp [A2.kill, hr])
      (by rw [killE_mode]) (by rw [killE_ty]) (by rw [killE_mode, hrm]; exact resMode_ne' fn)
    have h3 := h2.kill .replace false (x := x) (fun q E hE hm d hd he =>
      hxq (he ▸ ((hQb.kill _ _ _).setE (show ({ Er' with live := false, dtor := false } : Entry).mode ≠ .rootb by
        show Er'.mode ≠ .rootb; rw [hrm]; exact resMode_ne' fn)) q E hE hm d hd))
    have h4 := h3.setE (x := x)
      (E := { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn })
      (Ex := killE .replace false x (killE .replace false (base + fn.params.length) (callX fn)))
      (by simp [A2.kill, setE, upd_ne _ _ hxr', hbx])
      (by rw [killE_mode, killE_mode]; simp [callX]) (by rw [killE_ty, killE_ty]; simp [callX, hrt])
      (by rw [killE_mode, killE_mode]; simp [callX, resMode_ne' fn])
    rw [hΓ3]; simp only [ho, ↓reduceIte]; exact h4
  have hKO' := hKO3.weaker hW3
  -- the frame's end in that context
  have hendF : EndOK (setE (setE (callPostB Γ fn args) x (callRes Γ fn args)) (base + fn.params.length)
      { Er' with live := false, dtor := false }) (base + fn.params.length) := by
    refine ⟨fun p E hp hm d hd _ he => ?_, (DtorSafe.of_fresh hwfF hfr _ _).setE_off rfl,
      (DbindSafe.of_fresh hwfF hfr).setE_off hdb'⟩
    by_cases hpr : p = base + fn.params.length
    · subst hpr; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp
      exact resMode_ne' fn (hrm ▸ hm)
    · simp only [setE, upd_ne _ _ hpr] at hp
      -- a borrowed parameter of the final context is the body's, untouched
      cases h3p : Γ3 p with
      | none =>
        have := (hW.1 p).1.mp (by rw [hne3 p hpr, h3p]; rfl)
        simp only [setE] at this; rw [hp] at this; cases this
      | some E3 =>
        have hew := (hW.1 p).2 _ E (by rw [hne3 p hpr, h3p]; rfl) (by simpa [setE] using hp)
        have hm3 : E3.mode = .rootb := by rw [← hm, hew.mode, killE_mode]
        have hE3 := hew.fixed (Or.inl (by rw [killE_mode]; exact hm3))
        rw [hfix p E3 hpr h3p (Or.inl hm3)] at hE3
        subst hE3
        exact hge (he ▸ hRb3 p E h3p hm d hd)
  have hbody' := StmtT.sub (ξ := ξ.underD (base + fn.params.length)) (Weaker.refl hwfin hnmin) hseq3.ofNone (Or.inr hW3)
  have hsd := StmtT.scopeD (P := P) (F := F) (x := base + fn.params.length) (f := g)
    ⟨_, t, hEinr, by rw [hEinm]; exact hown,
      by rw [RSetup.liftE_ty _ (resMode_ne' fn)]; exact hsdt,
      by rw [RSetup.liftE_ty _ (resMode_ne' fn)]; exact hsdt.hasFn htf,
      hdok, hstr⟩ hrF hbody' hendF (by rw [hsp]; exact hKO') hW3.2.1 hW3.2.2.1
    (fun E hE hv => by
      simp only [setE, upd_same, Option.some.injEq] at hE; subst hE
      have : fn.resTy.holdsView = true := by rw [← hrt]; exact hv
      rw [hsdt.holdsView, htv] at this; cases this)
    (fun E hE hdb => by
      rw [hEinr] at hE; cases hE
      have hv := hwfin.view _ _ hEinr hdb
      rw [RSetup.liftE_ty _ (resMode_ne' fn), hsdt.holdsView, htv] at hv; cases hv)
    (by
      have hpn : ∀ v, Γ v = none → callPostB Γ fn args v = none := fun v hv => by
        have := h.postB.dm.1 v; rw [hv] at this; cases h' : callPostB Γ fn args v <;> simp_all
      have h1 := h.postB.fresh
      have h2 := h1.bind (E := callRes Γ fn args) (hpn x h.fresh) (FreshE.of_fresh rfl)
      refine h2.setE (FreshE.of_live rfl) (fun Ek hEk _ => ?_)
      have hbn : base + fn.params.length ≠ x :=
        Nat.ne_of_gt (Nat.lt_of_lt_of_le h.xlt (Nat.le_add_right _ _))
      have hbΓ : Γ (base + fn.params.length) = none := by
        cases hg : Γ (base + fn.params.length) with
        | none => rfl
        | some E => exact absurd (h.domlt _ E hg) (Nat.not_lt.mpr (Nat.le_add_right _ _))
      simp [A2.setE, upd_ne _ _ hbn, hpn _ hbΓ] at hEk)
    (by
      have hx1 : callPostB Γ fn args x = none := by
        have := h.postB.dm.1 x; rw [h.fresh] at this; cases h' : callPostB Γ fn args x <;> simp_all
      exact (h.postB.noSelf.add hx1 (fun _ _ r hr => h.reswfB r hr)).setE (fun hl => by simp at hl))
  rw [exitScope_setE_fresh hwfF hfr] at hsd
  exact hsd

/-- ... where no parameter is a `thru` one, as before AGORA-1316. -/
theorem typedIn_of_nil (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = [])
    {Δa : Ctx} (habΔ : (callS Γ F fn args base x kv).AbsOK Δa)
    (hioΔ : ∀ v ∈ inoutArgs fn.params args, ∃ E,
      exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) v = some E ∧
        E.mode.ownSlot = true ∧ E.live = true)
    (hbody : StmtT P .none ((callS Γ F fn args base x kv).canon (sigOf fn kv)) (F ++ zNk Γ fn args base kv)
      (fn.body.rename (callRen fn.params args base)) ((callS Γ F fn args base x kv).canon Δa))
    (hΔd : ∀ v E, Δa v = some E → E.dtor = false)
    (hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False)
    -- (the body keeps what is outside it: for the result's destructor frame)
    (hko : KeepOut ((callS Γ F fn args base x kv).canon (sigOf fn kv)) ((callS Γ F fn args base x kv).canon Δa) [])
    {Er' : Entry}
    (hr : exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)
      (base + fn.params.length) = some Er')
    (hrl : Er'.live = true) (hrm : Er'.mode = resMode fn) (hrt : Er'.ty = fn.resTy)
    (hxr : x ∉ roots Er'.vdeps)
    -- (S2b: the result holds nothing rooted at its own slot, so the move into
    -- `x` moves no dependency, `Rhs.bindE_of_not`)
    (hrr : ∀ d ∈ Er'.held, d.root ≠ base + fn.params.length)
    (hfin : ∀ Γ3, (Γ3 = setE (A2.kill .replace false x
          (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length)
              (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)))
            (base + fn.params.length) { Er' with live := false, dtor := false }
           else exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)))
          x (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
             else { Er' with mode := resMode fn, dtor := false, dbind := false })) →
      Weaker (exitScope (base + fn.params.length) Γ3) (setE (callPost Γ fn args) x (callRes Γ fn args))) :
    StmtT P ξ ((callS Γ F fn args base x kv).canon (sigOf fn kv)) F (callIn fn args base x)
      (setE (callPost Γ fn args) x (callRes Γ fn args)) := by
  have := h.typedIn_of (ξ := ξ) habΔ (by rw [Fn.wps_nil hton, h.pe_eq hton]; exact hioΔ) (by rw [sigOfT_nil hton]; exact hbody)
    hΔd hΔb (by rw [sigOfT_nil hton]; exact hko) (by rw [Fn.thruBk_nil hton]; intro p hp; cases hp)
    (by rw [Fn.wps_nil hton, h.pe_eq hton, bkCtx_nil hton]; exact hr) hrl hrm hrt hxr hrr
    (by rw [Fn.wps_nil hton, h.pe_eq hton, bkCtx_nil hton, callPostB_nil hton]; exact hfin)
  rw [sigOfT_nil hton, callPostB_nil hton] at this
  exact this

end CallH

theorem comp_rootKind (t : Ty) {k : Kind} (hk : k.isIdx = false) : comp (rootKind t .self) k = rootKind t k := by
  cases t <;> cases k <;> first | rfl | cases hk

theorem derive_comp {y : Var} {E : Entry} {d : Dep} (hd : d ∈ derive y E .self) {k : Kind} (hk : k.isIdx = false) :
    (⟨d.root, comp d.kind k⟩ : Dep) ∈ derive y E k := by
  unfold derive at hd ⊢
  split
  · rename_i hr; simp only [hr, ↓reduceIte, List.mem_singleton] at hd; subst hd
    simp [comp_rootKind _ hk]
  · rename_i hr; simp only [hr, Bool.false_eq_true, ↓reduceIte, List.mem_map] at hd
    obtain ⟨d0, hd0, rfl⟩ := hd
    exact List.mem_map.mpr ⟨d0, hd0, by simp [comp_self_r]⟩

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

theorem pe_dom (h : CallH P Γ F x fn args base kv) (j : Nat) :
    ∀ d ∈ (callPe Γ fn.params args j).path ++ (callPe Γ fn.params args j).held, (Γ d.root).isSome := by
  intro d hd
  unfold callPe at hd
  split at hd
  · rename_i t hj
    split at hd
    · simp at hd
    · rename_i hn
      have hjl := lt_of_get hj
      obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hjl
      obtain ⟨_, h1, hl, _⟩ := h.arg j hjl
      rw [hEa] at h1; cases h1
      simp only at hd
      rw [hae] at hd hn
      rcases List.mem_append.mp hd with hd | hd
      · rcases derive_roots_cases (typedDeps_coarse_roots hd) with
          ⟨hr, _⟩ | ⟨_, hrv⟩
        · rw [hr, hEa]; rfl
        · obtain ⟨Er, hEr, _⟩ := h.wf _ Ea hEa hl (Or.inl hn) _ hrv
          rw [hEr]; rfl
      · obtain ⟨Er, hEr, _⟩ := h.wf _ Ea hEa hl (Or.inl hn) _
          (held_vdeps (typedDeps_coarse_roots hd))
        rw [hEr]; rfl
  · simp at hd

/-- A lendable parameter `j`, as the exits leave it, is what the summary
    says the call lends from argument `j`. -/
theorem rr_sub (h : CallH P Γ F x fn args base kv) {L T : List Dep} {W : List Var}
    (hL : ∀ d ∈ L, ((Γ d.root).isSome ∧ d ∈ T) ∨
      ∃ j kd, d = ⟨callRen fn.params args base j, kd⟩ ∧ lendable fn j ∧ argDeps Γ args (j, kd) ⊆ T ∧
        kd.isName = false ∧ kindFits fn j kd ∧ args.getD j 0 ∈ W)
    (hR : compAll (argMem Γ W) ++ argNames Γ args ⊆ T) :
    ∀ d' ∈ rrL fn.params base 0 (callPe Γ fn.params args) L, (Γ d'.root).isSome ∧ d' ∈ T := by
  intro d' hd'
  rcases mem_rrL h.pe_lt fn.params 0 L hd' with ⟨hin, hne⟩ | ⟨k, t, hk, kd0, hkL, d'', hd'', rfl⟩
  · rcases hL d' hin with h1 | ⟨j, kd, rfl, ⟨hjl, hjm⟩, hsub, _, hfit, _⟩
    · exact h1
    · rcases hjm with hjm | ⟨b, hjm⟩
      · exfalso
        have hget : fn.params[j]? = some (.inp, fn.params[j].2) := by
          rw [List.getElem?_eq_getElem hjl, ← hjm]
        have hρ : callRen fn.params args base j = base + j := by unfold callRen; rw [hget]
        exact hne j fn.params[j].2 hget (by simp [hρ])
      · have hget : fn.params[j]? = some (.inout b, fn.params[j].2) := by
          rw [List.getElem?_eq_getElem hjl, ← hjm]
        have hρ : callRen fn.params args base j = args.getD j 0 := by unfold callRen; rw [hget]
        obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hjl
        obtain ⟨_, h1, _, hok, _⟩ := h.arg j hjl
        rw [hEa] at h1; cases h1
        simp only [hjm, paramOK] at hok
        obtain ⟨hty, hcan, hown'⟩ := hok
        have hown : Ea.mode = .own := by
          rcases hcan with hm | ⟨b', hm, _⟩
          · exact hm
          · exact absurd hm (h.noInout _ Ea b' hEa)
        have hni : Ea.ty ≠ .int := by
          intro hi; rw [hty] at hi; rw [hi] at hown'; cases hown'
        have hfk : rootKind Ea.ty kd = kd := by rw [hty]; exact hfit.1 b _ hget
        refine ⟨by show (Γ (callRen fn.params args base j)).isSome = true; rw [hρ, hEa]; rfl, hsub ?_⟩
        unfold argDeps
        rw [hae, ite_eq_right hni]
        simp [derive, hown, Mode.isRoot, hρ, hfk, Dep.coarse, Kind.coarse_of_not_idx hfit.2]
  · -- reached through the `in` parameter `k`
    have hkd : (⟨base + 0 + k, kd0⟩ : Dep) ∈ L := hkL
    rcases hL _ hkd with ⟨hdom, _⟩ | ⟨j, kd, he, _, hsub, hkn, hfit, hjW⟩
    · exfalso
      obtain ⟨E, hE⟩ := Option.isSome_iff_exists.mp hdom
      exact absurd (vlt (h.domlt _ E hE))
        (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right base 0) (Nat.le_add_right _ k)))
    · have hjk : j = k := by
        have he1 : base + 0 + k = callRen fn.params args base j := congrArg Dep.root he
        rcases callRen_cases fn.params args base j with ⟨b, t', hjp, hr⟩ | ⟨_, hr⟩
        · rw [hr] at he1
          have hlt := h.argLt (lt_of_get hjp)
          rw [← he1] at hlt
          exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))
        · rw [hr] at he1; simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he1; exact he1.symm
      have hkd' : kd = kd0 := (congrArg Dep.kind he).symm
      subst hjk hkd'
      rw [Nat.zero_add] at hd''
      refine ⟨h.pe_dom j d'' hd'', ?_⟩
      simp only [callPe, hk] at hd''
      split at hd''
      · simp at hd''
      · rename_i hn
        -- (AGORA-374: the parameter is its argument coarsened, as the call lends)
        have hki : kd.isIdx = false := hfit.2
        rcases List.mem_append.mp hd'' with hd'' | hd''
        · obtain ⟨e, he, rfl⟩ := typedDeps_coarse hd''
          apply hsub
          unfold argDeps
          rw [ite_eq_right hn]
          show (⟨e.root, comp e.kind.coarse kd⟩ : Dep) ∈ _
          rw [comp_coarse_of hki]
          exact List.mem_map_of_mem (f := Dep.coarse) (derive_comp he hki)
        · obtain ⟨e, he, rfl⟩ := List.mem_map.mp (typedDeps_sub _ _ hd'')
          apply hR
          have hmem : args.getD j 0 ∈ args := by
            have := lt_of_get hk
            simp [List.getD, show j < args.length from h.len ▸ this]
          cases hk' : e.kind.isName with
          | false =>
            exact List.mem_append_left _ (mem_compAll.mpr ⟨e.coarse, mem_argMem.mpr ⟨args.getD j 0, hjW, hn,
              mem_coarseMem.mpr ⟨e, List.mem_filter.mpr ⟨he, by simp [hk']⟩, rfl⟩⟩, kd,
              RSetup.kind4 hkn hki, rfl⟩)
          | true =>
            rw [Dep.coarse_eq (Kind.notIdx_of_name hk')]
            have hcn : comp e.kind kd = e.kind := by
              revert hk'; generalize e.kind = a; generalize kd = b
              cases a <;> cases b <;> simp [comp, Kind.isName]
            have he' : (⟨e.root, comp e.kind kd⟩ : Dep) = e := by rw [hcn]
            rw [he']
            refine List.mem_append_right _ (List.mem_flatMap.mpr ⟨args.getD j 0, hmem, ?_⟩)
            rw [ite_eq_right hn]
            exact List.mem_filter.mpr ⟨by unfold Entry.vdeps; exact List.mem_append_right _ he, hk'⟩

/-- No lifted dependency on a lendable parameter names a `sink` parameter's slot. -/
theorem lift_nosink (h : CallH P Γ F x fn args base kv) {v : Var} {E : Entry} (hrb : E.mode ≠ .rootb)
    (hE : ∀ d0 ∈ E.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root) :
    ∀ d ∈ ((callS Γ F fn args base x kv).liftE v E).vdeps, ∀ k t, fn.params[k]? = some (.sink, t) →
      d.root ≠ base + 0 + k := by
  intro d hd k t hk he
  rcases RSetup.liftE_vdeps_cases hrb hd with ⟨d0, hd0, rfl⟩ | ha
  · rcases hE d0 hd0 with hE0 | hge
    case inr =>
      -- (AGORA-937: a region's index, past every parameter's)
      simp only [Dep.ren, callS] at he
      replace he := h.kren_ge he (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k))
      rcases callRen_cases fn.params args base d0.root with ⟨b, t', hjp, _⟩ | ⟨_, hr⟩
      · exact absurd (lt_of_get hjp) (Nat.not_lt.mpr hge)
      · rw [hr] at he
        simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he
        rw [he] at hge
        exact absurd (lt_of_get hk) (Nat.not_lt.mpr hge)
    obtain ⟨hjl, hjm⟩ := hE0
    simp only [Dep.ren, callS] at he
    replace he := h.kren_ge he (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k))
    rcases callRen_cases fn.params args base d0.root with ⟨b, t', hjp, hr⟩ | ⟨_, hr⟩
    · rw [hr] at he
      have hlt := h.argLt (lt_of_get hjp)
      rw [he] at hlt
      exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))
    · rw [hr] at he
      simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he
      subst he
      rw [List.getElem?_eq_getElem hjl] at hk
      simp only [Option.some.injEq] at hk
      rcases hjm with hjm | ⟨b, hjm⟩ <;> rw [hk] at hjm <;> cases hjm
  · have hEr' : ∃ Er, Γ d.root = some Er := by
      rcases RSetup.mem_A.mp ha with ha | ha
      · obtain ⟨_, Er, hEr, _⟩ := h.R_facts ((callS Γ F fn args base x kv).compAll_Rd h.sOK
          ((callS Γ F fn args base x kv).compAll_Rf h.sOK ha)).1; exact ⟨Er, hEr⟩
      · obtain ⟨Er, hEr, _⟩ := h.argNames_rootE ((h.mem_N).mp ha).1; exact ⟨Er, hEr⟩
    obtain ⟨Er, hEr⟩ := hEr'
    have hlt := vlt (h.domlt _ _ hEr)
    rw [he] at hlt
    exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))

/-- AGORA-1316: ... nor at a parameter's slot nothing the entry depends on
    names (a `thru` one's, `isOutRegion`, `thruOK`). -/
theorem lift_noslot (h : CallH P Γ F x fn args base kv) {v : Var} {E : Entry} (hrb : E.mode ≠ .rootb)
    (K : Nat → Prop)
    (hE : ∀ d0 ∈ E.path ++ E.held, (lendable fn d0.root ∧ ¬ K d0.root) ∨ fn.params.length ≤ d0.root) :
    ∀ d ∈ ((callS Γ F fn args base x kv).liftE v E).path ++ ((callS Γ F fn args base x kv).liftE v E).held,
      ∀ k, k < fn.params.length → K k → d.root ≠ base + 0 + k := by
  intro d hd k hkl hK he
  rcases RSetup.liftE_ph_cases hrb hd with ⟨d0, hd0, rfl⟩ | ha
  · rcases hE d0 hd0 with hE0 | hge
    case inr =>
      -- (AGORA-937: a region's index, past every parameter's)
      simp only [Dep.ren, callS] at he
      replace he := h.kren_ge he (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k))
      rcases callRen_cases fn.params args base d0.root with ⟨b, t', hjp, _⟩ | ⟨_, hr⟩
      · exact absurd (lt_of_get hjp) (Nat.not_lt.mpr hge)
      · rw [hr] at he
        simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he
        rw [he] at hge
        exact absurd hkl (Nat.not_lt.mpr hge)
    obtain ⟨⟨hjl, hjm⟩, hnK⟩ := hE0
    simp only [Dep.ren, callS] at he
    replace he := h.kren_ge he (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k))
    rcases callRen_cases fn.params args base d0.root with ⟨b, t', hjp, hr⟩ | ⟨_, hr⟩
    · rw [hr] at he
      have hlt := h.argLt (lt_of_get hjp)
      rw [he] at hlt
      exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))
    · rw [hr] at he
      simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he
      subst he
      exact hnK hK
  · have hEr' : ∃ Er, Γ d.root = some Er := by
      rcases RSetup.mem_A.mp ha with ha | ha
      · obtain ⟨_, Er, hEr, _⟩ := h.R_facts ((callS Γ F fn args base x kv).compAll_Rd h.sOK
          ((callS Γ F fn args base x kv).compAll_Rf h.sOK ha)).1; exact ⟨Er, hEr⟩
      · obtain ⟨Er, hEr, _⟩ := h.argNames_rootE ((h.mem_N).mp ha).1; exact ⟨Er, hEr⟩
    obtain ⟨Er, hEr⟩ := hEr'
    have hlt := vlt (h.domlt _ _ hEr)
    rw [he] at hlt
    exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))

/-- AGORA-937 (turn-on 3): ... nor, substituted: what a region stands for
    is the caller's. -/
theorem lift_nosink_sub (h : CallH P Γ F x fn args base kv) {v : Var} {E : Entry} (hrb : E.mode ≠ .rootb)
    (hE : ∀ d0 ∈ E.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root) :
    ∀ d ∈ ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v E)).vdeps, ∀ k t,
      fn.params[k]? = some (.sink, t) → d.root ≠ base + 0 + k := by
  intro d hd k t hk he
  rw [RSetup.subE_vdeps] at hd
  obtain ⟨e, he', hde⟩ := List.mem_flatMap.mp hd
  rcases (callS Γ F fn args base x kv).mem_subD hde with rfl | ⟨w, _, _, hσ⟩
  · exact h.lift_nosink hrb hE d he' k t hk he
  · -- (what a region stands for: the caller's, a frozen root or a `thru` argument)
    obtain ⟨Er, hEr⟩ : ∃ Er, Γ d.root = some Er := by
      rcases List.mem_append.mp (RSetup.mem_allKinds (hσ.sub h.sOK)) with hr | hr
      · obtain ⟨_, Er, hEr, _⟩ := h.R_facts hr; exact ⟨Er, hEr⟩
      · obtain ⟨_, Er, hEr, _⟩ := h.thru_facts hr; exact ⟨Er, hEr⟩
    have hlt := vlt (h.domlt _ _ hEr)
    rw [he] at hlt
    exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))

theorem lift_noslot_sub (h : CallH P Γ F x fn args base kv) {v : Var} {E : Entry} (hrb : E.mode ≠ .rootb)
    (K : Nat → Prop)
    (hE : ∀ d0 ∈ E.path ++ E.held, (lendable fn d0.root ∧ ¬ K d0.root) ∨ fn.params.length ≤ d0.root) :
    ∀ d ∈ ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v E)).path ++
        ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE v E)).held,
      ∀ k, k < fn.params.length → K k → d.root ≠ base + 0 + k := by
  intro d hd k hkl hK he
  rw [RSetup.subE_path, RSetup.subE_held, ← List.flatMap_append] at hd
  obtain ⟨e, he', hde⟩ := List.mem_flatMap.mp hd
  rcases (callS Γ F fn args base x kv).mem_subD hde with rfl | ⟨w, _, _, hσ⟩
  · exact h.lift_noslot hrb K hE d he' k hkl hK he
  · -- (what a region stands for: the caller's, a frozen root or a `thru` argument)
    obtain ⟨Er, hEr⟩ : ∃ Er, Γ d.root = some Er := by
      rcases List.mem_append.mp (RSetup.mem_allKinds (hσ.sub h.sOK)) with hr | hr
      · obtain ⟨_, Er, hEr, _⟩ := h.R_facts hr; exact ⟨Er, hEr⟩
      · obtain ⟨_, Er, hEr, _⟩ := h.thru_facts hr; exact ⟨Er, hEr⟩
    have hlt := vlt (h.domlt _ _ hEr)
    rw [he] at hlt
    exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))

/-- AGORA-937 (turn-on 3): what a region stands for, the views its argument
    holds, is among what the arguments hold (`heldOfArgs`), which the
    caller's result and `inout` arguments hold after the call. -/
theorem σ_held (h : CallH P Γ F x fn args base kv) (v : Var) (hv : ¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn)) :
    (callS Γ F fn args base x kv).σ v ⊆ heldOfArgs Γ args := by
  intro d hd
  refine List.mem_append_left _ (mem_compAll.mpr ⟨d, h.callS_σ_Rd v hv hd, .self, Or.inl rfl, ?_⟩)
  rw [comp_self_r]

/-- AGORA-937 (3d): ... and so is what a region stands for, reached at any
    kind: the lift composes kinds. -/
theorem σC_held (h : CallH P Γ F x fn args base kv) {v : Var} (hv : ¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn))
    {k : Kind} {d : Dep}
    (hd : (callS Γ F fn args base x kv).σC v k d) : d ∈ heldOfArgs Γ args :=
  by
    obtain ⟨e0, he0, rfl, hk⟩ := hd
    exact List.mem_append_left _ (mem_compAll.mpr ⟨e0, h.callS_σ_Rd v hv he0, k.coarse,
      RSetup.kind4 (by simpa using hk) (Kind.coarse_isIdx k), rfl⟩)

/-- AGORA-1316 (stage 4c): what a region stands for, reached at any kind, is
    what its own argument holds. -/
theorem σC_arg (h : CallH P Γ F x fn args base kv) {v : Var} (hv : ¬ (fn.nvars ≤ v ∧ v - fn.nvars ∈ fn.thruOn))
    {k : Kind} {d : Dep} {W : List Var} (hW : args.getD (v - fn.nvars) 0 ∈ W)
    (hd : (callS Γ F fn args base x kv).σC v k d) : d ∈ compAll (argMem Γ W) := by
  obtain ⟨e0, he0, rfl, hk⟩ := hd
  obtain ⟨hint, hd'⟩ := h.callS_σ_arg v hv he0
  exact mem_compAll.mpr ⟨e0, mem_argMem.mpr ⟨_, hW, hint, hd'⟩, k.coarse,
    RSetup.kind4 (by simpa using hk) (Kind.coarse_isIdx k), rfl⟩

/-- AGORA-937 (turn-on 3): a lifted list of the callee's dependencies on
    lendable parameters or on regions, substituted, as the exits leave it: a
    region's stands for what its argument holds views of (`σC_arg`).
    AGORA-1316 (stage 4c): `W`, the arguments whose memory it may reach. -/
theorem lift_sub_sub (h : CallH P Γ F x fn args base kv) {L0 T X : List Dep} {W : List Var}
    (hL0 : ∀ d0 ∈ L0, (isOutRegion fn d0.root = true ∧ args.getD (d0.root - fn.nvars) 0 ∈ W) ∨
      (lendable fn d0.root ∧ argDeps Γ args (d0.root, d0.kind) ⊆ T ∧ d0.kind.isName = false ∧
        kindFits fn d0.root d0.kind ∧ args.getD d0.root 0 ∈ W))
    (hWF : argMemF Γ fn.params args ⊆ argMem Γ W)
    (hR : compAll (argMem Γ W) ++ argNames Γ args ⊆ T) (hX : X ⊆ (callS Γ F fn args base x kv).A) :
    ∀ d' ∈ rrL fn.params base 0 (callPe Γ fn.params args)
        ((rds (keptRen fn args base kv) L0 ++ X).flatMap (callS Γ F fn args base x kv).subD),
      (Γ d'.root).isSome ∧ d' ∈ T := by
  refine h.rr_sub (fun d hd => ?_) hR
  obtain ⟨e, he, hde⟩ := List.mem_flatMap.mp hd
  rcases List.mem_append.mp he with he | he
  · obtain ⟨d0, hd0, rfl⟩ := RSetup.mem_rds.mp he
    rcases hL0 d0 hd0 with ⟨hreg, hrW⟩ | ⟨hlen, hsub, hkn, hfit, hlW⟩
    · -- a region's: what it stands for, the views its argument holds
      have hσ := RSetup.mem_subD_pi h.sOK (S := callS Γ F fn args base x kv) (w := d0.root)
        (by rw [callS_isPi]; exact isOutRegion.reg hreg) hde
      obtain ⟨e0, he0, he, _⟩ := hσ
      have hR0 := RSetup.mem_allKinds (h.callS_σ_sub _ (isOutRegion.notThru hreg) he0)
      obtain ⟨_, Er, hEr, _⟩ := h.R_facts hR0
      exact Or.inl ⟨by rw [he]; show (Γ e0.root).isSome = true; rw [hEr]; rfl, hR (List.mem_append_left _ (h.σC_arg (isOutRegion.notThru hreg) hrW ⟨e0, he0, he, by assumption⟩))⟩
    · have hkeep : (callS Γ F fn args base x kv).subD (d0.ren (keptRen fn args base kv)) =
          [d0.ren (keptRen fn args base kv)] :=
        RSetup.subD_keep h.sOK (Or.inr ⟨d0.root, rfl, h.isPi_sig (Nat.le_of_lt hlen.1)⟩)
      rw [hkeep, List.mem_singleton] at hde; subst hde
      exact Or.inr ⟨d0.root, d0.kind, by simp [Dep.ren, keptRen_param hlen.1], hlen, hsub, hkn, hfit, hlW⟩
  · rw [RSetup.subD_keep h.sOK (Or.inl (RSetup.A_out h.sOK (hX he))), List.mem_singleton] at hde
    subst hde
    rcases RSetup.mem_A.mp (hX he) with hd | hd
    · obtain ⟨_, Er, hEr, _⟩ := h.R_facts ((callS Γ F fn args base x kv).compAll_Rd h.sOK
        ((callS Γ F fn args base x kv).compAll_Rf h.sOK hd)).1
      exact Or.inl ⟨by rw [hEr]; rfl, hR (List.mem_append_left _ (compAll_mono hWF hd))⟩
    · obtain ⟨Er, hEr, _⟩ := h.argNames_rootE ((h.mem_N).mp hd).1
      exact Or.inl ⟨by rw [hEr]; rfl, hR (List.mem_append_right _ ((h.mem_N).mp hd).1)⟩

theorem liftE_eq (S : RSetup) {v : Var} {E : Entry} (hrb : E.mode ≠ .rootb) :
    S.liftE v E = ⟨E.ty, liftMode E.mode, E.live,
      rds S.ρ E.path ++ (if E.mode.ownSlot || (E.fresh && E.ty != .int && E.mode != .dyn && E.mode != .region) then [] else S.A),
      rds S.ρ E.held ++ ownHeld E.mode.ownSlot E.ty (S.heldA E), E.dtor, E.dbind, E.fresh, E.heldFresh⟩ := by
  simp only [RSetup.liftE, hrb, ↓reduceIte]

/-- The callee's result, where the exits leave it. -/
theorem res_at (h : CallH P Γ F x fn args base kv) {Δa : Ctx} {Er : Entry}
    (hEr : Δa fn.params.length = some Er) (hErm : Er.mode = resMode fn)
    (hErv : ∀ d0 ∈ Er.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root) :
    exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa)
        (base + fn.params.length) =
      some (rrE fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er))) := by
  have hrb : Er.mode ≠ .rootb := by rw [hErm]; exact resMode_ne' fn
  refine exits_at h.pe_lt fn.params 0 _ ?_ (fun k p hkp _ he => ?_) (h.lift_nosink_sub hrb hErv)
  · rw [show base + fn.params.length = (callS Γ F fn args base x kv).ρ fn.params.length by
      rw [h.ρ_le (Nat.le_refl _), ren_res]]
    exact RSetup.canon_some h.sOK hEr (h.isPi_sig (Nat.le_refl _))
  · have hlt := lt_of_get hkp
    simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he
    rw [← he] at hlt; exact Nat.lt_irrefl _ hlt

/-- AGORA-1316: an entry where the exits leave it, depending on no `thru`
    slot, up to an owner's path. -/
theorem normE_rrE_wps (h : CallH P Γ F x fn args base kv) {E : Entry}
    (hE : ∀ d ∈ E.vdeps, ∀ p ∈ fn.thruOn, d.root ≠ base + p) :
    normE (rrE fn.wps base 0 (callS Γ F fn args base x kv).pe E) = normE (rrE fn.params base 0 (callPe Γ fn.params args) E) := by
  have hheld := h.rrL_wps (L := E.held) (fun d hd => hE d (by unfold Entry.vdeps; exact List.mem_append_right _ hd))
  by_cases ho : E.mode.ownSlot = true
  · simp [normE, rrE, ho, hheld]
  · have hpath := h.rrL_wps (L := E.path) (fun d hd => hE d (by unfold Entry.vdeps; simp [ho, hd]))
    simp [rrE, hpath, hheld]

/-- AGORA-1316: the parameters' exits with `thru` parameters (`Fn.wps`) leave
    what the exits before did, up to owners' paths, where every binding that
    outlives them depends on no parameter's slot that ends as a plain scope. -/
theorem exitsP_wps_path (h : CallH P Γ F x fn args base kv) {Δ : Ctx}
    (hΔ : ∀ y E, Δ y = some E → (∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + k) →
      ∀ d ∈ E.vdeps, ∀ k, k < fn.params.length →
        ((∃ t, fn.params[k]? = some (.sink, t)) ∨ k ∈ fn.thruOn) → d.root ≠ base + k) :
    PathEq (exitsP fn.params base 0 (callPe Γ fn.params args) Δ) (exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe Δ) := by
  intro y
  by_cases hslot : ∃ k p, fn.params[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧ y = base + k
  · obtain ⟨k, p, hk, hni, rfl⟩ := hslot
    have hkl : k < fn.params.length := lt_of_get hk
    obtain ⟨q, hq⟩ : ∃ q, fn.wps[k]? = some q :=
      ⟨_, List.getElem?_eq_getElem (by rw [Fn.length_wps]; exact hkl)⟩
    have hqi : ∀ b, q.1 ≠ .inout b := fun b he => by
      obtain ⟨qm, qt⟩ := q
      simp only at he; subst he
      rw [Fn.wps_inout.mp hq] at hk; cases hk; exact hni b rfl
    have e1 := exits_slot (base := base) (pe := (callS Γ F fn args base x kv).pe) fn.wps 0 Δ k q hq hqi
    have e2 := exits_slot (base := base) (pe := callPe Γ fn.params args) fn.params 0 Δ k p hk hni
    simp only [Nat.add_zero] at e1 e2
    rw [e1, e2]
  · have hy : ∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + k :=
      fun k p hk hni he => hslot ⟨k, p, hk, hni, he⟩
    cases hE : Δ y with
    | none => rw [exits_none _ _ _ hE, exits_none _ _ _ hE]
    | some E =>
      have hav := hΔ y E hE hy
      rw [exits_at h.peS_lt fn.wps 0 Δ hE (fun k q hq hqi he => ?_) (fun d hd k t hk he => ?_),
        exits_at h.pe_lt fn.params 0 Δ hE (fun k p hk hni he => hy k p hk hni (by simpa using he))
          (fun d hd k t hk he => hav d hd k (lt_of_get hk) (Or.inl ⟨t, hk⟩) (by simpa using he))]
      · simp only [Option.map_some]
        rw [h.normE_rrE_wps (fun d hd p hp => hav d hd p (lt_of_get (Fn.mem_thruOn hp).choose_spec) (Or.inr hp))]
      · have hkl : k < fn.params.length := by
          have := (List.getElem?_eq_some_iff.mp hq).1; rwa [Fn.length_wps] at this
        obtain ⟨p, hp⟩ : ∃ p, fn.params[k]? = some p := ⟨_, List.getElem?_eq_getElem hkl⟩
        refine hy k p hp (fun b hb => ?_) (by simpa using he)
        obtain ⟨pm, pt⟩ := p
        simp only at hb; subst hb
        exact hqi b (by rw [Fn.wps_inout.mpr hp] at hq; cases hq; rfl)
      · have hkl : k < fn.params.length := by
          have := (List.getElem?_eq_some_iff.mp hk).1; rwa [Fn.length_wps] at this
        by_cases hkt : k ∈ fn.thruOn
        · exact hav d hd k hkl (Or.inr hkt) (by simpa using he)
        · rw [Fn.wps_not hkt] at hk
          exact hav d hd k hkl (Or.inl ⟨t, hk⟩) (by simpa using he)

/-- AGORA-1316: the parameters' exits with `thru` parameters (`Fn.wps`) are
    the exits as before, where every binding that outlives them depends on
    no parameter's slot that ends as a plain scope. -/
theorem exitsP_wps (h : CallH P Γ F x fn args base kv) {Δ : Ctx}
    (hΔ : ∀ y E, Δ y = some E → (∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + k) →
      ∀ d ∈ E.path ++ E.held, ∀ k, k < fn.params.length →
        ((∃ t, fn.params[k]? = some (.sink, t)) ∨ k ∈ fn.thruOn) → d.root ≠ base + k) :
    exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe Δ = exitsP fn.params base 0 (callPe Γ fn.params args) Δ := by
  funext y
  by_cases hslot : ∃ k p, fn.params[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧ y = base + k
  · obtain ⟨k, p, hk, hni, rfl⟩ := hslot
    have hkl : k < fn.params.length := lt_of_get hk
    obtain ⟨q, hq⟩ : ∃ q, fn.wps[k]? = some q :=
      ⟨_, List.getElem?_eq_getElem (by rw [Fn.length_wps]; exact hkl)⟩
    have hqi : ∀ b, q.1 ≠ .inout b := fun b he => by
      obtain ⟨qm, qt⟩ := q
      simp only at he; subst he
      rw [Fn.wps_inout.mp hq] at hk; cases hk; exact hni b rfl
    have e1 := exits_slot (base := base) (pe := (callS Γ F fn args base x kv).pe) fn.wps 0 Δ k q hq hqi
    have e2 := exits_slot (base := base) (pe := callPe Γ fn.params args) fn.params 0 Δ k p hk hni
    simp only [Nat.add_zero] at e1 e2
    rw [e1, e2]
  · have hy : ∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + k :=
      fun k p hk hni he => hslot ⟨k, p, hk, hni, he⟩
    cases hE : Δ y with
    | none => rw [exits_none _ _ _ hE, exits_none _ _ _ hE]
    | some E =>
      have hav := hΔ y E hE hy
      have hvd : ∀ d ∈ E.vdeps, d ∈ E.path ++ E.held := fun d hd => by
        unfold Entry.vdeps at hd; rcases List.mem_append.mp hd with hd | hd
        · split at hd
          · cases hd
          · exact List.mem_append_left _ hd
        · exact List.mem_append_right _ hd
      rw [exits_at h.peS_lt fn.wps 0 Δ hE (fun k q hq hqi he => ?_) (fun d hd k t hk he => ?_),
        exits_at h.pe_lt fn.params 0 Δ hE (fun k p hk hni he => hy k p hk hni (by simpa using he))
          (fun d hd k t hk he => hav d (hvd d hd) k (lt_of_get hk) (Or.inl ⟨t, hk⟩) (by simpa using he)),
        h.rrE_wps (fun d hd p hp => hav d hd p (lt_of_get (Fn.mem_thruOn hp).choose_spec) (Or.inr hp))]
      · have hkl : k < fn.params.length := by
          have := (List.getElem?_eq_some_iff.mp hq).1; rwa [Fn.length_wps] at this
        obtain ⟨p, hp⟩ : ∃ p, fn.params[k]? = some p := ⟨_, List.getElem?_eq_getElem hkl⟩
        refine hy k p hp (fun b hb => ?_) (by simpa using he)
        obtain ⟨pm, pt⟩ := p
        simp only at hb; subst hb
        exact hqi b (by rw [Fn.wps_inout.mpr hp] at hq; cases hq; rfl)
      · have hkl : k < fn.params.length := by
          have := (List.getElem?_eq_some_iff.mp hk).1; rwa [Fn.length_wps] at this
        by_cases hkt : k ∈ fn.thruOn
        · exact hav d (hvd d hd) k hkl (Or.inr hkt) (by simpa using he)
        · rw [Fn.wps_not hkt] at hk
          exact hav d (hvd d hd) k hkl (Or.inl ⟨t, hk⟩) (by simpa using he)

/-- AGORA-1316: the result where the call's scopes end, with `thru`
    parameters (`Fn.wps`): as before, nothing of it depending on a `thru`
    slot (`isOutRegion`, `thruOK`). -/
theorem res_atW (h : CallH P Γ F x fn args base kv) {Δa : Ctx} {Er : Entry}
    (hEr : Δa fn.params.length = some Er) (hErm : Er.mode = resMode fn)
    (hErv : ∀ d0 ∈ Er.path ++ Er.held, (lendable fn d0.root ∧ d0.root ∉ fn.thruOn) ∨ fn.params.length ≤ d0.root) :
    exitsP fn.wps base 0 (callS Γ F fn args base x kv).pe ((callS Γ F fn args base x kv).canon Δa) (base + fn.params.length) =
      some (rrE fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er))) := by
  have hrb : Er.mode ≠ .rootb := by rw [hErm]; exact resMode_ne' fn
  have hav := h.lift_noslot_sub (v := fn.params.length) hrb (fun k => k ∈ fn.thruOn) hErv
  have hav' : ∀ d ∈ ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er)).path ++
      ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er)).held, ∀ p ∈ fn.thruOn, d.root ≠ base + p :=
    fun d hd p hp => by
      have := hav d hd p (lt_of_get (Fn.mem_thruOn hp).choose_spec) hp
      simpa using this
  rw [← h.rrE_wps hav']
  refine exits_at h.peS_lt fn.wps 0 _ ?_ (fun k p hkp _ he => ?_) (fun d hd k t hk => ?_)
  · rw [show base + fn.params.length = (callS Γ F fn args base x kv).ρ fn.params.length by
      rw [h.ρ_le (Nat.le_refl _), ren_res]]
    exact RSetup.canon_some h.sOK hEr (h.isPi_sig (Nat.le_refl _))
  · have hlt : k < fn.wps.length := (List.getElem?_eq_some_iff.mp hkp).1
    rw [Fn.length_wps] at hlt
    simp only [Nat.add_zero, Nat.add_left_cancel_iff] at he
    rw [← he] at hlt; exact Nat.lt_irrefl _ hlt
  · have hdv : d ∈ ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er)).path ++
        ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er)).held := by
      unfold Entry.vdeps at hd; rcases List.mem_append.mp hd with hd | hd
      · split at hd
        · cases hd
        · exact List.mem_append_left _ hd
      · exact List.mem_append_right _ hd
    by_cases hkt : k ∈ fn.thruOn
    · simpa using hav' d hdv k hkt
    · rw [Fn.wps_not hkt] at hk
      have hkl : k < fn.params.length := lt_of_get hk
      refine h.lift_noslot_sub (v := fn.params.length) hrb (fun k => ∃ t, fn.params[k]? = some (.sink, t))
        (fun d0 hd0 => (hErv d0 hd0).imp_left fun ⟨⟨hl, hm⟩, _⟩ => ⟨⟨hl, hm⟩, fun ⟨t', ht'⟩ => ?_⟩) d hdv k hkl ⟨t, hk⟩
      rw [List.getElem?_eq_getElem hl] at ht'
      rcases hm with hm | ⟨b, hm⟩ <;> rw [Option.some.inj ht'] at hm <;> cases hm

/-- AGORA-1316 (stage 4c): an argument the result may reach: one that is no
    text, or that the summary lends the result out of. -/
theorem mem_resArgs (h : CallH P Γ F x fn args base kv) {j : Nat} (hj : j < fn.params.length)
    (ht : (fn.params[j].2.isText && (fn.resFree && !fn.lendsAt j)) = false) :
    args.getD j 0 ∈ resArgs fn args := by
  have hjl : j < args.length := h.len ▸ hj
  exact mem_resArgs_iff.mpr ⟨j, by simp [List.getD, hjl], by
    unfold Fn.textAt; rw [List.getElem?_eq_getElem hj]; exact ht⟩

theorem lends_arg (h : CallH P Γ F x fn args base kv) {jk : Nat × Kind} (hj : jk.1 < fn.params.length)
    (hjk : jk ∈ fn.lends ++ fn.rholds) : args.getD jk.1 0 ∈ resArgs fn args :=
  h.mem_resArgs hj (by rw [Fn.lendsAt_of hjk]; simp)

/-- AGORA-1316 (stage 4c): a region the result may leave the call through is
    one of an argument the result may reach. -/
theorem resRegion_arg (h : CallH P Γ F x fn args base kv) {r : Nat} (hr : isResRegion fn r = true) :
    isOutRegion fn r = true ∧ args.getD (r - fn.nvars) 0 ∈ resArgs fn args := by
  have hlt := isRegionIdx_lt (isOutRegion.reg (isResRegion.out hr))
  refine ⟨isResRegion.out hr, h.mem_resArgs hlt ?_⟩
  unfold isResRegion Fn.textAt at hr
  rw [List.getElem?_eq_getElem hlt, Bool.and_eq_true, Bool.not_eq_true'] at hr
  exact hr.2

/-- ... what the call freezes is held by arguments that are no text (a text
    has a region). -/
theorem argMemF_res (h : CallH P Γ F x fn args base kv) :
    argMemF Γ fn.params args ⊆ argMem Γ (resArgs fn args) := fun d hd => by
  obtain ⟨i, hi, hreg, hn, hd⟩ := mem_argMemF.mp hd
  have hi' : i < fn.params.length := h.len ▸ hi
  refine mem_argMem.mpr ⟨_, h.mem_resArgs hi' ?_, hn, hd⟩
  suffices ht : fn.params[i].2.isText = false by rw [ht]; rfl
  rw [List.getElem?_eq_getElem hi'] at hreg
  have hreg : fn.params[i].2.holdsView = false := by simpa [regioned] using hreg
  revert hreg; generalize fn.params[i].2 = t
  intro ht; unfold Ty.isText; split
  · simp [Ty.holdsView] at ht
  · rfl

theorem res_props (h : CallH P Γ F x fn args base kv) {Er : Entry} (hErl : Er.live = true)
    (hErt : Er.ty = fn.resTy) (hErm : Er.mode = resMode fn)
    (hErp : ∀ d ∈ Er.path, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.lends)
    (hErh : ∀ d ∈ Er.held, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.rholds)
    (hEr0 : fn.resOwn = true → fn.resTy.holdsView = false → Er.held = []) :
    let Er' := rrE fn.params base 0 (callPe Γ fn.params args)
      ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE fn.params.length Er))
    Er'.live = true ∧ Er'.mode = resMode fn ∧ Er'.ty = fn.resTy ∧
    ((resMode fn).ownSlot = false → ∀ d ∈ Er'.path, (Γ d.root).isSome ∧ d ∈ (callRes Γ fn args).path) ∧
    (∀ d ∈ Er'.held, (Γ d.root).isSome ∧ d ∈ (callRes Γ fn args).held) := by
  obtain ⟨_, _, _, _, _, _, _, hlends, hrholds, _, hfits, _⟩ := h.fnok
  have hrb : Er.mode ≠ .rootb := by rw [hErm]; exact resMode_ne' fn
  have hl : ∀ jk ∈ fn.lends, argDeps Γ args jk ⊆ (callRes Γ fn args).path := fun jk hjk d hd =>
    List.mem_append_left _ (List.mem_flatMap.mpr ⟨jk, hjk, hd⟩)
  simp only [rrE, RSetup.subE_path, RSetup.subE_held, RSetup.subE_live, RSetup.subE_mode, RSetup.subE_ty,
    liftE_eq _ hrb]
  simp only [hErm, RSetup.liftMode_resMode]
  refine ⟨hErl, by first | rfl | trivial, hErt, fun ho => ?_, ?_⟩
  · simp only [ho]
    -- AGORA-937 (turn-on 4): a borrow of a region stands for what its
    -- argument holds views of, which the result borrows (`heldOfArgs`)
    exact h.lift_sub_sub (fun d0 hd0 => (hErp d0 hd0).imp h.resRegion_arg fun hr => ⟨(hlends _ hr).1, hl _ hr,
      (hlends _ hr).2, hfits _ (List.mem_append_left _ hr), h.lends_arg (hlends _ hr).1.1 (List.mem_append_left _ hr)⟩)
      h.argMemF_res (fun d hd => List.mem_append_right _ (by rw [heldOfRes_eq]; exact hd)) (by split <;> simp)
  · rw [RSetup.resMode_ownSlot, hErt]
    by_cases hc0 : (fn.resOwn && !fn.resTy.holdsView) = true
    · -- an owned result of a type that holds no views holds nothing
      simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hc0
      rw [hEr0 hc0.1 hc0.2]
      simp [ownHeld, hc0.1, hc0.2, rds, rrL_nil]
    · have hT : (callRes Γ fn args).held = fn.rholds.flatMap (argDeps Γ args) ++ heldOfRes Γ fn args := by
        simp only [callRes, ownHeld, hc0, Bool.false_eq_true, ↓reduceIte]
      rw [hT]
      -- AGORA-937 (turn-on 3): a view of a region stands for what its
      -- argument holds views of, which the result holds (`heldOfArgs`)
      exact h.lift_sub_sub (fun d0 hd0 => (hErh d0 hd0).imp h.resRegion_arg fun hr => ⟨(hrholds _ hr).1,
        fun d hd => List.mem_append_left _ (List.mem_flatMap.mpr ⟨_, hr, hd⟩),
        (hrholds _ hr).2, hfits _ (List.mem_append_right _ hr), h.lends_arg (hrholds _ hr).1.1 (List.mem_append_right _ hr)⟩)
        h.argMemF_res (fun d hd => List.mem_append_right _ (by rw [heldOfRes_eq]; exact hd)) ((ownHeld_sub _ _ _).trans ((callS Γ F fn args base x kv).heldA_sub _))

/-- An `inout` argument, where the exits leave it (AGORA-937: lifted, then
    substituted; turn-on 3: a view of a region stands for what its argument
    holds views of, which the argument holds after the call, `heldOfArgs`). -/
theorem inout_at (h : CallH P Γ F x fn args base kv) {Δa : Ctx} {i : Nat} {b : Eff} {t : Ty}
    (hip : fn.params[i]? = some (.inout b, t)) {Ei : Entry} (hEi : Δa i = some Ei) (hEim : Ei.mode = .inout b)
    (hEih : ∀ d ∈ Ei.held, isOutRegion fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) :
    exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) (args.getD i 0) =
      some (rrE fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE i Ei))) ∧
    ∀ d ∈ (rrE fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x kv).subE ((callS Γ F fn args base x kv).liftE i Ei))).held,
      (Γ d.root).isSome ∧
      d ∈ (argE Γ (args.getD i 0)).held ++ outHeld Γ fn args i ++ heldOfArgs Γ args := by
  obtain ⟨_, hnv, _, _, _, _, _, _, _, houts, _, hofits, _⟩ := h.fnok
  have hrb : Ei.mode ≠ .rootb := by rw [hEim]; simp
  have hρ : callRen fn.params args base i = args.getD i 0 := by unfold callRen; rw [hip]
  have hil := lt_of_get hip
  have hvd : ∀ d0 ∈ Ei.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root := by
    intro d0 hd0
    have hh : d0 ∈ Ei.held := by
      unfold Entry.vdeps at hd0; rw [hEim] at hd0; simpa [Mode.ownSlot] using hd0
    rcases hEih d0 hh with hr | ho
    · exact Or.inr (Nat.le_trans (Nat.le_of_lt hnv) (isRegionIdx_ge (isOutRegion.reg hr)))
    · exact Or.inl (houts _ ho).1
  refine ⟨exits_at h.pe_lt fn.params 0 _ ?_ (fun k p hkp _ he => ?_) (h.lift_nosink_sub hrb hvd), ?_⟩
  · rw [← hρ, ← h.ρ_le (Nat.le_of_lt hil)]; exact RSetup.canon_some h.sOK hEi (h.isPi_sig (Nat.le_of_lt hil))
  · have hlt := h.argLt hil
    rw [he] at hlt
    exact absurd hlt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))
  · simp only [rrE, RSetup.subE_held]
    simp only [liftE_eq _ hrb]
    refine h.lift_sub_sub (W := args) (fun d0 hd0 => (hEih d0 hd0).imp (fun hr => ⟨hr,
        RSetup.getD_mem' (h.len ▸ isRegionIdx_lt (isOutRegion.reg hr))⟩) fun ho => ⟨(houts _ ho).1, fun d hd => ?_,
      (houts _ ho).2.1, hofits _ ho, RSetup.getD_mem' (h.len ▸ (houts _ ho).1.1)⟩)
      argMemF_sub (fun d hd => List.mem_append_right _ hd) ((ownHeld_sub _ _ _).trans ((callS Γ F fn args base x kv).heldA_sub _))
    refine List.mem_append_left _ (List.mem_append_right _ ?_)
    unfold outHeld
    exact List.mem_flatMap.mpr ⟨(i, d0.root, d0.kind), List.mem_filter.mpr ⟨ho, by simp⟩, hd⟩

end CallH

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {base : Nat} {kv : KeptV}

/-- A frame binding, where the exits leave it. -/
theorem frame_at (h : CallH P Γ F x fn args base kv) {Δa : Ctx} {y : Var}
    (hy : ∀ v, keptRen fn args base kv v ≠ y) (hyx : y ≠ x) {E1 : Entry}
    (h1 : callPost Γ fn args y = some E1) :
    exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x kv).canon Δa) y =
      some (rrE fn.params base 0 (callPe Γ fn.params args) E1.clean) ∧
    (∀ d ∈ (rrE fn.params base 0 (callPe Γ fn.params args) E1.clean).vdeps, (Γ d.root).isSome) ∧
    EntryWeaker (rrE fn.params base 0 (callPe Γ fn.params args) E1.clean) E1 ∧
    (E1.live = true → (E1.ty ≠ .int ∨ E1.mode = .rootb) →
      ∀ d ∈ E1.vdeps, d ∈ (rrE fn.params base 0 (callPe Γ fn.params args) E1.clean).vdeps) := by
  have hc : (callS Γ F fn args base x kv).canon Δa y = some E1.clean := by
    rw [RSetup.canon_frame _ hy, h.frame_of hy hyx, h1]; rfl
  have hylt := h.post_lt h1
  have hyk : ∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + 0 + k := by
    intro k p _ _ he
    rw [he] at hylt
    exact absurd hylt (Nat.not_lt.mpr (Nat.le_trans (Nat.le_add_right _ 0) (Nat.le_add_right _ k)))
  by_cases hcl : ¬ E1.fixed ∧ (E1.ty = .int ∨ E1.live = false)
  · have hlive : E1.live = true → (E1.ty ≠ .int ∨ E1.mode = .rootb) → False := fun hl hn => by
      rcases hn with hn | hm
      · rcases hcl.2 with h' | h'
        · exact hn h'
        · rw [hl] at h'; cases h'
      · exact hcl.1 (Or.inl hm)
    by_cases hdk : E1.dbind = true ∧ E1.mode.ownSlot = true ∧ E1.ty ≠ .int
    · -- a dead binding `letd` made: what it views in memory stays, bound in the caller
      have hce : E1.clean = { E1 with path := [], held := memDeps E1.held } := by
        unfold Entry.clean; rw [ite_eq_left hcl, ite_eq_left hdk]
      have hroots : ∀ d ∈ memDeps E1.held, (Γ d.root).isSome ∧ d.root < base + 0 := by
        intro d hd
        have hd' := List.mem_filter.mp hd
        have hnm : d.kind.isName = false := by simpa using hd'.2
        have hdv : d ∈ E1.vdeps := by simp [Entry.vdeps, hdk.2.1, hd'.1]
        obtain ⟨Er, hEr, _⟩ := h.postwf.dtor y E1 h1 hdk.1 hdk.2.1 (Or.inl hdk.2.2) d hdv hnm
        exact ⟨by rw [← h.postdm.1, hEr]; rfl, h.post_lt hEr⟩
      have hheld : rrL fn.params base 0 (callPe Γ fn.params args) (memDeps E1.held) = memDeps E1.held :=
        rrL_id _ _ _ fun d hd => (hroots d hd).2
      have hrr : rrE fn.params base 0 (callPe Γ fn.params args) E1.clean = E1.clean := by
        rw [hce]; simp [rrE, rrL_nil, hheld]
      have hvd : E1.clean.vdeps = memDeps E1.held := by
        rw [hce]; simp [Entry.vdeps, hdk.2.1]
      refine ⟨?_, ?_, ?_, ?_⟩
      · rw [exits_at h.pe_lt fn.params 0 _ hc hyk (fun d hd k t hk he => by
          rw [hvd] at hd
          have := (hroots d hd).2
          rw [he] at this
          exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ k))), hrr]
      · rw [hrr, hvd]; exact fun d hd => (hroots d hd).1
      · rw [hrr, hce]
        exact ⟨rfl, rfl, fun hf => absurd hf hcl.1,
          fun hl => ⟨hl, fun _ => List.nil_subset _, fun d h => (List.mem_filter.mp h).1⟩,
          fun hd => ⟨hd, fun d h => (List.mem_filter.mp h).1⟩, rfl, fun hd => Or.inl hd,
          fun _ _ _ d hnm => by simp [memDeps, List.mem_filter, hnm],
      fun _ _ _ hfr => (by fresh_ew),
      fun _ _ hhf => by heldfresh_ew⟩
      · exact fun hl hn => (hlive hl hn).elim
    · have hce : E1.clean = { E1 with path := [], held := [] } := by
        unfold Entry.clean; rw [ite_eq_left hcl, ite_eq_right hdk]
      have hrr : rrE fn.params base 0 (callPe Γ fn.params args) E1.clean = { E1 with path := [], held := [] } := by
        rw [hce]; simp [rrE, rrL_nil]
      have hv0 : ({ E1 with path := [], held := [] } : Entry).vdeps = [] := by
        unfold Entry.vdeps; cases E1.mode.ownSlot <;> rfl
      refine ⟨?_, ?_, ?_, ?_⟩
      · rw [exits_at h.pe_lt fn.params 0 _ hc hyk (fun d hd => by rw [hce, hv0] at hd; cases hd)]
      · rw [hrr, hv0]; intro d hd; cases hd
      · rw [hrr]
        refine ⟨rfl, rfl, fun hf => absurd hf hcl.1, fun hl => ⟨hl, fun _ => by simp, by simp⟩,
          by intro h; simp_all, rfl, fun hd => Or.inl hd, fun hdb hos hn => absurd ⟨hdb, hos, ?_⟩ hdk,
      fun _ _ _ hfr => (by fresh_ew),
      fun _ _ hhf => hhf⟩
        rcases hn with hn | hn
        · exact hn
        · simp only at hos hn; rw [hn] at hos; cases hos
      · exact fun hl hn => (hlive hl hn).elim
  · have hce : E1.clean = E1 := by unfold Entry.clean; rw [ite_eq_right hcl]
    have hl : E1.live = true := by
      by_cases hrb : E1.fixed
      · exact h.post_live_rootb h1 (by
          rcases hrb with hrb | ⟨b, hb, _⟩
          · exact hrb
          · obtain ⟨E0, h0, hm0, _⟩ := h.postdt.2 y E1 h1
            exact absurd (hm0 ▸ hb : E0.mode = .inout b) (h.noio y E0 b h0))
      · cases hlv : E1.live
        · exact absurd ⟨hrb, Or.inr hlv⟩ hcl
        · rfl
    have hn : E1.ty ≠ .int ∨ E1.mode = .rootb := by
      by_cases hrb : E1.mode = .rootb
      · exact Or.inr hrb
      · exact Or.inl fun ht => hcl ⟨fun hf => by
          rcases hf with hf | ⟨b, hb, _⟩
          · exact hrb hf
          · obtain ⟨E0, h0, hm0, _⟩ := h.postdt.2 y E1 h1
            exact absurd (hm0 ▸ hb : E0.mode = .inout b) (h.noio y E0 b h0), Or.inl ht⟩
    have hroots : ∀ d ∈ E1.vdeps, (Γ d.root).isSome ∧ d.root < base + 0 := by
      intro d hd
      obtain ⟨Er, hEr, _⟩ := h.postwf y E1 h1 hl hn d.root (List.mem_map_of_mem hd)
      refine ⟨by rw [← h.postdm.1, hEr]; rfl, h.post_lt hEr⟩
    have hpath : E1.mode.ownSlot = false → rrL fn.params base 0 (callPe Γ fn.params args) E1.path = E1.path :=
      fun ho => rrL_id _ _ _ fun d hd => (hroots d (by simp [Entry.vdeps, ho, hd])).2
    have hheld : rrL fn.params base 0 (callPe Γ fn.params args) E1.held = E1.held :=
      rrL_id _ _ _ fun d hd => (hroots d (by simp [Entry.vdeps, hd])).2
    have hvd : (rrE fn.params base 0 (callPe Γ fn.params args) E1).vdeps = E1.vdeps := by
      unfold Entry.vdeps rrE
      cases ho : E1.mode.ownSlot
      · simp only [Bool.false_eq_true, ↓reduceIte]; rw [hpath ho, hheld]
      · simp only [↓reduceIte]; rw [hheld]
    refine ⟨?_, ?_, ?_, ?_⟩
    · rw [exits_at h.pe_lt fn.params 0 _ hc hyk (fun d hd k t hk he => by
        rw [hce] at hd
        have := (hroots d hd).2
        rw [he] at this
        exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ k)))]
    · rw [hce, hvd]; exact fun d hd => (hroots d hd).1
    · rw [hce]
      refine ⟨rfl, rfl, fun hrb => ?_, fun _ => ⟨hl, fun ho => ?_, ?_⟩,
      fun hd => ⟨hd, by
        show rrL fn.params base 0 (callPe Γ fn.params args) E1.held ⊆ E1.held
        rw [hheld]; exact List.Subset.refl _⟩, rfl, fun hd => Or.inl hd, fun _ _ _ d _ => by
        show d ∈ E1.held ↔ d ∈ rrL fn.params base 0 (callPe Γ fn.params args) E1.held
        rw [hheld],
      fun _ _ hb hfr => ⟨hfr, by
        show E1.path ⊆ rrL fn.params base 0 (callPe Γ fn.params args) E1.path
        rw [hpath (by rw [hb]; rfl)]; exact List.Subset.refl _⟩,
      fun _ _ hhf => hhf⟩
      · have hrb' : E1.mode = .rootb := by
          rcases hrb with hrb | ⟨b, hb, _⟩
          · exact hrb
          · obtain ⟨E0, h0, hm0, _⟩ := h.postdt.2 y E1 h1
            exact absurd (hm0 ▸ hb : E0.mode = .inout b) (h.noio y E0 b h0)
        have ho : E1.mode.ownSlot = false := by rw [hrb']; rfl
        show E1 = { E1 with path := _, held := _ }
        rw [hpath ho, hheld]
      · show rrL fn.params base 0 (callPe Γ fn.params args) E1.path ⊆ E1.path
        rw [hpath ho]; exact List.Subset.refl _
      · show rrL fn.params base 0 (callPe Γ fn.params args) E1.held ⊆ E1.held
        rw [hheld]; exact List.Subset.refl _
    · intro _ _ d hd; rw [hce, hvd]; exact hd

theorem dom_ne (h : CallH P Γ F x fn args base kv) {r : Var} (hr : (Γ r).isSome) :
    r ≠ x ∧ r ≠ base + fn.params.length := by
  obtain ⟨E, hE⟩ := Option.isSome_iff_exists.mp hr
  refine ⟨fun e => (by rw [e, h.fresh] at hE; cases hE), fun e => ?_⟩
  have hlt := h.domlt r E hE
  rw [e] at hlt
  exact absurd hlt (Nat.not_lt.mpr (Nat.le_add_right _ _))

theorem chain_id (h : CallH P Γ F x fn args base kv) {E : Entry} (hE : ∀ d ∈ E.vdeps, (Γ d.root).isSome) (o : Bool) :
    killE .replace false (base + fn.params.length) (killE .replace false x
      (if o then killE .replace false (base + fn.params.length) E else E)) = E := by
  have hn : ∀ d ∈ E.vdeps, d.root ≠ base + fn.params.length := fun d hd => (h.dom_ne (hE d hd)).2
  have hx : ∀ d ∈ E.vdeps, d.root ≠ x := fun d hd => (h.dom_ne (hE d hd)).1
  have h1 : (if o then killE .replace false (base + fn.params.length) E else E) = E := by
    cases o
    · rfl
    · exact killE_nohit hn
  rw [h1, killE_nohit hx, killE_nohit hn]

theorem post_none_ge (h : CallH P Γ F x fn args base kv) {y : Var} (hy : base ≤ y) : callPost Γ fn args y = none := by
  cases h1 : callPost Γ fn args y with
  | none => rfl
  | some E => exact absurd (h.post_lt h1) (Nat.not_lt.mpr hy)

/-- AGORA-1077: a borrowed parameter of the caller holds in memory nothing
    rooted at the call's binding nor at an argument the call changes: it is
    anchored where the call moves nothing (`RootbAnchRS`). -/
theorem anch_ne (h : CallH P Γ F x fn args base kv) {q : Var} {E0 : Entry}
    (h0 : Γ q = some E0) (hm0 : E0.mode = .rootb) {d : Dep} (hd0 : d ∈ E0.vdeps)
    (hnm : d.kind.isName = false) :
    d.root ≠ x ∧ ∀ i b t, fn.params[i]? = some (.inout b, t) → args.getD i 0 ≠ d.root := by
  have hb : d.kind.bound = .none := by
    cases hk : d.kind <;> simp_all [Kind.bound, Kind.isName]
  refine ⟨fun he => ?_, fun i b t hp hv => ?_⟩
  · rcases h.anch q E0 h0 hm0 d hd0 hb with hF | ⟨_, Er, hEr, _⟩ | ⟨_, _, Er, hEr, _⟩
    · exact h.xF (he ▸ hF)
    · rw [he, h.fresh] at hEr; cases hEr
    · rw [he, h.fresh] at hEr; cases hEr
  · have hvl : i < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
    have hpv : fn.params[i] = (.inout b, t) := (List.getElem?_eq_some_iff.mp hp).2
    obtain ⟨Ea, hEa, _, hok, hmvs, _⟩ := h.arg i hvl
    have hnF := (hmvs (by rw [hpv]; rfl)).1
    rcases h.anch q E0 h0 hm0 d hd0 hb with hF | ⟨_, Er, hEr, hmr, _⟩ | ⟨_, hna, _⟩
    · exact hnF (hv ▸ hF)
    · rw [← hv, hEa] at hEr; cases hEr
      rw [hpv] at hok; obtain ⟨_, hcd, _⟩ := hok
      rcases hcd with h' | ⟨_, h', _⟩ <;> rw [h'] at hmr <;> cases hmr
    · exact hna (hv ▸ RSetup.getD_mem' (h.len ▸ hvl))

/-- ... and after the call it holds what it held before. -/
theorem post_rootb_anch (h : CallH P Γ F x fn args base kv) {q : Var} {E1 : Entry}
    (hq : callPost Γ fn args q = some E1) (hm : E1.mode = .rootb) {d : Dep} (hd : d ∈ E1.vdeps)
    (hnm : d.kind.isName = false) :
    d.root ≠ x ∧ ∀ i b t, fn.params[i]? = some (.inout b, t) → args.getD i 0 ≠ d.root := by
  obtain ⟨E2, h2, -, hm2, hp2, hh2, -⟩ := killNames_get _ hq
  obtain ⟨Ey, hEy, hmy⟩ := h.postdm.2 q E1 hq
  have hmy' : Ey.mode = .rootb := by rw [← hmy]; exact hm
  have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ q := by
    intro pa hpa hmo hpy
    obtain ⟨k, hk, _, rfl⟩ := RSetup.mem_zip_getD hpa
    simp only at hmo hpy
    obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg k hk
    rw [hpy, hEy] at hEa; cases hEa
    generalize hp : fn.params[k] = p at hmo hok
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp => cases hmo
    | sink => obtain ⟨_, hmo', _⟩ := hok; rw [hmy'] at hmo'; cases hmo'
    | inout b => obtain ⟨_, hcd, _⟩ := hok; exact hcd.not_rootb hmy'
  obtain ⟨E0, h0, -, hm0, hp0, hh0, -⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
  have hm0' : E0.mode = .rootb := by rw [← hm0, ← hm2]; exact hm
  have hd0 : d ∈ E0.vdeps := by unfold Entry.vdeps at hd ⊢; rwa [← hm0, ← hp0, ← hh0, ← hm2, ← hp2, ← hh2]
  exact h.anch_ne h0 hm0' hd0 hnm

/-- What the exits, the result's move and the end of the result's scope
    leave is at least as strong as the context the summary promises. -/
theorem fin_weaker (h : CallH P Γ F x fn args base none) {Δa : Ctx} (hdt : DomTy (sigCtxT fn) Δa) {Er : Entry}
    (hErl : Er.live = true) (hErt : Er.ty = fn.resTy) (hErm : Er.mode = resMode fn)
    (hErp : ∀ d ∈ Er.path, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.lends)
    (hErh : ∀ d ∈ Er.held, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.rholds)
    (hEr0 : fn.resOwn = true → fn.resTy.holdsView = false → Er.held = [])
    (hio : ∀ i (hi : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δa i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isOutRegion fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = []))
    (hErd : Er.dtor = false) (hΔf : ∀ v E, Δa v = some E → E.dtor = false ∧ E.dbind = false)
    (Γ3 : Ctx)
    (hΓ3 : Γ3 = setE (A2.kill .replace false x
          (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length)
              (exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x none).canon Δa)))
            (base + fn.params.length)
              { rrE fn.params base 0 (callPe Γ fn.params args)
                  ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er)) with live := false, dtor := false }
           else exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x none).canon Δa)))
          x (if fn.resOwn then { (⟨(rrE fn.params base 0 (callPe Γ fn.params args)
                ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))).ty, .own, true, [],
                (rrE fn.params base 0 (callPe Γ fn.params args)
                ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))).held, false, false, false, false⟩ : Entry) with mode := resMode fn }
             else { rrE fn.params base 0 (callPe Γ fn.params args)
                ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))
                with mode := resMode fn, dtor := false, dbind := false })) :
    Weaker (exitScope (base + fn.params.length) Γ3) (setE (callPost Γ fn args) x (callRes Γ fn args)) := by
  obtain ⟨hl', hm', ht', hp', hh'⟩ := h.res_props hErl hErt hErm hErp hErh hEr0
  generalize hE' : rrE fn.params base 0 (callPe Γ fn.params args)
    ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er)) = Er'
    at hl' hm' ht' hp' hh' hΓ3
  have hrd : Er'.dtor = false := by rw [← hE']; simp [rrE, RSetup.liftE, hErm, resMode_ne', hErd]
  generalize hΓb : exitsP fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x none).canon Δa) = Γb
    at hΓ3
  subst hΓ3
  have hx1 : callPost Γ fn args x = none := by
    have := h.postdm.1 x; rw [h.fresh] at this; cases h' : callPost Γ fn args x <;> simp_all
  have hxr : x ≠ base + fn.params.length := by
    intro e; have := vlt h.xlt; rw [e] at this; exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
  -- the bindings other than `x` and the result slot
  have hother : ∀ y, y ≠ x → y ≠ base + fn.params.length →
      exitScope (base + fn.params.length) (setE (A2.kill .replace false x
        (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length) Γb)
          (base + fn.params.length) { Er' with live := false, dtor := false } else Γb)) x
        (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
         else { Er' with mode := resMode fn, dtor := false, dbind := false })) y =
      (Γb y).map (fun E => killE .replace false (base + fn.params.length) (killE .replace false x
        (if fn.resOwn then killE .replace false (base + fn.params.length) E else E))) := by
    intro y hyx hyr
    cases ho : fn.resOwn <;>
      simp [A2.exitScope, setE, upd_ne _ _ hyx, upd_ne _ _ hyr, A2.kill, Option.map_map, Function.comp_def]
  have key : ∀ y, (exitScope (base + fn.params.length) (setE (A2.kill .replace false x
        (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length) Γb)
          (base + fn.params.length) { Er' with live := false, dtor := false } else Γb)) x
        (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
         else { Er' with mode := resMode fn, dtor := false, dbind := false })) y = none ∧
        setE (callPost Γ fn args) x (callRes Γ fn args) y = none) ∨
      ∃ Eo Et, exitScope (base + fn.params.length) (setE (A2.kill .replace false x
        (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length) Γb)
          (base + fn.params.length) { Er' with live := false, dtor := false } else Γb)) x
        (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
         else { Er' with mode := resMode fn, dtor := false, dbind := false })) y = some Eo ∧
        setE (callPost Γ fn args) x (callRes Γ fn args) y = some Et ∧ EntryWeaker Eo Et := by
    intro y
    have hT : ∀ y, y ≠ x → setE (callPost Γ fn args) x (callRes Γ fn args) y = callPost Γ fn args y :=
      fun y hyx => by simp [setE, upd_ne _ _ hyx]
    by_cases hyr : y = base + fn.params.length
    · subst hyr
      left
      refine ⟨exitScope_none, ?_⟩
      rw [hT _ hxr.symm]; exact h.post_none_ge (Nat.le_add_right _ _)
    by_cases hyx : y = x
    · subst hyx
      right
      -- the result, moved into `x`
      have hv : ∀ d ∈ (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
          else { Er' with mode := resMode fn, dtor := false, dbind := false }).vdeps, (Γ d.root).isSome := by
        intro d hd
        cases ho : fn.resOwn
        · rw [ho] at hd
          have hos : (resMode fn).ownSlot = false := by simp [resMode, ho, Mode.ownSlot]
          simp only [Bool.false_eq_true, ↓reduceIte, Entry.vdeps, hos, List.mem_append] at hd
          rcases hd with hd | hd
          · exact (hp' hos d hd).1
          · exact (hh' d hd).1
        · rw [ho] at hd
          have hos : (resMode fn).ownSlot = true := by simp [resMode, ho, Mode.ownSlot]
          simp only [↓reduceIte, Entry.vdeps, hos, List.nil_append] at hd
          exact (hh' d hd).1
      refine ⟨killE .replace false (base + fn.params.length)
          (if fn.resOwn then { (⟨Er'.ty, .own, true, [], Er'.held, false, false, false, false⟩ : Entry) with mode := resMode fn }
            else { Er' with mode := resMode fn, dtor := false, dbind := false }), callRes Γ fn args,
        by simp [A2.exitScope, upd_ne _ _ hxr, setE, A2.kill], by simp [setE], ?_⟩
      rw [killE_nohit (fun d hd => (h.dom_ne (hv d hd)).2)]
      cases ho : fn.resOwn
      · have hos : (resMode fn).ownSlot = false := by simp [resMode, ho, Mode.ownSlot]
        exact RSetup.EntryWeaker.mk' (by simp [callRes, ht']) (by simp [callRes])
          (by simp [resMode_ne' fn, resMode_inout fn])
          (by simp [callRes, hl']) (fun _ d hd => (hp' hos d hd).2) (fun d hd => (hh' d hd).2)
          (fun hd => absurd hd (by simp))
      · exact RSetup.EntryWeaker.mk' (by simp [callRes, ht']) (by simp [callRes])
          (by simp [resMode_ne' fn, resMode_inout fn])
          (by simp [callRes]) (fun _ d hd => by simp at hd) (fun d hd => (hh' d hd).2)
    rw [hother y hyx hyr, hT y hyx]
    have hnone : Γb y = none → callPost Γ fn args y = none →
        ((Γb y).map (fun E => killE .replace false (base + fn.params.length) (killE .replace false x
          (if fn.resOwn then killE .replace false (base + fn.params.length) E else E))) = none ∧
          callPost Γ fn args y = none) := fun h1 h2 => ⟨by rw [h1]; rfl, h2⟩
    -- a callee binding (unbound, lifted to none), or the frame's
    have hcases : (∃ v, (callS Γ F fn args base x none).ρ v = y ∧
        (Δa v = none → (callS Γ F fn args base x none).canon Δa y = none)) ∨
        ((∀ v, (callS Γ F fn args base x none).ρ v ≠ y) ∧
          (callS Γ F fn args base x none).canon Δa y = (callS Γ F fn args base x none).Φ y) := by
      rcases RSetup.canon_cases_sub h.sOK Δa y with ⟨v, hv, _, hc⟩ | ⟨v, hv, _, hc⟩ | hfr
      · exact Or.inl ⟨v, hv, fun hn => by rw [hc, hn]; rfl⟩
      · exact Or.inl ⟨v, hv, fun _ => hc⟩
      · exact Or.inr hfr
    rcases hcases with ⟨v, hv, hc⟩ | ⟨hy, hc⟩
    · change callRen fn.params args base v = y at hv
      rcases callRen_cases fn.params args base v with ⟨b, t, hvp, hr⟩ | ⟨hnv, hr⟩
      · -- an `inout` argument
        rw [hr] at hv; subst hv
        have hvl := lt_of_get hvp
        have hpv := get_of hvp
        obtain ⟨Ei, hEi, hEil, hEih, hEi0⟩ := hio v hvl b (by rw [hpv])
        obtain ⟨E0, h0, hm0, ht0⟩ := hdt.2 v Ei hEi
        have hvt : v ∉ fn.thruOn := fun hm => by
          obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm; rw [hvp] at ht'; cases ht'
        rw [sigCtxT_param hvl hvt, sigCtx_of hvp] at h0; cases h0
        simp only [paramE, regionP_mode, regionP_ty] at hm0 ht0
        obtain ⟨hat, hheld⟩ := h.inout_at hvp hEi hm0 hEih
        rw [hΓb] at hat
        obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hvl
        obtain ⟨_, h1, _, hok, hmv, _⟩ := h.arg v hvl
        rw [hEa] at h1; cases h1
        simp only [hpv, paramOK] at hok
        obtain ⟨hty, hcan, _⟩ := hok
        have hown : Ea.mode = .own := by
          rcases hcan with hm | ⟨b', hm, _⟩
          · exact hm
          · exact absurd hm (h.noInout _ Ea b' hEa)
        obtain ⟨Et, hEt, _⟩ := h.postdm.get hEa
        have hak : args[v]? = some (args.getD v 0) := by
          simp [List.getD, show v < args.length from h.len ▸ hvl]
        have hu : ∀ k', k' ≠ v → args[k']? ≠ some (args.getD v 0) := by
          intro k' hk' he
          have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
          have hge : args.getD k' 0 = args.getD v 0 := by simp [List.getD, he]
          exact hk' (h.moving hvl (h.len ▸ hk'l) (by rw [hpv]; rfl) hge)
        obtain ⟨E2, h2, ht2, hm2, _, hh2, _⟩ := killNames_get _ hEt
        have hpost := callPostAux_at fn.params args 0 v Γ hak hu hvp rfl E2 h2
        simp only [postEnt, Nat.zero_add, hae] at hpost
        obtain ⟨hpt, hpm, _, hph, _⟩ := hpost
        rw [← ht2] at hpt; rw [← hm2] at hpm; rw [← hh2] at hph
        have hrb : Ei.mode ≠ .rootb := by rw [hm0]; simp
        have hvd : ∀ d ∈ (rrE fn.params base 0 (callPe Γ fn.params args)
            ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE v Ei))).vdeps, (Γ d.root).isSome := by
          intro d hd
          have hos : (rrE fn.params base 0 (callPe Γ fn.params args)
              ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE v Ei))).mode.ownSlot = true := by
            simp [rrE, liftE_eq _ hrb, hm0, liftMode, Mode.ownSlot]
          simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append] at hd
          exact (hheld d hd).1
        -- A2-drop.2: the argument is no binding `letd` made (`CallDtorSafe`), so neither is it after
        have hEtb : Et.dbind = false := by
          cases hb : Et.dbind with
          | false => rfl
          | true =>
            obtain ⟨E0, h0, hd0⟩ := h.post_dbind hEt hb
            rw [hEa] at h0; cases h0
            rw [h.dsafe.2.2 v hvl b (by rw [hpv]) Ea hEa] at hd0; cases hd0
        refine Or.inr ⟨rrE fn.params base 0 (callPe Γ fn.params args) ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE v Ei)),
          Et, by rw [hat, Option.map_some, h.chain_id hvd], hEt, ?_⟩
        refine ⟨?_, ?_, fun hr => by simp [rrE, liftE_eq _ hrb, hm0, liftMode] at hr,
          fun _ => ⟨by simp [rrE, liftE_eq _ hrb, hEil], fun ho => ?_, fun d hd => ?_⟩,
          fun hd => absurd hd (by simp [rrE, liftE_eq _ hrb, (hΔf v Ei hEi).1]),
          by rw [hEtb]; simp [rrE, liftE_eq _ hrb, (hΔf v Ei hEi).2],
          fun hd => absurd (h.postwf.arm _ Et hEt hd) (by rw [hEtb]; simp),
          fun hd => absurd hd (by simp [rrE, liftE_eq _ hrb, (hΔf v Ei hEi).2]),
          fun _ _ hb _ => (by rw [hpm, hown] at hb; cases hb),
          fun _ hb hf => absurd hf (by
            -- AGORA-1179: an `inout` argument whose type holds views is not
            -- held-fresh after the call
            have htv : t.holdsView = true := by
              rcases hb with hb | ⟨_, _, hb⟩
              · rw [hpm, hown] at hb; cases hb
              · rw [hpt, hty] at hb; exact hb
            obtain ⟨E3, h3, hf3⟩ := killNames_hf _ hEt
            rw [hf3, callPostAux_at_hf fn.params args 0 v Γ hak hu hvp htv _ h3]; simp)⟩
        · rw [hpt, hty]; simp [rrE, liftE_eq _ hrb, ht0]
        · rw [hpm, hown]; simp [rrE, liftE_eq _ hrb, hm0, liftMode]
        · simp [rrE, liftE_eq _ hrb, hm0, liftMode, Mode.ownSlot] at ho
        · rw [hph, ← hae]
          by_cases hv : t.holdsView = true
          · simp only [hv, ↓reduceIte]; exact (hheld d hd).2
          · -- an `inout` parameter whose type holds no views holds nothing
            have hv' : t.holdsView = false := by simpa using hv
            have he0 := hEi0 (by rw [hpv]; exact hv')
            simp only [rrE, RSetup.subE_held, liftE_eq _ hrb, he0, ht0, hm0, Mode.ownSlot, hv', ownHeld] at hd
            simp [rds, rrL_nil] at hd
      · -- a parameter slot, the result slot, or a callee local
        rw [hr] at hv; subst hv
        refine Or.inl (hnone ?_ (h.post_none_ge (Nat.le_add_right _ _)))
        rw [← hΓb]
        rcases Nat.lt_trichotomy v fn.params.length with hlt | heq | hgt
        · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hlt
          have := exits_slot (base := base) (pe := callPe Γ fn.params args) fn.params 0
            ((callS Γ F fn args base x none).canon Δa) v fn.params[v] hget
            (fun b he => hnv b fn.params[v].2 (by rw [hget, ← he]))
          simpa using this
        · exact absurd (by rw [heq]) hyr
        · apply exits_none
          cases hpv : (callS Γ F fn args base x none).isPi v
          · have hnone' : Δa v = none := by
              have := hdt.1 v
              rw [sigCtxT_off (fun hvl => absurd hvl (Nat.not_lt.mpr (Nat.le_of_lt hgt)))
                (by rwa [callS_isPi] at hpv) h.fnok.2.1,
                h.sigCtx_pi hgt, hpv] at this
              cases h' : Δa v <;> simp_all
            exact hc hnone'
          · -- AGORA-937: a region's index: the call binds nothing there
            rw [← hr]
            show (callS Γ F fn args base x none).canon Δa ((callS Γ F fn args base x none).ρ v) = none
            rw [RSetup.canon_ρ_sub h.sOK, hpv]; rfl
    · -- the frame
      cases h1 : callPost Γ fn args y with
      | none =>
        refine Or.inl ⟨?_, rfl⟩
        have : Γb y = none := by
          rw [← hΓb]; apply exits_none
          rw [hc, h.frame_of hy hyx, h1]; rfl
        rw [this]; rfl
      | some E1 =>
        obtain ⟨hat, hvd, hw, -⟩ := h.frame_at (Δa := Δa) hy hyx h1
        rw [hΓb] at hat
        exact Or.inr ⟨_, E1, by rw [hat, Option.map_some, h.chain_id hvd], rfl, hw⟩
  refine ⟨fun y => ?_, h.postwf.add hx1 (fun _ _ r hr => h.reswf r hr), h.resnames, ?_⟩
  · rcases key y with ⟨h1, h2⟩ | ⟨Eo, Et, h1, h2, hw⟩
    · rw [h1, h2]; exact ⟨Iff.rfl, fun E E' hE => (by cases hE)⟩
    · rw [h1, h2]
      refine ⟨by simp, fun E E' hE hE' => ?_⟩
      cases hE; cases hE'; exact hw
  -- AGORA-1077: what the summary holds beyond the exits: the result's and a
  -- changed argument's, which no borrowed parameter reaches back from
  intro y Et hy hl hn d hd hnm hko
  have hnr : ∀ r, (r = x ∨ ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = r) →
      d.root ≠ r → NoReachX (setE (callPost Γ fn args) x (callRes Γ fn args)) r d := by
    intro r hr hne
    refine ⟨hne, fun Ep hp hm hpl hre => ?_⟩
    obtain ⟨q, Eq, hq, hqm, _, d', hd', hn', hr'⟩ := hre.last Ep hp hm hpl
    have hqx : q ≠ x := by
      intro e; subst e; simp only [setE, upd_same, Option.some.injEq] at hq; subst hq
      exact resMode_ne' fn (by simpa [callRes] using hqm)
    simp only [setE, upd_ne _ _ hqx] at hq
    obtain ⟨h1, h2⟩ := h.post_rootb_anch hq hqm hd' hn'
    rcases hr with rfl | ⟨i, b, t, hp, rfl⟩
    · exact h1 hr'
    · exact h2 i b t hp hr'.symm
  have hyb : y ≠ base + fn.params.length := by
    intro e; rw [e] at hy
    simp only [setE, upd_ne _ _ (Ne.symm hxr), h.post_none_ge (Nat.le_add_right _ _)] at hy; cases hy
  by_cases hyx : y = x
  · subst hyx
    simp only [setE, upd_same, Option.some.injEq] at hy; subst hy
    refine Or.inr (hnr _ (Or.inl rfl) fun he => ?_)
    obtain ⟨Er, hEr, _⟩ := h.reswf d.root (List.mem_map_of_mem hd)
    rw [he, hx1] at hEr; cases hEr
  · simp only [setE, upd_ne _ _ hyx] at hy
    by_cases hio : ∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = y
    · refine Or.inr (hnr y (Or.inr hio) ?_)
      by_cases hk : d.kind = .own
      · exact hko hk
      · exact h.postNoSelfDep y Et hy hl hn d hd hnm hk
    · -- a frame binding: the exits keep it as it was
      have hfr : ∀ v, callRen fn.params args base v ≠ y := by
        intro v hv
        rcases callRen_cases fn.params args base v with ⟨b, t, hp, hr⟩ | ⟨_, hr⟩
        · exact hio ⟨v, b, t, hp, hr ▸ hv⟩
        · rw [hr] at hv
          have := h.post_lt hy; rw [← hv] at this
          exact absurd this (Nat.not_lt.mpr (Nat.le_add_right _ _))
      obtain ⟨hat, hvd, -, hin⟩ := h.frame_at (Δa := Δa) hfr hyx hy
      rw [hΓb] at hat
      refine Or.inl ⟨_, ?_, hin hl hn d hd⟩
      rw [hother y hyx hyb, hat, Option.map_some, h.chain_id hvd]

theorem fin_weakerW (h : CallH P Γ F x fn args base none) {Δa : Ctx} (hdt : DomTy (sigCtxT fn) Δa) {Er : Entry}
    (hErl : Er.live = true) (hErt : Er.ty = fn.resTy) (hErm : Er.mode = resMode fn)
    (hErp : ∀ d ∈ Er.path, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.lends)
    (hErh : ∀ d ∈ Er.held, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.rholds)
    (hEr0 : fn.resOwn = true → fn.resTy.holdsView = false → Er.held = [])
    (hio : ∀ i (hi : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δa i = some Ei ∧ Ei.live = true ∧
        (∀ d ∈ Ei.held, isOutRegion fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = []))
    (hErd : Er.dtor = false) (hΔf : ∀ v E, Δa v = some E → E.dtor = false ∧ E.dbind = false)
    -- (AGORA-1316: what outlives the exits depends on no slot that ends as a
    -- plain scope)
    (hsurv : ∀ y E, (callS Γ F fn args base x none).canon Δa y = some E →
      (∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + k) →
      ∀ d ∈ E.vdeps, ∀ k, k < fn.params.length →
        ((∃ t, fn.params[k]? = some (.sink, t)) ∨ k ∈ fn.thruOn) → d.root ≠ base + k)
    (Γ3 : Ctx)
    (hΓ3 : Γ3 = setE (A2.kill .replace false x
          (if fn.resOwn then setE (A2.kill .replace false (base + fn.params.length)
              (exitsP fn.wps base 0 (callS Γ F fn args base x none).pe ((callS Γ F fn args base x none).canon Δa)))
            (base + fn.params.length)
              { rrE fn.params base 0 (callPe Γ fn.params args)
                  ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er)) with live := false, dtor := false }
           else exitsP fn.wps base 0 (callS Γ F fn args base x none).pe ((callS Γ F fn args base x none).canon Δa)))
          x (if fn.resOwn then { (⟨(rrE fn.params base 0 (callPe Γ fn.params args)
                ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))).ty, .own, true, [],
                (rrE fn.params base 0 (callPe Γ fn.params args)
                ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))).held, false, false, false, false⟩ : Entry) with mode := resMode fn }
             else { rrE fn.params base 0 (callPe Γ fn.params args)
                ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))
                with mode := resMode fn, dtor := false, dbind := false })) :
    Weaker (exitScope (base + fn.params.length) Γ3) (setE (callPost Γ fn args) x (callRes Γ fn args)) := by
  have hpe := h.exitsP_wps_path hsurv
  have hw := h.fin_weaker hdt hErl hErt hErm hErp hErh hEr0 hio hErd hΔf _ rfl
  have hnoio : ∀ v E b, exitsP fn.wps base 0 (callS Γ F fn args base x none).pe ((callS Γ F fn args base x none).canon Δa) v = some E →
      E.mode ≠ .inout b := fun v E b hv => by
    obtain ⟨E0, h0, hm⟩ := exits_src _ _ _ hv
    rw [hm]; exact RSetup.canon_noio h.sOK h0 b
  refine hw.pathEq ?_ ?_
  · subst hΓ3
    unfold exitScope setE
    refine PathEq.upd (PathEq.kill (PathEq.upd (PathEq.kill ?_ _ _ _) _ _) _ _ _) _ _
    split
    · exact PathEq.upd (PathEq.kill hpe _ _ _) _ _
    · exact hpe
  · have hk : ∀ {Γ' : Ctx}, (∀ v E b, Γ' v = some E → E.mode ≠ .inout b) → ∀ e hv y,
        ∀ v E b, A2.kill e hv y Γ' v = some E → E.mode ≠ .inout b := fun hΓ' e hv y v E b h' => by
      obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp h'
      rw [killE_mode]; exact hΓ' v E1 b h1
    have hu : ∀ {Γ' : Ctx}, (∀ v E b, Γ' v = some E → E.mode ≠ .inout b) → ∀ y (o : Option Entry),
        (∀ E, o = some E → ∀ b, E.mode ≠ .inout b) →
        ∀ v E b, A2.upd Γ' y o v = some E → E.mode ≠ .inout b := fun hΓ' y o ho v E b h' => by
      simp only [A2.upd] at h'
      split at h'
      · exact ho E h' b
      · exact hΓ' v E b h'
    have hres : ∀ b, (rrE fn.params base 0 (callPe Γ fn.params args)
        ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er))).mode ≠ .inout b := by
      intro b
      have hrb : Er.mode ≠ .rootb := by rw [hErm]; exact resMode_ne' fn
      simp only [rrE, RSetup.subE_mode]
      rw [RSetup.liftE_mode _ hrb, hErm, RSetup.liftMode_resMode]
      unfold resMode; split <;> simp
    subst hΓ3
    unfold exitScope setE
    refine hu (hk (hu (hk ?_ _ _ _) _ _ ?_) _ _ _) _ _ (fun _ h' => by cases h')
    · split
      · exact hu (hk hnoio _ _ _) _ _ (fun E h' b => by
          simp only [Option.some.injEq] at h'; subst h'; exact hres b)
      · exact hnoio
    · intro E h' b
      simp only [Option.some.injEq] at h'; subst h'
      split <;> (simp only; unfold resMode; split <;> simp)

/-- AGORA-937 (turn-on 2): in the frame of a call of a through-changing
    function every region stands for nothing: the call (made where no
    binding is a region, `MInv.noRegion`) passed no argument holding views
    (`CallT`'s `ThruFn` premise, `CallH.thru`), and a region stands for what
    its argument holds views of. So the body's own calls, which may pass
    views of the regions to through-changing code, pass none where the call
    places them (`RSetup.callR_canon`). This needs `callR Γ args = []`. A
    call made where no binding is a region and that meets the regions-only
    branch has it, but a route-U call (`CallThruOK`) may pass views of real
    memory, and then `callR` is not empty. -/
theorem σ_nil_of_thru (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = []) (hR : callR Γ args = []) (v : Var) :
    (callS Γ F fn args base x kv).σ v = [] :=
  RSetup.σ_nil_of_R h.sOK hR (show (callS Γ F fn args base x kv).T = [] by simp [callS, thruArgsL, hton]) v

/-- AGORA-937 (3d, route U): a call that passes views of memory its callee
    changes strictly inside the elements sets the body up ready for it. -/
theorem thruReady (h : CallH P Γ F x fn args base kv) (_hton : fn.thruOn = []) (ht : fn.body.Thru P) (hc : CallThruOK P Γ F fn args) :
    (callS Γ F fn args base x kv).ThruReady := by
  obtain ⟨hcalls, -, hnr, hreg, hio, hw, hton⟩ := hc
  have has : ∀ a ∈ args, ∃ E0, Γ a = some E0 := fun a ha => by
    obtain ⟨i, hi', rfl⟩ := List.getElem_of_mem ha
    obtain ⟨Ea, hEa, _⟩ := h.arg i (by rw [← h.len]; exact hi')
    exact ⟨Ea, by simpa [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hi'] using hEa⟩
  have hht : fn.body.hasThru = true := by
    rcases ht with hh | ⟨g, hg, htg⟩
    · exact hh
    · exact absurd htg (hcalls g hg)
  -- an argument by its parameter's index
  have hargE : ∀ i (hi : i < fn.params.length), ∃ Ea, Γ (args.getD i 0) = some Ea ∧
      argE Γ (args.getD i 0) = Ea := fun i hi => by
    obtain ⟨Ea, hEa, _⟩ := h.arg i hi
    exact ⟨Ea, hEa, by unfold argE; rw [hEa]; rfl⟩
  have hmemA : ∀ i, i < fn.params.length → args.getD i 0 ∈ args := fun i hi => by
    simp [List.getD, show i < args.length from h.len ▸ hi]
  -- a region's index, and what it stands for
  have hσ : ∀ u, (callS Γ F fn args base x kv).isPi u = true → ∃ p, ∃ hp : p < fn.params.length,
      u = fn.nvars + p ∧ fn.params[p].2.holdsView = true ∧
      (callS Γ F fn args base x kv).σ u =
        (if (argE Γ (args.getD p 0)).ty = .int then [] else memDeps (argE Γ (args.getD p 0)).held) := by
    intro u hu
    obtain ⟨hle, hlt, hrg⟩ := (isRegionIdx_iff_nil hton).mp hu
    have hu' : u = fn.nvars + (u - fn.nvars) := (Nat.add_sub_cancel' hle).symm
    refine ⟨u - fn.nvars, hlt, hu', hrg, ?_⟩
    have hul : u < fn.nvars + fn.params.length := by
      have := Nat.add_lt_add_left hlt fn.nvars; rwa [← hu'] at this
    simp only [callS]
    rw [ite_eq_left_of_eq_true _ _ (eq_true ⟨hle, hul⟩)]
    simp only [hton, List.contains_nil, Bool.false_eq_true, ↓reduceIte]
    -- (AGORA-374: a region stands for views and handles, which name no index)
    split
    · rfl
    · rename_i hint
      rw [coarseMem_eq fun e he => by
        rcases (hreg _ hlt hrg hint e he).1 with h' | h' <;> rw [h'] <;> rfl]
  -- a root a region stands for: in what the call passes views of
  have hroot : ∀ u, (callS Γ F fn args base x kv).isPi u = true → ∀ e ∈ (callS Γ F fn args base x kv).σ u,
      e.root ∈ callR Γ args := by
    intro u hu e he
    obtain ⟨p, hp, -, -, hσu⟩ := hσ u hu
    rw [hσu] at he
    split at he
    · cases he
    · rename_i hint
      exact mem_callR.mpr ⟨_, hmemA p hp, hint, List.mem_map_of_mem he⟩
  refine ⟨List.eq_nil_iff_forall_not_mem.mpr fun d hd => ?_, (show (callS Γ F fn args base x kv).T = [] by simp [callS, thruArgsL, hton]), fun u hu => ?_⟩
  · obtain ⟨i, hi, hrg, hint, hdm⟩ := mem_argMemF.mp hd
    have hil : i < fn.params.length := h.len ▸ hi
    have hrf : fn.params[i].2.holdsView = false := by
      simpa [List.getElem?_eq_getElem hil, regioned] using hrg
    rcases hnr i hil hrf with h' | h'
    · exact hint h'
    · unfold coarseMem at hdm; rw [h'] at hdm; cases hdm
  obtain ⟨p, hp, rfl, hph, hσu⟩ := hσ _ hu
  refine ⟨fun e he => ?_, fun e he => ?_⟩
  · rw [hσu] at he; split at he
    · cases he
    · exact (hreg p hp hph (by assumption) e he).1
  obtain ⟨hna, hkind, hpath, -, hlive, hdt, hF, ⟨Er, tw, hEr, hl, hmo, hty, -, hofE⟩⟩ :=
    hw e.root (hroot _ hu e he)
  have hwΓ : (Γ e.root).isSome := by rw [← h.postdm.1 e.root, hEr]; rfl
  obtain ⟨Ew, hEw⟩ := Option.isSome_iff_exists.mp hwΓ
  have hwb : e.root < base := h.domlt _ _ hEw
  have hnρ : ∀ v, keptRen fn args base kv v ≠ e.root := by
    intro v hv
    rcases keptRen_cases fn args base kv v with ⟨_, hkr⟩ | ⟨j, u, sv, hkv, _, hkr⟩
    · rw [hkr] at hv
      rcases callRen_mem fn.params args base v with hge | hio
      · rw [hv] at hge; exact absurd hge (Nat.not_le.mpr hwb)
      · rw [hv] at hio; exact hna (inoutArgs_sub _ _ h.len _ hio)
    · rw [hkr] at hv; exact h.kept_notCallR hkv (hv ▸ hroot _ hu e he)
  have hxw : e.root ≠ x := fun e' => by rw [e', h.fresh] at hEw; cases hEw
  -- the frame after the call, as the body sees it
  have hΦ : ∀ y E, (callS Γ F fn args base x kv).Φ y = some E →
      (y = x ∧ E = (callX fn).clean) ∨ ∃ E', callPost Γ fn args y = some E' ∧ E = E'.clean := by
    intro y E hy
    simp only [callS] at hy
    split at hy
    · cases hy
    · by_cases hyx : y = x
      · subst hyx; simp [setE] at hy; exact Or.inl ⟨rfl, hy.symm⟩
      · right
        simp only [setE, upd_ne _ _ hyx] at hy
        cases hp' : callPost Γ fn args y with
        | none => rw [hp'] at hy; cases hy
        | some E' => rw [hp'] at hy; cases hy; exact ⟨E', rfl, rfl⟩
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · -- no other region on the root
    intro u' hu' hne e' he'
    obtain ⟨p', hp', rfl, hph', hσu'⟩ := hσ _ hu'
    rw [hσu'] at he'
    rw [hσu] at he
    split at he
    · cases he
    split at he'
    · cases he'
    exact ((hreg p hp hph (by assumption) e he).2 p' hp' (fun e => hne (by rw [e])) hph'
      (by assumption) e' he')
  · -- a lent argument reaches the root at a view or its handle
    intro w' d hd hr
    have hpe : (callS Γ F fn args base x kv).pe w' = callPe Γ fn.params args w' := by rw [(h.pe_eq hton)]
    rw [hpe] at hd
    unfold callPe at hd
    split at hd
    · rename_i t' hw'
      have hwl : w' < fn.params.length := lt_of_get hw'
      split at hd
      · simp [Entry.vdeps, Mode.ownSlot] at hd
      · simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd
        rcases hd with hd | hd
        · exfalso
          obtain ⟨d1, hd', rfl⟩ := typedDeps_coarse hd
          unfold derive at hd'
          split at hd'
          · simp only [List.mem_singleton] at hd'; subst hd'
            exact hna (hr ▸ hmemA w' hwl)
          · obtain ⟨e0, he0, rfl⟩ := List.mem_map.mp hd'
            exact hpath _ (hmemA w' hwl) e0 he0 hr
        · obtain ⟨d1, hd', rfl⟩ := typedDeps_coarse hd
          rcases hkind _ (hmemA w' hwl) d1 (by unfold Entry.vdeps; exact List.mem_append_right _ hd') hr with
            h' | h'
          · exact Or.inl (by simp [Dep.coarse, h', Kind.coarse])
          · exact Or.inr (Or.inl (by simp [Dep.coarse, h', Kind.coarse]))
    · simp [Entry.vdeps, Mode.ownSlot] at hd
  · -- nothing live after the call is ended by the change inside
    intro y E hy hlE
    rcases hΦ y E hy with ⟨rfl, rfl⟩ | ⟨E', hE', rfl⟩
    · unfold hits; simp only [Bool.and_eq_false_iff, List.any_eq_false]
      exact Or.inr fun d hd => absurd (Entry.clean_vdeps_sub hd) (by rw [callX_vdeps]; simp)
    · rw [clean_live] at hlE
      rw [hits_clean hlE]
      obtain ⟨U, hU, hv, ht, hm, hl, -⟩ := callPost_base hio has hE'
      have := hlive y U hU (hl hlE)
      unfold hits at this ⊢; rwa [ht, hm, hv] at this
  · -- nor a destructor's view
    intro y E hy hd hos
    rcases hΦ y E hy with ⟨rfl, rfl⟩ | ⟨E', hE', rfl⟩
    · unfold hitsMem; simp only [Bool.and_eq_false_iff, List.any_eq_false]
      exact Or.inr fun d hd => absurd (Entry.clean_vdeps_sub hd) (by rw [callX_vdeps]; simp)
    · obtain ⟨U, hU, hv, ht, hm0, -, hd0⟩ := callPost_base hio has hE'
      have hm : hitsMem .dropIn false e.root E' = false := by
        have := hdt y U hU (hd0 (by rw [← Entry.clean_dtor]; exact hd)) (by rw [hm0, ← clean_mode]; exact hos)
        unfold hitsMem at this ⊢; rwa [ht, hm0, hv] at this
      unfold hitsMem at hm ⊢
      rw [clean_ty, clean_mode]
      simp only [Bool.and_eq_false_iff, List.any_eq_false] at hm ⊢
      exact hm.imp id fun h' d hd => h' d (Entry.clean_vdeps_sub hd)
  · -- the root is not lent out, nor frozen for the call
    intro hm
    rcases List.mem_append.mp hm with hm | hm
    · exact hF hm
    · exact (mem_zN.mp (zNk_sub hm)).2.2 (by simp [thruW, hht, hton, hroot _ hu e he])
  · -- the root: a live owned `Vec` of the frame
    refine ⟨Er.clean, ?_, by rw [clean_live]; exact hl, by rw [clean_mode]; exact hmo, ?_⟩
    · simp only [callS]
      rw [ite_eq_right (fun ⟨v, hv⟩ => hnρ v hv)]
      simp [setE, upd_ne _ _ hxw, hEr]
    · refine ⟨by simp [Entry.rvec, clean_ty, hty, Ty.isVec], fun d hd hk => hofE d ?_ hk⟩
      unfold Entry.clean at hd; split at hd
      · simp only at hd; split at hd
        · exact List.mem_filter.mp hd |>.1
        · cases hd
      · exact hd

/-- ... so the rename's `ThruOrReady` holds for the body. -/
theorem thruOrReady (h : CallH P Γ F x fn args base kv) (hton : fn.thruOn = []) (ht : fn.body.Thru P) :
    (callS Γ F fn args base x kv).ThruOrReady P fn.body :=
  (h.thru ht).imp (fun hR => ⟨RSetup.Rf_nil h.sOK hR, Or.inl hR, fun _ _ _ => Or.inl (show (callS Γ F fn args base x kv).T = [] by simp [callS, thruArgsL, hton])⟩)
    fun hc => have hc := hc.resolve_right (absurd hton); ⟨(h.thruReady hton) ht hc, hc.1⟩

/-- **A call whose callee changes through its body is ready for the lift**
    (`ThruOrReady`), whether it reaches a `thru` parameter or not: route U
    reaches none (`CallThruOK`), so a call that does freezes nothing, and its
    callee calls through-changing code only in `thru` functions
    (`ThruCallOK`, stage 4a). -/
theorem thruOrReadyT (h : CallH P Γ F x fn args base kv) (ht : fn.body.Thru P) :
    (callS Γ F fn args base x kv).ThruOrReady P fn.body := by
  by_cases hton : fn.thruOn = []
  · exact h.thruOrReady hton ht
  · -- (nothing is frozen: views go only to parameters with a region)
    refine Or.inl ⟨(h.thruCall.1 hton).2.2.2.2.2, Or.inr (by simpa [callS, thruArgsL] using hton),
      fun g hg hgt => Or.inr ?_⟩
    · obtain ⟨fg, hfg, hne, hpt⟩ := (h.thruCall.1 hton).2.1 g hg hgt
      refine ⟨fg, hfg, hne, fun hpart => hpt ?_⟩
      -- (a part substituted: a part-lend at a part parameter)
      obtain ⟨q, a, hσ, hT, hk⟩ := hpart
      have hdq : a ∈ thruσ Γ F fn args base x kv q := by
        have := List.mem_singleton_self a; rw [← hσ] at this; exact this
      obtain ⟨_, hp, _, _, hka⟩ := h.thruσ_T hdq hT
      have hk' : argKindOf Γ (args.getD (q - fn.nvars) 0) ≠ .self := fun he => hk (by rw [hka, he]; rfl)
      obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hpart'⟩ := h.thruArgs _ hp
      exact List.ne_nil_of_mem (hpart' hk')

/-- The inside of the call is well-typed where the call was. -/
theorem typedIn (h : CallH P Γ F x fn args base none) (hton : fn.thruOn = []) (hsr : SrcRel P) :
    StmtT P ξ ((callS Γ F fn args base x none).canon (sigCtx fn)) F (callIn fn args base x)
      (setE (callPost Γ fn args) x (callRes Γ fn args)) := by
  obtain ⟨hsrc, _, _, _, _, _, _, hlends, hrholds, _, _, _, _, Δa, hbody, hΔf,
    ⟨Er, hEr, hErl, hErt, hErm, hErp, hErh, hEr0⟩, hio, hpt⟩ := h.fnok
  rw [sigCtxT_nil hton] at hbody
  have hΔd : ∀ v E, Δa v = some E → E.dtor = false := fun v E h => (hΔf v E h).1
  obtain ⟨hren, habΔ⟩ := RSetup.StmtT.ren h.sOK h.prog hbody hsrc (h.sig_abs hton) (sigCtx_wf fn h.fnok.2.1) (sigCtx_names fn) (sigCtx_freshOK fn)
    (sigCtx_noSelfDep fn h.fnok.2.1) (fun ht => (h.thruOrReady hton) ht) (fun v hv => callS_isReg_lt (h.fnok.2.2.1 v hv))
  have hdt := StmtT.domTy hbody hsrc
  have hErv : ∀ d0 ∈ Er.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root := by
    intro d0 hd0
    unfold Entry.vdeps at hd0
    rcases List.mem_append.mp hd0 with hd | hd
    · split at hd
      · cases hd
      · rcases hErp d0 hd with hr | hr
        · -- AGORA-937 (turn-on 4): a borrow of a region
          exact Or.inr (Nat.le_trans (Nat.le_of_lt h.fnok.2.1) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
        · exact Or.inl (hlends _ hr).1
    · rcases hErh d0 hd with hr | hr
      · -- AGORA-937 (turn-on 3): a view of a region
        exact Or.inr (Nat.le_trans (Nat.le_of_lt h.fnok.2.1) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
      · exact Or.inl (hrholds _ hr).1
  obtain ⟨hl', hm', ht', hp', hh'⟩ := h.res_props hErl hErt hErm hErp hErh hEr0
  -- A2-drop.2: the body's own `letd` bindings have ended (`StmtT.dkeep`)
  have hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False := fun v E hv hd hos hn => by
    obtain ⟨E0, h0, hd0, _⟩ := DKeep.of_src hsrc (StmtT.dkeep hbody) v E hv hd hos hn (by simp)
    rw [(sigCtx_flags h0).2] at hd0; cases hd0
  -- what the body keeps of the bindings outside it (for the result's frame)
  have hrel := hsr hbody hsrc (sigCtx_anch fn h.fnok.2.1) (sigCtx_names fn)
  have hko : KeepOut ((callS Γ F fn args base x none).canon (sigCtx fn)) ((callS Γ F fn args base x none).canon Δa) [] := by
    refine ⟨fun v E hv _ => ?_, fun v E' hv => ⟨by simp, ?_⟩⟩
    · rcases RSetup.canon_cases_sub h.sOK (sigCtx fn) v with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ |
          ⟨hfr, hc⟩
      · rw [hc] at hv
        obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
        rw [RSetup.canon_ρs h.sOK _ hp]
        by_cases hrb : E0.mode = .rootb
        · exact ⟨_, by rw [hrel.rootb w E0 h0 hrb]; rfl, rfl, rfl, fun _ => rfl⟩
        · have hd := hrel.dom w; rw [h0] at hd
          cases h1 : Δa w with
          | none => rw [h1] at hd; cases hd
          | some E1 =>
            obtain ⟨E0', h0', hm1, ht1⟩ := hrel.mode w E1 h1
            rw [h0] at h0'; cases h0'
            have hrb1 : E1.mode ≠ .rootb := by rw [hm1]; exact hrb
            refine ⟨_, rfl, ?_, ?_, fun hr => ?_⟩
            · simp only [Function.comp_apply, RSetup.subE_mode]
              rw [RSetup.liftE_mode _ hrb1, RSetup.liftE_mode _ hrb, hm1]
            · simp only [Function.comp_apply, RSetup.subE_ty]
              rw [RSetup.liftE_ty _ hrb1, RSetup.liftE_ty _ hrb, ht1]
            · simp only [Function.comp_apply, RSetup.subE_mode] at hr
              exact absurd ((RSetup.liftE_rootb h.sOK).mp hr) hrb
      · rw [hc] at hv; cases hv
      · rw [hc] at hv
        exact ⟨E, by rw [RSetup.canon_frame _ hfr]; exact hv, rfl, rfl, fun _ => rfl⟩
    · rcases RSetup.canon_cases_sub h.sOK Δa v with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ | ⟨hfr, hc⟩
      · rw [hc] at hv
        obtain ⟨E1, h1, _⟩ := Option.map_eq_some_iff.mp hv
        obtain ⟨E0, h0, _⟩ := hrel.mode w E1 h1
        exact ⟨_, by rw [RSetup.canon_ρs h.sOK _ hp, h0]; rfl⟩
      · rw [hc] at hv; cases hv
      · rw [hc] at hv
        exact ⟨E', by rw [RSetup.canon_frame _ hfr]; exact hv⟩
  refine (h.typedIn_of_nil hton) habΔ (by have := h.inout_end_live habΔ hio; rwa [Fn.wps_nil hton, h.pe_eq hton] at this) (hren.mono (ξ' := .none) (fun _ _ h' => RSetup.liftX_none h')) hΔd hΔb hko (h.res_at hEr hErm hErv) hl' hm' ht' ?_
    (fun d hd => (h.dom_ne (hh' d hd).1).2)
    (fun Γ3 hΓ3 => h.fin_weaker (by rw [sigCtxT_nil hton]; exact hdt) hErl hErt hErm hErp hErh hEr0 hio (hΔd _ Er hEr) hΔf Γ3 hΓ3)
  intro hx
  obtain ⟨d, hd, hdx⟩ := List.mem_map.mp hx
  have hdom : (Γ d.root).isSome := by
    unfold Entry.vdeps at hd
    rcases List.mem_append.mp hd with hd | hd
    · split at hd
      · cases hd
      · rename_i ho
        rw [hm'] at ho
        exact (hp' (by simpa using ho) d hd).1
    · exact (hh' d hd).1
  exact (h.dom_ne hdom).1 hdx

theorem bk_ne_res (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) :
    a ≠ base + fn.params.length := fun he => by
  obtain ⟨Ea, hEa, _⟩ := h.bk_bound ha
  have := vlt (h.domlt _ _ hEa); have := veq he; omega

/-- **The call's end, with the arguments written back**: what the summary
    says of the bindings, and of each argument written back that it is the
    borrow it was (`backE`). -/
theorem fin_back (h : CallH P Γ F x fn args base kv) {Γ4 Γ5 : Ctx}
    (hw : Weaker Γ4 (setE (callPost Γ fn args) x (callRes Γ fn args)))
    (heq : ∀ v, v ∉ fn.bkArgs args → Γ5 v = Γ4 v)
    (hbk : ∀ a ∈ fn.bkArgs args, Γ5 a = some (bkS Γ F fn args base x kv a)) :
    Weaker Γ5 (setE (callPostB Γ fn args) x (callRes Γ fn args)) := by
  have hx1 : callPostB Γ fn args x = none := by
    have := h.postB.dm.1 x; rw [h.fresh] at this; cases h' : callPostB Γ fn args x <;> simp_all
  have hT1 : ∀ v, v ∉ fn.bkArgs args → setE (callPostB Γ fn args) x (callRes Γ fn args) v =
      setE (callPost Γ fn args) x (callRes Γ fn args) v := fun v hv => by
    by_cases hvx : v = x
    · subst hvx; simp [A2.setE]
    · simp only [A2.setE, upd_ne _ _ hvx]; exact backC_of_not hv
  have hT2 : ∀ a ∈ fn.bkArgs args, setE (callPostB Γ fn args) x (callRes Γ fn args) a = some (backE Γ args a) :=
    fun a ha => by simp only [A2.setE, upd_ne _ _ (h.bk_ne_x ha)]; exact backC_of_mem ha
  -- what a lift adds to a borrow of the callee: what the arguments hold by name
  have hA : ∀ a ∈ fn.bkArgs args, (callS Γ F fn args base x kv).A ⊆ argNames Γ args := fun a ha d hd => by
    obtain ⟨p, hp, _⟩ := List.mem_map.mp ha
    have hRf : argMemF Γ fn.params args = [] :=
      (h.thruCall.1 (List.ne_nil_of_mem (Fn.mem_thruBk.mp hp).1)).2.2.2.2.2
    rcases RSetup.mem_A.mp hd with hd | hd
    · rw [show (callS Γ F fn args base x kv).Rf = [] from hRf] at hd; simp [compAll] at hd
    · exact ((h.mem_N).mp hd).1
  refine ⟨fun v => ?_, h.postB.wf.add hx1 (fun _ _ r hr => h.reswfB r hr), h.postB.names, ?_⟩
  · by_cases hv : v ∈ fn.bkArgs args
    · refine ⟨by simp [hbk v hv, hT2 v hv], fun E E' hE hE' => ?_⟩
      rw [hbk v hv] at hE; rw [hT2 v hv] at hE'; cases hE; cases hE'
      refine RSetup.EntryWeaker.mk' rfl rfl (by simp [bkS, Entry.fixed]) rfl (fun _ d hd => ?_) (hA v hv)
        (fun hd => by cases hd) rfl (fun hd => by cases hd) (fun hd => by cases hd)
        (fun _ _ _ hf => by cases hf) (fun _ _ hf => by cases hf)
      rcases List.mem_cons.mp hd with rfl | hd
      · exact List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hA v hv hd)
    · rw [heq v hv, hT1 v hv]; exact hw.1 v
  · intro v E' hv hl hn d hd hnm ho
    by_cases hvb : v ∈ fn.bkArgs args
    · left
      rw [hT2 v hvb] at hv; cases hv
      refine ⟨_, hbk v hvb, ?_⟩
      simp only [backE, bkS, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.cons_append, List.mem_cons,
        List.mem_append, or_self] at hd ⊢
      rcases hd with rfl | hd
      · exact Or.inl rfl
      · obtain ⟨_, _, _, _, hn'⟩ := A2.argNames_mem hd; rw [hn'] at hnm; cases hnm
    · rw [hT1 v hvb] at hv
      rcases hw.2.2.2 v E' hv hl hn d hd hnm ho with ⟨E, hE, hdE⟩ | ⟨h1, h2⟩
      · exact Or.inl ⟨E, by rw [heq v hvb]; exact hE, hdE⟩
      · -- (a borrowed parameter reaches what it did: none is written back)
        have hfix : ∀ p Ep, setE (callPostB Γ fn args) x (callRes Γ fn args) p = some Ep → Ep.mode = .rootb →
            setE (callPost Γ fn args) x (callRes Γ fn args) p = some Ep := fun p Ep hp hm => by
          by_cases hpb : p ∈ fn.bkArgs args
          · rw [hT2 p hpb] at hp; cases hp; cases hm
          · rwa [hT1 p hpb] at hp
        exact Or.inr ⟨h1, fun Ep hp hm hl hr => h2 Ep (hfix _ _ hp hm) hm hl (Reaches.of_rootb hfix hr Ep hp hm)⟩

/-- Every dependency of an argument written back is of a binding the caller
    has. -/
theorem bkS_dep (h : CallH P Γ F x fn args base kv) {a : Var} (ha : a ∈ fn.bkArgs args) :
    ∀ d ∈ (bkS Γ F fn args base x kv a).path ++ (bkS Γ F fn args base x kv a).held, (Γ d.root).isSome := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨_, _, Er, _, _, hon, _, _, _, _, _, _, hEr, _⟩ := h.bkA hp
  have hRf : argMemF Γ fn.params args = [] := (h.thruCall.1 (List.ne_nil_of_mem hon)).2.2.2.2.2
  have hA : ∀ d ∈ (callS Γ F fn args base x kv).A, (Γ d.root).isSome := fun d hd => by
    rcases RSetup.mem_A.mp hd with hd | hd
    · rw [show (callS Γ F fn args base x kv).Rf = [] from hRf] at hd; simp [compAll] at hd
    · obtain ⟨_, Er, hEr, _⟩ := h.N_root hd; rw [hEr]; rfl
  intro d hd
  simp only [bkS, List.cons_append, List.mem_cons, List.mem_append, or_self] at hd
  rcases hd with rfl | hd
  · simp only; rw [hEr]; rfl
  · exact hA d hd

/-- AGORA-1316: ... with `thru` parameters (`sigCtxT`, `Fn.wps`). -/
theorem typedInT (h : CallH P Γ F x fn args base none) (hsr : SrcRel P) :
    StmtT P ξ ((callS Γ F fn args base x none).canon (sigCtxT fn)) F (callIn fn args base x)
      (setE (callPostB Γ fn args) x (callRes Γ fn args)) := by
  obtain ⟨hsrc, _, _, _, _, _, _, hlends, hrholds, _, _, _, _, Δa, hbody, hΔf,
    ⟨Er, hEr, hErl, hErt, hErm, hErp, hErh, hEr0⟩, hio, hpt⟩ := h.fnok
  have hΔd : ∀ v E, Δa v = some E → E.dtor = false := fun v E h => (hΔf v E h).1
  obtain ⟨hren, habΔ⟩ := RSetup.StmtT.ren h.sOK h.prog hbody hsrc h.sigT_abs (sigCtxT_wf fn h.fnok.2.1) (sigCtxT_names fn) (sigCtxT_freshOK fn)
    (sigCtxT_noSelfDep fn h.fnok.2.1) (fun ht => h.thruOrReadyT ht) (fun v hv => callS_isReg_lt (h.fnok.2.2.1 v hv))
  have hdt := StmtT.domTy hbody hsrc
  have hErv : ∀ d0 ∈ Er.vdeps, lendable fn d0.root ∨ fn.params.length ≤ d0.root := by
    intro d0 hd0
    unfold Entry.vdeps at hd0
    rcases List.mem_append.mp hd0 with hd | hd
    · split at hd
      · cases hd
      · rcases hErp d0 hd with hr | hr
        · -- AGORA-937 (turn-on 4): a borrow of a region
          exact Or.inr (Nat.le_trans (Nat.le_of_lt h.fnok.2.1) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
        · exact Or.inl (hlends _ hr).1
    · rcases hErh d0 hd with hr | hr
      · -- AGORA-937 (turn-on 3): a view of a region
        exact Or.inr (Nat.le_trans (Nat.le_of_lt h.fnok.2.1) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
      · exact Or.inl (hrholds _ hr).1
  obtain ⟨hl', hm', ht', hp', hh'⟩ := h.res_props hErl hErt hErm hErp hErh hEr0
  -- A2-drop.2: the body's own `letd` bindings have ended (`StmtT.dkeep`)
  have hΔb : ∀ v E, Δa v = some E → E.dbind = true → E.mode.ownSlot = true →
      (E.ty ≠ .int ∨ E.mode = .rootb) → False := fun v E hv hd hos hn => by
    obtain ⟨E0, h0, hd0, _⟩ := DKeep.of_src hsrc (StmtT.dkeep hbody) v E hv hd hos hn (by simp)
    rw [(sigCtxT_flags h0).2] at hd0; cases hd0
  -- what the body keeps of the bindings outside it (for the result's frame)
  have hrel := hsr hbody hsrc (sigCtxT_anch fn h.fnok.2.1) (sigCtxT_names fn)
  have hko : KeepOut ((callS Γ F fn args base x none).canon (sigCtxT fn)) ((callS Γ F fn args base x none).canon Δa) [] := by
    refine ⟨fun v E hv _ => ?_, fun v E' hv => ⟨by simp, ?_⟩⟩
    · rcases RSetup.canon_cases_sub h.sOK (sigCtxT fn) v with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ |
          ⟨hfr, hc⟩
      · rw [hc] at hv
        obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
        rw [RSetup.canon_ρs h.sOK _ hp]
        by_cases hrb : E0.mode = .rootb
        · exact ⟨_, by rw [hrel.rootb w E0 h0 hrb]; rfl, rfl, rfl, fun _ => rfl⟩
        · have hd := hrel.dom w; rw [h0] at hd
          cases h1 : Δa w with
          | none => rw [h1] at hd; cases hd
          | some E1 =>
            obtain ⟨E0', h0', hm1, ht1⟩ := hrel.mode w E1 h1
            rw [h0] at h0'; cases h0'
            have hrb1 : E1.mode ≠ .rootb := by rw [hm1]; exact hrb
            refine ⟨_, rfl, ?_, ?_, fun hr => ?_⟩
            · simp only [Function.comp_apply, RSetup.subE_mode]
              rw [RSetup.liftE_mode _ hrb1, RSetup.liftE_mode _ hrb, hm1]
            · simp only [Function.comp_apply, RSetup.subE_ty]
              rw [RSetup.liftE_ty _ hrb1, RSetup.liftE_ty _ hrb, ht1]
            · simp only [Function.comp_apply, RSetup.subE_mode] at hr
              exact absurd ((RSetup.liftE_rootb h.sOK).mp hr) hrb
      · rw [hc] at hv; cases hv
      · rw [hc] at hv
        exact ⟨E, by rw [RSetup.canon_frame _ hfr]; exact hv, rfl, rfl, fun _ => rfl⟩
    · rcases RSetup.canon_cases_sub h.sOK Δa v with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ | ⟨hfr, hc⟩
      · rw [hc] at hv
        obtain ⟨E1, h1, _⟩ := Option.map_eq_some_iff.mp hv
        obtain ⟨E0, h0, _⟩ := hrel.mode w E1 h1
        exact ⟨_, by rw [RSetup.canon_ρs h.sOK _ hp, h0]; rfl⟩
      · rw [hc] at hv; cases hv
      · rw [hc] at hv
        exact ⟨E', by rw [RSetup.canon_frame _ hfr]; exact hv⟩
  -- AGORA-1316: the result keeps no view of a `thru` parameter (`thruOK`, `isOutRegion`)
  have hlt : ∀ jk ∈ fn.lends ++ fn.rholds, jk.1 ∉ fn.thruOn := fun jk hjk hm => by
    have hne : fn.thruOn ≠ [] := fun he => by rw [he] at hm; cases hm
    exact (h.thruCall.1 hne).1.2.2 jk hjk (List.mem_filter.mp hm).1
  have hErv' : ∀ d0 ∈ Er.path ++ Er.held, (lendable fn d0.root ∧ d0.root ∉ fn.thruOn) ∨
      fn.params.length ≤ d0.root := by
    intro d0 hd0
    rcases List.mem_append.mp hd0 with hd | hd
    · rcases hErp d0 hd with hr | hr
      · exact Or.inr (Nat.le_trans (Nat.le_of_lt h.fnok.2.1) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
      · exact Or.inl ⟨(hlends _ hr).1, hlt _ (List.mem_append_left _ hr)⟩
    · rcases hErh d0 hd with hr | hr
      · exact Or.inr (Nat.le_trans (Nat.le_of_lt h.fnok.2.1) (isRegionIdx_ge (isOutRegion.reg (isResRegion.out hr))))
      · exact Or.inl ⟨(hrholds _ hr).1, hlt _ (List.mem_append_right _ hr)⟩
  -- what outlives the parameters' exits depends on no slot that ends as a plain scope
  have hsurv : ∀ y E, (callS Γ F fn args base x none).canon Δa y = some E →
      (∀ k p, fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + k) →
      ∀ d ∈ E.vdeps, ∀ k, k < fn.params.length →
        ((∃ t, fn.params[k]? = some (.sink, t)) ∨ k ∈ fn.thruOn) → d.root ≠ base + k := by
    intro y E hy hns d hd k hkl hk
    rcases RSetup.canon_cases_sub h.sOK Δa y with ⟨w, rfl, hp, hc⟩ | ⟨w, rfl, _, hc⟩ | ⟨hfr, hc⟩
    · rw [hc] at hy
      obtain ⟨Ew, hEw, rfl⟩ := Option.map_eq_some_iff.mp hy
      simp only [Function.comp_apply] at hd
      obtain ⟨E0, h0, hm0, _⟩ := hdt.2 w Ew hEw
      rcases sigCtxT_cases h0 with ⟨h0, hnt, _⟩ | ⟨hwl, hwt, rfl⟩ | ⟨_, hh, hwt, rfl⟩ | ⟨_, hle, _, _, hrg, rfl⟩
      · rcases sigCtx_cases h0 with ⟨hwl, rfl⟩ | ⟨hwr, rfl⟩ | ⟨hgt, _, _, hrg, rfl⟩
        · -- a parameter: an `inout` one is its argument, what it holds is the frame's
          -- or a lent parameter's slot that is no `thru` one; another's slot ends
          rw [regionP_mode] at hm0
          generalize hpw : fn.params[w] = pw at hm0
          obtain ⟨pm, t⟩ := pw
          have hget : fn.params[w]? = some (pm, t) := by rw [List.getElem?_eq_getElem hwl, hpw]
          cases pm with
          | inout b =>
            simp only [paramE] at hm0
            have hrb : Ew.mode ≠ .rootb := by rw [hm0]; simp
            obtain ⟨Ei, hEi, _, hEih, _⟩ := hio w hwl b (by rw [hpw])
            rw [hEw] at hEi; cases hEi
            have hos : ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE w Ew)).mode.ownSlot = true := by
              rw [RSetup.subE_mode, RSetup.liftE_mode _ hrb, hm0]; rfl
            have hdh : d ∈ ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE w Ew)).held := by
              rw [Entry.vdeps, ite_eq_left hos, List.nil_append] at hd; exact hd
            rcases h.inout_held hrb hEih d hdh with hl | ⟨r, hr, hri, hrt, hre⟩
            · intro he; rw [he] at hl; exact absurd hl (Nat.not_lt.mpr (Nat.le_add_right _ _))
            · intro he
              have hrk : r = k := Nat.add_left_cancel (show base + r = base + k from hre.symm.trans he)
              subst hrk
              rcases hk with ⟨t', ht'⟩ | hkt
              · rw [List.getElem?_eq_getElem hr] at ht'; rw [Option.some.inj ht'] at hri; cases hri
              · exact hrt hkt
          | inp =>
            exact absurd (show (callS Γ F fn args base x none).ρ w = base + w by
              rw [h.ρ_le (Nat.le_of_lt hwl)]; unfold callRen; rw [hget]) (hns w _ hget (fun _ h' => by cases h'))
          | sink =>
            exact absurd (show (callS Γ F fn args base x none).ρ w = base + w by
              rw [h.ρ_le (Nat.le_of_lt hwl)]; unfold callRen; rw [hget]) (hns w _ hget (fun _ h' => by cases h'))
        · -- the result: what it keeps is lent by no sink or `thru` parameter
          subst hwr
          have hm0' : Ew.mode = resMode fn := by rw [hm0]
          have hrb : Ew.mode ≠ .rootb := by rw [hm0']; exact resMode_ne' fn
          rw [hEr] at hEw; cases hEw
          have hpd : d ∈ ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er)).path ++
              ((callS Γ F fn args base x none).subE ((callS Γ F fn args base x none).liftE fn.params.length Er)).held := by
            unfold Entry.vdeps at hd; rcases List.mem_append.mp hd with hd | hd
            · split at hd
              · cases hd
              · exact List.mem_append_left _ hd
            · exact List.mem_append_right _ hd
          have := h.lift_noslot_sub (v := fn.params.length) hrb
            (fun k => (∃ t, fn.params[k]? = some (.sink, t)) ∨ k ∈ fn.thruOn)
            (fun d0 hd0 => (hErv' d0 hd0).imp_left fun ⟨⟨hl, hm⟩, hnt⟩ => ⟨⟨hl, hm⟩, by
              rintro (⟨t', ht'⟩ | hkt)
              · rw [List.getElem?_eq_getElem hl] at ht'
                rcases hm with hm | ⟨b, hm⟩ <;> rw [Option.some.inj ht'] at hm <;> cases hm
              · exact hnt hkt⟩) d hpd k hkl hk
          simpa using this
        · -- a region: none where the call places it
          exfalso
          have : isRegionIdx fn w = true := by
            rcases hrg with hrg | hrg <;> simp [isRegionIdx, *]
          rw [callS_isPi, this] at hp; cases hp
      · -- a `thru` parameter's slot ends
        obtain ⟨tw, htw⟩ := Fn.mem_thruOn hwt
        exact absurd (show (callS Γ F fn args base x none).ρ w = base + w by
          rw [h.ρ_le (Nat.le_of_lt hwl)]; unfold callRen; rw [htw]) (hns w _ htw (fun _ h' => by cases h'))
      · exfalso
        have : isRegionIdx fn w = true := isRegionIdx_iff.mpr ⟨hh.1, hh.2, Or.inr hwt⟩
        rw [callS_isPi, this] at hp; cases hp
      · exfalso; rw [callS_isPi, hrg] at hp; cases hp
    · rw [hc] at hy; cases hy
    · -- the frame: what it depends on is below `base`
      rw [hc] at hy
      intro he
      have hl := h.Φ_dep_lt hy d hd
      rw [he] at hl; exact absurd hl (Nat.not_lt.mpr (Nat.le_add_right _ _))
  refine h.typedIn_of habΔ (h.inout_end_live habΔ hio) (hren.mono (ξ' := .none) (fun _ _ h' => RSetup.liftX_none h')) hΔd hΔb hko hpt
    (by
      rw [exitsP_congr fn.wps 0 (show bkCtx Γ F fn args base x none ((callS Γ F fn args base x none).canon Δa)
        (base + fn.params.length) = _ from setAll_of_not fun ha => h.bk_ne_res ha rfl)]
      exact h.res_atW hEr hErm hErv') hl' hm' ht' ?_
    (fun d hd => (h.dom_ne (hh' d hd).1).2)
    (fun Γ3 hΓ3 => by
      refine h.fin_back (h.fin_weakerW hdt hErl hErt hErm hErp hErh hEr0 hio (hΔd _ Er hEr) hΔf hsurv _ rfl)
        (fun v hv => ?_) (fun a ha => ?_)
      · -- what is not written back ends as it does without the write-back
        have hE := exitsP_congr (pe := (callS Γ F fn args base x none).pe) (base := base) fn.wps 0
          (show bkCtx Γ F fn args base x none ((callS Γ F fn args base x none).canon Δa) v = _ from setAll_of_not hv)
        rw [hΓ3]
        cases ho : fn.resOwn <;> simp only [A2.exitScope, A2.setE, A2.kill, upd, Bool.false_eq_true, ↓reduceIte, hE]
      · -- ... and the argument is the borrow the slot was
        have hdep := h.bkS_dep ha
        have hvd : ∀ d ∈ (bkS Γ F fn args base x none a).vdeps, (Γ d.root).isSome := fun d hd => hdep d hd
        have hE : exitsP fn.wps base 0 (callS Γ F fn args base x none).pe
            (bkCtx Γ F fn args base x none ((callS Γ F fn args base x none).canon Δa)) a = some (bkS Γ F fn args base x none a) := by
          have hlt : ∀ {r : Var}, (Γ r).isSome → r < base := fun hr => by
            obtain ⟨E, hE⟩ := Option.isSome_iff_exists.mp hr; exact h.domlt _ _ hE
          obtain ⟨Ea, hEa, _⟩ := h.bk_bound ha
          rw [exits_at (pe := (callS Γ F fn args base x none).pe) (base := base) h.peS_lt fn.wps 0 _
            (show bkCtx Γ F fn args base x none ((callS Γ F fn args base x none).canon Δa) a = _ from setAll_of_mem ha)
            (fun k p _ _ he => by have := vlt (h.domlt _ _ hEa); have := veq he; omega)
            (fun d hd k t _ he => by have := vlt (hlt (hvd d hd)); have := veq he; omega)]
          unfold rrE
          rw [rrL_id _ _ _ (fun d hd => hlt (hdep d (List.mem_append_left _ hd))),
            rrL_id _ _ _ (fun d hd => hlt (hdep d (List.mem_append_right _ hd)))]
        have hk1 := fun hv => killE_nohit (e := .replace) (hv := hv) (x := x) (E := bkS Γ F fn args base x none a)
          (fun d hd => (h.dom_ne (hvd d hd)).1)
        have hk2 := fun hv => killE_nohit (e := .replace) (hv := hv) (x := base + fn.params.length)
          (E := bkS Γ F fn args base x none a) (fun d hd => (h.dom_ne (hvd d hd)).2)
        have hax := h.bk_ne_x ha
        have har := h.bk_ne_res ha
        rw [hΓ3]
        cases ho : fn.resOwn <;> simp [A2.exitScope, A2.setE, A2.kill, upd, hax, har, hE, hk1, hk2])
  intro hx
  obtain ⟨d, hd, hdx⟩ := List.mem_map.mp hx
  have hdom : (Γ d.root).isSome := by
    unfold Entry.vdeps at hd
    rcases List.mem_append.mp hd with hd | hd
    · split at hd
      · cases hd
      · rename_i ho
        rw [hm'] at ho
        exact (hp' (by simpa using ho) d hd).1
    · exact (hh' d hd).1
  exact (h.dom_ne hdom).1 hdx

/-- The call's expansion is well-typed where the call was. -/
theorem typed (h : CallH P Γ F x fn args base none) (hton : fn.thruOn = []) (hsr : SrcRel P) {k : Stmt} {Δ : Ctx} (hk : k.src = true)
    (hkT : StmtT P (ξ.under x) (setE (callPost Γ fn args) x (callRes Γ fn args)) F k Δ) (hpx : EndOK Δ x) :
    StmtT P ξ ((callS Γ F fn args base x none).canon (sigCtx fn)) F (callStmt fn args base x k) (exitScope x Δ) :=
  StmtT.scope ⟨callX fn, h.canon_x _, by simp [callX, resMode_ne' fn]⟩ h.xF (StmtT.seq hk (h.typedIn hton hsr) hkT) hpx

/-- AGORA-1316: ... with `thru` parameters. -/
theorem typedT (h : CallH P Γ F x fn args base none) (hsr : SrcRel P) {k : Stmt} {Δ : Ctx} (hk : k.src = true)
    (hkT : StmtT P (ξ.under x) (setE (callPostB Γ fn args) x (callRes Γ fn args)) F k Δ) (hpx : EndOK Δ x) :
    StmtT P ξ ((callS Γ F fn args base x none).canon (sigCtxT fn)) F (callStmt fn args base x k) (exitScope x Δ) :=
  StmtT.scope ⟨callX fn, h.canon_x _, by simp [callX, resMode_ne' fn]⟩ h.xF (StmtT.seq hk (h.typedInT hsr) hkT) hpx

end CallH

end A2
