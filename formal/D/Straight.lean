module

public import D.Sim

@[expose] public section

/-!
# D7: the simulation of a straight-line body (AGORA-1100, step 2c-i)

A straight-line A2 body (`skip`, `seq`, `letv` of a fresh vector, of an
expression or of a variable, and the run-time `scope` a `letv` opens) lowers to
one list of D operations, `low`. One A2 step consumes a prefix of it: a step
from `s` to `s'` runs operations `ops` with `low s = ops ++ low s'`, from a
frame related to the store before into one related to the store after
(`step_low`). A `.var` binding is lowered as a move or as a copy (`Ann`),
as the type says; the step lemma asks that the run take the branch the
annotation names. A whole run that ends runs the whole lowering, without the
sweep (`steps0_low`) and with it (`steps_low`, `A2.Steps`: each step's
marking sweep keeps the relation on a store in order, `frameRel_sweepD`).
-/

namespace D.Tie

open A2

/-- How a `letv x (.var y)` is lowered: a move of an owner (`copy x y; off y`)
    or a copy of a value no one owns (`put x`). -/
inductive Ann where
  | move
  | copy
deriving DecidableEq, Repr

/-- The straight-line fragment, with each `.var` binding's annotation. -/
inductive SL where
  | skip
  | seq (a b : SL)
  | letNew (x : Var) (t : Ty) (body : SL)
  | letExpr (x : Var) (e : Expr) (body : SL)
  | letVar (x y : Var) (a : Ann) (body : SL)
  | scope (x : Var) (body : SL)

/-- The A2 statement a fragment stands for. -/
def SL.stmt : SL → Stmt
  | .skip => .skip
  | .seq a b => .seq a.stmt b.stmt
  | .letNew x t s => .letv x (.new t) s.stmt
  | .letExpr x e s => .letv x (.expr e) s.stmt
  | .letVar x y _ s => .letv x (.var y) s.stmt
  | .scope x s => .scope x s.stmt

/-- Its D operations, in the order the A2 run performs them. -/
def SL.low : SL → List D.Op
  | .skip => []
  | .seq a b => a.low ++ b.low
  | .letNew x _ s => .new x :: (s.low ++ [.drop x, .off x])
  | .letExpr x _ s => .put x :: (s.low ++ [.drop x, .off x])
  | .letVar x y .move s => .copy x y :: .off y :: (s.low ++ [.drop x, .off x])
  | .letVar x _ .copy s => .put x :: (s.low ++ [.drop x, .off x])
  | .scope x s => s.low ++ [.drop x, .off x]

/-- The variables a fragment names. -/
def SL.vars : SL → List Var
  | .skip => []
  | .seq a b => a.vars ++ b.vars
  | .letNew x _ s => x :: s.vars
  | .letExpr x _ s => x :: s.vars
  | .letVar x y _ s => x :: y :: s.vars
  | .scope x s => x :: s.vars

/-- The run takes the branch the annotation of the binding about to run names:
    a move reads an owner, a copy a value no one owns. -/
def SL.annOK (m : Mem) : SL → Prop
  | .seq a _ => a.annOK m
  | .scope _ s => s.annOK m
  | .letVar _ y .move _ => ∃ v, m.st y = some ⟨true, some v⟩
  | .letVar _ y .copy _ => ∃ v, m.st y = some ⟨false, some v⟩
  | _ => True

/-- No dead block of a destructor type is waiting: A2's `reap` step, which
    runs such a block's destructor (outside the fragment), cannot fire. -/
def NoDead (m : Mem) : Prop := ∀ k bl, m.blk k = some bl → bl.kind ≠ .dead

theorem SL.stmt_skip {s : SL} (h : s.stmt = .skip) : s = .skip := by
  cases s <;> simp [SL.stmt] at h ⊢

theorem runOpsC_one (o : D.Op) (fr : D.Fr) (live : List Nat) :
    runOpsC [o] fr live = D.stepC fr live o := by
  simp only [runOpsC]
  cases D.stepC fr live o <;> rfl

/-- One A2 step of a straight-line body runs a prefix of its lowering, from a
    related frame into a related frame. -/
theorem step_low {P : Prog} {S : List Var} :
    ∀ (s : SL) {m m' : Mem} {s' : Stmt} {fr : D.Fr} {live : List Nat}
      {ownMap : Nat → List Nat},
      Step P m s.stmt (.ok m' s') → (∀ x ∈ s.vars, x ∈ S) → s.annOK m → NoDead m →
      FrameRel S m fr live ownMap →
      ∃ s2 : SL, s2.stmt = s' ∧ (∀ x ∈ s2.vars, x ∈ S) ∧
        ∃ ops fr' live' ownMap', s.low = ops ++ s2.low ∧
          runOpsC ops fr live = some (fr', live') ∧ FrameRel S m' fr' live' ownMap'
  | .skip, _, _, _, _, _, _, h, _, _, hnd, _ => by
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
  | .seq a b, m, m', s', fr, live, ownMap, h, hS, ha, hnd, hr => by
    have hSa : ∀ x ∈ a.vars, x ∈ S := fun x hx => hS x (by simp [SL.vars, hx])
    have hSb : ∀ x ∈ b.vars, x ∈ S := fun x hx => hS x (by simp [SL.vars, hx])
    simp only [SL.stmt] at h
    generalize hA : a.stmt = A at h
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | seqSkip =>
      obtain rfl := SL.stmt_skip hA
      exact ⟨b, rfl, hSb, [], fr, live, ownMap, by simp [SL.low], rfl, hr⟩
    | seqL ha' =>
      subst hA
      obtain ⟨a2, rfl, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := step_low a ha' hSa ha hnd hr
      refine ⟨.seq a2 b, rfl, ?_, ops, fr', live', ow', ?_, hrun, hr'⟩
      · intro x hx
        simp only [SL.vars, List.mem_append] at hx
        exact hx.elim (hS2 x) (hSb x)
      · simp [SL.low, hlow]
  | .letNew x t body, m, m', s', fr, live, ownMap, h, hS, _, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | letv hnone hev =>
      cases hev
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_new hr hx hnone t
      refine ⟨.scope x body, rfl, fun y hy => hS y (by simpa [SL.vars] using hy),
        [.new x], fr', live', _, by simp [SL.low], by rw [runOpsC_one]; exact hst, hr'⟩
  | .letExpr x e body, m, m', s', fr, live, ownMap, h, hS, _, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | letv hnone hev =>
      cases hev
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr hx hnone _
      refine ⟨.scope x body, rfl, fun y hy => hS y (by simpa [SL.vars] using hy),
        [.put x], fr', live', ownMap, by simp [SL.low], by rw [runOpsC_one]; exact hst, hr'⟩
  | .letVar x y .move body, m, m', s', fr, live, ownMap, h, hS, ha, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    have hy : y ∈ S := hS y (by simp [SL.vars])
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | letv hnone hev =>
      obtain ⟨v0, hv0⟩ := ha
      cases hev with
      | moveOwn hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_move hr hx hy hne hnone hyv
        refine ⟨.scope x body, rfl, fun z hz => hS z (by
          simp only [SL.vars, List.mem_cons] at hz ⊢
          rcases hz with h | h
          · exact Or.inl h
          · exact Or.inr (Or.inr h)),
          [.copy x y, .off y], fr', live', ownMap, by simp [SL.low], hrun, hr'⟩
      | copy hyv => simp [hv0] at hyv
  | .letVar x y .copy body, m, m', s', fr, live, ownMap, h, hS, ha, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | letv hnone hev =>
      obtain ⟨v0, hv0⟩ := ha
      cases hev with
      | moveOwn hyv => simp [hv0] at hyv
      | copy hyv =>
        obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr hx hnone _
        refine ⟨.scope x body, rfl, fun z hz => hS z (by
          simp only [SL.vars, List.mem_cons] at hz ⊢
          rcases hz with h | h
          · exact Or.inl h
          · exact Or.inr (Or.inr h)),
          [.put x], fr', live', ownMap, by simp [SL.low], by rw [runOpsC_one]; exact hst, hr'⟩
  | .scope x body, m, m', s', fr, live, ownMap, h, hS, ha, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    have hSb : ∀ z ∈ body.vars, z ∈ S := fun z hz => hS z (by simp [SL.vars, hz])
    simp only [SL.stmt] at h
    generalize hB : body.stmt = B at h
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | scopeSkip hst hd =>
      obtain rfl := SL.stmt_skip hB
      obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr hx hst hd
      exact ⟨.skip, rfl, by simp [SL.vars], [.drop x, .off x], fr', live', ownMap,
        by simp [SL.low], hrun, hr'⟩
    | scopeIn hb =>
      subst hB
      obtain ⟨b2, rfl, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := step_low body hb hSb ha hnd hr
      refine ⟨.scope x b2, rfl, ?_, ops, fr', live', ow', by simp [SL.low, hlow], hrun, hr'⟩
      intro z hz
      simp only [SL.vars, List.mem_cons] at hz
      exact hz.elim (fun e => e ▸ hx) (hS2 z)

/-- A whole run of a straight-line body that ends (`Steps0`, the steps
    themselves, before 2c-ii adds the sweep each step ends with) runs its whole
    lowering, from a related frame into a related frame. `I` is an invariant of
    the run the caller provides, preserved by each step, that gives each step
    its conditions: the annotation of the binding about to run is the branch the
    run takes, and no dead destructor block waits. -/
theorem steps0_low {P : Prog} {S : List Var} (I : Mem → SL → Prop)
    (hI : ∀ m s, I m s → s.annOK m ∧ NoDead m)
    (hpres : ∀ m s m' (s2 : SL), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m' s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps0 P m t (.ok m' .skip) →
      ∀ (s : SL), s.stmt = t → I m s → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat},
      FrameRel S m fr live ownMap →
      ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
        FrameRel S m' fr' live' ownMap' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R at h
  induction h with
  | refl =>
    intro s hs _ _ fr live ownMap hr
    cases hR
    obtain rfl := SL.stmt_skip hs
    exact ⟨fr, live, ownMap, rfl, hr⟩
  | step hst _ ih =>
    intro s hs hIs hS fr live ownMap hr
    subst hs
    obtain ⟨ha, hnd⟩ := hI _ _ hIs
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      step_low s hst hS ha hnd hr
    obtain ⟨fr', live', ow', hrun2, hr'⟩ :=
      ih hR s2 rfl (hpres _ _ _ _ hIs hst) hS2 hr1
    refine ⟨fr', live', ow', ?_, hr'⟩
    rw [hlow, runOpsC_append, hrun]
    exact hrun2
  | panic => cases hR

/-! ## Conditions a straight-line run keeps -/

/-- An A2 statement with no `letv … (.var …)`: a fragment standing for it
    meets every annotation condition. -/
def NoVarLet : Stmt → Prop
  | .seq a b => NoVarLet a ∧ NoVarLet b
  | .letv _ (.var _) _ => False
  | .letv _ _ b => NoVarLet b
  | .scope _ b => NoVarLet b
  | _ => True

theorem SL.annOK_of_noVarLet (m : Mem) : ∀ s : SL, NoVarLet s.stmt → s.annOK m
  | .skip, _ => trivial
  | .seq a _, h => SL.annOK_of_noVarLet m a h.1
  | .letNew _ _ _, _ => trivial
  | .letExpr _ _ _, _ => trivial
  | .letVar _ _ _ _, h => h.elim
  | .scope _ s, h => SL.annOK_of_noVarLet m s h

/-- A step of the fragment leaves the blocks as they are, and keeps a body
    free of `.var` bindings. -/
theorem step_keep {P : Prog} :
    ∀ (s : SL) {m m' : Mem} {t : Stmt}, Step P m s.stmt (.ok m' t) → NoDead m →
      NoVarLet s.stmt → m'.blk = m.blk ∧ NoVarLet t
  | .skip, _, _, _, h, hnd, _ => by
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
  | .seq a b, m, m', t, h, hnd, hp => by
    simp only [SL.stmt] at h hp
    generalize hA : a.stmt = A at h hp
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | seqSkip => exact ⟨rfl, hp.2⟩
    | seqL ha' =>
      subst hA
      obtain ⟨hb, hp2⟩ := step_keep a ha' hnd hp.1
      exact ⟨hb, hp2, hp.2⟩
  | .letNew x t0 body, m, m', t, h, hnd, hp => by
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | letv _ hev => cases hev; exact ⟨rfl, hp⟩
  | .letExpr x e body, m, m', t, h, hnd, hp => by
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | letv _ hev => cases hev; exact ⟨rfl, hp⟩
  | .letVar _ _ _ _, _, _, _, _, _, hp => hp.elim
  | .scope x body, m, m', t, h, hnd, hp => by
    simp only [SL.stmt] at h hp
    generalize hB : body.stmt = B at h hp
    cases h with
    | reap _ hb _ => exact absurd rfl (hnd _ _ hb)
    | scopeSkip _ _ => exact ⟨rfl, trivial⟩
    | scopeIn hb =>
      subst hB
      obtain ⟨h1, h2⟩ := step_keep body hb hnd hp
      exact ⟨h1, h2⟩

/-- `steps0_low` for a body with no `.var` binding, from a store with no dead
    destructor block: the invariant is `NoDead` and `NoVarLet`, which every
    step keeps (`step_keep`). -/
theorem steps0_low_noVar {P : Prog} {S : List Var} {m m' : Mem} (s : SL)
    (h : Steps0 P m s.stmt (.ok m' .skip)) (hnd : NoDead m) (hp : NoVarLet s.stmt)
    (hS : ∀ x ∈ s.vars, x ∈ S) {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hr : FrameRel S m fr live ownMap) :
    ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' := by
  refine steps0_low (fun m s => NoDead m ∧ NoVarLet s.stmt)
    (fun m s hI => ⟨SL.annOK_of_noVarLet m s hI.2, hI.1⟩) ?_ h s rfl ⟨hnd, hp⟩ hS hr
  intro m s m' s2 hI hst
  obtain ⟨hb, hp2⟩ := step_keep s hst hI.1 hI.2
  exact ⟨fun k bl hk => hI.1 k bl (hb ▸ hk), hp2⟩

/-- A witness that `steps0_low` is not vacuous: A2 runs `: 0 vec_new` to its
    end (the binding, then the scope's release) from the empty store, and its
    lowering `[new 0, drop 0, off 0]` runs from `D.Fr.init` into a frame related
    to the store the run ends in, with no block left live. -/
theorem straight_witness (P : Prog) (t : Ty) :
    let m0 : Mem := ⟨fun _ => false, 0, 1, fun _ => none, fun _ => none, fun _ => none,
      fun _ => false⟩
    ∃ m2 fr' live' ownMap',
      Steps0 P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) ∧
      (SL.letNew 0 t .skip).low = [.new 0, .drop 0, .off 0] ∧
      runOpsC [.new 0, .drop 0, .off 0] D.Fr.init [] = some (fr', live') ∧
      FrameRel [0] m2 fr' live' ownMap' ∧ live' = [] := by
  intro m0
  let m1 : Mem := ({ m0 with alloc := A2.upd (A2.upd m0.alloc 0 true) 1 true, nid := 2 }).set 0
    ⟨true, some (.node t 0 1 [])⟩
  have hfree : A2.Frees m1.alloc (.node t 0 1 [])
      (A2.upd (A2.upd m1.alloc 0 false) 1 false) :=
    .node (by simp [m1, m0, Mem.set, A2.upd]) (by simp [m1, m0, Mem.set, A2.upd]) .nil
  have hrun : Steps0 P m0 (SL.letNew 0 t .skip).stmt (.ok ({ m1 with
      alloc := A2.upd (A2.upd m1.alloc 0 false) 1 false }.remove 0) .skip) :=
    .step (.letv rfl .new) (.step (.scopeSkip rfl (.owned hfree)) .refl)
  have hr0 : FrameRel [0] m0 D.Fr.init [] (fun _ => []) := frameRel_empty [0] 1
  obtain ⟨fr', live', ow', hops, hr'⟩ :=
    steps0_low_noVar (SL.letNew 0 t .skip) hrun (fun _ _ h => by simp [m0] at h) trivial
      (by simp [SL.vars]) hr0
  refine ⟨_, fr', live', ow', hrun, rfl, hops, hr', ?_⟩
  cases hl : live' with
  | nil => rfl
  | cons b bs =>
    obtain ⟨x, hx, v, hxv, _⟩ := hr'.held b (by simp [hl])
    simp at hx
    subst hx
    simp [Mem.remove, A2.upd] at hxv

/-- **With the sweep**: a whole run of `A2.Steps` (each step ends with the
    marking sweep and the settling of orphans) of a straight-line body runs its
    whole lowering between related frames. The invariant `I` the caller
    provides gives each state its step's conditions; after each step the sweep
    keeps the relation (on a store in order, `frameRel_sweepD`; on one with no
    block, the sweep changes nothing, `sweepD_of_noBlk`), and the swept store
    keeps `I`. `I` asks for no dead destructor block, so there is no orphan
    and settling changes nothing (`settle_of_noOrphan`). -/
theorem steps_low {P : Prog} {S : List Var} (I : Mem → SL → Prop)
    (hI : ∀ m s, I m s → s.annOK m ∧ NoDead m)
    (hpres : ∀ m s m' (s2 : SL), I m s → Step P m s.stmt (.ok m' s2.stmt) →
      (∀ {fr live ownMap}, FrameRel S m' fr live ownMap → FrameRel S m'.sweepD fr live ownMap) ∧
      I m'.sweepD s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps P m t (.ok m' .skip) →
      ∀ (s : SL), s.stmt = t → I m s → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat},
      FrameRel S m fr live ownMap →
      ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
        FrameRel S m' fr' live' ownMap' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R at h
  induction h with
  | refl =>
    intro s hs _ _ fr live ownMap hr
    cases hR
    obtain rfl := SL.stmt_skip hs
    exact ⟨fr, live, ownMap, rfl, hr⟩
  | step hst hset _ ih =>
    intro s hs hIs hS fr live ownMap hr
    subst hs
    obtain ⟨ha, hnd⟩ := hI _ _ hIs
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      step_low s hst hS ha hnd hr
    obtain ⟨hsw, hI2⟩ := hpres _ _ _ _ hIs hst
    have hno : ¬ Orphan _ := fun ⟨k, n, f, u, p, hk⟩ =>
      (hI _ _ hI2).2 k _ hk rfl
    obtain ⟨rfl, rfl⟩ := settle_of_noOrphan hset hno
    obtain ⟨fr', live', ow', hrun2, hr'⟩ := ih hR s2 rfl hI2 hS2 (hsw hr1)
    refine ⟨fr', live', ow', ?_, hr'⟩
    rw [hlow, runOpsC_append, hrun]
    exact hrun2
  | panic => cases hR

/-- `steps_low` where every store after a step is in order (`HeapOK`). -/
theorem steps_low_heap {P : Prog} {S : List Var} (I : Mem → SL → Prop)
    (hI : ∀ m s, I m s → s.annOK m ∧ NoDead m)
    (hpres : ∀ m s m' (s2 : SL), I m s → Step P m s.stmt (.ok m' s2.stmt) →
      HeapOK m' ∧ I m'.sweepD s2)
    {m m' : Mem} (s : SL) (h : Steps P m s.stmt (.ok m' .skip)) (hIs : I m s)
    (hS : ∀ x ∈ s.vars, x ∈ S) {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hr : FrameRel S m fr live ownMap) :
    ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' :=
  steps_low I hI (fun m s m' s2 hIs hst =>
    ⟨fun hr => frameRel_sweepD hr (hpres m s m' s2 hIs hst).1, (hpres m s m' s2 hIs hst).2⟩)
    h s rfl hIs hS hr

/-- No block at all: an `Arc`, a lock or a destructor value's block. -/
def NoBlk (m : Mem) : Prop := ∀ k, m.blk k = none

/-- On a store with no block the marking sweep changes nothing: it removes
    blocks no slot reaches and frees only what their payloads own. -/
theorem sweepD_of_noBlk {m : Mem} (h : NoBlk m) : m.sweepD = m := by
  have hb : sweepBlkD m.vals m.blk = m.blk := by
    funext k
    unfold sweepBlkD
    simp only [h k]
    split
    · rfl
    · split <;> rfl
  have ha : sweepAllocD m.vals m.blk m.alloc = m.alloc := by
    funext i
    unfold sweepAllocD UnreachedD
    simp only [Bool.and_eq_left_iff_imp, Bool.not_eq_true', decide_eq_false_iff_not]
    rintro - ⟨k, bl, hk, -⟩
    rw [h k] at hk
    cases hk
  unfold Mem.sweepD
  rw [hb, ha]

/-- **A body with no `.var` binding, from a store with no block, with the
    sweep**: its whole lowering runs between related frames, with no condition
    left to the caller. Every step keeps the blocks as they are (`step_keep`),
    so there is never a block, the sweep changes nothing and no orphan waits. -/
theorem steps_low_noVar {P : Prog} {S : List Var} {m m' : Mem} (s : SL)
    (h : Steps P m s.stmt (.ok m' .skip)) (hnb : NoBlk m) (hp : NoVarLet s.stmt)
    (hS : ∀ x ∈ s.vars, x ∈ S) {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hr : FrameRel S m fr live ownMap) :
    ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' := by
  have hnd : ∀ {m}, NoBlk m → NoDead m := fun hnb k bl hk => by rw [hnb k] at hk; cases hk
  refine steps_low (fun m s => NoBlk m ∧ NoVarLet s.stmt)
    (fun m s hI => ⟨SL.annOK_of_noVarLet m s hI.2, hnd hI.1⟩) ?_ h s rfl ⟨hnb, hp⟩ hS hr
  intro m s m' s2 hI hst
  obtain ⟨hb, hp2⟩ := step_keep s hst (hnd hI.1) hI.2
  have hnb' : NoBlk m' := fun k => by rw [hb]; exact hI.1 k
  rw [sweepD_of_noBlk hnb']
  exact ⟨fun hr => hr, hnb', hp2⟩

/-- The witness with the sweep: A2's full run (`Steps`: each step ends with the
    marking sweep and settling) of `: 0 vec_new` from the empty store is matched
    by its lowering `[new 0, drop 0, off 0]`, with no block left live, and no
    condition left to the caller (`steps_low_noVar`). -/
theorem straight_witness_swept (P : Prog) (t : Ty) :
    let m0 : Mem := ⟨fun _ => false, 0, 1, fun _ => none, fun _ => none, fun _ => none,
      fun _ => false⟩
    ∃ m2 fr' live' ownMap',
      Steps P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) ∧
      runOpsC (SL.letNew 0 t .skip).low D.Fr.init [] = some (fr', live') ∧
      FrameRel [0] m2 fr' live' ownMap' ∧ live' = [] := by
  intro m0
  let m1 : Mem := ({ m0 with alloc := A2.upd (A2.upd m0.alloc 0 true) 1 true, nid := 2 }).set 0
    ⟨true, some (.node t 0 1 [])⟩
  let m2 : Mem := { m1 with alloc := A2.upd (A2.upd m1.alloc 0 false) 1 false }.remove 0
  have hnb1 : NoBlk m1 := fun _ => rfl
  have hnb2 : NoBlk m2 := fun _ => rfl
  have hno : ∀ {m : Mem}, NoBlk m → ¬ Orphan m := fun hnb ⟨k, _, _, _, _, hk⟩ => by
    rw [hnb k] at hk; cases hk
  have hfree : A2.Frees m1.alloc (.node t 0 1 [])
      (A2.upd (A2.upd m1.alloc 0 false) 1 false) :=
    .node (by simp [m1, m0, Mem.set, A2.upd]) (by simp [m1, m0, Mem.set, A2.upd]) .nil
  have h2 : Steps P m1 (Stmt.scope 0 .skip) (.ok m2.sweepD .skip) := by
    refine .step (.scopeSkip rfl (.owned hfree)) (.done ?_) .refl
    rw [sweepD_of_noBlk hnb2]; exact hno hnb2
  have hrun : Steps P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) := by
    have h1 : Steps P m0 (SL.letNew 0 t .skip).stmt (.ok m2.sweepD .skip) := by
      refine .step (.letv rfl .new) (.done ?_) ?_
      · rw [sweepD_of_noBlk hnb1]; exact hno hnb1
      · rw [sweepD_of_noBlk hnb1]; exact h2
    rwa [sweepD_of_noBlk hnb2] at h1
  obtain ⟨fr', live', ow', hops, hr'⟩ :=
    steps_low_noVar (SL.letNew 0 t .skip) hrun (fun _ => rfl) trivial
      (by simp [SL.vars]) (frameRel_empty [0] 1)
  refine ⟨m2, fr', live', ow', hrun, hops, hr', ?_⟩
  cases hl : live' with
  | nil => rfl
  | cons b bs =>
    obtain ⟨x, hx, v, hxv, _⟩ := hr'.held b (by simp [hl])
    simp at hx
    subst hx
    simp [m2, Mem.remove, A2.upd] at hxv

end D.Tie
