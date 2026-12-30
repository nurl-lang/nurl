module

public import C.A2Call
public import C.A2Tail
import A2.Ctx
import A2.Wf

@[expose] public section

/-!
# C7x: A2's `exit`, decided by obligations on `CtxT` (AGORA-970, AGORA-975, AGORA-1053)

`checkStmt2` is sound for every exit context `ξ` and never looks at it, so it
cannot give `exit n`'s premise `ξ.up n Γ`. `checkXTc` returns, beside the end
context (as a `CtxT Entry`), the obligations its exits put on `ξ`: a list of
`(n, T)`, each to hold as `ξ n T.get`, deduplicated on merge and under scope
exit. Its soundness: for every `ξ` meeting them, `StmtT` holds.
A scope's body hands its obligations out through `Exits.under` (the scope's
end is checked at each one via `exitScopeTree`, using `rootsT` to skip
subtrees that do not name the variable); a block discharges its own (`n = 0`,
the context is the block's end) and hands the rest out one level up
(`Exits.blk`). An `exit` ends in its own context; a branch that ends in an
`exit` takes the other branch's end when the exit's rule allows it
(`exitToTree`), as a panicking branch does. Any statement `checkStmt2Tc`
accepts has no obligation. `Stmt.src` is checked once at entry (`chk := !s.src`)
just as in `checkStmt2T`.
-/

namespace C

open A2

/-- The obligations an exit puts on the exits context (function-context view). -/
abbrev Obl := List (Nat × Ctx)

def OblOK (ξ : Exits) (E : Obl) : Prop := ∀ e ∈ E, ξ e.1 e.2

/-- `Exits.underD`'s clause on the binding at an exit, decided: no borrowed
    parameter, and a `letd`'s if its type holds views. -/
def underDB (Γ : Ctx) (x : Var) : Bool :=
  match Γ x with
  | some E => decide (E.mode ≠ .rootb) && (!E.ty.holdsView || E.dbind)
  | none => true

theorem underDB_sound {Γ : Ctx} {x : Var} (h : underDB Γ x = true) :
    ∀ E, Γ x = some E → E.mode ≠ .rootb ∧ (E.ty.holdsView = true → E.dbind = true) := by
  intro E hE
  simp only [underDB, hE, Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true'] at h
  obtain ⟨hm, hv⟩ := h
  refine ⟨hm, fun hh => ?_⟩
  rcases hv with hv | hv
  · rw [hh] at hv; cases hv
  · exact hv

/-- An exit from `Γ` may end in `Δ` (`StmtT.exit`'s conditions on the two),
    decided over the domain (kept for `XSound`'s external signature). -/
def exitToB (D : List Var) (Γ Δ : Ctx) : Bool :=
  ctxWF2B D Δ && nameWFB D Δ && freshOKB D Δ && noSelfDepB D Δ &&
  D.all fun v => (Γ v).isSome == (Δ v).isSome &&
    (match Δ v, Γ v with
     | some E, some E0 => decide (E.mode = E0.mode) && decide (E.ty = E0.ty) &&
         (!fixedB E0 || decide (E = E0)) &&
         -- DKeep
         (!(E.dbind && E.mode.ownSlot && (decide (E.ty ≠ .int) || decide (E.mode = .rootb))) ||
           (E0.dbind && E0.mode.ownSlot && (decide (E0.ty ≠ .int) || decide (E0.mode = .rootb)) &&
             E.vdeps.all fun d => d.kind.isName || decide (d ∈ E0.vdeps))) &&
         -- DStay
         (!(E0.dbind && E0.mode.ownSlot) || (E.dbind && E.mode.ownSlot))
     | none, none => true
     | _, _ => false)

/-- What `exitToB` decides: `StmtT.exit`'s (and `StmtT.loop`'s) conditions
    on the context left from and the one ended in. -/
theorem exitToB_parts {D : List Var} {Γ Δ : Ctx}
    (hs : Supported2 Γ D) (hsΔ : Supported2 Δ D) (h : exitToB D Γ Δ = true) :
    PanicPrem Γ Δ := by
  simp only [exitToB, Bool.and_eq_true, List.all_eq_true] at h
  obtain ⟨⟨⟨⟨hwf, hnw⟩, hfr⟩, hsd⟩, hall⟩ := h
  have hv : ∀ v, ((Γ v).isSome == (Δ v).isSome) = true ∧ _ := fun v => by
    by_cases hd : v ∈ D
    · exact hall v hd
    · simp [hs v hd, hsΔ v hd]
  refine ⟨ctxWF2B_sound hsΔ hwf, nameWFB_sound hsΔ hnw, fun v => ?_, fun v E hE => ?_,
    fun v E hE hdb hos hty _ => ?_, fun v E0 hE0 hdb hos _ => ?_, fun _ => freshOKB_sound hsΔ hfr,
    fun _ => noSelfDepB_sound hsΔ hsd⟩
  · have := (hv v).1; simpa using this
  · have := (hv v).2; rw [hE] at this
    revert this
    cases hΓ : Γ v with
    | none => intro h; cases h
    | some E0 =>
      intro h
      simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true'] at h
      obtain ⟨⟨⟨⟨hm, ht⟩, hf⟩, _⟩, _⟩ := h
      refine ⟨E0, rfl, hm, ht, fun hfx => ?_⟩
      rcases hf with h0 | h0
      · exact absurd hfx (fixedB_sound h0)
      · exact h0
  · have := (hv v).2; rw [hE] at this
    revert this
    cases hΓ : Γ v with
    | none => intro h; cases h
    | some E0 =>
      intro h
      simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true', List.all_eq_true] at h
      obtain ⟨⟨_, hk⟩, _⟩ := h
      rcases hk with hk | hk
      · exfalso; revert hk; simp [hdb, hos]; rcases hty with h0 | h0 <;> simp [h0]
      · obtain ⟨⟨⟨hd0, ho0⟩, ht0⟩, hvd⟩ := hk
        refine ⟨E0, rfl, hd0, ho0, ?_, fun d hd hn => ?_⟩
        · rcases ht0 with h0 | h0
          · exact Or.inl h0
          · exact Or.inr h0
        · have := hvd d hd; simp [hn] at this; exact this
  · have := (hv v).2
    revert this
    cases hΔv : Δ v with
    | none => rw [hE0]; intro h; cases h
    | some E =>
      rw [hE0]
      intro h
      simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at h
      obtain ⟨_, hst⟩ := h
      rcases hst with h0 | h0
      · exfalso; simp [hdb, hos] at h0
      · exact ⟨E, rfl, h0.1, h0.2⟩

theorem exit_of_prem {P : Prog} {ξ : Exits} {Γ Δ : Ctx} {F : List Var} {n : Nat}
    (hp : PanicPrem Γ Δ) (hx : ξ n Γ) : StmtT P ξ Γ F (.exit n) Δ :=
  .exit (Or.inl hx) hp.1 hp.2.1 hp.2.2.1 hp.2.2.2.1 hp.2.2.2.2.1 hp.2.2.2.2.2.1 hp.2.2.2.2.2.2.1
    hp.2.2.2.2.2.2.2

/-- (AGORA-1105) What an exit allows composes: an exit from Γ1 that may end
    in Γ2, from where an exit may end in Γ3, may end in Γ3. -/
theorem PanicPrem.trans {Γ1 Γ2 Γ3 : Ctx} (h1 : PanicPrem Γ1 Γ2) (h2 : PanicPrem Γ2 Γ3) :
    PanicPrem Γ1 Γ3 := by
  obtain ⟨_, _, hs1, he1, hk1, hd1, hf1, hn1⟩ := h1
  obtain ⟨w2, n2, hs2, he2, hk2, hd2, hf2, hn2⟩ := h2
  refine ⟨w2, n2, fun v => (hs1 v).trans (hs2 v), fun v E3 h3 => ?_,
    hk1.trans hk2 (fun _ h => h), hd1.trans hd2 (fun _ h => h), fun h => hf2 (hf1 h), fun h => hn2 (hn1 h)⟩
  obtain ⟨E2, h2v, hm2, ht2, hx2⟩ := he2 v E3 h3
  obtain ⟨E1, h1v, hm1, ht1, hx1⟩ := he1 v E2 h2v
  refine ⟨E1, h1v, hm2.trans hm1, ht2.trans ht1, fun hfx => ?_⟩
  obtain rfl := hx1 hfx
  exact hx2 hfx

theorem panic_of_prem {P : Prog} {ξ : Exits} {Γ Δ : Ctx} {F : List Var}
    (hp : PanicPrem Γ Δ) : StmtT P ξ Γ F .panic Δ :=
  .panic hp.1 hp.2.1 hp.2.2.1 hp.2.2.2.1 hp.2.2.2.2.1 hp.2.2.2.2.2.1 hp.2.2.2.2.2.2.1
    hp.2.2.2.2.2.2.2

/-- Single-slot `exitTo` check on two `Option Entry` values. -/
def exitToOpt (oΓ oΔ : Option Entry) : Bool :=
  match oΔ, oΓ with
  | some E, some E0 =>
    decide (E.mode = E0.mode) && decide (E.ty = E0.ty) &&
    (!fixedB E0 || decide (E = E0)) &&
    (!(E.dbind && E.mode.ownSlot && (decide (E.ty ≠ .int) || decide (E.mode = .rootb))) ||
      (E0.dbind && E0.mode.ownSlot && (decide (E0.ty ≠ .int) || decide (E0.mode = .rootb)) &&
        E.vdeps.all fun d => d.kind.isName || decide (d ∈ E0.vdeps))) &&
    (!(E0.dbind && E0.mode.ownSlot) || (E.dbind && E.mode.ownSlot))
  | none, none => true
  | _, _ => false

theorem exitToOpt_sound {oΓ oΔ : Option Entry} (h : exitToOpt oΓ oΔ = true) :
    oΓ.isSome = oΔ.isSome ∧
    (∀ E, oΔ = some E → ∃ E0, oΓ = some E0 ∧ E.mode = E0.mode ∧ E.ty = E0.ty ∧ (E0.fixed → E = E0)) ∧
    (∀ E, oΔ = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∃ E0, oΓ = some E0 ∧ E0.dbind = true ∧ E0.mode.ownSlot = true ∧
        (E0.ty ≠ .int ∨ E0.mode = .rootb) ∧ ∀ d ∈ E.vdeps, d.kind.isName = false → d ∈ E0.vdeps) ∧
    (∀ E0, oΓ = some E0 → E0.dbind = true → E0.mode.ownSlot = true →
      ∃ E, oΔ = some E ∧ E.dbind = true ∧ E.mode.ownSlot = true) := by
  cases oΔ with
  | none =>
    cases oΓ with
    | none => exact ⟨rfl, fun _ h1 => (by cases h1), fun _ h1 => (by cases h1), fun _ h1 => (by cases h1)⟩
    | some _ => simp [exitToOpt] at h
  | some E =>
    cases oΓ with
    | none => simp [exitToOpt] at h
    | some E0 =>
      simp only [exitToOpt, Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true',
        List.all_eq_true] at h
      obtain ⟨⟨⟨⟨hm, ht⟩, hf⟩, hk⟩, hst⟩ := h
      refine ⟨rfl, fun E' hE' => ?_, fun E' hE' hdb hos hty => ?_, fun E0' hE0' hdb hos => ?_⟩
      · cases hE'
        refine ⟨E0, rfl, hm, ht, fun hfx => ?_⟩
        rcases hf with h0 | h0
        · exact absurd hfx (fixedB_sound h0)
        · exact h0
      · cases hE'
        rcases hk with hk | hk
        · exfalso; revert hk; simp [hdb, hos]; rcases hty with h0 | h0 <;> simp [h0]
        · obtain ⟨⟨⟨hd0, ho0⟩, ht0⟩, hvd⟩ := hk
          refine ⟨E0, rfl, hd0, ho0, ?_, fun d hd hn => ?_⟩
          · rcases ht0 with h0 | h0
            · exact Or.inl h0
            · exact Or.inr h0
          · have := hvd d hd; simp [hn] at this; exact this
      · cases hE0'
        rcases hst with h0 | h0
        · exfalso; simp [hdb, hos] at h0
        · exact ⟨E, rfl, h0.1, h0.2⟩

/-- Simultaneous tree-walk entry check for `exitTo` / `panicTo`
    (structurally recursive on the first tree so it reduces in the kernel). -/
def exitToEntriesTree : CtxT Entry → CtxT Entry → Bool
  | .empty, TΔ => allNoneTree TΔ
  | .node v l r, .empty => v.isNone && allNoneTree l && allNoneTree r
  | .node v1 l1 r1, .node v2 l2 r2 =>
    exitToOpt v1 v2 && exitToEntriesTree l1 l2 && exitToEntriesTree r1 r2

theorem exitToEntriesTree_sound : ∀ {TΓ TΔ : CtxT Entry}, exitToEntriesTree TΓ TΔ = true →
    ∀ v, exitToOpt (TΓ.get v) (TΔ.get v) = true
  | .empty, TΔ, h, v => by
    have h2 := allNoneTree_sound h v
    simp [CtxT.get_empty, h2, exitToOpt]
  | .node val l r, .empty, h, v => by
    have h1 := allNoneTree_sound (T := .node val l r) (by rw [allNoneTree_node]; exact h) v
    rw [h1]; rfl
  | .node v1 l1 r1, .node v2 l2 r2, h, v => by
    simp only [exitToEntriesTree, Bool.and_eq_true] at h
    obtain ⟨⟨hv, hl⟩, hr⟩ := h
    simp only [CtxT.get_node]
    split
    · exact hv
    · split
      · exact exitToEntriesTree_sound hl _
      · exact exitToEntriesTree_sound hr _

/-- Tree-native `exitToB` / `panicToB`. -/
def exitToTree (TΓ TΔ : CtxT Entry) : Bool :=
  wfTree TΔ && freshOKTree TΔ && noSelfDepTree TΔ && exitToEntriesTree TΓ TΔ

theorem exitToTree_parts {TΓ TΔ : CtxT Entry} (h : exitToTree TΓ TΔ = true) :
    PanicPrem TΓ.get TΔ.get := by
  simp only [exitToTree, Bool.and_eq_true] at h
  obtain ⟨⟨⟨hwf, hfr⟩, hsd⟩, hent⟩ := h
  obtain ⟨hcw, hnw⟩ := wfTree_sound hwf
  have hall := fun v => exitToOpt_sound (exitToEntriesTree_sound hent v)
  refine ⟨hcw, hnw, fun v => (hall v).1, fun v E hE => (hall v).2.1 E hE,
    fun v E hE hdb hos hty _ => (hall v).2.2.1 E hE hdb hos hty,
    fun v E0 hE0 hdb hos _ => (hall v).2.2.2 E0 hE0 hdb hos,
    fun _ => freshOKTree_sound hfr, fun _ => noSelfDepTree_sound hsd⟩

theorem exitToSelf_prem {T : CtxT Entry} (h : wfTree T = true) : PanicPrem T.get T.get := by
  obtain ⟨hwf, hnw⟩ := wfTree_sound h
  exact ⟨hwf, hnw, fun _ => rfl, fun _ E hE => ⟨E, hE, rfl, rfl, fun _ => rfl⟩,
    DKeep.refl _ [], DStay.refl _ [], id, id⟩

/-! ### Tree-backed exit obligations -/

/-- Exit obligations with tree-backed contexts. -/
abbrev OblT := List (Nat × CtxT Entry)

def OblOKT (ξ : Exits) (E : OblT) : Prop := ∀ e ∈ E, ξ e.1 e.2.get

/-- Insert an obligation at the front, dropping any later duplicate (same exit
    depth and equal tree) so first-occurrence order is preserved for `loopEndT`. -/
def addObl (e : Nat × CtxT Entry) (E : OblT) : OblT :=
  e :: E.filter (fun e' => !(e'.1 == e.1 && e'.2.eq e.2))

theorem addObl_supported {D : List Var} {e : Nat × CtxT Entry} {E : OblT}
    (he : Supported2 e.2.get D) (hE : ∀ x ∈ E, Supported2 x.2.get D) :
    ∀ x ∈ addObl e E, Supported2 x.2.get D := by
  intro x hx
  simp only [addObl, List.mem_cons, List.mem_filter] at hx
  rcases hx with rfl | ⟨hx', _⟩
  · exact he
  · exact hE x hx'

theorem addObl_ok {ξ : Exits} {e : Nat × CtxT Entry} {E : OblT}
    (h : OblOKT ξ (addObl e E)) : ξ e.1 e.2.get ∧ OblOKT ξ E := by
  have hhead : ξ e.1 e.2.get := h e (List.mem_cons_self ..)
  refine ⟨hhead, fun x hx => ?_⟩
  by_cases heq : (x.1 == e.1 && x.2.eq e.2) = true
  · simp only [Bool.and_eq_true, beq_iff_eq] at heq
    rw [heq.1, CtxT.eq_sound heq.2]
    exact hhead
  · have hkeep : (!(x.1 == e.1 && x.2.eq e.2)) = true := by simp [heq]
    exact h x (List.mem_cons_of_mem _ (List.mem_filter.mpr ⟨hx, hkeep⟩))

theorem addObl_mem_tail {e x : Nat × CtxT Entry} {E : OblT} (hx : x ∈ E) :
    ∃ x' ∈ addObl e E, x'.1 = x.1 ∧ x'.2.get = x.2.get := by
  by_cases heq : (x.1 == e.1 && x.2.eq e.2) = true
  · simp only [Bool.and_eq_true, beq_iff_eq] at heq
    exact ⟨e, List.mem_cons_self .., heq.1.symm, (CtxT.eq_sound heq.2).symm⟩
  · have hkeep : (!(x.1 == e.1 && x.2.eq e.2)) = true := by simp [heq]
    exact ⟨x, List.mem_cons_of_mem _ (List.mem_filter.mpr ⟨hx, hkeep⟩), rfl, rfl⟩

theorem addObl_mem_head {e : Nat × CtxT Entry} {E : OblT} :
    e ∈ addObl e E :=
  List.mem_cons_self ..

/-- Merge two obligation lists, deduplicating equal `(depth, tree)` pairs. -/
def mergeObl (E1 E2 : OblT) : OblT :=
  match E1, E2 with
  | [], _ => E2
  | _, [] => E1
  | _, _ => E1.foldr addObl E2

theorem mergeObl_foldr_supported {D : List Var} : ∀ {E1 E2 : OblT},
    (∀ e ∈ E1, Supported2 e.2.get D) → (∀ e ∈ E2, Supported2 e.2.get D) →
    ∀ e ∈ E1.foldr addObl E2, Supported2 e.2.get D
  | [], _, _, h2 => h2
  | a :: _, _, h1, h2 =>
    addObl_supported (h1 a (List.mem_cons_self ..))
      (mergeObl_foldr_supported (fun e he => h1 e (List.mem_cons_of_mem _ he)) h2)

theorem mergeObl_supported {D : List Var} {E1 E2 : OblT}
    (h1 : ∀ e ∈ E1, Supported2 e.2.get D) (h2 : ∀ e ∈ E2, Supported2 e.2.get D) :
    ∀ e ∈ mergeObl E1 E2, Supported2 e.2.get D := by
  unfold mergeObl
  cases E1 with
  | nil => exact h2
  | cons a t =>
    cases E2 with
    | nil => exact h1
    | cons b u => exact mergeObl_foldr_supported h1 h2

theorem mergeObl_foldr_ok {ξ : Exits} : ∀ {E1 E2 : OblT},
    OblOKT ξ (E1.foldr addObl E2) → OblOKT ξ E1 ∧ OblOKT ξ E2
  | [], _, h => ⟨fun _ he => (by cases he), h⟩
  | a :: t, E2, h => by
    obtain ⟨ha, hrest⟩ := addObl_ok h
    obtain ⟨ht, h2⟩ := mergeObl_foldr_ok hrest
    refine ⟨fun e he => ?_, h2⟩
    rcases List.mem_cons.mp he with rfl | he'
    · exact ha
    · exact ht e he'

theorem mergeObl_ok {ξ : Exits} {E1 E2 : OblT}
    (h : OblOKT ξ (mergeObl E1 E2)) : OblOKT ξ E1 ∧ OblOKT ξ E2 := by
  unfold mergeObl at h
  cases E1 with
  | nil => exact ⟨fun _ he => (by cases he), h⟩
  | cons a t =>
    cases E2 with
    | nil => exact ⟨h, fun _ he => (by cases he)⟩
    | cons b u => exact mergeObl_foldr_ok h

theorem mergeObl_foldr_mem_right : ∀ {E1 E2 : OblT} {e : Nat × CtxT Entry},
    e ∈ E2 → ∃ e' ∈ E1.foldr addObl E2, e'.1 = e.1 ∧ e'.2.get = e.2.get
  | [], _, e, he => ⟨e, he, rfl, rfl⟩
  | _ :: _, _, _, he => by
    obtain ⟨e1, h1, hn1, hg1⟩ := mergeObl_foldr_mem_right he
    obtain ⟨e2, h2, hn2, hg2⟩ := addObl_mem_tail h1
    exact ⟨e2, h2, hn2.trans hn1, hg2.trans hg1⟩

theorem mergeObl_mem_right {E1 E2 : OblT} {e : Nat × CtxT Entry}
    (he : e ∈ E2) : ∃ e' ∈ mergeObl E1 E2, e'.1 = e.1 ∧ e'.2.get = e.2.get := by
  unfold mergeObl
  cases E1 with
  | nil => exact ⟨e, he, rfl, rfl⟩
  | cons _ _ =>
    cases E2 with
    | nil => cases he
    | cons _ _ => exact mergeObl_foldr_mem_right he

/-- Single-pass `oblUnder` on `OblT`: checks `EndOK` and leaves `x`'s scope
    on each obligation via `exitScopeTree` (with `rootsT` skip and `kill`-elision),
    deduplicating the resulting obligations. -/
def oblUnderT (x : Var) : OblT → Option OblT
  | [] => some []
  | (n, T) :: rest =>
    match exitScopeTree T x with
    | some T' => (oblUnderT x rest).map (addObl (n, T'))
    | none => none

theorem oblUnderT_sound {x : Var} {D : List Var} : ∀ {E E' : OblT},
    (∀ e ∈ E, Supported2 e.2.get D) → oblUnderT x E = some E' →
    (∀ e ∈ E', Supported2 e.2.get D) ∧ ∀ ξ, OblOKT ξ E' → OblOKT (ξ.under x) E
  | [], E', _, h => by
    simp only [oblUnderT, Option.some.injEq] at h; subst h
    exact ⟨fun _ he => (by cases he), fun _ _ _ he => (by cases he)⟩
  | (n, T) :: rest, E', hE, h => by
    unfold oblUnderT at h
    split at h
    · rename_i T' hT'
      cases hrest : oblUnderT x rest with
      | none => simp [hrest] at h
      | some Erest =>
        simp only [hrest, Option.map_some, Option.some.injEq] at h; subst h
        obtain ⟨hend, hget⟩ := exitScopeTree_sound hT'
        have hsT' : Supported2 T'.get D := by
          rw [hget]; exact supported2_exitScope (hE (n, T) (List.mem_cons_self ..)) x
        obtain ⟨hsR, hokR⟩ := oblUnderT_sound (fun e he => hE e (List.mem_cons_of_mem _ he)) hrest
        refine ⟨addObl_supported hsT' hsR, fun ξ hξ e he => ?_⟩
        obtain ⟨hhead, htail⟩ := addObl_ok hξ
        rcases List.mem_cons.mp he with rfl | he'
        · rw [hget] at hhead; exact ⟨hend, hhead⟩
        · exact hokR ξ htail e he'
    · cases h

/-- Single-pass `oblUnderD` on `OblT` (for `letd`). -/
def oblUnderDT (x : Var) : OblT → Option OblT
  | [] => some []
  | (n, T) :: rest =>
    if underDB T.get x then
      match exitScopeTree T x with
      | some T' => (oblUnderDT x rest).map (addObl (n, T'))
      | none => none
    else none

theorem oblUnderDT_sound {x : Var} {D : List Var} : ∀ {E E' : OblT},
    (∀ e ∈ E, Supported2 e.2.get D) → oblUnderDT x E = some E' →
    (∀ e ∈ E', Supported2 e.2.get D) ∧ ∀ ξ, OblOKT ξ E' → OblOKT (ξ.underD x) E
  | [], E', _, h => by
    simp only [oblUnderDT, Option.some.injEq] at h; subst h
    exact ⟨fun _ he => (by cases he), fun _ _ _ he => (by cases he)⟩
  | (n, T) :: rest, E', hE, h => by
    unfold oblUnderDT at h
    split at h
    · rename_i hud
      split at h
      · rename_i T' hT'
        cases hrest : oblUnderDT x rest with
        | none => simp [hrest] at h
        | some Erest =>
          simp only [hrest, Option.map_some, Option.some.injEq] at h; subst h
          obtain ⟨hend, hget⟩ := exitScopeTree_sound hT'
          have hsT' : Supported2 T'.get D := by
            rw [hget]; exact supported2_exitScope (hE (n, T) (List.mem_cons_self ..)) x
          obtain ⟨hsR, hokR⟩ := oblUnderDT_sound (fun e he => hE e (List.mem_cons_of_mem _ he)) hrest
          refine ⟨addObl_supported hsT' hsR, fun ξ hξ e he => ?_⟩
          obtain ⟨hhead, htail⟩ := addObl_ok hξ
          rcases List.mem_cons.mp he with rfl | he'
          · rw [hget] at hhead; exact ⟨hend, underDB_sound hud, hhead⟩
          · exact hokR ξ htail e he'
      · cases h
    · cases h

def oblBlkOKT (TΔ : CtxT Entry) (E : OblT) : Bool :=
  E.all fun e => e.1 != 0 || e.2.eq TΔ

def oblBlkT (E : OblT) : OblT := E.filterMap fun e => match e.1 with
  | 0 => none
  | n + 1 => some (n, e.2)

theorem oblBlkT_supported {D : List Var} {E : OblT} (hE : ∀ e ∈ E, Supported2 e.2.get D) :
    ∀ e ∈ oblBlkT E, Supported2 e.2.get D := by
  intro e he
  obtain ⟨e', he', hm⟩ := List.mem_filterMap.mp he
  cases hn : e'.1 with
  | zero => simp [hn] at hm
  | succ m => simp only [hn, Option.some.injEq] at hm; subst hm; exact hE e' he'

theorem oblBlkT_ok {ξ : Exits} {TΔ : CtxT Entry} {E : OblT}
    (hb : oblBlkOKT TΔ E = true) (h : OblOKT ξ (oblBlkT E)) :
    OblOKT (ξ.blk TΔ.get) E := by
  intro ⟨n, Te⟩ he
  cases n with
  | zero =>
    have := List.all_eq_true.mp hb _ he
    simp only [bne_self_eq_false, Bool.false_or] at this
    exact Or.inl (CtxT.eq_sound this)
  | succ m =>
    exact h (m, Te) (List.mem_filterMap.mpr ⟨(m + 1, Te), he, rfl⟩)

theorem oblBlkT_noZero {ξ : Exits} {Δ : Ctx} {E : OblT}
    (hz : ∀ e ∈ E, e.1 ≠ 0) (h : OblOKT ξ (oblBlkT E)) :
    OblOKT (ξ.blk Δ) E := by
  intro ⟨n, Te⟩ he
  cases n with
  | zero => exact absurd rfl (hz _ he)
  | succ m => exact h (m, Te) (List.mem_filterMap.mpr ⟨(m + 1, Te), he, rfl⟩)

def blkJoinT (TΔ : CtxT Entry) : OblT → CtxT Entry
  | [] => TΔ
  | (0, Te) :: E => blkJoinT (joinCandTree TΔ Te) E
  | _ :: E => blkJoinT TΔ E

theorem blkJoinT_supported {D : List Var} {TΔ : CtxT Entry} (hΔ : Supported2 TΔ.get D) :
    ∀ {E : OblT}, Supported2 (blkJoinT TΔ E).get D
  | [] => hΔ
  | (0, _) :: E => blkJoinT_supported (E := E) (joinCandTree_supported hΔ)
  | (_ + 1, _) :: E => blkJoinT_supported (E := E) hΔ

def oblBlkWkT (TΔ : CtxT Entry) (E : OblT) : Bool :=
  E.all fun e => e.1 != 0 || weaker2Tree e.2 TΔ

theorem oblBlkWkT_ok {ξ : Exits} {TΔ : CtxT Entry} {E : OblT}
    (hb : oblBlkWkT TΔ E = true) (h : OblOKT ξ (oblBlkT E)) :
    OblOKT (ξ.blk TΔ.get) E := by
  intro ⟨n, Te⟩ he
  cases n with
  | zero =>
    have := List.all_eq_true.mp hb _ he
    simp only [bne_self_eq_false, Bool.false_or] at this
    exact Or.inr (weaker2Tree_sound this)
  | succ m =>
    exact h (m, Te) (List.mem_filterMap.mpr ⟨(m + 1, Te), he, rfl⟩)

def loopEndT (T : CtxT Entry) : OblT → CtxT Entry
  | [] => T
  | (0, Te) :: _ => Te
  | _ :: E => loopEndT T E

theorem loopEndT_supported {T : CtxT Entry} {D : List Var} (hs : Supported2 T.get D) :
    ∀ {E : OblT}, (∀ e ∈ E, Supported2 e.2.get D) → Supported2 (loopEndT T E).get D
  | [], _ => hs
  | (0, Te) :: _, h => h (0, Te) (List.mem_cons_self ..)
  | (_ + 1, _) :: E, h => loopEndT_supported (E := E) hs (fun e he => h e (List.mem_cons_of_mem _ he))

/-- (AGORA-2168) Where a panic after exits `E` may end: in the context of the
    one that leaves the most blocks. No run comes to a panic put after a loop
    that nothing leaves but `E`, and the block that they leave joins its end
    with theirs, where the function's result is set and in the loop's own
    context it is not. -/
def deadEndT (T : CtxT Entry) : OblT → CtxT Entry
  | [] => T
  | (n, Te) :: E => if E.all (fun e => decide (e.1 ≤ n)) then Te else deadEndT T E

theorem deadEndT_supported {T : CtxT Entry} {D : List Var} (hs : Supported2 T.get D) :
    ∀ {E : OblT}, (∀ e ∈ E, Supported2 e.2.get D) → Supported2 (deadEndT T E).get D
  | [], _ => hs
  | (n, Te) :: E, h => by
    unfold deadEndT
    split
    · exact h (n, Te) (List.mem_cons_self ..)
    · exact deadEndT_supported (E := E) hs (fun e he => h e (List.mem_cons_of_mem _ he))

/-- ... if a panic in `T` may (`exitToTree`: `StmtT.panic`'s premises). -/
def deadEndOK (T : CtxT Entry) (E : OblT) : Bool := exitToTree T (deadEndT T E)

/-- What `checkX` finds (function-context view, kept for external signature). -/
structure XR where
  Δ : Ctx
  E : Obl
  tail : Option (Nat × Ctx)

/-- What `checkXTc` finds (tree-backed). -/
structure XRT where
  Δ : CtxT Entry
  E : OblT
  tail : Option (Nat × CtxT Entry)

def XRT.toXR (r : XRT) : XR :=
  ⟨r.Δ.get, r.E.map (fun e => (e.1, e.2.get)), r.tail.map (fun t => (t.1, t.2.get))⟩

def blkTailT (r : XRT) : Option (Nat × CtxT Entry) :=
  match r.tail with
  | some (m + 1, Te) => if r.E.all (fun e => e.1 != 0) then some (m, Te) else none
  | _ => none

theorem blkTailT_some {r : XRT} {n : Nat} {Te : CtxT Entry} (h : blkTailT r = some (n, Te)) :
    r.tail = some (n + 1, Te) ∧ ∀ e ∈ r.E, e.1 ≠ 0 := by
  unfold blkTailT at h
  split at h
  · rename_i m T0 ht
    split at h
    · rename_i hall
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      refine ⟨ht, fun e he => ?_⟩
      have := List.all_eq_true.mp hall e he
      simpa using this
    · cases h
  · cases h

/-! ### A scope whose body always exits keeps the exit's tail (AGORA-1055) -/

/-- No live fixed entry of `T` is hit when the scope of `x` ends: a walk
    that passes over a subtree no entry of which names `x` (`rootsT`, as
    `noPinT`), so a scope's tail costs the part of the context that names
    `x`, not the whole context. -/
def noFixHitT (x : Var) : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    !(rootsT (.node val l r)).testBit x ||
    ((match val with
     | some E => !fixedB E || !E.live || !hits .replace false x E
     | none => true) && noFixHitT x l && noFixHitT x r)

theorem noFixHitT_get {x : Var} : ∀ {T : CtxT Entry}, noFixHitT x T = true →
    ∀ v E, T.get v = some E → E.fixed → E.live = true → hits .replace false x E = false
  | .empty, _, v, E, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, v, E, hE => by
    simp only [noFixHitT, Bool.or_eq_true, Bool.not_eq_true', Bool.and_eq_true] at h
    rcases h with hsk | ⟨⟨hv, hl⟩, hr⟩
    · intro _ _
      exact hits_of_rootIn (rootsT_rootIn hsk v E hE)
    simp only [CtxT.get_node] at hE
    split at hE
    · subst hE
      intro hf hlv
      cases hb : fixedB E with
      | false => exact absurd hf (fixedB_sound hb)
      | true => simpa [hb, hlv] using hv
    · split at hE
      · exact noFixHitT_get hl _ _ hE
      · exact noFixHitT_get hr _ _ hE

/-- What `tail_under` asks of the exit's context `Te` for the scope of `x`,
    decided: `x`'s entry is no fixed one, and leaving the scope changes no
    live fixed entry. -/
def tailFixOK (x : Var) (Te : CtxT Entry) : Bool :=
  (match Te.get x with | some E => !fixedB E | none => true) && noFixHitT x Te

theorem tailFixOK_sound {x : Var} {Te : CtxT Entry} (h : tailFixOK x Te = true) :
    (∀ E, Te.get x = some E → ¬ E.fixed) ∧
    (∀ v E, Te.get v = some E → E.fixed → E.live = true → hits .replace false x E = false) := by
  simp only [tailFixOK, Bool.and_eq_true] at h
  obtain ⟨h1, h2⟩ := h
  refine ⟨fun E hE => ?_, noFixHitT_get h2⟩
  rw [hE] at h1; simp only [Bool.not_eq_true'] at h1; exact fixedB_sound h1

/-- The tail of a scope's body, the scope of `x` left, where `tailFixOK`
    holds. A tail's context is always the end context of the statement it
    belongs to (`XSoundT`), so the body's is `TΔ`, and the scope's is `TΔ'`,
    the end the scope computes already (`exitScopeTree TΔ x`): the tail
    costs no scope exit of its own. -/
def tailUnderT (x : Var) (TΔ TΔ' : CtxT Entry) : Option (Nat × CtxT Entry) → Option (Nat × CtxT Entry)
  | some (n, _) => if tailFixOK x TΔ then some (n, TΔ') else none
  | none => none

theorem tailUnderT_some {x : Var} {TΔ TΔ' : CtxT Entry} {t : Option (Nat × CtxT Entry)} {n : Nat}
    {Te' : CtxT Entry} (h : tailUnderT x TΔ TΔ' t = some (n, Te')) :
    (∃ Te, t = some (n, Te)) ∧ tailFixOK x TΔ = true ∧ Te' = TΔ' := by
  unfold tailUnderT at h
  split at h
  · rename_i m Te
    split at h
    · rename_i hf
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      exact ⟨⟨Te, rfl⟩, hf, rfl⟩
    · cases h
  · cases h

/-- Each obligation `oblUnderT` takes is left by the scope, and its image
    is among the result's. -/
theorem oblUnderT_mem {x : Var} : ∀ {E E' : OblT}, oblUnderT x E = some E' →
    ∀ e ∈ E, ∃ T', exitScopeTree e.2 x = some T' ∧ ∃ e' ∈ E', e'.1 = e.1 ∧ e'.2.get = T'.get
  | [], _, _, _, he => by cases he
  | (n, T) :: rest, E', h, e, he => by
    unfold oblUnderT at h
    split at h
    · rename_i T' hT'
      cases hrest : oblUnderT x rest with
      | none => simp [hrest] at h
      | some Erest =>
        simp only [hrest, Option.map_some, Option.some.injEq] at h; subst h
        rcases List.mem_cons.mp he with rfl | he'
        · exact ⟨T', hT', (n, T'), addObl_mem_head, rfl, rfl⟩
        · obtain ⟨T2, h2, e2, hm2, hn2, hg2⟩ := oblUnderT_mem hrest e he'
          obtain ⟨e3, hm3, hn3, hg3⟩ := addObl_mem_tail (e := (n, T')) hm2
          exact ⟨T2, h2, e3, hm3, hn3.trans hn2, hg3.trans hg2⟩
    · cases h

/-- (AGORA-1055) What a scope of `x` keeps of its body's tail `(n, Te)`:
    the scope left, it is a tail of the scope (`tail_under`). -/
theorem tail_scope {x : Var} {D : List Var} {E E' : OblT} {n : Nat} {Te Te' : CtxT Entry}
    (hE : oblUnderT x E = some E') (hfx : tailFixOK x Te = true) (hst : exitScopeTree Te x = some Te')
    (hsT : Supported2 Te.get D) (hwf : CtxWF Te.get) (hm : ∃ e ∈ E, e.1 = n ∧ e.2.get = Te.get) :
    Supported2 Te'.get D ∧ CtxWF Te'.get ∧ (∃ e ∈ E', e.1 = n ∧ e.2.get = Te'.get) ∧
      ∀ Δ', PanicPrem Te'.get Δ' → PanicPrem Te.get (tailCtx Te.get Δ' x) ∧
        EndOK (tailCtx Te.get Δ' x) x ∧ exitScope x (tailCtx Te.get Δ' x) = Δ' := by
  obtain ⟨hend, hget⟩ := exitScopeTree_sound hst
  obtain ⟨hxf, hfix⟩ := tailFixOK_sound hfx
  obtain ⟨e0, he0, hn0, hg0⟩ := hm
  obtain ⟨T0', h0', e1, he1, hn1, hg1⟩ := oblUnderT_mem hE e0 he0
  have hg0' : T0'.get = Te'.get := by
    rw [(exitScopeTree_sound h0').2, hget, hg0]
  refine ⟨by rw [hget]; exact supported2_exitScope hsT x,
    by rw [hget]; exact CtxWF.exitScope hwf x hend.2.2,
    ⟨e1, he1, hn1.trans hn0, hg1.trans hg0'⟩, fun Δ' hp => ?_⟩
  rw [hget] at hp
  exact tail_under hwf hend hxf hfix hp

/-- (AGORA-1055) An `ite` both of whose arms always exit may end in its
    entry context, where each arm's exit allows it. -/
def iteBothT (T : CtxT Entry) : Option (Nat × CtxT Entry) → Option (Nat × CtxT Entry) → Bool
  | some (_, Tea), some (_, Teb) => exitToTree Tea T && exitToTree Teb T
  | _, _ => false

theorem iteBothT_some {T : CtxT Entry} {ta tb : Option (Nat × CtxT Entry)} (h : iteBothT T ta tb = true) :
    ∃ na Tea nb Teb, ta = some (na, Tea) ∧ tb = some (nb, Teb) ∧
      exitToTree Tea T = true ∧ exitToTree Teb T = true := by
  unfold iteBothT at h
  split at h
  · rename_i na Tea nb Teb
    simp only [Bool.and_eq_true] at h
    exact ⟨na, Tea, nb, Teb, rfl, rfl, h.1, h.2⟩
  · cases h

/-- (AGORA-1105) An `ite` both of whose arms always exit to the same block
    may end in the join of the two exit contexts, where each arm's exit
    allows it, and then never falls through either: its tail is that join,
    an exit of its own to the same block. The block they leave joins the
    exits (not the context the `ite` began in, where a result each arm set
    to a borrow of a different parameter is not yet live), and a loop whose
    round it ends takes the tail to its own context (`loopTailOK`). -/
def iteJoinT : Option (Nat × CtxT Entry) → Option (Nat × CtxT Entry) → Option (Nat × CtxT Entry)
  | some (na, Tea), some (nb, Teb) =>
    if na == nb && exitToTree Tea (joinCandTree Tea Teb) && exitToTree Teb (joinCandTree Tea Teb)
    then some (na, joinCandTree Tea Teb) else none
  | _, _ => none

theorem iteJoinT_some {ta tb : Option (Nat × CtxT Entry)} {n : Nat} {J : CtxT Entry}
    (h : iteJoinT ta tb = some (n, J)) :
    ∃ Tea Teb, ta = some (n, Tea) ∧ tb = some (n, Teb) ∧ J = joinCandTree Tea Teb ∧
      exitToTree Tea J = true ∧ exitToTree Teb J = true := by
  unfold iteJoinT at h
  split at h
  · rename_i na Tea nb Teb
    split at h
    · rename_i hc
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      simp only [Bool.and_eq_true, beq_iff_eq] at hc
      obtain ⟨⟨hn, ha⟩, hb⟩ := hc
      subst hn
      exact ⟨Tea, Teb, rfl, rfl, rfl, ha, hb⟩
    · cases h
  · cases h

/-- (AGORA-1105) A loop body that never falls through (it has a tail) ends
    its round wherever its exit allows: in the loop's own context `T` if the
    tail's exit may end there. -/
def loopTailOK (T : CtxT Entry) : Option (Nat × CtxT Entry) → Bool
  | some (_, Te) => exitToTree Te T
  | none => false

theorem loopTailOK_some {T : CtxT Entry} {t : Option (Nat × CtxT Entry)} (h : loopTailOK T t = true) :
    ∃ n Te, t = some (n, Te) ∧ exitToTree Te T = true := by
  unfold loopTailOK at h
  split at h
  · rename_i n Te
    exact ⟨n, Te, rfl, h⟩
  · cases h

/-- (AGORA-1009) `withElem v i x s`'s checks before its body (`checkXTc`'s
    case): its result where `checkStmt2Tc` checks it whole (`.inl`), else
    the context its body is checked in (`.inr`): `StmtT.withElem`'s premises
    on `v`, `x`, `i` and the element `.pop v` hands over. -/
def withElemPreXT (chk : Bool) (P : Prog) (RT : RhsTreeDec) (C : CallDec) (D : List Var)
    (T : CtxT Entry) (F : List Var) (v : Var) (i : Expr) (x : Var) (s : Stmt) : Option (XRT ⊕ CtxT Entry) :=
  match checkStmt2Tc chk P RT C D T F (.withElem v i x s) with
  | some TΔ => some (.inl ⟨TΔ, [], none⟩)
  | none =>
    match T.get v with
    | some Ev =>
      if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ Ev.mode = .own ∧ v ∉ s.vars then
        if checkExpr2 T.get i && noPinT v T && dtorSafeT T .replace false v then
          match RT (killT .replace false v T) F (.pop v) with
          | some (E, T1) => if E.ty.dtorFree then some (.inr (T1.set x (some E))) else none
          | none => none
        else none
      else none
    | none => none

/-- (AGORA-1058) The exits that leave an element frame's body: at each, the
    element is given back (`pushBT`, `noIdxB`: `Exits.give`) and its scope
    ended (`exitScopeTree`: `Exits.under`), as at the body's end; what
    leaves is the frame's own obligation. -/
def oblGiveT (D : List Var) (F : List Var) (v x : Var) : OblT → Option OblT
  | [] => some []
  | (n, T) :: rest =>
    match pushBT T F v x with
    | some TΔ =>
      if noIdxB D TΔ.get v then
        match exitScopeTree TΔ x with
        | some T' => (oblGiveT D F v x rest).map (addObl (n, T'))
        | none => none
      else none
    | none => none

theorem oblGiveT_sound {D F : List Var} {v x : Var} (hv : v ∈ D) (hx : x ∈ D) : ∀ {E E' : OblT},
    (∀ e ∈ E, Supported2 e.2.get D) → oblGiveT D F v x E = some E' →
    (∀ e ∈ E', Supported2 e.2.get D) ∧ ∀ ξ, OblOKT ξ E' → OblOKT ((ξ.under x).give F v x) E
  | [], E', _, h => by
    simp only [oblGiveT, Option.some.injEq] at h; subst h
    exact ⟨fun _ he => (by cases he), fun _ _ _ he => (by cases he)⟩
  | (n, T) :: rest, E', hE, h => by
    unfold oblGiveT at h
    split at h
    · rename_i TΔ hpu
      split at h
      · rename_i hnx
        split at h
        · rename_i T' hT'
          cases hrest : oblGiveT D F v x rest with
          | none => simp [hrest] at h
          | some Erest =>
            simp only [hrest, Option.map_some, Option.some.injEq] at h; subst h
            have hsT := hE (n, T) (List.mem_cons_self ..)
            obtain ⟨Δ0, hp, ho, hsΔ⟩ := pushBT_soundP hsT
              (fun w hw => by simp [Stmt.vars] at hw; rcases hw with hw | hw <;> subst hw <;> assumption) hpu
            obtain ⟨hend, hget⟩ := exitScopeTree_sound hT'
            have hsT' : Supported2 T'.get D := by rw [hget]; exact supported2_exitScope hsΔ x
            obtain ⟨hsR, hokR⟩ := oblGiveT_sound hv hx (fun e he => hE e (List.mem_cons_of_mem _ he)) hrest
            refine ⟨addObl_supported hsT' hsR, fun ξ hξ e he => ?_⟩
            obtain ⟨hhead, htail⟩ := addObl_ok hξ
            rcases List.mem_cons.mp he with rfl | he'
            · rw [hget] at hhead
              exact ⟨Δ0, TΔ.get, hp, ho.imp id And.right, noIdxB_sound hsΔ hnx, Or.inl ⟨hend, hhead⟩⟩
            · exact hokR ξ htail e he'
        · cases h
      · cases h
    · cases h

/-- ... and after it (`rs`, the body's result): the element given back
    (`pushBT`, `noIdxB`) and its scope ended, at the body's end and
    (AGORA-1058) at every exit that leaves the body (`oblGiveT`). -/
def withElemPostXT (D : List Var) (F : List Var) (v x : Var) : Option XRT → Option XRT
  | some rs =>
    match pushBT rs.Δ F v x with
    | some TΔ =>
      if noIdxB D TΔ.get v then
        match exitScopeTree TΔ x with
        | some T' =>
          match oblGiveT D F v x rs.E with
          | some E' => some ⟨T', E', none⟩
          | none => none
        | none => none
      else none
    | none => none
  | none => none

/-- (AGORA-1293) `callc x c j σ zs k`'s checks before its body (`checkXTc`'s
    case): its result where `checkStmt2Tc` checks it whole (`.inl`), else the
    context its body is checked in (`.inr`): `StmtT.callc`'s premises on the
    closure `c`, its interface `σ` and the call, as `checkStmt2Tc` decides
    them, and the result's binding `x` set. A body that leaves through an
    exit (a match on the call's answer with an early return in an arm) is
    checked here with its exits, as `letcall`'s is. -/
def callcPreXT (chk : Bool) (P : Prog) (RT : RhsTreeDec) (C : CallDec) (D : List Var)
    (T : CtxT Entry) (F : List Var) (x c : Var) (j σ : Nat) (zs : List Var) (k : Stmt) :
    Option (XRT ⊕ CtxT Entry) :=
  match checkStmt2Tc chk P RT C D T F (.callc x c j σ zs k) with
  | some TΔ => some (.inl ⟨TΔ, [], none⟩)
  | none =>
    match T.get c with
    | some Ec =>
      match fnTysOf Ec.ty.undtor with
      | some (ms, _) =>
        match fnOf P σ with
        | some sig =>
          if (!chk || k.src) ∧ T.get x = none ∧ x ∉ F ∧ ms[j]? = some σ ∧ sig.params.head? = some (.inp, Ec.ty) ∧
              (∀ o ∈ sig.outHolds, o.2.1 ≠ 0) ∧
              (sig.resOwn = true → sig.resTy.holdsDtor = true → x ∈ k.movedFirst ∧ x ∉ k.assigns) then
            if recvApartB zs Ec && noReplB T.get zs then
              match C false T F σ (c :: zs) with
              | some (E, T1) => some (.inr (settleT (x :: c :: zs) (T1.set x (some (recvRes c Ec E)))))
              | none => none
            else none
          else none
        | none => none
      | none => none
    | none => none

/-- ... and after it (`rs`, the body's result): `x`'s scope ended at the
    body's end and at every exit that leaves it, as `letcall`'s is. -/
def callcPostXT (x : Var) : Option XRT → Option XRT
  | some rs =>
    match oblUnderT x rs.E with
    | some E' =>
      match exitScopeTree rs.Δ x with
      | some TΔ' => some ⟨TΔ', E', tailUnderT x rs.Δ TΔ' rs.tail⟩
      | none => none
    | none => none
  | none => none

/-- AGORA-1053: single-pass tree-backed statement + exit checker.
    `chk = false` means the whole statement has already passed `Stmt.src`, so
    sub-statements skip redundant `Stmt.src` walks (as in `checkStmt2Tc`).
    No `pre2T` / `hasExit` / `hasLoop` scans are performed. -/
def checkXTc (chk : Bool) (P : Prog) (RT : RhsTreeDec) (C : CallDec) (D : List Var) :
    CtxT Entry → List Var → Stmt → Option XRT
  | T, _, .exit n => if wfTree T then some ⟨T, [(n, T)], some (n, T)⟩ else none
  | T, F, .seq a b =>
    if !chk || b.src then
      match checkXTc chk P RT C D T F a with
      | some ra =>
        if ra.E.isEmpty then checkXTc chk P RT C D ra.Δ F b
        else if isPanic b && deadEndOK ra.Δ ra.E then some ⟨deadEndT ra.Δ ra.E, ra.E, none⟩
        else match checkXTc chk P RT C D ra.Δ F b with
          | some rb => some ⟨rb.Δ, mergeObl ra.E rb.E, rb.tail⟩
          | none => none
      | none => none
    else none
  | T, F, .block s =>
    match checkXTc chk P RT C D T F s with
    | some r =>
      if oblBlkOKT r.Δ r.E then
        some ⟨r.Δ, oblBlkT r.E, blkTailT r⟩
      else
        let TJ := blkJoinT r.Δ r.E
        if wfTree T && weaker2Tree r.Δ TJ && oblBlkWkT TJ r.E then
          some ⟨TJ, oblBlkT r.E, none⟩
        else none
    | none => none
  | T, F, .ite c a b =>
    if (!chk || a.src) ∧ (!chk || b.src) ∧ checkExpr2 T.get c then
      match checkXTc chk P RT C D T F a, checkXTc chk P RT C D T F b with
      | some ra, some rb =>
        let E := mergeObl ra.E rb.E
        if ra.Δ.eq rb.Δ then some ⟨ra.Δ, E, none⟩
        else match iteJoinT ra.tail rb.tail with
        | some (n, J) => some ⟨J, addObl (n, J) E, some (n, J)⟩
        | none =>
        if iteBothT T ra.tail rb.tail then some ⟨T, E, none⟩
        else if isPanic a && exitToTree T rb.Δ then some ⟨rb.Δ, E, none⟩
        else if isPanic b && exitToTree T ra.Δ then some ⟨ra.Δ, E, none⟩
        else match ra.tail, rb.tail with
          | some (0, Tea), some (_, Teb) =>
            if exitToTree Teb ra.Δ then some ⟨ra.Δ, E, none⟩
            else if exitToTree Tea rb.Δ then some ⟨rb.Δ, E, none⟩ else none
          | some (_, Te), _ => if exitToTree Te rb.Δ then some ⟨rb.Δ, E, none⟩ else none
          | none, some (_, Te) => if exitToTree Te ra.Δ then some ⟨ra.Δ, E, none⟩ else none
          | none, none =>
            match joinIte2Tree T ra.Δ rb.Δ with
            | some TJ => some ⟨TJ, E, none⟩
            | none => none
      | _, _ => none
    else none
  | T, F, .letv x r s =>
    if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F then
      match r.undefTy with
      | some t =>
        -- AGORA-1257: an owner declared before its value (`StmtT.letu`)
        if decide (t.ok = true ∧ (t.owning = true ∧ t.holdsView = false) ∧ t.holdsDtor = false) then
          match checkXTc chk P RT C D (T.set x (some ⟨t, .own, false, [], [], false, false, false, false⟩)) F s with
          | some rs =>
            match oblUnderT x rs.E with
            | some E' =>
              match exitScopeTree rs.Δ x with
              | some TΔ' => some ⟨TΔ', E', tailUnderT x rs.Δ TΔ' rs.tail⟩
              | none => none
            | none => none
          | none => none
        else none
      | none =>
      match RT T F r with
      | some (E, T1) =>
        if decide (E.mode = .own → E.ty.holdsDtor = false) then
          match checkXTc chk P RT C D (T1.set x (some (r.bindE x E))) F s with
          | some rs =>
            match oblUnderT x rs.E with
            | some E' =>
              match exitScopeTree rs.Δ x with
              | some TΔ' => some ⟨TΔ', E', tailUnderT x rs.Δ TΔ' rs.tail⟩
              | none => none
            | none => none
          | none => none
        else none
      | none => none
    else none
  | T, F, .scope x s =>
    match T.get x with
    | some E =>
      if decide (E.mode ≠ .rootb) && decide (x ∉ F) then
        match checkXTc chk P RT C D T F s with
        | some rs =>
          match oblUnderT x rs.E with
          | some E' =>
            match exitScopeTree rs.Δ x with
            | some TΔ' => some ⟨TΔ', E', tailUnderT x rs.Δ TΔ' rs.tail⟩
            | none => none
          | none => none
        | none => none
      else none
    | none => none
  | T, F, .letd x f r s =>
    if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ x ∉ s.assigns then
      match RT T F r with
      | some (E, T1) =>
        match letdTys f E.ty with
        | some (t, τ) =>
          if decide (E.mode = .own) && t.isStruct && !t.hasFn &&
              letdFnB P f t E.ty x s && takeOKB P T.get r then
            match checkXTc chk P RT C D (T1.set x (some (Entry.arm { E with ty := τ, held := E.held }))) F s with
            | some rs =>
              match oblUnderDT x rs.E with
              | some E' =>
                match exitScopeTree rs.Δ x with
                | some TΔ' => some ⟨TΔ', E', none⟩
                | none => none
              | none => none
            | none => none
          else none
        | none => none
      | none => none
    else none
  | T, F, .letcall x f args s =>
    if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ dtorHeadB P f x s ∧ noReplB T.get args then
      match C true T F f args with
      | some (E, T1) =>
        match checkXTc chk P RT C D (settleT (x :: args) (T1.set x (some E))) F s with
        | some rs =>
          match oblUnderT x rs.E with
          | some E' =>
            match exitScopeTree rs.Δ x with
            | some TΔ' => some ⟨TΔ', E', tailUnderT x rs.Δ TΔ' rs.tail⟩
            | none => none
          | none => none
        | none => none
      | none => none
    else none
  -- (AGORA-1293) a closure's call: as `checkStmt2Tc` checks it, or, where
  -- its body holds exits, the body checked here with them (`callcPreXT`,
  -- `callcPostXT`, out of this function as `withElem`'s are)
  | T, F, .callc x c j σ zs k =>
    match callcPreXT chk P RT C D T F x c j σ zs k with
    | some (.inl r) => some r
    | some (.inr T1) => callcPostXT x (checkXTc chk P RT C D T1 F k)
    | none => none
  | T, F, .loop s =>
    if !chk || s.src then
      match checkXTc chk P RT C D T F s with
      | some rs =>
        let Tle := loopEndT T rs.E
        if rs.Δ.eq T && exitToTree T Tle then
          some ⟨Tle, rs.E, none⟩
        else if loopTailOK T rs.tail && exitToTree T Tle then
          some ⟨Tle, rs.E, none⟩
        else
          let TJ := joinCandTree T rs.Δ
          if weaker2Tree T TJ then
            match checkXTc chk P RT C D TJ F s with
            | some rj =>
              let Tjle := loopEndT TJ rj.E
              if weaker2Tree TJ TJ && weaker2Tree rj.Δ TJ && exitToTree TJ Tjle then
                some ⟨Tjle, rj.E, none⟩
              else none
            | none => none
          else none
      | none => none
    else none
  -- (AGORA-1009) an element handed over: as `checkStmt2Tc` checks it, or,
  -- where its body holds exits, the body checked here with them: one that
  -- leaves the body gives the element back first (AGORA-1058:
  -- `StmtT.withElem`'s body is typed at `Exits.give`; `oblGiveT`).
  -- (The checks around the body are `withElemPreXT`
  -- and `withElemPostXT`, out of this function: the kernel unfolds it once
  -- a statement, and a long case here costs every program.)
  | T, F, .withElem v i x s =>
    match withElemPreXT chk P RT C D T F v i x s with
    | some (.inl r) => some r
    | some (.inr T1) => withElemPostXT D F v x (checkXTc chk P RT C D T1 F s)
    | none => none
  | T, F, s =>
    match checkStmt2Tc chk P RT C D T F s with
    | some TΔ => some ⟨TΔ, [], none⟩
    | none => none

def checkXT (P : Prog) (RT : RhsTreeDec) (_R : RhsDec) (C : CallDec) (D : List Var)
    (Γ : Ctx) (F : List Var) (s : Stmt) : Option XR :=
  (checkXTc (!s.src) P RT C D (tblOf D Γ) F s).map XRT.toXR

def checkX (P : Prog) (R : RhsDec) (C : CallDec) (D : List Var) : Ctx → List Var → Stmt → Option XR :=
  checkXT P (rhsTreeOf D R) R C D

/-- What `checkX` proves of a statement (function-context view). -/
def XSound (P : Prog) (D : List Var) (Γ : Ctx) (F : List Var) (s : Stmt) (r : XR) : Prop :=
  Supported2 r.Δ D ∧ (∀ e ∈ r.E, Supported2 e.2 D) ∧ (∀ ξ, OblOK ξ r.E → StmtT P ξ Γ F s r.Δ) ∧
    ∀ n Γe, r.tail = some (n, Γe) → Supported2 Γe D ∧ (n, Γe) ∈ r.E ∧
      ∀ Δ', Supported2 Δ' D → exitToB D Γe Δ' = true → ∀ ξ, OblOK ξ r.E → StmtT P ξ Γ F s Δ'

/-- What `checkXTc` proves of a statement (tree-backed view). -/
def XSoundT (P : Prog) (D : List Var) (T : CtxT Entry) (F : List Var) (s : Stmt) (r : XRT) : Prop :=
  Supported2 r.Δ.get D ∧ (∀ e ∈ r.E, Supported2 e.2.get D) ∧
    (∀ ξ, OblOKT ξ r.E → StmtT P ξ T.get F s r.Δ.get) ∧
    ∀ n Te, r.tail = some (n, Te) → Supported2 Te.get D ∧ CtxWF Te.get ∧ Te.get = r.Δ.get ∧
      (∃ e ∈ r.E, e.1 = n ∧ e.2.get = Te.get) ∧
      ∀ Δ', PanicPrem Te.get Δ' → ∀ ξ, OblOKT ξ r.E → StmtT P ξ T.get F s Δ'

theorem checkXTc_sound {chk : Bool} {P : Prog} {RT : RhsTreeDec} {C : CallDec} {D : List Var}
    (hRT : RT.OK D) (hC : C.OK P D) :
    ∀ {s : Stmt} {T : CtxT Entry} {F : List Var} {r : XRT},
      (chk = true ∨ s.src = true) → Supported2 T.get D → (∀ v ∈ s.vars, v ∈ D) →
      checkXTc chk P RT C D T F s = some r → XSoundT P D T F s r := by
  intro s
  induction s with
  | exit n =>
    intro T F r _ hs _ h
    simp only [checkXTc] at h
    split at h
    · rename_i hwf
      simp only [Option.some.injEq] at h; subst h
      refine ⟨hs, fun e he => ?_, fun ξ hξ => exit_of_prem (exitToSelf_prem hwf) (hξ _ (List.mem_singleton_self _)),
        fun n' Te ht => ?_⟩
      · simp only [List.mem_singleton] at he; subst he; exact hs
      · simp only [Option.some.injEq, Prod.mk.injEq] at ht; obtain ⟨rfl, rfl⟩ := ht
        exact ⟨hs, (wfTree_sound hwf).1, rfl, ⟨(n, T), List.mem_singleton_self _, rfl, rfl⟩, fun Δ' hprem ξ hξ =>
          exit_of_prem hprem (hξ _ (List.mem_singleton_self _))⟩
    · cases h
  | seq a b iha ihb =>
    intro T F r hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i hsrc0
      have hsrc := chkSrc hsrc0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.2))
      split at h
      · rename_i ra hra
        split at h
        · rename_i hempty
          have hEa : ra.E = [] := by cases h0 : ra.E <;> simp [h0] at hempty ⊢
          obtain ⟨sa, _, ta, _⟩ := iha (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.1))
            hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hra
          obtain ⟨sb, eb, tb, tlb⟩ := ihb (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.2))
            sa (fun v hv => hD v (by simp [Stmt.vars, hv])) h
          refine ⟨sb, eb, fun ξ hξ => ?_, fun n Te ht => ?_⟩
          · exact .seq hsrc (ta ξ (fun _ he => by rw [hEa] at he; cases he)) (tb ξ hξ)
          · obtain ⟨hse, hwe, heq, hm, hre⟩ := tlb n Te ht
            exact ⟨hse, hwe, heq, hm, fun Δ' hprem ξ hξ =>
              .seq hsrc (ta ξ (fun _ he => by rw [hEa] at he; cases he)) (hre Δ' hprem ξ hξ)⟩
        · split at h
          · rename_i hdead
            simp only [Bool.and_eq_true] at hdead
            obtain ⟨hpb, hde⟩ := hdead
            obtain rfl := isPanic_eq hpb
            simp only [Option.some.injEq] at h; subst h
            obtain ⟨sa, ea, ta, _⟩ := iha (srcInh hck (fun h => by simpa [Stmt.src] using h))
              hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hra
            exact ⟨deadEndT_supported sa ea, ea,
              fun ξ hξ => .seq hsrc (ta ξ hξ) (panic_of_prem (exitToTree_parts hde)), fun _ _ ht => by cases ht⟩
          · split at h
            · rename_i rb hrb
              simp only [Option.some.injEq] at h; subst h
              obtain ⟨sa, ea, ta, _⟩ := iha (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.1))
                hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hra
              obtain ⟨sb, eb, tb, tlb⟩ := ihb (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.2))
                sa (fun v hv => hD v (by simp [Stmt.vars, hv])) hrb
              refine ⟨sb, mergeObl_supported ea eb, fun ξ hξ => ?_, fun n Te ht => ?_⟩
              · obtain ⟨h1, h2⟩ := mergeObl_ok hξ
                exact .seq hsrc (ta ξ h1) (tb ξ h2)
              · obtain ⟨hse, hwe, heq, ⟨e0, hm, hn0, hg0⟩, hre⟩ := tlb n Te ht
                obtain ⟨e1, hm1, hn1, hg1⟩ := mergeObl_mem_right hm
                refine ⟨hse, hwe, heq, ⟨e1, hm1, hn1.trans hn0, hg1.trans hg0⟩, fun Δ' hprem ξ hξ => ?_⟩
                obtain ⟨h1, h2⟩ := mergeObl_ok hξ
                exact .seq hsrc (ta ξ h1) (hre Δ' hprem ξ h2)
            · cases h
      · cases h
    · cases h
  | block s ih =>
    intro T F r hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i r0 hr0
      obtain ⟨s0, e0, t0, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
        hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hr0
      split at h
      · rename_i hb
        simp only [Option.some.injEq] at h; subst h
        refine ⟨s0, oblBlkT_supported e0, fun ξ hξ => .block (t0 _ (oblBlkT_ok hb hξ)), fun n Te ht => ?_⟩
        obtain ⟨ht0, hz⟩ := blkTailT_some ht
        obtain ⟨sT, wT, eT, ⟨e0, hmem, hn0, hg0⟩, hre⟩ := tl0 (n + 1) Te ht0
        refine ⟨sT, wT, eT, ⟨(n, e0.2), List.mem_filterMap.mpr ⟨e0, hmem, by simp [hn0]⟩, rfl, hg0⟩, fun Δ' hprem ξ hξ => ?_⟩
        exact .block (hre Δ' hprem _ (oblBlkT_noZero hz hξ))
      · split at h
        · rename_i hj
          simp only [Bool.and_eq_true] at hj
          obtain ⟨⟨hwfT, hwk⟩, hbw⟩ := hj
          simp only [Option.some.injEq] at h; subst h
          have sj := blkJoinT_supported (E := r0.E) s0
          obtain ⟨hcw, hnw⟩ := wfTree_sound hwfT
          exact ⟨sj, oblBlkT_supported e0, fun ξ hξ =>
            .block (.sub (Weaker.refl hcw hnw) (t0 _ (oblBlkWkT_ok hbw hξ)) (Or.inr (weaker2Tree_sound hwk))),
            fun _ _ ht => by cases ht⟩
        · cases h
    · cases h
  | ite c a b iha ihb =>
    intro T F r hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i hc
      obtain ⟨ha0, hb0, hce⟩ := hc
      have ha := chkSrc ha0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.1))
      have hb := chkSrc hb0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.2))
      split at h
      · rename_i ra rb hra hrb
        obtain ⟨sa, ea, ta, tla⟩ := iha (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.1))
          hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hra
        obtain ⟨sb, eb, tb, tlb⟩ := ihb (srcInh hck (fun h => by simp [Stmt.src] at h; exact h.2))
          hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hrb
        have hE := mergeObl_supported ea eb
        split at h
        · rename_i hag
          simp only [Option.some.injEq] at h; subst h
          have heq := CtxT.eq_sound hag
          refine ⟨sa, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
          obtain ⟨h1, h2⟩ := mergeObl_ok hξ
          exact .ite ha hb (checkExpr2_sound hce) (ta ξ h1) (heq ▸ tb ξ h2)
        · split at h
          · rename_i n J hJ
            simp only [Option.some.injEq] at h; subst h
            obtain ⟨Tea, Teb, hta, htb, hJe, hea, heb⟩ := iteJoinT_some hJ
            obtain ⟨hsea, _, _, _, hrea⟩ := tla n Tea hta
            obtain ⟨_, _, _, _, hreb⟩ := tlb n Teb htb
            have hsJ : Supported2 J.get D := hJe ▸ joinCandTree_supported hsea
            have hpa := exitToTree_parts hea
            have hpb := exitToTree_parts heb
            refine ⟨hsJ, addObl_supported hsJ hE, fun ξ hξ => ?_, fun n' Te ht => ?_⟩
            · obtain ⟨_, hξE⟩ := addObl_ok hξ
              obtain ⟨h1, h2⟩ := mergeObl_ok hξE
              exact .ite ha hb (checkExpr2_sound hce) (hrea J.get hpa ξ h1) (hreb J.get hpb ξ h2)
            · simp only [Option.some.injEq, Prod.mk.injEq] at ht
              obtain ⟨rfl, rfl⟩ := ht
              refine ⟨hsJ, hpa.1, rfl, ⟨(n, J), addObl_mem_head, rfl, rfl⟩, fun Δ' hp ξ hξ => ?_⟩
              obtain ⟨_, hξE⟩ := addObl_ok hξ
              obtain ⟨h1, h2⟩ := mergeObl_ok hξE
              exact .ite ha hb (checkExpr2_sound hce) (hrea Δ' (hpa.trans hp) ξ h1)
                (hreb Δ' (hpb.trans hp) ξ h2)
          · split at h
            · rename_i hboth
              simp only [Option.some.injEq] at h; subst h
              obtain ⟨na, Tea, nb, Teb, hta, htb, hea, heb⟩ := iteBothT_some hboth
              obtain ⟨_, _, _, _, hrea⟩ := tla na Tea hta
              obtain ⟨_, _, _, _, hreb⟩ := tlb nb Teb htb
              refine ⟨hs, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
              obtain ⟨h1, h2⟩ := mergeObl_ok hξ
              exact .ite ha hb (checkExpr2_sound hce) (hrea T.get (exitToTree_parts hea) ξ h1)
                (hreb T.get (exitToTree_parts heb) ξ h2)
            · split at h
              · rename_i hp
                simp only [Bool.and_eq_true] at hp
                simp only [Option.some.injEq] at h; subst h
                have hap := isPanic_eq hp.1; subst hap
                refine ⟨sb, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                obtain ⟨_, h2⟩ := mergeObl_ok hξ
                exact .ite ha hb (checkExpr2_sound hce) (panic_of_prem (exitToTree_parts hp.2)) (tb ξ h2)
              · split at h
                · rename_i _ hp
                  simp only [Bool.and_eq_true] at hp
                  simp only [Option.some.injEq] at h; subst h
                  have hbp := isPanic_eq hp.1; subst hbp
                  refine ⟨sa, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                  obtain ⟨h1, _⟩ := mergeObl_ok hξ
                  exact .ite ha hb (checkExpr2_sound hce) (ta ξ h1) (panic_of_prem (exitToTree_parts hp.2))
                · split at h
                  · rename_i Tea m Teb hta htb
                    split at h
                    · rename_i hto
                      simp only [Option.some.injEq] at h; subst h
                      obtain ⟨_, _, _, _, hre⟩ := tlb m Teb htb
                      refine ⟨sa, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                      obtain ⟨h1, h2⟩ := mergeObl_ok hξ
                      exact .ite ha hb (checkExpr2_sound hce) (ta ξ h1) (hre ra.Δ.get (exitToTree_parts hto) ξ h2)
                    · split at h
                      · rename_i _ hto
                        simp only [Option.some.injEq] at h; subst h
                        obtain ⟨_, _, _, _, hre⟩ := tla 0 Tea hta
                        refine ⟨sb, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                        obtain ⟨h1, h2⟩ := mergeObl_ok hξ
                        exact .ite ha hb (checkExpr2_sound hce) (hre rb.Δ.get (exitToTree_parts hto) ξ h1) (tb ξ h2)
                      · cases h
                  · rename_i n Te hta _
                    split at h
                    · rename_i hto
                      simp only [Option.some.injEq] at h; subst h
                      obtain ⟨_, _, _, _, hre⟩ := tla n Te hta
                      refine ⟨sb, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                      obtain ⟨h1, h2⟩ := mergeObl_ok hξ
                      exact .ite ha hb (checkExpr2_sound hce) (hre rb.Δ.get (exitToTree_parts hto) ξ h1) (tb ξ h2)
                    · cases h
                  · rename_i n Te hta htb
                    split at h
                    · rename_i hto
                      simp only [Option.some.injEq] at h; subst h
                      obtain ⟨_, _, _, _, hre⟩ := tlb n Te htb
                      refine ⟨sa, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                      obtain ⟨h1, h2⟩ := mergeObl_ok hξ
                      exact .ite ha hb (checkExpr2_sound hce) (ta ξ h1) (hre ra.Δ.get (exitToTree_parts hto) ξ h2)
                    · cases h
                  · split at h
                    · rename_i TJ hj
                      simp only [Option.some.injEq] at h; subst h
                      obtain ⟨sj, wΓ, wa, wb⟩ := joinIte2Tree_sound sa hj
                      refine ⟨sj, hE, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                      obtain ⟨k1, k2⟩ := mergeObl_ok hξ
                      exact .ite ha hb (checkExpr2_sound hce)
                        (.sub wΓ (ta ξ k1) (Or.inr wa))
                        (.sub wΓ (tb ξ k2) (Or.inr wb))
                    · cases h
      · cases h
    · cases h
  | letv x r s ih =>
    intro T F rr hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc0, hx, hF⟩ := hc
      have hsrc := chkSrc hsrc0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
      split at h
      · -- AGORA-1257: an owner declared before its value
        rename_i t hu
        obtain rfl := Rhs.undefTy_some hu
        split at h
        · rename_i ht
          obtain ⟨hok, hown, hnd⟩ := of_decide_eq_true ht
          split at h
          · rename_i rs hrs
            split at h
            · rename_i E' hE'
              split at h
              · rename_i TΔ' hstep
                simp only [Option.some.injEq] at h; subst h
                have hset : (T.set x (some ⟨t, .own, false, [], [], false, false, false, false⟩)).get =
                    setE T.get x ⟨t, .own, false, [], [], false, false, false, false⟩ := set_get_eq_upd
                have hs2 : Supported2 (T.set x (some ⟨t, .own, false, [], [], false, false, false, false⟩)).get D := by
                  rw [hset]; exact supported2_setE hs (hD x (by simp [Stmt.vars])) _
                obtain ⟨s0, e0, t0, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
                  hs2 (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
                obtain ⟨heE', hokE'⟩ := oblUnderT_sound e0 hE'
                obtain ⟨hend, hΔ⟩ := exitScopeTree_sound hstep
                unfold XSoundT; simp only [hΔ]
                refine ⟨supported2_exitScope s0 x, heE', fun ξ hξ => ?_, fun n Te' ht => ?_⟩
                · have t0' := t0 _ (hokE' ξ hξ)
                  rw [hset] at t0'
                  exact .letu hsrc hx hF hok hown hnd t0' hend
                · obtain ⟨⟨Te, hrt0⟩, hfx, rfl⟩ := tailUnderT_some ht
                  obtain ⟨_, wT, eT, mT, hre⟩ := tl0 n Te hrt0
                  rw [eT] at wT mT
                  obtain ⟨s', w', m', hk⟩ := tail_scope hE' hfx hstep s0 wT mT
                  refine ⟨s', w', hΔ, m', fun Δ' hp ξ hξ => ?_⟩
                  obtain ⟨hp', hend', hex⟩ := hk Δ' hp
                  replace hp' : PanicPrem Te.get (tailCtx rs.Δ.get Δ' x) := by rw [eT]; exact hp'
                  have t1 := hre _ hp' _ (hokE' ξ hξ)
                  rw [hset] at t1
                  have t2 := StmtT.letu (ξ := ξ) hsrc hx hF hok hown hnd t1 hend'
                  rwa [hex] at t2
              · cases h
            · cases h
          · cases h
        · cases h
      split at h
      · rename_i E T1 hr
        split at h
        · rename_i hnd
          split at h
          · rename_i rs hrs
            split at h
            · rename_i E' hE'
              split at h
              · rename_i TΔ' hstep
                simp only [Option.some.injEq] at h; subst h
                obtain ⟨hrt, hs1⟩ := hRT T F r E T1 hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hr
                have hset : (T1.set x (some (r.bindE x E))).get = setE T1.get x (r.bindE x E) := set_get_eq_upd
                have hs2 : Supported2 (T1.set x (some (r.bindE x E))).get D := by
                  rw [hset]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) (r.bindE x E)
                obtain ⟨s0, e0, t0, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
                  hs2 (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
                obtain ⟨heE', hokE'⟩ := oblUnderT_sound e0 hE'
                obtain ⟨hend, hΔ⟩ := exitScopeTree_sound hstep
                unfold XSoundT; simp only [hΔ]
                refine ⟨supported2_exitScope s0 x, heE', fun ξ hξ => ?_, fun n Te' ht => ?_⟩
                · have t0' := t0 _ (hokE' ξ hξ)
                  rw [hset] at t0'
                  exact .letv hsrc hx hF hrt t0' hend (of_decide_eq_true hnd)
                · obtain ⟨⟨Te, hrt0⟩, hfx, rfl⟩ := tailUnderT_some ht
                  obtain ⟨_, wT, eT, mT, hre⟩ := tl0 n Te hrt0
                  rw [eT] at wT mT
                  obtain ⟨s', w', m', hk⟩ := tail_scope hE' hfx hstep s0 wT mT
                  refine ⟨s', w', hΔ, m', fun Δ' hp ξ hξ => ?_⟩
                  obtain ⟨hp', hend', hex⟩ := hk Δ' hp
                  replace hp' : PanicPrem Te.get (tailCtx rs.Δ.get Δ' x) := by rw [eT]; exact hp'
                  have t1 := hre _ hp' _ (hokE' ξ hξ)
                  rw [hset] at t1
                  have t2 := StmtT.letv (ξ := ξ) hsrc hx hF hrt t1 hend' (of_decide_eq_true hnd)
                  rwa [hex] at t2
              · cases h
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | scope x s ih =>
    intro T F rr hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i E hE
      split at h
      · rename_i hc
        simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
        split at h
        · rename_i rs hrs
          split at h
          · rename_i E' hE'
            split at h
            · rename_i TΔ' hstep
              simp only [Option.some.injEq] at h; subst h
              obtain ⟨s0, e0, t0, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h))
                hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
              obtain ⟨heE', hokE'⟩ := oblUnderT_sound e0 hE'
              obtain ⟨hend, hΔ⟩ := exitScopeTree_sound hstep
              unfold XSoundT; simp only [hΔ]
              refine ⟨supported2_exitScope s0 x, heE',
                fun ξ hξ => .scope ⟨E, hE, hc.1⟩ hc.2 (t0 _ (hokE' ξ hξ)) hend, fun n Te' ht => ?_⟩
              obtain ⟨⟨Te, hrt0⟩, hfx, rfl⟩ := tailUnderT_some ht
              obtain ⟨_, wT, eT, mT, hre⟩ := tl0 n Te hrt0
              rw [eT] at wT mT
              obtain ⟨s', w', m', hk⟩ := tail_scope hE' hfx hstep s0 wT mT
              refine ⟨s', w', hΔ, m', fun Δ' hp ξ hξ => ?_⟩
              obtain ⟨hp', hend', hex⟩ := hk Δ' hp
              replace hp' : PanicPrem Te.get (tailCtx rs.Δ.get Δ' x) := by rw [eT]; exact hp'
              have t2 := StmtT.scope (P := P) (ξ := ξ) ⟨E, hE, hc.1⟩ hc.2 (hre _ hp' _ (hokE' ξ hξ)) hend'
              rwa [hex] at t2
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | letd x f r s ih =>
    intro T F rr hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc0, hx, hF, hna⟩ := hc
      have hsrc := chkSrc hsrc0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
      split at h
      · rename_i E T1 hr
        split at h
        · rename_i t τ hty
          split at h
          · rename_i hc2
            simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hc2
            obtain ⟨⟨⟨⟨hm, hst⟩, hfn⟩, hdt⟩, htk⟩ := hc2
            split at h
            · rename_i rs hrs
              split at h
              · rename_i E' hE'
                split at h
                · rename_i TΔ' hstep
                  simp only [Option.some.injEq] at h; subst h
                  obtain ⟨hrt, hs1⟩ := hRT T F r E T1 hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hr
                  have hset : (T1.set x (some (Entry.arm { E with ty := τ, held := E.held }))).get =
                      setE T1.get x (Entry.arm { E with ty := τ, held := E.held }) := set_get_eq_upd
                  have hs2 : Supported2 (T1.set x (some (Entry.arm { E with ty := τ, held := E.held }))).get D := by
                    rw [hset]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) _
                  obtain ⟨s0, e0, t0, _⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
                    hs2 (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
                  obtain ⟨heE', hokE'⟩ := oblUnderDT_sound e0 hE'
                  obtain ⟨hend, hΔ⟩ := exitScopeTree_sound hstep
                  unfold XSoundT; simp only [hΔ]
                  refine ⟨supported2_exitScope s0 x, heE', fun ξ hξ => ?_, fun _ _ ht => (by cases ht)⟩
                  have t0' := t0 _ (hokE' ξ hξ)
                  rw [hset] at t0'
                  exact .letd hsrc hx hF hrt hm (letdTys_sound hty) hst hfn
                    ⟨letdFnB_sound hdt, takeOKB_sound htk⟩ (HeldUp.refl T1.get E)
                    t0' hend hna
                · cases h
              · cases h
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | letcall x f args s ih =>
    intro T F rr hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc0, hx, hF, hdk, hnrB⟩ := hc
      have hsrc := chkSrc hsrc0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
      split at h
      · rename_i E T1 hcall
        split at h
        · rename_i rs hrs
          split at h
          · rename_i E' hE'
            split at h
            · rename_i TΔ' hstep
              simp only [Option.some.injEq] at h; subst h
              obtain ⟨Γ0, hpre, _, hct, hs1⟩ := hC true T F f args E T1 hs (fun a ha => hD a (by simp [Stmt.vars, ha])) hcall
              replace hct := hct rfl
              have hself : (T1.set x (some E)).get = setE T1.get x E := set_get_eq_upd
              have hs2 : Supported2 (T1.set x (some E)).get D := by
                rw [hself]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) E
              -- a statement typed from the settled tree is typed from the
              -- context after the call (`stmtT_settleT`, one `sub` step)
              have settle : ∀ {ξ : Exits} {Δ : Ctx},
                  StmtT P ξ (settleT (x :: args) (T1.set x (some E))).get F s Δ →
                  StmtT P ξ (setE T1.get x E) F s Δ := fun ht => by
                have t1 := stmtT_settleT _ ht
                rwa [hself] at t1
              obtain ⟨s0, e0, t0, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
                (settleT_supported hs2 _) (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
              obtain ⟨heE', hokE'⟩ := oblUnderT_sound e0 hE'
              obtain ⟨hend, hΔ⟩ := exitScopeTree_sound hstep
              unfold XSoundT; simp only [hΔ]
              refine ⟨supported2_exitScope s0 x, heE',
                fun ξ hξ => stmtT_letcallPre hpre hsrc hx hF hct (settle (t0 _ (hokE' ξ hξ))) hend
                  (dtorHeadB_sound hdk) (noReplB_sound hnrB), fun n Te' ht => ?_⟩
              obtain ⟨⟨Te, hrt0⟩, hfx, rfl⟩ := tailUnderT_some ht
              obtain ⟨_, wT, eT, mT, hre⟩ := tl0 n Te hrt0
              rw [eT] at wT mT
              obtain ⟨s', w', m', hk⟩ := tail_scope hE' hfx hstep s0 wT mT
              refine ⟨s', w', hΔ, m', fun Δ' hp ξ hξ => ?_⟩
              obtain ⟨hp', hend', hex⟩ := hk Δ' hp
              replace hp' : PanicPrem Te.get (tailCtx rs.Δ.get Δ' x) := by rw [eT]; exact hp'
              have t2 := stmtT_letcallPre (ξ := ξ) hpre hsrc hx hF hct
                (settle (hre _ hp' _ (hokE' ξ hξ))) hend' (dtorHeadB_sound hdk) (noReplB_sound hnrB)
              rwa [hex] at t2
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | callc x c j σ zs k ih =>
    intro T F rr hck hs hD h
    simp only [checkXTc] at h
    split at h
    · -- checked whole by `checkStmt2Tc`
      rename_i r0 hpre
      simp only [Option.some.injEq] at h; subst h
      simp only [callcPreXT] at hpre
      split at hpre
      · rename_i TΔ h0
        simp only [Option.some.injEq, Sum.inl.injEq] at hpre; subst hpre
        exact ⟨(checkStmt2Tc_sound hRT hC (ξ := .none) hck hs hD h0).2, fun _ he => (by cases he),
          fun ξ _ => (checkStmt2Tc_sound hRT hC hck hs hD h0).1, fun _ _ ht => (by cases ht)⟩
      · repeat (first | (split at hpre) | (cases hpre))
    · -- the body checked here, with its own exits
      rename_i T1x hpre
      simp only [callcPreXT] at hpre
      split at hpre
      · cases hpre
      · split at hpre
        · rename_i Ec hEc
          split at hpre
          · rename_i ms q hms
            split at hpre
            · rename_i sig hsig
              split at hpre
              · rename_i hc
                obtain ⟨hsrc0, hx, hF, hj, hhd, hout, hdk⟩ := hc
                have hsrc := chkSrc hsrc0 (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
                split at hpre
                · rename_i hap0
                  simp only [Bool.and_eq_true] at hap0
                  obtain ⟨hap, hnrB⟩ := hap0
                  split at hpre
                  · rename_i E T1 hcall
                    simp only [Option.some.injEq, Sum.inr.injEq] at hpre; subst hpre
                    simp only [callcPostXT] at h
                    split at h
                    · rename_i rs hrs
                      split at h
                      · rename_i E' hE'
                        split at h
                        · rename_i TΔ' hstep
                          simp only [Option.some.injEq] at h; subst h
                          obtain ⟨hct, hs1⟩ := hC.plain hs
                            (fun a ha => hD a (by simp [Stmt.vars] at ha ⊢; rcases ha with ha | ha <;> simp [ha])) hcall
                          have hself : (T1.set x (some (recvRes c Ec E))).get = setE T1.get x (recvRes c Ec E) :=
                            set_get_eq_upd
                          have hs2 : Supported2 (T1.set x (some (recvRes c Ec E))).get D := by
                            rw [hself]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) (recvRes c Ec E)
                          have settle : ∀ {ξ : Exits} {Δ : Ctx},
                              StmtT P ξ (settleT (x :: c :: zs) (T1.set x (some (recvRes c Ec E)))).get F k Δ →
                              StmtT P ξ (setE T1.get x (recvRes c Ec E)) F k Δ := fun ht => by
                            have t1 := stmtT_settleT _ ht
                            rwa [hself] at t1
                          obtain ⟨s0, e0, t0, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
                            (settleT_supported hs2 _) (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
                          obtain ⟨heE', hokE'⟩ := oblUnderT_sound e0 hE'
                          rw [fnOf_eq] at hsig
                          obtain ⟨hend, hΔ⟩ := exitScopeTree_sound hstep
                          unfold XSoundT; simp only [hΔ]
                          refine ⟨supported2_exitScope s0 x, heE',
                            fun ξ hξ => .callc hsrc hx hF hEc (fnTysOf_some hms) hj hsig hhd hout hct
                              (recvApartB_sound hap) (settle (t0 _ (hokE' ξ hξ))) hend hdk (noReplB_sound hnrB),
                            fun n Te' ht => ?_⟩
                          obtain ⟨⟨Te, hrt0⟩, hfx, rfl⟩ := tailUnderT_some ht
                          obtain ⟨_, wT, eT, mT, hre⟩ := tl0 n Te hrt0
                          rw [eT] at wT mT
                          obtain ⟨s', w', m', hk⟩ := tail_scope hE' hfx hstep s0 wT mT
                          refine ⟨s', w', hΔ, m', fun Δ' hp ξ hξ => ?_⟩
                          obtain ⟨hp', hend', hex⟩ := hk Δ' hp
                          replace hp' : PanicPrem Te.get (tailCtx rs.Δ.get Δ' x) := by rw [eT]; exact hp'
                          have t2 := StmtT.callc (ξ := ξ) hsrc hx hF hEc (fnTysOf_some hms) hj hsig hhd hout hct
                            (recvApartB_sound hap) (settle (hre _ hp' _ (hokE' ξ hξ))) hend' hdk (noReplB_sound hnrB)
                          rwa [hex] at t2
                        · cases h
                      · cases h
                    · cases h
                  · cases hpre
                · cases hpre
              · cases hpre
            · cases hpre
          · cases hpre
        · cases hpre
    · cases h
  | loop s ih =>
    intro T F r hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i hsrc0
      have hsrc := chkSrc hsrc0 (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
      split at h
      · rename_i rs hrs
        split at h
        · rename_i hc
          simp only [Bool.and_eq_true] at hc
          obtain ⟨hag, hto⟩ := hc
          simp only [Option.some.injEq] at h; subst h
          obtain ⟨_, e0, t0, _⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
            hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
          have heq := CtxT.eq_sound hag
          have hsl := loopEndT_supported hs e0
          obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩ := exitToTree_parts hto
          refine ⟨hsl, e0, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
          exact .loop hsrc (heq ▸ t0 ξ hξ) h1 h2 h3 h4 h5 h6 h7 h8
        · split at h
          · rename_i hc
            simp only [Bool.and_eq_true] at hc
            obtain ⟨htl, hto⟩ := hc
            simp only [Option.some.injEq] at h; subst h
            obtain ⟨_, e0, _, tl0⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
              hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hrs
            obtain ⟨n, Te, ht, hte⟩ := loopTailOK_some htl
            obtain ⟨_, _, _, _, hre⟩ := tl0 n Te ht
            have hsl := loopEndT_supported hs e0
            obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩ := exitToTree_parts hto
            refine ⟨hsl, e0, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
            exact .loop hsrc (hre T.get (exitToTree_parts hte) ξ hξ) h1 h2 h3 h4 h5 h6 h7 h8
          · split at h
            · rename_i hwj
              split at h
              · rename_i rj hrj
                split at h
                · rename_i hc
                  simp only [Bool.and_eq_true] at hc
                  obtain ⟨⟨hjj, hwd⟩, hto⟩ := hc
                  simp only [Option.some.injEq] at h; subst h
                  have sJ := joinCandTree_supported (Tb := rs.Δ) hs
                  obtain ⟨_, e0, t0, _⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h; exact h))
                    sJ (fun v hv => hD v (by simp [Stmt.vars, hv])) hrj
                  have hsl := loopEndT_supported sJ e0
                  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩ := exitToTree_parts hto
                  refine ⟨hsl, e0, fun ξ hξ => ?_, fun _ _ ht => by cases ht⟩
                  exact .sub (weaker2Tree_sound hwj)
                    (.loop hsrc (.sub (weaker2Tree_sound hjj) (t0 ξ hξ)
                      (Or.inr (weaker2Tree_sound hwd))) h1 h2 h3 h4 h5 h6 h7 h8)
                    (Or.inl rfl)
                · cases h
              · cases h
            · cases h
      · cases h
    · cases h
  | withElem v i x s ih =>
    intro T F r hck hs hD h
    simp only [checkXTc] at h
    split at h
    · -- checked whole by `checkStmt2Tc`
      rename_i r0 hpre
      simp only [Option.some.injEq] at h; subst h
      simp only [withElemPreXT] at hpre
      split at hpre
      · rename_i TΔ h0
        simp only [Option.some.injEq, Sum.inl.injEq] at hpre; subst hpre
        exact ⟨(checkStmt2Tc_sound hRT hC (ξ := .none) hck hs hD h0).2, fun _ he => (by cases he),
          fun ξ _ => (checkStmt2Tc_sound hRT hC hck hs hD h0).1, fun _ _ ht => (by cases ht)⟩
      · repeat (first | (split at hpre) | (cases hpre))
    · -- the body checked here, with its own exits
      rename_i T1 hpre
      simp only [withElemPreXT] at hpre
      split at hpre
      · cases hpre
      · split at hpre
        · rename_i Ev hEv
          split at hpre
          · rename_i hc
            obtain ⟨hsrc, hx, hF, hm, hvs⟩ := hc
            have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
            split at hpre
            · rename_i hc2
              simp only [Bool.and_eq_true] at hc2
              obtain ⟨⟨hi, hnp⟩, hds⟩ := hc2
              split at hpre
              · rename_i E T1' hpop
                split at hpre
                · rename_i hdf
                  simp only [Option.some.injEq, Sum.inr.injEq] at hpre; subst hpre
                  simp only [withElemPostXT] at h
                  split at h
                  · rename_i rs hrs
                    split at h
                    · rename_i T0 h0
                      split at h
                      · rename_i hnx
                        split at h
                        · rename_i T' hT'
                          split at h
                          · rename_i E' hE'
                            simp only [Option.some.injEq] at h; subst h
                            have hvD : v ∈ D := hD v (by simp [Stmt.vars])
                            have hxD : x ∈ D := hD x (by simp [Stmt.vars])
                            have hkm : (killT .replace false v T).get = kill .replace false v T.get := killT_get
                            obtain ⟨hrt, hs1⟩ := hRT (killT .replace false v T) F (.pop v) E T1'
                              (by rw [hkm]; exact supported2_kill hs .replace false v)
                              (fun w hw => by simp [Rhs.vars] at hw; subst hw; exact hvD) hpop
                            rw [hkm] at hrt
                            have hset : (T1'.set x (some E)).get = setE T1'.get x E := set_get_eq_upd
                            obtain ⟨sΔ, hsE, tb, _⟩ := ih (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
                              (by rw [hset]; exact supported2_setE hs1 hxD E) (fun w hw => hD w (by simp [Stmt.vars, hw])) hrs
                            obtain ⟨hsE', hok⟩ := oblGiveT_sound (F := F) hvD hxD hsE hE'
                            obtain ⟨t2, s2⟩ := pushBT_sound (P := P) (ξ := .none) sΔ
                              (fun w hw => by simp [Stmt.vars] at hw; rcases hw with hw | hw <;> subst hw <;> assumption) h0
                            obtain ⟨he, hΔ⟩ := exitScopeTree_sound hT'
                            refine ⟨by rw [hΔ]; exact supported2_exitScope s2 x, hsE',
                              fun ξ hξ => ?_, fun _ _ ht => (by cases ht)⟩
                            have t1 := tb _ (hok ξ hξ)
                            rw [hset] at t1
                            rw [hΔ]
                            exact .withElem hsrc hx hF hEv hm (checkExpr2_sound hi) (noPinT_sound hnp)
                              (dtorSafeT_sound hds) hrt t1 t2 (noIdxB_sound s2 hnx) he hvs hdf
                          · cases h
                        · cases h
                      · cases h
                    · cases h
                  · cases h
                · cases hpre
              · cases hpre
            · cases hpre
          · cases hpre
        · cases hpre
    · cases h
  | _ =>
    intro T F r hck hs hD h
    simp only [checkXTc] at h
    split at h
    · rename_i TΔ h0
      simp only [Option.some.injEq] at h; subst h
      refine ⟨(checkStmt2Tc_sound hRT hC (ξ := .none) hck hs hD h0).2, fun _ he => (by cases he),
        fun ξ _ => (checkStmt2Tc_sound hRT hC hck hs hD h0).1, fun _ _ ht => (by cases ht)⟩
    · cases h

theorem checkXT_sound {P : Prog} {RT : RhsTreeDec} {R : RhsDec} {C : CallDec} {D : List Var}
    (hRT : RT.OK D) (_hR : R.OK D) (hC : C.OK P D) :
    ∀ {s : Stmt} {Γ : Ctx} {F : List Var} {r : XR}, Supported2 Γ D → (∀ v ∈ s.vars, v ∈ D) →
      checkXT P RT R C D Γ F s = some r → XSound P D Γ F s r := by
  intro s Γ F r hs hD h
  unfold checkXT at h
  cases hT : checkXTc (!s.src) P RT C D (tblOf D Γ) F s with
  | none => simp [hT] at h
  | some rt =>
    simp only [hT, Option.map_some, Option.some.injEq] at h; subst h
    have hself : (tblOf D Γ).get = Γ := ctxOfTbl_self hs
    have hsT : Supported2 (tblOf D Γ).get D := by rwa [hself]
    have hck : (!s.src) = true ∨ s.src = true := by cases s.src <;> simp
    obtain ⟨hΔ, hE, hst, htl⟩ := checkXTc_sound hRT hC hck hsT hD hT
    rw [hself] at hst
    refine ⟨hΔ, fun e he => ?_, fun ξ hξ => hst ξ (fun e he => hξ (e.1, e.2.get) (List.mem_map.mpr ⟨e, he, rfl⟩)),
      fun n Γe ht => ?_⟩
    · obtain ⟨e', he', rfl⟩ := List.mem_map.mp he
      exact hE e' he'
    · simp only [XRT.toXR, Option.map_eq_some_iff] at ht
      obtain ⟨⟨n', Te⟩, hte, heq⟩ := ht
      simp only [Prod.mk.injEq] at heq; obtain ⟨rfl, rfl⟩ := heq
      obtain ⟨hsTe, _, _, ⟨e0, hmem, hn0, hg0⟩, hre⟩ := htl n' Te hte
      refine ⟨hsTe, List.mem_map.mpr ⟨e0, hmem, by simp [hn0, hg0]⟩, fun Δ' hΔ' hto ξ hξ => ?_⟩
      have := hre Δ' (exitToB_parts hsTe hΔ' hto) ξ (fun e he => hξ (e.1, e.2.get) (List.mem_map.mpr ⟨e, he, rfl⟩))
      rwa [hself] at this

theorem checkX_sound {P : Prog} {R : RhsDec} {C : CallDec} {D : List Var} (hR : R.OK D) (hC : C.OK P D) :
    ∀ {s : Stmt} {Γ : Ctx} {F : List Var} {r : XR}, Supported2 Γ D → (∀ v ∈ s.vars, v ∈ D) →
      checkX P R C D Γ F s = some r → XSound P D Γ F s r :=
  checkXT_sound (rhsTreeOf_OK hR) hR hC

end C
