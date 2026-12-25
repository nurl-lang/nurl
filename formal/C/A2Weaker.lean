module

public import C.A2Panic
public import C.Dedup
import A2.Ctx

@[expose] public section

/-!
# C7w: A2's `Weaker` decided; joins by weakening (AGORA-975)

A2's `sub` rule types a statement from a weaker context or lets it end in
one (`Weaker`, entry by entry `EntryWeaker`, then `CtxWF` and `NameWF`).
C7's `ite` joined two arms only where they ended in the same context, so a
binding moved on one path and kept on the other (nurlc's drop flags: the
slot may still own, MEMORY.md §2.4) was refused. Here `Weaker` is decided
over the finite domain (`weaker2B_sound`), and `joinCand` proposes a context
both arms' ends weaken to: an entry the arms disagree on is dead, holds and
reaches what either did, and runs a destructor if either may. The checker
verifies the proposal (`weaker2B` both ways), so the proposal itself needs
no proof; only `joinCand_supported` does.
-/

namespace C

open A2

def subW (a b : List Dep) : Bool := a.all (fun d => decide (d ∈ b))

theorem subW_sound {a b : List Dep} (h : subW a b = true) : a ⊆ b := fun d hd =>
  of_decide_eq_true (List.all_eq_true.mp h d hd)

/-- `EntryWeaker`, decided. -/
def entryWeaker2B (E E' : Entry) : Bool :=
  decide (E'.ty = E.ty) && decide (E'.mode = E.mode) && (!fixedB E || decide (E' = E)) &&
  (!E'.live || (E.live && (E.mode.ownSlot || subW E.path E'.path) && subW E.held E'.held)) &&
  (!E.dtor || (E'.dtor && subW E.held E'.held)) &&
  decide (E'.dbind = E.dbind) &&
  (!E'.dtor || E.dtor || E.dbind) &&
  (!(E.dbind && E.mode.ownSlot && decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
    (E'.held.all (fun d => d.kind.isName || decide (d ∈ E.held)) &&
     E.held.all (fun d => d.kind.isName || decide (d ∈ E'.held)))) &&
  (!(E'.live && decide (E'.ty ≠ .int) && decide (E'.mode = .bor) && E'.fresh) ||
    (E.fresh && subW E'.path E.path)) &&
  (!(decide (E'.ty ≠ .int) && (decide (E'.mode = .bor) || E'.mode.ownSlot && !E'.dbind && E'.ty.holdsView) && E'.heldFresh)
    || E.heldFresh)

theorem entryWeaker2B_sound {E E' : Entry} (h : entryWeaker2B E E' = true) : EntryWeaker E E' := by
  simp only [entryWeaker2B, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_true_eq] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨hty, hm⟩, hfx⟩, hl⟩, hd⟩, hdb⟩, hr⟩, hdh⟩, hfr⟩, hhf⟩ := h
  refine ⟨hty, hm, ?_, ?_, ?_, hdb, ?_, ?_, ?_, ?_⟩
  · intro hf
    rcases hfx with h0 | h0
    · exact absurd hf (fixedB_sound h0)
    · exact h0
  · intro hl'
    rcases hl with h0 | ⟨⟨h1, h2⟩, h3⟩
    · rw [hl'] at h0; cases h0
    · refine ⟨h1, fun ho => ?_, subW_sound h3⟩
      rcases h2 with h2 | h2
      · rw [ho] at h2; cases h2
      · exact subW_sound h2
  · intro hd'
    rcases hd with h0 | ⟨h1, h2⟩
    · rw [hd'] at h0; cases h0
    · exact ⟨h1, subW_sound h2⟩
  · intro hd'
    rcases hr with (h0 | h0) | h0
    · rw [hd'] at h0; cases h0
    · exact Or.inl h0
    · exact Or.inr h0
  · intro hdb' ho hk d hn
    rcases hdh with h0 | ⟨h1, h2⟩
    · simp [hdb', ho, hk] at h0
    · constructor
      · intro hd1
        have := List.all_eq_true.mp h1 d hd1
        simp only [Bool.or_eq_true, hn] at this
        rcases this with h | h
        · cases h
        · exact of_decide_eq_true h
      · intro hd1
        have := List.all_eq_true.mp h2 d hd1
        simp only [Bool.or_eq_true, hn] at this
        rcases this with h | h
        · cases h
        · exact of_decide_eq_true h
  · intro hl' hi hb hf
    rcases hfr with h0 | ⟨h1, h2⟩
    · simp [hl', hi, hb, hf] at h0
    · exact ⟨h1, subW_sound h2⟩
  · intro hi hb hf
    rcases hhf with h0 | h0
    · rcases hb with hb | ⟨hb1, hb2⟩
      · simp [hi, hb, hf] at h0
      · simp [hi, hb1, hb2.1, hb2.2, hf] at h0
    · exact h0

/-- Entrywise `Weaker` over the domain, decided (without `CtxWF`/`NameWF`). -/
def weakerEntries2B (D : List Var) (Γ Γ' : Ctx) : Bool :=
  D.all fun v => match Γ v, Γ' v with
    | none, none => true
    | some E, some E' => E == E' || entryWeaker2B E E'
    | _, _ => false

theorem weakerEntries2B_sound {D : List Var} {Γ Γ' : Ctx} (hs : Supported2 Γ D) (hs' : Supported2 Γ' D)
    (h : weakerEntries2B D Γ Γ' = true) :
    ∀ v, (Γ v = none ↔ Γ' v = none) ∧ ∀ E E', Γ v = some E → Γ' v = some E' → EntryWeaker E E' := by
  intro v
  by_cases hv : v ∈ D
  · have := List.all_eq_true.mp h v hv
    revert this
    cases ha : Γ v <;> cases hb : Γ' v <;> intro this
    · exact ⟨Iff.rfl, fun E E' e1 _ => by cases e1⟩
    · cases this
    · cases this
    · rename_i E E'
      refine ⟨by simp, fun E1 E1' e1 e2 => ?_⟩
      cases e1; cases e2
      simp only [Bool.or_eq_true, beq_iff_eq] at this
      rcases this with rfl | hw
      · exact EntryWeaker.refl _
      · exact entryWeaker2B_sound hw
  · rw [hs v hv, hs' v hv]
    exact ⟨Iff.rfl, fun E _ e1 _ => by cases e1⟩

/-- `CtxWF` checked by walking a `CtxT` directly (no outer lookups). -/
def ctxWF2BTree (T : CtxT Entry) : Bool :=
  let Γ := T.get
  T.all fun E =>
    (!E.live || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) || rootsHave Γ (roots E.vdeps)) &&
    (!E.dbind || !E.mode.ownSlot || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
      rootsHave Γ ((E.vdeps.filter (fun d => !d.kind.isName)).map (·.root))) &&
    (!E.dtor || E.dbind) && (!E.dbind || E.ty.holdsView)

theorem ctxWF2BTree_sound {T : CtxT Entry} (h : ctxWF2BTree T = true) : CtxWF T.get := by
  have get : ∀ v E, T.get v = some E → _ := fun v E hE => CtxT.all_sound h v E hE
  refine ⟨fun v E hE hl hk r hr => ?_, fun v E hE hd ho hk d hd' hn => ?_, fun v E hE hd => ?_, fun v E hE hd => ?_⟩
  · have := get v E hE
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this.1.1.1 with (h0 | h0) | h0
    · rw [hl] at h0; cases h0
    · exact absurd hk h0
    · exact rootsHave_sound h0 r hr
  · have := get v E hE
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this.1.1.2 with ((h0 | h0) | h0) | h0
    · rw [hd] at h0; cases h0
    · rw [ho] at h0; cases h0
    · exact absurd hk h0
    · exact rootsHave_sound h0 d.root (List.mem_map.mpr ⟨d, List.mem_filter.mpr ⟨hd', by simp [hn]⟩, rfl⟩)
  · have := get v E hE
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at this
    rcases this.1.2 with h0 | h0
    · rw [hd] at h0; cases h0
    · exact h0
  · have := get v E hE
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at this
    rcases this.2 with h0 | h0
    · rw [hd] at h0; cases h0
    · exact h0

/-- `NameWF` checked by walking a `CtxT` directly (no outer lookups). -/
def nameWFBTree (T : CtxT Entry) : Bool :=
  let Γ := T.get
  T.all fun E => !E.live || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) || depsNamedB Γ E.vdeps

theorem nameWFBTree_sound {T : CtxT Entry} (h : nameWFBTree T = true) : NameWF T.get := by
  intro v E hE hl hk
  have := CtxT.all_sound h v E hE
  simp only [Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
  rcases this with (h0 | h0) | h0
  · rw [hl] at h0; cases h0
  · exact absurd hk h0
  · exact depsNamedB_sound h0

/-- AGORA-1077: a predicate of every slot of a tree, at its index (`f`
    maps a subtree's index to the whole tree's). -/
def allKeyGo (p : Nat → Option Entry → Bool) (f : Nat → Nat) : CtxT Entry → Bool
  | .empty => true
  | .node val l r => p (f 0) val && allKeyGo p (fun n => f (2 * n + 1)) l &&
      allKeyGo p (fun n => f (2 * n + 2)) r

theorem allKeyGo_sound {p : Nat → Option Entry → Bool} (hn : ∀ k, p k none = true) :
    ∀ {T : CtxT Entry} {f : Nat → Nat}, allKeyGo p f T = true → ∀ n, p (f n) (T.get n) = true
  | .empty, _, _, _ => by simp [CtxT.get_empty, hn]
  | .node val l r, f, h, n => by
    simp only [allKeyGo, Bool.and_eq_true] at h
    obtain ⟨⟨h0, hl⟩, hr⟩ := h
    simp only [CtxT.get_node]
    by_cases hn0 : n = 0
    · subst hn0; simpa using h0
    · simp only [beq_iff_eq, hn0, ↓reduceIte]
      split
      · have := allKeyGo_sound hn hl ((n - 1) / 2)
        rwa [show 2 * ((n - 1) / 2) + 1 = n by omega] at this
      · have := allKeyGo_sound hn hr ((n - 1) / 2)
        rwa [show 2 * ((n - 1) / 2) + 2 = n by omega] at this

/-- AGORA-1077: `NoSelfDep` of one slot, at its index. -/
def noSelfDepOpt (v : Var) (o : Option Entry) : Bool :=
  match o with
  | some E => !E.live || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
      E.vdeps.all fun d => d.kind.isName || decide (d.root ≠ v)
  | none => true

def noSelfDepTree (T : CtxT Entry) : Bool := allKeyGo noSelfDepOpt id T

theorem noSelfDepOpt_sound {Γ : Ctx} (h : ∀ v, noSelfDepOpt v (Γ v) = true) : NoSelfDep Γ := by
  intro v E hE hl hk d hd hnm
  have := h v
  rw [hE] at this
  simp only [noSelfDepOpt, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
  rcases this with (h0 | h0) | h0
  · rw [hl] at h0; cases h0
  · exact absurd hk h0
  · have := List.all_eq_true.mp h0 d hd
    exact fun _ => by simpa [hnm] using this

theorem noSelfDepTree_sound {T : CtxT Entry} (h : noSelfDepTree T = true) : NoSelfDep T.get :=
  noSelfDepOpt_sound (allKeyGo_sound (fun _ => rfl) h)

/-! ### AGORA-1077: what a weaker context holds beyond the other, decided

A dependency the weaker context holds where the stronger did not must reach
nothing back (`NewNoReach`): it is rooted elsewhere than its binding, and at
no live borrowed parameter, or the binding is held in memory by no live
borrowed parameter at all (so no reach through one ends at it). -/

/-- No live borrowed parameter of the slot holds anything rooted at `v`. -/
def unreachedOpt (v : Var) (o : Option Entry) : Bool :=
  match o with
  | some Eq => !(decide (Eq.mode = .rootb) && Eq.live) || Eq.vdeps.all fun e => e.kind.isName || decide (e.root ≠ v)
  | none => true

theorem unreachedOpt_sound {v : Var} {Eq : Entry} (h : unreachedOpt v (some Eq) = true)
    (hm : Eq.mode = .rootb) (hl : Eq.live = true) : ∀ e ∈ Eq.vdeps, e.kind.isName = false → e.root ≠ v := by
  intro e he hn
  simp only [unreachedOpt, hm, hl, decide_true, Bool.and_self, Bool.not_true, Bool.false_or] at h
  have := List.all_eq_true.mp h e he
  simpa [hn] using this

def rootbLiveB (Γ : Ctx) (r : Var) : Bool :=
  match Γ r with
  | some Ep => decide (Ep.mode = .rootb) && Ep.live
  | none => false

/-- One slot of `NewNoReach Γ Γ'`, at its index, `unr` saying which bindings
    no live borrowed parameter of `Γ'` holds. -/
def nnrOpt (Γ' : Ctx) (unr : Var → Bool) (v : Var) (o o' : Option Entry) : Bool :=
  match o' with
  | some E' => !E'.live || !(decide (E'.ty ≠ .int ∨ E'.mode = .rootb)) ||
      E'.vdeps.all fun d => d.kind.isName ||
        (match o with | some E => decide (d ∈ E.vdeps) | none => false) ||
        (decide (d.root ≠ v) && (!rootbLiveB Γ' d.root || unr v))
  | none => true

theorem nnrOpt_sound {Γ Γ' : Ctx} {unr : Var → Bool}
    (hunr : ∀ v, unr v = true → ∀ q Eq, Γ' q = some Eq → Eq.mode = .rootb → Eq.live = true →
      ∀ e ∈ Eq.vdeps, e.kind.isName = false → e.root ≠ v)
    (h : ∀ v, nnrOpt Γ' unr v (Γ v) (Γ' v) = true) : NewNoReach Γ Γ' := by
  intro v E' hv hl hn d hd hnm _
  have := h v
  rw [hv] at this
  simp only [nnrOpt, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
  rcases this with (h0 | h0) | h0
  · rw [hl] at h0; cases h0
  · exact absurd hn h0
  · have h1 := List.all_eq_true.mp h0 d hd
    simp only [hnm, Bool.false_or, Bool.or_eq_true, Bool.and_eq_true, decide_eq_true_eq,
      Bool.not_eq_true'] at h1
    rcases h1 with h1 | ⟨hne, h1⟩
    · cases hE : Γ v with
      | none => rw [hE] at h1; cases h1
      | some E => rw [hE] at h1; exact Or.inl ⟨E, rfl, by simpa using h1⟩
    · refine Or.inr ⟨hne, fun Ep hp hm hpl hr => ?_⟩
      rcases h1 with h1 | h1
      · simp [rootbLiveB, hp, hm, hpl] at h1
      · obtain ⟨q, Eq, hq, hqm, hql, e, he, hen, her⟩ := hr.last Ep hp hm hpl
        exact hunr v h1 q Eq hq hqm hql e he hen her

/-- `NewNoReach Γ Γ'` over a domain. -/
def newNoReach2B (D : List Var) (Γ Γ' : Ctx) : Bool :=
  D.all fun v => nnrOpt Γ' (fun w => D.all fun q => unreachedOpt w (Γ' q)) v (Γ v) (Γ' v)

theorem newNoReach2B_sound {D : List Var} {Γ Γ' : Ctx} (hs' : Supported2 Γ' D)
    (h : newNoReach2B D Γ Γ' = true) : NewNoReach Γ Γ' := by
  refine nnrOpt_sound (unr := fun w => D.all fun q => unreachedOpt w (Γ' q))
    (fun v hu q Eq hq hqm hql => ?_) (fun v => ?_)
  · have := List.all_eq_true.mp hu q (mem_of_some2 hs' hq)
    rw [hq] at this
    exact unreachedOpt_sound this hqm hql
  · by_cases hv : v ∈ D
    · exact List.all_eq_true.mp h v hv
    · simp [hs' v hv, nnrOpt]

/-- ... over a tree. -/
def newNoReachTree (Γ : Ctx) (T : CtxT Entry) : Bool :=
  allKeyGo (fun v o => nnrOpt T.get (fun w => T.all fun Eq => unreachedOpt w (some Eq)) v (Γ v) o) id T

theorem newNoReachTree_sound {Γ : Ctx} {T : CtxT Entry} (h : newNoReachTree Γ T = true) :
    NewNoReach Γ T.get := by
  refine nnrOpt_sound (unr := fun w => T.all fun Eq => unreachedOpt w (some Eq))
    (fun v hu q Eq hq hqm hql => unreachedOpt_sound (CtxT.all_sound hu q Eq hq) hqm hql)
    (fun v => allKeyGo_sound (p := fun v o => nnrOpt T.get _ v (Γ v) o) (fun _ => rfl) h v)

/-- `Weaker Γ Γ'` over the domain, decided. -/
def weaker2B (D : List Var) (Γ Γ' : Ctx) : Bool :=
  weakerEntries2B D Γ Γ' && ctxWF2B D Γ' && nameWFB D Γ' && newNoReach2B D Γ Γ'

theorem weaker2B_sound {D : List Var} {Γ Γ' : Ctx} (hs : Supported2 Γ D) (hs' : Supported2 Γ' D)
    (h : weaker2B D Γ Γ' = true) : Weaker Γ Γ' := by
  simp only [weaker2B, Bool.and_eq_true] at h
  obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := h
  exact ⟨weakerEntries2B_sound hs hs' h1, ctxWF2B_sound hs' h2, nameWFB_sound hs' h3,
    newNoReach2B_sound hs' h4⟩

/-- `Weaker Γ Γ`, where `Γ` is well formed. -/
theorem weaker_self2 {D : List Var} {Γ : Ctx} (hs : Supported2 Γ D)
    (h1 : ctxWF2B D Γ = true) (h2 : nameWFB D Γ = true) : Weaker Γ Γ :=
  ⟨fun v => ⟨Iff.rfl, fun E E' e1 e2 => by rw [e1] at e2; cases e2; exact EntryWeaker.refl _⟩,
    ctxWF2B_sound hs h1, nameWFB_sound hs h2, NewNoReach.of_le fun _ E h => ⟨E, h, fun _ hd => hd⟩⟩

/-- `a`, then what of `b` it lacks. -/
def depUnion (a b : List Dep) : List Dep := a ++ b.filter (fun d => !decide (d ∈ a))

/-- Two arms' entries for one binding, joined: live only if both are, what
    either holds or reaches, armed if either is, fresh only if both are on
    one path. -/
def joinE (Ea Eb : Entry) : Entry :=
  { Ea with live := Ea.live && Eb.live, path := depUnion Ea.path Eb.path,
            held := depUnion Ea.held Eb.held, dtor := Ea.dtor || Eb.dtor,
            fresh := Ea.fresh && Eb.fresh && decide (Ea.path = Eb.path),
            heldFresh := Ea.heldFresh && Eb.heldFresh }

/-- A context both arms' ends may weaken to (the checker verifies it). -/
def joinCand (Δa Δb : Ctx) : Ctx := fun v =>
  match Δa v, Δb v with
  | some Ea, some Eb => if Ea = Eb then some Ea else some (joinE Ea Eb)
  | _, _ => Δa v

theorem joinCand_supported {D : List Var} {Δa Δb : Ctx} (ha : Supported2 Δa D) :
    Supported2 (joinCand Δa Δb) D := by
  intro v hv
  have h0 := ha v hv
  simp only [joinCand, h0]

/-- A context read from a finite radix tree. -/
def ctxOfList (T : CtxT Entry) : Ctx := T.get

/-- The join candidate over `D`, as a binary radix tree: built once where the
    join is decided, so every later read takes `O(bit-length of key)` steps
    (bounded by the tree depth) and never replays the arms the join was built
    from. -/
def joinTbl (D : List Var) (Δa Δb : Ctx) : CtxT Entry :=
  tblOf D (joinCand Δa Δb)

theorem joinTbl_supported (D : List Var) (Δa Δb : Ctx) : Supported2 (ctxOfList (joinTbl D Δa Δb)) D :=
  fun _ hv => ctxOfTbl_none (joinCand Δa Δb) hv

/-- Check both arms' weakening into a materialized join tree `T` once (single
    tree build, single `ctxWF2BTree` and `nameWFBTree` pass). -/
def joinCheckAux (D : List Var) (Δa Δb : Ctx) (T : CtxT Entry) : Option Ctx :=
  if ctxWF2BTree T && nameWFBTree T &&
      weakerEntries2B D Δa T.get && weakerEntries2B D Δb T.get &&
      newNoReachTree Δa T && newNoReachTree Δb T then
    some T.get
  else none

/-- Join two arms' end contexts of an `ite` by weakening. -/
def joinIte2 (D : List Var) (Γ Δa Δb : Ctx) : Option Ctx :=
  if ctxWF2B D Γ && nameWFB D Γ then
    joinCheckAux D Δa Δb (joinTbl D Δa Δb)
  else none

theorem joinIte2_sound {D : List Var} {Γ Δa Δb J : Ctx}
    (hs : Supported2 Γ D) (hsa : Supported2 Δa D) (hsb : Supported2 Δb D)
    (h : joinIte2 D Γ Δa Δb = some J) :
    Supported2 J D ∧ Weaker Γ Γ ∧ Weaker Δa J ∧ Weaker Δb J := by
  unfold joinIte2 at h
  split at h
  · rename_i hΓ
    simp only [Bool.and_eq_true] at hΓ
    unfold joinCheckAux at h
    split at h
    · rename_i hJ
      simp only [Option.some.injEq] at h
      subst h
      simp only [Bool.and_eq_true] at hJ
      obtain ⟨⟨⟨⟨⟨hwf, hnw⟩, hwa⟩, hwb⟩, hna⟩, hnb⟩ := hJ
      have hsJ : Supported2 (joinTbl D Δa Δb).get D := joinTbl_supported D Δa Δb
      have wfJ : CtxWF (joinTbl D Δa Δb).get := ctxWF2BTree_sound hwf
      have nwJ : NameWF (joinTbl D Δa Δb).get := nameWFBTree_sound hnw
      exact ⟨hsJ, weaker_self2 hs hΓ.1 hΓ.2,
        ⟨weakerEntries2B_sound hsa hsJ hwa, wfJ, nwJ, newNoReachTree_sound hna⟩,
        ⟨weakerEntries2B_sound hsb hsJ hwb, wfJ, nwJ, newNoReachTree_sound hnb⟩⟩
    · cases h
  · cases h

/-- Single-entry `CtxWF ∧ NameWF` predicate. -/
def wfEntry (Γ : Ctx) (E : Entry) : Bool :=
  (!E.live || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
    (rootsHave Γ (roots E.vdeps) && depsNamedB Γ E.vdeps)) &&
  (!E.dbind || !E.mode.ownSlot || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
    rootsHave Γ ((E.vdeps.filter (fun d => !d.kind.isName)).map (·.root))) &&
  (!E.dtor || E.dbind) && (!E.dbind || E.ty.holdsView)

/-- AGORA-1053: a subtree whose entries all have no dependencies, no destructor
    flag and no `dbind` flag satisfies `wfEntry Γ` for every `Γ`. Because this
    is a pure function of the subtree alone, the kernel computes it once per
    shared subtree and reuses it across contexts, so `wfTree` skips plain
    subtrees in `O(1)`. -/
def wfSimpleT : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    (match val with
     | some E => E.vdeps.isEmpty && !E.dtor && !E.dbind
     | none => true) && wfSimpleT l && wfSimpleT r

theorem wfSimpleT_entry {Γ : Ctx} : ∀ {T : CtxT Entry}, wfSimpleT T = true →
    ∀ v E, T.get v = some E → wfEntry Γ E = true
  | .empty, _, _, _, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, v, E, hE => by
    simp only [wfSimpleT, Bool.and_eq_true] at h
    obtain ⟨⟨hv, hl⟩, hr⟩ := h
    simp only [CtxT.get_node] at hE
    split at hE
    · subst hE
      simp only [Bool.and_eq_true, Bool.not_eq_true'] at hv
      obtain ⟨⟨hvd, hdt⟩, hdb⟩ := hv
      cases hvd' : E.vdeps with
      | nil => simp [wfEntry, hvd', hdt, hdb, roots, rootsHave, depsNamedB]
      | cons _ _ => simp [hvd'] at hvd
    · split at hE
      · exact wfSimpleT_entry hl _ E hE
      · exact wfSimpleT_entry hr _ E hE

def wfTreeGo (Γ : Ctx) : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    wfSimpleT (.node val l r) ||
    ((match val with
      | some E => wfEntry Γ E
      | none => true) && wfTreeGo Γ l && wfTreeGo Γ r)

theorem wfTreeGo_sound {Γ : Ctx} : ∀ {T : CtxT Entry}, wfTreeGo Γ T = true →
    ∀ v E, T.get v = some E → wfEntry Γ E = true
  | .empty, _, _, _, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, v, E, hE => by
    simp only [wfTreeGo, Bool.or_eq_true, Bool.and_eq_true] at h
    rcases h with hsim | ⟨⟨hv, hl⟩, hr⟩
    · exact wfSimpleT_entry hsim v E hE
    · simp only [CtxT.get_node] at hE
      split at hE
      · subst hE; exact hv
      · split at hE
        · exact wfTreeGo_sound hl _ E hE
        · exact wfTreeGo_sound hr _ E hE

/-- Combined `CtxWF` and `NameWF` checked in a single walk of `T`, skipping
    plain subtrees via `wfSimpleT`. -/
def wfTree (T : CtxT Entry) : Bool := wfTreeGo T.get T

theorem wfTree_sound {T : CtxT Entry} (h : wfTree T = true) : CtxWF T.get ∧ NameWF T.get := by
  have get : ∀ v E, T.get v = some E → wfEntry T.get E = true := wfTreeGo_sound h
  refine ⟨⟨fun v E hE hl hk r hr => ?_, fun v E hE hd ho hk d hd' hn => ?_,
      fun v E hE hd => ?_, fun v E hE hd => ?_⟩, fun v E hE hl hk => ?_⟩
  · have := get v E hE
    simp only [wfEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this.1.1.1 with (h0 | h0) | h0
    · rw [hl] at h0; cases h0
    · exact absurd hk h0
    · exact rootsHave_sound h0.1 r hr
  · have := get v E hE
    simp only [wfEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this.1.1.2 with ((h0 | h0) | h0) | h0
    · rw [hd] at h0; cases h0
    · rw [ho] at h0; cases h0
    · exact absurd hk h0
    · exact rootsHave_sound h0 d.root (List.mem_map.mpr ⟨d, List.mem_filter.mpr ⟨hd', by simp [hn]⟩, rfl⟩)
  · have := get v E hE
    simp only [wfEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at this
    rcases this.1.2 with h0 | h0
    · rw [hd] at h0; cases h0
    · exact h0
  · have := get v E hE
    simp only [wfEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at this
    rcases this.2 with h0 | h0
    · rw [hd] at h0; cases h0
    · exact h0
  · have := get v E hE
    simp only [wfEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this.1.1.1 with (h0 | h0) | h0
    · rw [hl] at h0; cases h0
    · exact absurd hk h0
    · exact depsNamedB_sound h0.2

/-- AGORA-1053: a subtree with no `fresh` entry satisfies `FreshE Γ` for every
    `Γ`; pure function of the subtree so the kernel reuses it across contexts. -/
def freshSimpleT : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    (match val with | some E => !E.fresh | none => true) && freshSimpleT l && freshSimpleT r

theorem freshSimpleT_entry {Γ : Ctx} : ∀ {T : CtxT Entry}, freshSimpleT T = true →
    ∀ v E, T.get v = some E → freshEB Γ E = true
  | .empty, _, _, _, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, v, E, hE => by
    simp only [freshSimpleT, Bool.and_eq_true] at h
    obtain ⟨⟨hv, hl⟩, hr⟩ := h
    simp only [CtxT.get_node] at hE
    split at hE
    · subst hE
      simp only [Bool.not_eq_true'] at hv
      simp [freshEB, hv]
    · split at hE
      · exact freshSimpleT_entry hl _ E hE
      · exact freshSimpleT_entry hr _ E hE

def freshOKTreeGo (Γ : Ctx) : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    freshSimpleT (.node val l r) ||
    ((match val with | some E => freshEB Γ E | none => true) && freshOKTreeGo Γ l && freshOKTreeGo Γ r)

theorem freshOKTreeGo_sound {Γ : Ctx} : ∀ {T : CtxT Entry}, freshOKTreeGo Γ T = true →
    ∀ v E, T.get v = some E → freshEB Γ E = true
  | .empty, _, _, _, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, v, E, hE => by
    simp only [freshOKTreeGo, Bool.or_eq_true, Bool.and_eq_true] at h
    rcases h with hsim | ⟨⟨hv, hl⟩, hr⟩
    · exact freshSimpleT_entry hsim v E hE
    · simp only [CtxT.get_node] at hE
      split at hE
      · subst hE; exact hv
      · split at hE
        · exact freshOKTreeGo_sound hl _ E hE
        · exact freshOKTreeGo_sound hr _ E hE

def freshOKTree (T : CtxT Entry) : Bool := freshOKTreeGo T.get T

theorem freshOKTree_sound {T : CtxT Entry} (h : freshOKTree T = true) : FreshOK T.get :=
  fun v E hE => freshEB_sound (freshOKTreeGo_sound h v E hE)


/-- Entrywise weakening check on two `Option Entry` slots. -/
def weakerOpt (o1 o2 : Option Entry) : Bool :=
  match o1, o2 with
  | none, none => true
  | some E1, some E2 => E1 == E2 || entryWeaker2B E1 E2
  | _, _ => false

theorem weakerOpt_sound {o1 o2 : Option Entry} (h : weakerOpt o1 o2 = true) :
    (o1 = none ↔ o2 = none) ∧ ∀ E1 E2, o1 = some E1 → o2 = some E2 → EntryWeaker E1 E2 := by
  cases o1 <;> cases o2 <;> simp [weakerOpt] at h
  · exact ⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩
  · refine ⟨by simp, fun _ _ h1 h2 => ?_⟩
    cases h1; cases h2
    rcases h with heq | hw
    · subst heq; exact EntryWeaker.refl _
    · exact entryWeaker2B_sound hw

/-- Every slot in `T` is `none` (structurally recursive on `T`). -/
def allNoneTree (T : CtxT Entry) : Bool := T.allNone

theorem allNoneTree_node (v : Option Entry) (l r : CtxT Entry) :
    allNoneTree (.node v l r) = (v.isNone && allNoneTree l && allNoneTree r) := CtxT.allNone_node v l r

theorem allNoneTree_sound : ∀ {T : CtxT Entry}, allNoneTree T = true → ∀ v, T.get v = none
  | .empty, _, _ => rfl
  | .node val l r, h, v => by
    simp only [allNoneTree_node, Bool.and_eq_true] at h
    obtain ⟨⟨hv, hl⟩, hr⟩ := h
    have hvn : val = none := by cases val <;> simp at hv ⊢
    simp only [CtxT.get_node]
    split
    · exact hvn
    · split
      · exact allNoneTree_sound hl _
      · exact allNoneTree_sound hr _

/-- Simultaneous tree-walk entrywise weakening check on two `CtxT` trees
    (structurally recursive on the first tree so it reduces in the kernel). -/
def weakerEntriesTree : CtxT Entry → CtxT Entry → Bool
  | .empty, T2 => allNoneTree T2
  | .node v l r, .empty => v.isNone && allNoneTree l && allNoneTree r
  | .node v1 l1 r1, .node v2 l2 r2 =>
    weakerOpt v1 v2 && weakerEntriesTree l1 l2 && weakerEntriesTree r1 r2

theorem weakerEntriesTree_sound : ∀ {T1 T2 : CtxT Entry}, weakerEntriesTree T1 T2 = true →
    ∀ v, (T1.get v = none ↔ T2.get v = none) ∧
      ∀ E1 E2, T1.get v = some E1 → T2.get v = some E2 → EntryWeaker E1 E2
  | .empty, T2, h, v => by
    have h2 := allNoneTree_sound h v
    exact ⟨by simp [CtxT.get_empty, h2], fun _ _ h1 _ => by simp [CtxT.get_empty] at h1⟩
  | .node val l r, .empty, h, v => by
    have h1 := allNoneTree_sound (T := .node val l r) (by rw [allNoneTree_node]; exact h) v
    rw [h1]
    exact ⟨by simp [CtxT.get_empty], fun _ _ _ h2 => by simp [CtxT.get_empty] at h2⟩
  | .node v1 l1 r1, .node v2 l2 r2, h, v => by
    simp only [weakerEntriesTree, Bool.and_eq_true] at h
    obtain ⟨⟨hv, hl⟩, hr⟩ := h
    simp only [CtxT.get_node]
    split
    · exact weakerOpt_sound hv
    · split
      · exact weakerEntriesTree_sound hl _
      · exact weakerEntriesTree_sound hr _

def weaker2Tree (T1 T2 : CtxT Entry) : Bool :=
  wfTree T2 && weakerEntriesTree T1 T2 && newNoReachTree T1.get T2

theorem weaker2Tree_sound {T1 T2 : CtxT Entry} (h : weaker2Tree T1 T2 = true) :
    Weaker T1.get T2.get := by
  simp only [weaker2Tree, Bool.and_eq_true] at h
  obtain ⟨hwf, hnw⟩ := wfTree_sound h.1.1
  exact ⟨weakerEntriesTree_sound h.1.2, hwf, hnw, newNoReachTree_sound h.2⟩

/-- Simultaneous candidate join of two `CtxT` trees (`joinCand` on trees). -/
def joinCandTree : CtxT Entry → CtxT Entry → CtxT Entry
  | .empty, _ => .empty
  | _, .empty => .empty
  | .node v1 l1 r1, .node v2 l2 r2 =>
    let vj := match v1, v2 with
      | some Ea, some Eb => some (if Ea == Eb then Ea else joinE Ea Eb)
      | _, _ => none
    CtxT.mkNode vj (joinCandTree l1 l2) (joinCandTree r1 r2)

theorem joinCandTree_none_of_left : ∀ {Ta Tb : CtxT Entry} {v : Nat},
    Ta.get v = none → (joinCandTree Ta Tb).get v = none
  | .empty, _, _, _ => rfl
  | .node _ _ _, .empty, _, _ => rfl
  | .node v1 l1 r1, .node v2 l2 r2, v, h0 => by
    unfold joinCandTree
    rw [CtxT.get_mkNode]
    simp only [CtxT.get_node] at h0 ⊢
    split at h0
    · rename_i h1; subst h0; simp [h1]
    · rename_i h1
      simp only [h1]
      split at h0
      · rename_i h2; simp only [h2, ↓reduceIte]; exact joinCandTree_none_of_left h0
      · rename_i h2; simp only [h2]; exact joinCandTree_none_of_left h0

theorem joinCandTree_supported {D : List Var} {Ta Tb : CtxT Entry}
    (hsa : Supported2 Ta.get D) : Supported2 (joinCandTree Ta Tb).get D :=
  fun v hv => joinCandTree_none_of_left (hsa v hv)

def joinOptEntry (oa ob : Option Entry) : Option (Option Entry) :=
  match oa, ob with
  | none, none => some none
  | some Ea, some Eb =>
    if Ea == Eb then some (some Ea)
    else
      let Ej := joinE Ea Eb
      if entryWeaker2B Ea Ej && entryWeaker2B Eb Ej then some (some Ej) else none
  | _, _ => none

theorem joinOptEntry_sound {oa ob oj : Option Entry} (h : joinOptEntry oa ob = some oj) :
    ((oa = none ↔ oj = none) ∧ ∀ Ea Ej, oa = some Ea → oj = some Ej → EntryWeaker Ea Ej) ∧
    ((ob = none ↔ oj = none) ∧ ∀ Eb Ej, ob = some Eb → oj = some Ej → EntryWeaker Eb Ej) := by
  unfold joinOptEntry at h
  cases oa <;> cases ob
  · simp only [Option.some.injEq] at h; subst h
    exact ⟨⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩, ⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩⟩
  · cases h
  · cases h
  · rename_i Ea Eb
    simp only at h
    split at h
    · rename_i heq
      simp only [beq_iff_eq] at heq; subst heq
      simp only [Option.some.injEq] at h; subst h
      exact ⟨⟨Iff.rfl, fun _ _ h1 h2 => by cases h1; cases h2; exact EntryWeaker.refl _⟩,
             ⟨Iff.rfl, fun _ _ h1 h2 => by cases h1; cases h2; exact EntryWeaker.refl _⟩⟩
    · split at h
      · rename_i hw
        simp only [Bool.and_eq_true] at hw
        simp only [Option.some.injEq] at h; subst h
        exact ⟨⟨by simp, fun _ _ h1 h2 => by cases h1; cases h2; exact entryWeaker2B_sound hw.1⟩,
               ⟨by simp, fun _ _ h1 h2 => by cases h1; cases h2; exact entryWeaker2B_sound hw.2⟩⟩
      · cases h

/-- Simultaneous join and entrywise weakening check on two `CtxT` trees. -/
def joinAndCheckTree : CtxT Entry → CtxT Entry → Option (CtxT Entry)
  | .empty, .empty => some .empty
  | .empty, tb => if tb.allNone then some .empty else none
  | ta, .empty => if ta.allNone then some .empty else none
  | .node va la ra, .node vb lb rb =>
    match joinOptEntry va vb with
    | none => none
    | some vj =>
      match joinAndCheckTree la lb, joinAndCheckTree ra rb with
      | some lj, some rj => some (CtxT.mkNode vj lj rj)
      | _, _ => none

theorem joinAndCheckTree_sound : ∀ {Ta Tb TJ : CtxT Entry},
    joinAndCheckTree Ta Tb = some TJ →
    (∀ v, (Ta.get v = none ↔ TJ.get v = none) ∧
          ∀ Ea Ej, Ta.get v = some Ea → TJ.get v = some Ej → EntryWeaker Ea Ej) ∧
    (∀ v, (Tb.get v = none ↔ TJ.get v = none) ∧
          ∀ Eb Ej, Tb.get v = some Eb → TJ.get v = some Ej → EntryWeaker Eb Ej)
  | .empty, .empty, TJ, h => by
    simp only [joinAndCheckTree, Option.some.injEq] at h; subst h
    exact ⟨fun _ => ⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩,
           fun _ => ⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩⟩
  | .empty, .node vb lb rb, TJ, h => by
    simp only [joinAndCheckTree] at h
    split at h
    · rename_i han
      simp only [Option.some.injEq] at h; subst h
      have hnb := CtxT.allNone_sound han
      exact ⟨fun _ => ⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩,
             fun v => ⟨by rw [hnb v]; rfl, fun _ _ h1 _ => by rw [hnb v] at h1; cases h1⟩⟩
    · cases h
  | .node va la ra, .empty, TJ, h => by
    simp only [joinAndCheckTree] at h
    split at h
    · rename_i han
      simp only [Option.some.injEq] at h; subst h
      have hna := CtxT.allNone_sound han
      exact ⟨fun v => ⟨by rw [hna v]; rfl, fun _ _ h1 _ => by rw [hna v] at h1; cases h1⟩,
             fun _ => ⟨Iff.rfl, fun _ _ h1 _ => by cases h1⟩⟩
    · cases h
  | .node va la ra, .node vb lb rb, TJ, h => by
    simp only [joinAndCheckTree] at h
    split at h
    · cases h
    · rename_i vj hv
      split at h
      · rename_i lj rj hl hr
        simp only [Option.some.injEq] at h; subst h
        obtain ⟨hva, hvb⟩ := joinOptEntry_sound hv
        obtain ⟨hla, hlb⟩ := joinAndCheckTree_sound hl
        obtain ⟨hra, hrb⟩ := joinAndCheckTree_sound hr
        refine ⟨fun v => ?_, fun v => ?_⟩
        · rw [CtxT.get_mkNode]
          simp only [CtxT.get_node]
          split
          · exact hva
          · split
            · exact hla _
            · exact hra _
        · rw [CtxT.get_mkNode]
          simp only [CtxT.get_node]
          split
          · exact hvb
          · split
            · exact hlb _
            · exact hrb _
      · cases h

/-- Join two `CtxT` arm end-contexts in `O(|T|)` tree walks (no lookups). -/
def joinIte2Tree (T Ta Tb : CtxT Entry) : Option (CtxT Entry) :=
  if wfTree T then
    match joinAndCheckTree Ta Tb with
    | some TJ => if wfTree TJ && newNoReachTree Ta.get TJ && newNoReachTree Tb.get TJ then some TJ else none
    | none => none
  else none

theorem joinIte2Tree_sound {D : List Var} {T Ta Tb TJ : CtxT Entry}
    (hsa : Supported2 Ta.get D) (h : joinIte2Tree T Ta Tb = some TJ) :
    Supported2 TJ.get D ∧ Weaker T.get T.get ∧ Weaker Ta.get TJ.get ∧ Weaker Tb.get TJ.get := by
  unfold joinIte2Tree at h
  split at h
  · rename_i hT
    split at h
    · rename_i TJ' hJ
      split at h
      · rename_i hwfJ
        simp only [Option.some.injEq] at h; subst h
        obtain ⟨wfT, nwT⟩ := wfTree_sound hT
        simp only [Bool.and_eq_true] at hwfJ
        obtain ⟨⟨hwfJ, hna⟩, hnb⟩ := hwfJ
        obtain ⟨wfJ, nwJ⟩ := wfTree_sound hwfJ
        obtain ⟨wa, wb⟩ := joinAndCheckTree_sound hJ
        have hsJ : Supported2 TJ'.get D := fun v hv => (wa v).1.mp (hsa v hv)
        exact ⟨hsJ, Weaker.refl wfT nwT, ⟨wa, wfJ, nwJ, newNoReachTree_sound hna⟩,
          ⟨wb, wfJ, nwJ, newNoReachTree_sound hnb⟩⟩
      · cases h
    · cases h
  · cases h

end C
