module

public import A2.Fresh

@[expose] public section

/-! A2 — AGORA-1159: the rules keep `NoSelfDep`: no live binding holds a
memory dependency rooted at itself.

A rule adds a dependency to a binding only where it binds a fresh name
(whose entry depends on bound roots), moves an owner (whose old binding
held nothing rooted at itself, `Rhs.bindE`), or asks it of the value
(`assign`, `push`, `editBV`: `x ∉ roots`, `ThruV`).  A call adds what the
arguments hold to an `inout` argument, which no other argument reaches in
memory (`CallT`), and what its summary says the parameter holds of the
others: never of itself (`FnOK`).  A panic, an exit and a loop end where
their premise says.

`NoSelf` (`A2/Typing.lean`), the memory invariant's, asks more: no reach
back through borrowed parameters either, which the typing alone does not
keep (`A2/COUNT_DESIGN.md`).  The renaming of a callee's body asks only
this first step of its contexts (`A2/Rename.lean`). -/

namespace A2

theorem NoSelfDep.moveOut {Γ : Ctx} (h : NoSelfDep Γ) (e : Eff) (hv : Bool) (y : Var) (Ey : Entry) :
    NoSelfDep (A2.setE (A2.kill e hv y Γ) y { Ey with live := false, dtor := false }) :=
  (h.kill e hv y).setE fun hl => absurd hl (by simp)

theorem NoSelfDep.killNames {Γ : Ctx} (h : NoSelfDep Γ) : ∀ ds : List Dep, NoSelfDep (A2.killNames ds Γ)
  | [] => h
  | d :: ds => by
    show NoSelfDep (A2.kill d.kind.bound false d.root (A2.killNames ds Γ))
    exact (NoSelfDep.killNames h ds).kill _ _ _

theorem NoSelfDep.killHv {Γ : Ctx} (h : NoSelfDep Γ) : ∀ ks : List (Eff × Bool × Var), NoSelfDep (A2.killHv ks Γ)
  | [] => h
  | (e, hv, r) :: ks => by
    show NoSelfDep (A2.kill e hv r (A2.killHv ks Γ))
    exact (NoSelfDep.killHv h ks).kill _ _ _

/-- The bindings of `rs` also holding `D`, none of whose dependencies is
    rooted at one of them. -/
theorem NoSelfDep.holdOn {Γ : Ctx} (h : NoSelfDep Γ) {rs : List Var} {D : List Dep}
    (hD : ∀ r ∈ rs, ∀ d ∈ D, d.kind.isName = false → d.root ≠ r) : NoSelfDep (A2.holdOn rs D Γ) := by
  intro v E hv hl hn d hd hnm
  simp only [A2.holdOn] at hv
  cases h0 : Γ v with
  | none => rw [h0] at hv; cases hv
  | some E0 =>
    rw [h0] at hv; simp only [Option.map_some, Option.some.injEq] at hv; subst hv
    by_cases hvr : v ∈ rs
    · simp only [hvr, ↓reduceIte, Entry.hold_live, Entry.hold_ty, Entry.hold_mode] at hl hn hd
      simp only [Entry.vdeps, Entry.hold_mode, Entry.hold_path, Entry.hold_held] at hd
      rcases List.mem_append.mp hd with hd | hd
      · exact h v E0 h0 hl hn d (List.mem_append_left _ hd) hnm
      · rcases List.mem_append.mp hd with hd | hd
        · exact h v E0 h0 hl hn d (List.mem_append_right _ hd) hnm
        · exact fun _ => hD v hvr d (ownHeld_sub _ _ _ hd) hnm
    · simp only [hvr, ↓reduceIte] at hl hn hd
      exact h v E0 h0 hl hn d hd hnm

theorem PushArg.noSelfDep {Γ Γ1 : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {D : List Dep}
    (hpa : PushArg Γ F y E t D Γ1) (h : NoSelfDep Γ) : NoSelfDep Γ1 := by
  cases hpa with
  | move => exact h.moveOut _ _ _ _
  | int => exact h
  | slice => exact h

/-- A push's container, of a type that holds no integer, keeps its type
    and mode where the value pushed is another binding. -/
theorem PushArg.at_ne {Γ Γ1 : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {D : List Dep}
    (hpa : PushArg Γ F y E t D Γ1) {x : Var} (hxy : x ≠ y) {Ex Ex1 : Entry} (hx : Γ x = some Ex)
    (hx1 : Γ1 x = some Ex1) : Ex1.ty = Ex.ty ∧ Ex1.mode = Ex.mode := by
  cases hpa with
  | move =>
    simp only [A2.setE, upd_ne _ _ hxy, A2.kill, hx, Option.map_some, Option.some.injEq] at hx1
    subst hx1; exact ⟨killE_ty .., killE_mode ..⟩
  | int => rw [hx] at hx1; cases hx1; exact ⟨rfl, rfl⟩
  | slice => rw [hx] at hx1; cases hx1; exact ⟨rfl, rfl⟩

theorem EditArg.noSelfDep {Γ Γ1 : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep}
    (h : EditArg Γ F op t D Γ1) (hs : NoSelfDep Γ) : NoSelfDep Γ1 := by
  cases h with
  | push _ _ _ hpa => exact hpa.noSelfDep hs
  | trunc _ => exact hs
  | set _ _ _ _ hpa => exact hpa.noSelfDep hs

theorem RhsT.noSelfDep {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (hr : RhsT Γ F r E Γ1)
    (h : NoSelfDep Γ) : NoSelfDep Γ1 := by
  cases hr <;> first
    | exact h
    | exact h.kill _ _ _
    | exact h.moveOut _ _ _ _
    | exact (h.kill _ _ _).setE fun _ _ d hd => by simp [Entry.vdeps] at hd
    | (refine PushArg.noSelfDep (by assumption) ?_
       first | exact h | exact PushArg.noSelfDep (by assumption) h)

/-- A fresh binding whose entry depends on bound roots only. -/
theorem NoSelfDep.addB {Γ : Ctx} (h : NoSelfDep Γ) {x : Var} (hx : Γ x = none) {E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) : NoSelfDep (A2.setE Γ x E) :=
  h.add hx hE

/-! ### Calls -/

theorem comp_isName_l {a k : Kind} (h : (comp a k).isName = false) : a.isName = false := by
  cases a <;> cases k <;> simp_all [comp, Kind.isName]

theorem callPostAux_noSelfDep {Γ0 : Ctx} {fn : Fn} {args : List Var} (h0 : NoSelfDep Γ0) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      (∀ a ∈ as, ∃ E0, Γ0 a = some E0) →
      (∀ k b t a, ps[k]? = some (.inout b, t) → as[k]? = some a → t.holdsView = true →
        ∀ d ∈ outHeld Γ0 fn args (i + k) ++ heldOfArgs Γ0 args, d.kind.isName = false → d.root ≠ a) →
      NoSelfDep Γ → NoSelfDep (callPostAux Γ0 fn args ps as i Γ) := by
  intro ps
  induction ps with
  | nil => intro as i Γ _ _ h; cases as <;> exact h
  | cons p ps ih =>
    intro as i Γ hdom hio h
    obtain ⟨pm, t⟩ := p
    cases as with
    | nil => cases pm <;> exact h
    | cons a as =>
      have hdom' : ∀ a' ∈ as, ∃ E0, Γ0 a' = some E0 := fun a' h' => hdom a' (by simp [h'])
      have hio' : ∀ k b t a', ps[k]? = some (.inout b, t) → as[k]? = some a' → t.holdsView = true →
          ∀ d ∈ outHeld Γ0 fn args (i + 1 + k) ++ heldOfArgs Γ0 args, d.kind.isName = false → d.root ≠ a' := by
        intro k b t a' hp ha hv
        have := hio (k + 1) b t a' (by simpa using hp) (by simpa using ha) hv
        rwa [show i + (k + 1) = i + 1 + k by omega] at this
      obtain ⟨E0, h0a⟩ := hdom a (by simp)
      have hargE : argE Γ0 a = E0 := by unfold argE; rw [h0a]; rfl
      cases pm with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ hdom' hio' (h.kill _ _ _)
        · exact ih as (i + 1) Γ hdom' hio' h
      | sink => exact ih as (i + 1) _ hdom' hio' ((h.kill _ _ _).setE fun hl => absurd hl (by simp))
      | inout b =>
        refine ih as (i + 1) _ hdom' hio' ((h.kill _ _ _).setE fun hl hn d hd hnm => ?_)
        simp only [hargE] at hl hn hd
        simp only [Entry.vdeps] at hd
        rcases List.mem_append.mp hd with hd | hd
        · exact h0 a E0 h0a hl hn d (List.mem_append_left _ hd) hnm
        · split at hd
          · rename_i hv
            rcases List.mem_append.mp hd with hd | hd
            · rcases List.mem_append.mp hd with hd | hd
              · exact h0 a E0 h0a hl hn d (List.mem_append_right _ hd) hnm
              · exact fun _ => hio 0 b t a (by simp) (by simp) hv d (List.mem_append_left _ (by simpa using hd)) hnm
            · exact fun _ => hio 0 b t a (by simp) (by simp) hv d (List.mem_append_right _ hd) hnm
          · exact h0 a E0 h0a hl hn d (List.mem_append_right _ hd) hnm

/-- **A call keeps `NoSelfDep`**: an `inout` argument gains what the
    arguments hold, none of them reaching it in memory but itself (`CallT`),
    and what its summary says it holds of the others (`FnOK`: of no
    parameter itself). -/
theorem callPost_noSelfDep {P : Prog} {Γ : Ctx} {fn : Fn} {args : List Var} (hfn : FnOK P fn)
    (hlen : args.length = fn.params.length) (hdom : ∀ a ∈ args, ∃ E0, Γ a = some E0)
    (hio : ∀ k (hk : k < fn.params.length) b t, fn.params[k] = (.inout b, t) →
      ∃ Ea, Γ (args.getD k 0) = some Ea ∧ Ea.live = true ∧ Ea.ty ≠ .int ∧
        -- (AGORA-1179: nor by itself, `.own` included)
        args.getD k 0 ∉ roots (memDeps Ea.vdeps) ∧
        ∀ j < fn.params.length, j ≠ k → args.getD j 0 ≠ args.getD k 0 ∧
          args.getD k 0 ∉ roots (memDeps (argE Γ (args.getD j 0)).vdeps))
    (h : NoSelfDep Γ) : NoSelfDep (callPost Γ fn args) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, houts, _⟩ := hfn
  unfold callPost
  refine NoSelfDep.killNames ?_ _
  refine callPostAux_noSelfDep h fn.params args 0 Γ hdom (fun k b t a hp ha hv d hd hnm => ?_) h
  rw [Nat.zero_add] at hd
  have hk : k < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
  have hpk : fn.params[k] = (.inout b, t) := (List.getElem?_eq_some_iff.mp hp).2
  have hak : args.getD k 0 = a := by simp [List.getD, ha]
  obtain ⟨Ea, hEa, hl, hne, hself, hoth⟩ := hio k hk b t hpk
  rw [hak] at hEa hself hoth
  have hae : argE Γ a = Ea := by unfold argE; rw [hEa]; rfl
  -- what another argument holds in memory is not rooted at `a`
  have hother : ∀ j < fn.params.length, j ≠ k → ∀ d' ∈ (argE Γ (args.getD j 0)).vdeps,
      d'.kind.isName = false → d'.root ≠ a := fun j hj hjk d' hd' hnm' he => by
    obtain ⟨_, hnr⟩ := hoth j hj hjk
    exact hnr (he ▸ List.mem_map_of_mem (List.mem_filter.mpr ⟨hd', by simp [hnm']⟩))
  rcases List.mem_append.mp hd with hd | hd
  · -- what the summary says the parameter holds: of another parameter
    simp only [outHeld, List.mem_flatMap, List.mem_filter, beq_iff_eq] at hd
    obtain ⟨o, ⟨ho, hok'⟩, hdo⟩ := hd
    obtain ⟨⟨hj, _⟩, _, hjne⟩ := houts o ho
    have hjk : o.2.1 ≠ k := by rw [← hok']; exact hjne
    unfold argDeps at hdo
    split at hdo
    · cases hdo
    · obtain ⟨d1, hd1, rfl⟩ := List.mem_map.mp hdo
      simp only [Dep.coarse_root]
      have hnm1 : d1.kind.isName = false := by
        simpa [Dep.coarse, Kind.coarse_isName] using hnm
      unfold derive at hd1
      split at hd1
      · simp only [List.mem_singleton] at hd1; subst hd1
        intro he
        exact (hoth o.2.1 hj hjk).1 he
      · obtain ⟨d2, hd2, rfl⟩ := List.mem_map.mp hd1
        have hos : (argE Γ (args.getD o.2.1 0)).mode.ownSlot = false := by
          cases hm : (argE Γ (args.getD o.2.1 0)).mode <;> simp_all [Mode.isRoot, Mode.ownSlot]
        exact hother o.2.1 hj hjk d2
          (by simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]; exact List.mem_append_left _ hd2)
          (comp_isName_l hnm1)
  · -- what the arguments hold
    simp only [heldOfArgs] at hd
    rcases List.mem_append.mp hd with hd | hd
    · obtain ⟨d0, hd0, k', _, rfl⟩ := mem_compAll.mp hd
      obtain ⟨a'', ha'', hn'', hd0'⟩ := mem_argMem.mp hd0
      obtain ⟨d3, hd3, hr3, hnm3⟩ := coarseMem_root hd0'
      show d0.root ≠ a
      rw [← hr3]
      by_cases haa : a'' = a
      · subst haa; rw [hae] at hd3
        intro he
        exact hself (he ▸ List.mem_map_of_mem (List.mem_filter.mpr ⟨List.mem_append_right _ hd3, by simp [hnm3]⟩))
      · obtain ⟨j, hj, rfl⟩ := mem_args ha''
        have hjk : j ≠ k := fun e => haa (by rw [e]; exact hak)
        exact hother j (hlen ▸ hj) hjk d3 (List.mem_append_right _ hd3) hnm3
    · simp only [argNames, List.mem_flatMap] at hd
      obtain ⟨a', _, hda⟩ := hd
      split at hda
      · cases hda
      · rw [(List.mem_filter.mp hda).2] at hnm; cases hnm

/-- ... from a call's own premises. -/
theorem CallT.noSelfDep {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} (hc : CallT P Γ F f args E Γ1) (h : NoSelfDep Γ) : NoSelfDep Γ1 := by
  obtain ⟨fn, hf, hlen, hargs, _, _, rfl, rfl, _⟩ := hc
  refine callPost_noSelfDep (hP fn (List.mem_of_getElem? hf)) hlen (fun a ha => ?_)
    (fun k hk b t hpk => ?_) h
  · obtain ⟨i, hi, rfl⟩ := mem_args ha
    obtain ⟨Ea, hEa, _⟩ := hargs i (hlen ▸ hi)
    exact ⟨Ea, hEa⟩
  · obtain ⟨Ea, hEa, hl, hok, hmv, _⟩ := hargs k hk
    obtain ⟨_, hself, _, _, hoth⟩ := hmv (by rw [hpk]; rfl)
    refine ⟨Ea, hEa, hl, ?_, hself, fun j hj hjk => ⟨(hoth j hj hjk).1, (hoth j hj hjk).2.1⟩⟩
    rw [hpk] at hok; obtain ⟨ht, _, ho⟩ := hok
    intro he; rw [he] at ht; rw [← ht] at ho; cases ho

/-- ... and an argument written back reaches in memory another binding. -/
theorem CallBT.noSelfDep {P : Prog} (hP : ProgOK P) {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} (h : CallBT P Γ F f args E Γ1) (hs : NoSelfDep Γ) : NoSelfDep Γ1 := by
  obtain ⟨fn, Γ2, hf, hc, hb, rfl⟩ := h
  refine backC_ind (Q := NoSelfDep) (hc.noSelfDep hP hs) fun a ha Γ2 h2 => h2.setE fun _ _ d hd hnm _ => ?_
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hne⟩ := hc.bk hf hb ha
  simp only [backE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.cons_append, List.mem_cons,
    List.mem_append, or_self] at hd
  rcases hd with rfl | hd
  · exact hne
  · obtain ⟨_, _, _, _, hn⟩ := argNames_mem hd; rw [hn] at hnm; cases hnm

/-! ### The contexts a rule's body starts from -/

/-- `unpair`'s fields, each holding what the struct held: bound roots, not
    the struct in memory. -/
theorem NoSelfDep.unpairIn {Γ : Ctx} (h : NoSelfDep Γ) (hw : CtxWF Γ) {y x z : Var} {E : Entry} {a b : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hne : E.ty ≠ .int) (hos : E.mode.ownSlot = true)
    (hx : Γ x = none) (hz : Γ z = none) (hof : OwnFree y E) :
    NoSelfDep (A2.setE (A2.setE (A2.setE (A2.kill .replace false y Γ) y { E with live := false, dtor := false }) x
      ((Rhs.var y).bindE x (compE E a))) z ((Rhs.var y).bindE z (compE E b))) := by
  have hbound : ∀ d ∈ E.held, ∃ Er, Γ d.root = some Er := fun d hd => by
    obtain ⟨Er, hEr, _⟩ := hw y E hy hl (Or.inl hne) d.root
      (List.mem_map_of_mem (by simp [Entry.vdeps, hos, hd]))
    exact ⟨Er, hEr⟩
  have hnoy : ∀ d ∈ E.held, d.kind.isName = false → d.root ≠ y := fun d hd hnm => by
    by_cases hk : d.kind = .own
    · exact hof d hd hk
    · exact h y E hy hl (Or.inl hne) d (by simp [Entry.vdeps, hos, hd]) hnm hk
  have hfresh : ∀ (w : Var), Γ w = none → ∀ (t : Ty), ∀ d ∈ (compE E t).vdeps, d.root ≠ w := by
    intro w hw' t d hd he
    obtain ⟨Er, hEr⟩ := hbound d (compE_vdeps_sub E t d hd)
    rw [he, hw'] at hEr; cases hEr
  have h0 := h.moveOut .replace false y E
  have h1 := (h0.setE (x := x) (E' := compE E a) fun _ _ d hd _ _ => hfresh x hx a d hd).bindE (.var y)
    fun _ hmf _ _ d hd hnm _ => by
      simp only [Rhs.movesFrom, Option.some.injEq] at hmf; subst hmf
      exact hnoy d (compE_held_sub hd) hnm
  exact (h1.setE (x := z) (E' := compE E b) fun _ _ d hd _ _ => hfresh z hz b d hd).bindE (.var y)
    fun _ hmf _ _ d hd hnm _ => by
      simp only [Rhs.movesFrom, Option.some.injEq] at hmf; subst hmf
      exact hnoy d (compE_held_sub hd) hnm

/-- What moves out through a borrow `x` to a fresh `y`: what `x` holds,
    whose roots are bound. -/
theorem NoSelfDep.takeBIn {Γ : Ctx} (h : NoSelfDep Γ) (hw : CtxWF Γ) {x y : Var} {Ex : Entry} {t : Ty}
    {op : Edit} (hy : Γ y = none) (hx : Γ x = some Ex) (hl : Ex.live = true) (hnint : Ex.ty ≠ .int) :
    NoSelfDep (A2.setE (A2.setE (killThru op Ex.ty Ex.path Γ) x Ex) y (compE Ex t)) := by
  have hS : NoSelfDep (A2.setE (killThru op Ex.ty Ex.path Γ) x Ex) :=
    (h.killNames _).setE fun _ _ d hd hnm => h x Ex hx hl (Or.inl hnint) d hd hnm
  exact hS.setE (x := y) (E' := compE Ex t) fun _ _ d hd _ _ he => by
    obtain ⟨Er, hEr, _⟩ := hw x Ex hx hl (Or.inl hnint) d.root
      (List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ (compE_vdeps_sub Ex t d hd)))
    rw [he, hy] at hEr; cases hEr

theorem NoSelfDep.takeBVIn {Γ : Ctx} (h : NoSelfDep Γ) (hw : CtxWF Γ) {x y : Var} {Ex : Entry} {t : Ty}
    {op : Edit} (hy : Γ y = none) (hx : Γ x = some Ex) (hl : Ex.live = true) (hnint : Ex.ty ≠ .int) :
    NoSelfDep (A2.setE (A2.setE (holdThru [] Ex.path (killThruV op Ex.ty Ex.path Γ)) x Ex) y (compE Ex t)) := by
  have hS : NoSelfDep (A2.setE (holdThru [] Ex.path (killThruV op Ex.ty Ex.path Γ)) x Ex) :=
    ((h.killHv _).holdOn fun _ _ d hd => by cases hd).setE fun _ _ d hd hnm => h x Ex hx hl (Or.inl hnint) d hd hnm
  exact hS.setE (x := y) (E' := compE Ex t) fun _ _ d hd _ _ he => by
    obtain ⟨Er, hEr, _⟩ := hw x Ex hx hl (Or.inl hnint) d.root
      (List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ (compE_vdeps_sub Ex t d hd)))
    rw [he, hy] at hEr; cases hEr

/-! ### The rules -/

/-- AGORA-1174 (item 3): a kept call's view, re-viewed at the result,
    depends on no binding of its own. -/
theorem NoSelfDep.kept {Γ : Ctx} {x sv : Var} {u : Ty} (h : NoSelfDep Γ) (hsvx : sv ≠ x) :
    NoSelfDep (upd Γ sv (some (ghostE u x))) :=
  h.setE (x := sv) (fun _ _ d hd _ _ => by
    simp [ghostE, Entry.vdeps, Mode.ownSlot] at hd; subst hd; exact Ne.symm hsvx)

/-- **The rules keep `NoSelfDep`**, of a source statement. -/
theorem StmtT.noSelfDep {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) : s.src = true → CtxWF Γ → NoSelfDep Γ → NoSelfDep Δ := by
  induction ht with
  | skip => exact fun _ _ h => h
  | @seq _ Γ Γ1 Δ F a b hb ta tb iha ihb =>
    intro hs hw h; simp only [Stmt.src, Bool.and_eq_true] at hs
    exact ihb hs.2 (ta.wf hP hw) (iha hs.1 hw h)
  | sub hw _ ho ih =>
    intro hs _ h
    have h1 := ih hs hw.wf (hw.noSelfDep h)
    rcases ho with rfl | ho
    · exact h1
    · exact ho.noSelfDep h1
  | ite _ _ _ _ _ iha _ =>
    intro hs hw h; simp only [Stmt.src, Bool.and_eq_true] at hs; exact iha hs.1 hw h
  | «while» => exact fun _ _ h => h
  | insert _ _ _ _ ih => exact fun _ hw h => ih rfl hw h
  | block _ ih => exact ih
  | catchR => intro hs; simp [Stmt.src] at hs
  | scope => intro hs; simp [Stmt.src] at hs
  | give => intro hs; simp [Stmt.src] at hs
  | scopeD => intro hs; simp [Stmt.src] at hs
  | scopeL => intro hs; simp [Stmt.src] at hs
  | rbind => intro hs; simp [Stmt.src] at hs
  | frozen => intro hs; simp [Stmt.src] at hs
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw hks hx _ _ _ _ _ _ hH hsw _ _ ih =>
    intro _ hw h
    exact (ih hks (hw.keep hx hH) (h.keep hx hH)).exitScope x
  | @letki _ Γ Δ F x y k Ey a b hks hx _ _ _ _ _ _ hH _ _ ih =>
    intro _ hw h
    have hH' : KeepH Γ [y] (Ey.held ++ []) := by simpa using hH
    exact (ih hks (hw.keep hx hH') (h.keep hx hH')).exitScope x
  | @letks _ Γ Δ F x y z k Ey Ez u sw hks hx _ _ _ _ _ _ hH _ _ ih =>
    intro _ hw h
    exact (ih hks (hw.keepSelf hx hH) (h.keepSelf hx hH)).exitScope x
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx hxl _ _ _ _ _ hxn _ hy hys hz hzl hzk hH =>
    intro _ _ h
    obtain ⟨_, _, _, hxH⟩ := assignk_ne hx hxl hxn hy hys hz hzl hzk
    have := (unbind_of_exit hxn (h.exitScope x)).keep (ys := y :: zs) (tz := Ty.kprod sw Ey.ty Ez.ty)
      (upd_same _ _ _) (hH.unbind hxH)
    rwa [keepCtx_unbind] at this
  | @assignm _ Γ F x y Ex Ey hx hxl _ _ _ _ _ hxn _ hy hys hH =>
    intro _ _ h
    obtain ⟨_, _, hxH⟩ := assignm_ne hx hxl hxn hy hys
    have := (unbind_of_exit hxn (h.exitScope x)).keep (ys := [y]) (tz := Ey.ty)
      (upd_same _ _ _) (((show KeepH Γ [y] (Ey.held ++ []) by rw [List.append_nil]; exact hH).unbind hxH))
    rwa [keepCtx_unbind] at this
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw hks hx _ _ _ _ _ _ hH hsw _ _ _ _ _ _ ih =>
    intro _ hw h
    exact (ih hks (hw.keep hx hH) (h.keep hx hH)).exitScope x
  | @letak _ Γ Δ F x y k Ey t hks hx _ hy _ _ _ _ _ _ _ ih =>
    intro _ hw h
    exact (ih hks (hw.arcKeep hx) (h.arcKeep ⟨Ey, hy⟩)).exitScope x
  | @letu _ Γ Δ F x t k hks hx _ _ _ _ _ _ ih =>
    intro _ hw h
    exact (ih hks (hw.add hx (fun hl => by simp at hl)) (h.add hx (fun hl => by simp at hl))).exitScope x
  | @letv _ Γ Γ1 Δ F x r k E hks hx _ hr _ _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdom, _, hEr⟩ := hr.wf hw
    have hx1 : Γ1 x = none := by have := hdom x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hwx := (hw1.add hx1 hEr (fun hd => absurd hd (by simp [hr.dtor_false.2]))
      (fun ha => absurd ha (by simp [hr.dtor_false.1])) (fun hd => absurd hd (by simp [hr.dtor_false.2]))).bindE r
    exact (ih hks hwx (((hr.noSelfDep h).add hx1 hEr).bindE r
      fun y hmf hl hn => hr.noRootFrom h hmf hl hn)).exitScope x
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey E hks hx _ _ _ _ _ _ hr hb _ _ _ _ _ ihs ihp =>
    intro _ hw h
    obtain ⟨hw1, hdom, _, hE⟩ := hr.wf (hw.kill .replace false y)
    have hx1 : Γ1 x = none := by
      have := hdom x; simp only [A2.kill, hx, Option.map_none] at this; cases h' : Γ1 x <;> simp_all
    have hwx := hw1.add hx1 hE (fun hd => absurd hd (by simp [hr.dtor_false.2]))
      (fun ha => absurd ha (by simp [hr.dtor_false.1])) (fun hd => absurd hd (by simp [hr.dtor_false.2]))
    have h1 := ihs hks hwx ((hr.noSelfDep (h.kill _ _ _)).add hx1 hE)
    exact (ihp rfl (hb.wf hP hwx) h1).exitScope x
  | @withLock _ Γ Δ F a x k Ea t hks hx _ _ _ _ _ _ _ _ _ _ ih =>
    intro _ hw h
    have hwx := hw.add hx (E := lockE t) (fun _ _ r hr => by simp [roots] at hr) (fun hd => absurd hd (by simp))
      (fun ha => absurd ha (by simp)) (fun hd => absurd hd (by simp))
    exact (ih hks hwx (h.add hx fun _ _ r hr => by simp [roots] at hr)).exitScope x
  | @letd _ Γ Γ1 Δ F x f r k E t H τ hks hx _ hr hmo hty hstr _ _ hH _ _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdom, _, hE⟩ := hr.wf hw
    have hx1 : Γ1 x = none := by have := hdom x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hos : E.mode.ownSlot = true := by rw [hmo]; rfl
    have hv1 : (Entry.arm { E with ty := τ, held := H }).vdeps = H := by
      simp [Entry.vdeps, Entry.arm, hos]
    have hne : E.ty ≠ .int := hty.ne_int hstr
    have hroot := hH.root hmo (hE hr.out.2 (Or.inl hne))
    have hR : ∀ r ∈ roots (Entry.arm { E with ty := τ, held := H }).vdeps,
        ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := fun r hr' => by
      rw [hv1] at hr'; obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr'; exact hroot d hd
    have hwx := hw1.add hx1 (E := Entry.arm { E with ty := τ, held := H }) (fun _ _ => hR)
      (fun _ _ _ d hd _ => by rw [hv1] at hd; exact hroot d hd)
      (fun h => h) (fun h => by simp only [Entry.arm, Ty.dtorViews, Bool.and_eq_true] at h; exact h.2)
    exact (ih hks hwx ((hr.noSelfDep h).add hx1 fun _ _ => hR)).exitScope x
  | @letcall _ Γ Γ1 Δ F x f args k E hks hx _ hc _ _ _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdm, hE⟩ := hc.wf hP hw
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hwx := hw1.add hx1 (fun _ _ => hE) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
      (fun ha => absurd ha (by simp [hc.dtor_false.1])) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
    exact (ih hks hwx ((hc.noSelfDep hP h).add hx1 fun _ _ => hE)).exitScope x
  | @letcallk _ Γ Γ1 Δ F x f args k E j u sv hks hx _ hc hk _ _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdm, hE⟩ := hc.wf hP hw
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hwx := hw1.add hx1 (fun _ _ => hE) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
      (fun ha => absurd ha (by simp [hc.dtor_false.1])) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
    obtain ⟨l, hl⟩ := hc.kept_sv hk
    exact (ih hks (hwx.kept hk.get.2.1 hl (by simp [ghostE]) (hc.kept_res hk))
      (((hc.noSelfDep hP h).add hx1 fun _ _ => hE).kept hk.get.2.1)).exitScope x
  | @letrec _ Γ Γ1 Δ F x f k E fn hks hx _ _ _ _ _ hc _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdm, hE⟩ := hc.wf hP hw
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hwx := hw1.add hx1 (fun _ _ => hE) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
      (fun ha => absurd ha (by simp [hc.dtor_false.1])) (fun hd => absurd hd (by simp [hc.dtor_false.2]))
    exact (ih hks hwx ((hc.noSelfDep hP h).add hx1 fun _ _ => hE)).exitScope x
  | @callc _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig hks hx _ hc htc _ _ _ _ hcT _ _ _ _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdm, hE⟩ := hcT.wf hP hw
    have hx1 : Γ1 x = none := by have := hdm.1 x; rw [hx] at this; cases h' : Γ1 x <;> simp_all
    have hlc : Ec.live = true := by
      obtain ⟨fn, _, hlen, hargs, _⟩ := hcT
      obtain ⟨Ea, hEa, hl, _⟩ := hargs 0 (by rw [← hlen]; simp)
      simp only [List.getD_cons_zero] at hEa; rw [hc] at hEa; cases hEa; exact hl
    have hR := recvRes_roots hw hdm hc hlc (fun h => by rw [h] at htc; cases htc) hE
    have hwx := hw1.add hx1 (fun _ _ => hR)
      (fun hd => absurd hd (by simp [hcT.dtor_false.2]))
      (fun ha => absurd ha (by simp [hcT.dtor_false.1])) (fun hd => absurd hd (by simp [hcT.dtor_false.2]))
    exact (ih hks hwx ((hcT.noSelfDep hP h).add hx1 fun _ _ => hR)).exitScope x
  | @callcE _ Γ Γ1 Δ F x c j zs k Ec E0 ms q σ sig b hks hx _ _ _ _ _ _ _ _ _ _ _ _ _ hcT _ _ _ _ _ _ ih =>
    intro _ hw h
    obtain ⟨hw1, hdm, hE⟩ := hcT.wf hP (hw.kill _ _ _)
    have hx1 : Γ1 x = none := by
      have := hdm.1 x; simp only [A2.kill, hx, Option.map_none, Option.isSome_none] at this
      cases h' : Γ1 x <;> simp_all
    have hwx := (hw1.add hx1 (fun _ _ => hE)
      (fun hd => absurd hd (by simp [hcT.dtor_false.2]))
      (fun ha => absurd ha (by simp [hcT.dtor_false.1])) (fun hd => absurd hd (by simp [hcT.dtor_false.2]))).kill
        .replace false c
    exact (ih hks hwx (((hcT.noSelfDep hP (h.kill _ _ _)).add hx1 fun _ _ => hE).kill .replace false c)).exitScope x
  | @unpair _ Γ Δ F y x z k E a b hks hy hl hm hty _ hx hz hxz _ _ _ _ _ _ _ _ _ hof ih =>
    intro _ hw h
    have hwb := (hw.unpair (a := a) (b := b) hy hl hm.ownSlot (unpair_ne_int hty) hx hz hxz).bindE2 hxz y
    exact ((ih hks hwb (h.unpairIn hw hy hl (unpair_ne_int hty) hm.ownSlot hx hz hof)).exitScope z).exitScope x
  | @assign _ Γ Γ1 F x r Ex E hx _ hmodes hr _ hxd _ _ _ =>
    intro _ _ h
    have hos : Ex.mode.ownSlot = E.mode.ownSlot := by
      rcases hmodes with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> rw [h1, h2] <;> rfl
    have hvd : ({ E with mode := Ex.mode } : Entry).vdeps = E.vdeps := by simp [Entry.vdeps, hos]
    have hS : NoSelfDep (A2.setE (A2.kill .replace false x Γ1) x { E with mode := Ex.mode }) :=
      ((hr.noSelfDep h).kill _ _ _).setE fun _ _ d hd _ _ he => by
        rw [hvd] at hd; exact hxd (he ▸ List.mem_map_of_mem hd)
    refine hS.bindEM (fun hmo => ?_) r fun y hmf hl hn => hr.noRootFrom h hmf hl ?_
    · rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h2⟩
      · simp [h1, Mode.ownSlot]
      · simp [h1, Mode.ownSlot]
      · rw [hmo] at h2; cases h2
    · rcases hn with hn | hn
      · exact Or.inl hn
      · rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ <;> rw [h1] at hn <;> cases hn
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D hx hl hty hcan hxF hy hly htyy hyx hpa hxD hx1 hl1 _ _ =>
    intro _ _ h
    have h1 := hpa.noSelfDep h
    obtain ⟨hty1, hm1⟩ := hpa.at_ne (fun e => hyx e.symm) hx hx1
    have hos : Ex1.mode.ownSlot = true := by
      rw [hm1]; rcases hcan with h' | ⟨b, h', _⟩ <;> rw [h'] <;> rfl
    have hnint : Ex1.ty ≠ .int := by rw [hty1, hty]; simp
    have hS : NoSelfDep (A2.setE (A2.kill .realloc t.holdsView x Γ1) x
        { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView }) :=
      (h1.kill _ _ _).setE fun _ _ d hd hnm hko => by
        simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append] at hd
        rcases List.mem_append.mp hd with hd | hd
        · exact h1 x Ex1 hx1 hl1 (Or.inl hnint) d (by simp [Entry.vdeps, hos, hd]) hnm hko
        · exact fun he => hxD (he ▸ List.mem_map_of_mem (ownHeld_sub _ _ _ hd))
    exact hS.pushE hos y Ey fun ho _ _ d hd hnm =>
      PushArg.noRootY h hy hly htyy hpa (htyy ▸ ho) hx1 (fun e => hyx e.symm) hl1 (Or.inl hnint) d
        (List.mem_append.mpr ((List.mem_append.mp hd).imp id (ownHeld_sub _ _ _ ·))) hnm
  | @free _ Γ F x E t hx _ _ _ _ _ =>
    intro _ _ h
    exact h.moveOut .replace false x E
  | @editB _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ hty _ _ harg hyx hx1 hl1 _ =>
    intro _ _ h
    have h1 := harg.noSelfDep h
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    have hnint : Ex1.ty ≠ .int := by rw [hE1, hty]; simp
    exact (h1.killNames _).setE fun _ _ d hd hnm => h1 x Ex1 hx1 hl1 (Or.inl hnint) d hd hnm
  | @editBV _ Γ Γ1 F x op Ex Ex1 t D _ hx hmx _ hty _ _ _ harg hyx hx1 hl1 _ _ hV _ =>
    intro _ hw h
    have h1 := harg.noSelfDep h
    have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
    have hm1 : Ex1.mode = .bor := by rw [hE1, hmx]
    have hos : Ex1.mode.ownSlot = false := by rw [hm1]; rfl
    have hnint : Ex1.ty ≠ .int := by rw [hE1, hty]; simp
    have hD : ∀ r ∈ roots (memDeps D), ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true :=
      fun r hr => harg.roots hw r (roots_memDeps hr)
    have hk : NoSelfDep (holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1)) :=
      (h1.killHv _).holdOn fun r hr d hd _ he => by
        obtain ⟨dp, hdp, rfl⟩ := List.mem_map.mp hr
        exact (hV dp hdp).2.2 (he ▸ List.mem_map_of_mem (List.mem_append_left _ hd))
    refine hk.setE fun _ _ d hd hnm hko => ?_
    simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte] at hd
    rcases List.mem_append.mp hd with hd | hd
    · exact h1 x Ex1 hx1 hl1 (Or.inl hnint) d (by simp [Entry.vdeps, hos, hd]) hnm hko
    · rcases List.mem_append.mp hd with hd | hd
      · exact h1 x Ex1 hx1 hl1 (Or.inl hnint) d (by simp [Entry.vdeps, hos, hd]) hnm hko
      · intro he
        obtain ⟨Er, hEr, hro⟩ := hD d.root (List.mem_map_of_mem hd)
        rw [he, hx1] at hEr; cases hEr; rw [hm1] at hro; cases hro
  | @takeB _ Γ Δ F x y i k Ex t hks hy _ hx hmx hl hty _ _ _ _ _ _ _ ih =>
    intro _ hw h
    exact (ih hks (takeB_ctxWF hw hy hx hmx hl hty)
      (h.takeBIn hw hy hx hl (by rw [hty]; simp))).exitScope y
  | @takeBV _ Γ Δ F x y i k Ex t hks hy _ hx hmx hl hty _ _ _ _ _ _ _ _ _ ih =>
    intro _ hw h
    exact (ih hks (takeBV_ctxWF hw hy hx hmx hl hty)
      (h.takeBVIn hw hy hx hl (by rw [hty]; simp))).exitScope y
  | panic _ _ _ _ _ _ _ hsΔ => exact fun _ _ h => hsΔ h
  | exit _ _ _ _ _ _ _ _ hsΔ => exact fun _ _ h => hsΔ h
  | loop _ _ _ _ _ _ _ _ _ hsΔ => exact fun _ _ h => hsΔ h

end A2
