module

public import D.Sim
public import A2.Soundness

@[expose] public section

/-!
# D7: the simulation of a straight-line body (AGORA-1100, step 2c-i)

A straight-line A2 body (`skip`, `seq`, `letv` of a fresh vector, of an
expression or of a variable, and the run-time `scope` a `letv` opens) lowers to
one list of D operations, `low`. One A2 step consumes a prefix of it: a step
from `s` to `s'` runs operations `ops` with `low s = ops ++ low s'`, from a
frame related to the store before into one related to the store after
(`step_low`). A `.var` binding is lowered as `copy x y; off y` whichever
branch the run takes: a move hands the block over (`tie_letv_move`), a copy
copies a clear flag (`tie_letv_copy`). A whole run that ends runs the whole lowering, without the
sweep (`steps0_low`) and with it (`steps_low`, `A2.Steps`: each step's
marking sweep keeps the relation on a store in order, `frameRel_sweepD`).
-/

namespace D.Tie

open A2

/-- The D value of a slot whose flag is clear is not part of the relation:
    any value the frame has made may stand there. -/
theorem frameRel_setVal {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) {x : Var} (hxS : x ∈ S)
    (hf : fr.flg x = false) {v' : Option Nat} (hv : ∀ b, v' = some b → b < fr.next) :
    FrameRel S m ⟨D.upd fr.val x v', fr.flg, fr.next⟩ live ownMap where
  nodup := hr.nodup
  liveMade := hr.liveMade
  valMade := fun s b h => by
    dsimp only [D.upd] at h; split at h
    · exact hv b h
    · exact hr.valMade s b h
  outside := fun y hy => by
    have hne : y ≠ x := fun e => hy (e ▸ hxS)
    exact ⟨by simp [D.upd, hne, (hr.outside y hy).1], (hr.outside y hy).2⟩
  addrLive := hr.addrLive
  addrDisj := hr.addrDisj
  ownIff := fun y hyS => by
    have hy := hr.ownIff y hyS
    by_cases hyx : y = x
    · subst hyx
      revert hy
      split
      · rintro (⟨hv0, hfy⟩ | ⟨b, -, -, hfy, -⟩)
        · exact .inl ⟨hv0, hfy⟩
        · simp [hf] at hfy
      · intro h; exact h
    · revert hy
      split
      · rintro (⟨hv0, hfy⟩ | ⟨b, hb, hvy, hfy, hids⟩)
        · exact .inl ⟨hv0, hfy⟩
        · exact .inr ⟨b, hb, by simp [D.upd, hyx, hvy], hfy, hids⟩
      · intro h; exact h
  held := fun b hb => by
    obtain ⟨y, hyS, w, hmy, hvy, hfy, hids⟩ := hr.held b hb
    have hyx : y ≠ x := fun e => by subst e; simp [hf] at hfy
    exact ⟨y, hyS, w, hmy, by simp [D.upd, hyx, hvy], hfy, hids⟩
  uniqOwner := fun y z b hyS hzS hb hvy hfy hvz hfz => by
    have hyx : y ≠ x := fun e => by subst e; simp [hf] at hfy
    have hzx : z ≠ x := fun e => by subst e; simp [hf] at hfz
    simp only [D.upd, hyx, hzx, ↓reduceIte] at hvy hvz
    exact hr.uniqOwner y z b hyS hzS hb hvy hfy hvz hfz

/-- **A copy**: `letv x (.var y)` of a value `y` holds without owning it
    (`EvalR.copy`) matches the same `[copy x y, off y]` as a move: the flag it
    copies is clear, so `x` owns nothing, and `y`'s stays clear. -/
theorem tie_letv_copy {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x y : Var} (hxS : x ∈ S) (hyS : y ∈ S) (hne : x ≠ y)
    (hnone : m.st x = none) {v : Val} (hyv : m.st y = some ⟨false, some v⟩) :
    ∃ fr' live',
      runOpsC [.copy x y, .off y] fr live = some (fr', live') ∧ live' = live ∧
      FrameRel S (m.set x ⟨false, some v⟩) fr' live' ownMap := by
  have hfy : fr.flg y = false := by
    have := hr.ownIff y hyS; rw [hyv] at this; exact this
  obtain ⟨fr1, live1, hst, hr1⟩ := tie_letv_unowned hr hxS hnone v
  simp only [D.stepC] at hst
  obtain ⟨rfl, rfl⟩ := Option.some.inj hst |> Prod.mk.inj
  have hr2 := frameRel_setVal hr1 hxS (by simp [D.upd]) (v' := fr.val y)
    (fun b hb => hr.valMade y b hb)
  refine ⟨_, _, rfl, rfl, ?_⟩
  have hval : D.upd fr.val x (fr.val y) = D.upd (D.upd fr.val x none) x (fr.val y) := by
    funext z; simp [D.upd]; split <;> rfl
  have hflg : D.upd (D.upd fr.flg x (fr.flg y)) y false = D.upd fr.flg x false := by
    funext z
    by_cases hzy : z = y
    · subst hzy; simp [D.upd, Ne.symm hne, hfy]
    · by_cases hzx : z = x
      · subst hzx; simp [D.upd, hzy, hfy]
      · simp [D.upd, hzx, hzy]
  rw [hval, hflg]
  exact hr2


/-- The straight-line fragment. -/
inductive SL where
  | skip
  | seq (a b : SL)
  | letNew (x : Var) (t : Ty) (body : SL)
  | letExpr (x : Var) (e : Expr) (body : SL)
  | letVar (x y : Var) (body : SL)
  | scope (x : Var) (body : SL)

/-- The A2 statement a fragment stands for. -/
def SL.stmt : SL → Stmt
  | .skip => .skip
  | .seq a b => .seq a.stmt b.stmt
  | .letNew x t s => .letv x (.new t) s.stmt
  | .letExpr x e s => .letv x (.expr e) s.stmt
  | .letVar x y s => .letv x (.var y) s.stmt
  | .scope x s => .scope x s.stmt

/-- Its D operations, in the order the A2 run performs them. -/
def SL.low : SL → List D.Op
  | .skip => []
  | .seq a b => a.low ++ b.low
  | .letNew x _ s => .new x :: (s.low ++ [.drop x, .off x])
  | .letExpr x _ s => .put x :: (s.low ++ [.drop x, .off x])
  | .letVar x y s => .copy x y :: .off y :: (s.low ++ [.drop x, .off x])
  | .scope x s => s.low ++ [.drop x, .off x]

/-- The variables a fragment names. -/
def SL.vars : SL → List Var
  | .skip => []
  | .seq a b => a.vars ++ b.vars
  | .letNew x _ s => x :: s.vars
  | .letExpr x _ s => x :: s.vars
  | .letVar x y s => x :: y :: s.vars
  | .scope x s => x :: s.vars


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
      Step P m s.stmt (.ok m' s') → (∀ x ∈ s.vars, x ∈ S) → ¬ Orphan m →
      FrameRel S m fr live ownMap →
      ∃ s2 : SL, s2.stmt = s' ∧ (∀ x ∈ s2.vars, x ∈ S) ∧
        ∃ ops fr' live' ownMap', s.low = ops ++ s2.low ∧
          runOpsC ops fr live = some (fr', live') ∧ FrameRel S m' fr' live' ownMap'
  | .skip, _, _, _, _, _, _, h, _, hnd, _ => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
  | .seq a b, m, m', s', fr, live, ownMap, h, hS, hnd, hr => by
    have hSa : ∀ x ∈ a.vars, x ∈ S := fun x hx => hS x (by simp [SL.vars, hx])
    have hSb : ∀ x ∈ b.vars, x ∈ S := fun x hx => hS x (by simp [SL.vars, hx])
    simp only [SL.stmt] at h
    generalize hA : a.stmt = A at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | seqSkip =>
      obtain rfl := SL.stmt_skip hA
      exact ⟨b, rfl, hSb, [], fr, live, ownMap, by simp [SL.low], rfl, hr⟩
    | seqL ha' =>
      subst hA
      obtain ⟨a2, rfl, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := step_low a ha' hSa hnd hr
      refine ⟨.seq a2 b, rfl, ?_, ops, fr', live', ow', ?_, hrun, hr'⟩
      · intro x hx
        simp only [SL.vars, List.mem_append] at hx
        exact hx.elim (hS2 x) (hSb x)
      · simp [SL.low, hlow]
  | .letNew x t body, m, m', s', fr, live, ownMap, h, hS, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | letv hnone hev =>
      cases hev with
      | new hes =>
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_new hr hx hnone t hes
      refine ⟨.scope x body, rfl, fun y hy => hS y (by simpa [SL.vars] using hy),
        [.new x], fr', live', _, by simp [SL.low], by rw [runOpsC_one]; exact hst, hr'⟩
  | .letExpr x e body, m, m', s', fr, live, ownMap, h, hS, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | letv hnone hev =>
      cases hev
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr hx hnone _
      refine ⟨.scope x body, rfl, fun y hy => hS y (by simpa [SL.vars] using hy),
        [.put x], fr', live', ownMap, by simp [SL.low], by rw [runOpsC_one]; exact hst, hr'⟩
  | .letVar x y body, m, m', s', fr, live, ownMap, h, hS, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    have hy : y ∈ S := hS y (by simp [SL.vars])
    have hSc : ∀ z ∈ (SL.scope x body).vars, z ∈ S := fun z hz => hS z (by
      simp only [SL.vars, List.mem_cons] at hz ⊢
      rcases hz with h | h
      · exact Or.inl h
      · exact Or.inr (Or.inr h))
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | letv hnone hev =>
      cases hev with
      | moveOwn hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_move hr hx hy hne hnone hyv
        exact ⟨.scope x body, rfl, hSc, [.copy x y, .off y], fr', live', ownMap,
          by simp [SL.low], hrun, hr'⟩
      | copy hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_copy hr hx hy hne hnone hyv
        exact ⟨.scope x body, rfl, hSc, [.copy x y, .off y], fr', live', ownMap,
          by simp [SL.low], hrun, hr'⟩
  | .scope x body, m, m', s', fr, live, ownMap, h, hS, hnd, hr => by
    have hx : x ∈ S := hS x (by simp [SL.vars])
    have hSb : ∀ z ∈ body.vars, z ∈ S := fun z hz => hS z (by simp [SL.vars, hz])
    simp only [SL.stmt] at h
    generalize hB : body.stmt = B at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | scopeSkip hst hd =>
      obtain rfl := SL.stmt_skip hB
      obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr hx hst hd
      exact ⟨.skip, rfl, by simp [SL.vars], [.drop x, .off x], fr', live', ownMap,
        by simp [SL.low], hrun, hr'⟩
    | scopeIn hb =>
      subst hB
      obtain ⟨b2, rfl, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := step_low body hb hSb hnd hr
      refine ⟨.scope x b2, rfl, ?_, ops, fr', live', ow', by simp [SL.low, hlow], hrun, hr'⟩
      intro z hz
      simp only [SL.vars, List.mem_cons] at hz
      exact hz.elim (fun e => e ▸ hx) (hS2 z)

/-- A whole run of a straight-line body that ends (`Steps0`, the steps
    themselves, without the sweep each step of `Steps` ends with) runs its
    whole lowering, from a related frame into a related frame. `I` is an
    invariant of the run the caller provides, kept by each step, that says no
    orphan waits (A2's `reap` step, which runs a destructor, outside the
    fragment). -/
theorem steps0_low {P : Prog} {S : List Var} (I : Mem → SL → Prop)
    (hI : ∀ m s, I m s → ¬ Orphan m)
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
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      step_low s hst hS (hI _ _ hIs) hr
    obtain ⟨fr', live', ow', hrun2, hr'⟩ :=
      ih hR s2 rfl (hpres _ _ _ _ hIs hst) hS2 hr1
    refine ⟨fr', live', ow', ?_, hr'⟩
    rw [hlow, runOpsC_append, hrun]
    exact hrun2
  | panic => cases hR

/-- No block at all: an `Arc`, a lock or a destructor value's block. -/
def NoBlk (m : Mem) : Prop := ∀ k, m.blk k = none

theorem NoBlk.noOrphan {m : Mem} (h : NoBlk m) : ¬ Orphan m := fun ⟨k, _, _, _, _, hk⟩ => by
  rw [h k] at hk; cases hk

/-- A step of the fragment leaves the blocks as they are. -/
theorem step_blk {P : Prog} :
    ∀ (s : SL) {m m' : Mem} {t : Stmt}, Step P m s.stmt (.ok m' t) → ¬ Orphan m →
      m'.blk = m.blk
  | .skip, _, _, _, h, hnd => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
  | .seq a b, m, m', t, h, hnd => by
    simp only [SL.stmt] at h
    generalize hA : a.stmt = A at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | seqSkip => rfl
    | seqL ha' => subst hA; exact step_blk a ha' hnd
  | .letNew _ _ _, m, m', t, h, hnd => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | letv _ hev => cases hev; rfl
  | .letExpr _ _ _, m, m', t, h, hnd => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | letv _ hev => cases hev; rfl
  | .letVar _ _ _, m, m', t, h, hnd => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | letv _ hev => cases hev <;> rfl
  | .scope x body, m, m', t, h, hnd => by
    simp only [SL.stmt] at h
    generalize hB : body.stmt = B at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hnd
    | scopeSkip _ _ => rfl
    | scopeIn hb => subst hB; exact step_blk body hb hnd

/-- `steps0_low` from a store with no block: every step keeps it so
    (`step_blk`), so no run invariant is left to the caller. -/
theorem steps0_low_noBlk {P : Prog} {S : List Var} {m m' : Mem} (s : SL)
    (h : Steps0 P m s.stmt (.ok m' .skip)) (hnb : NoBlk m)
    (hS : ∀ x ∈ s.vars, x ∈ S) {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hr : FrameRel S m fr live ownMap) :
    ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' :=
  steps0_low (fun m _ => NoBlk m) (fun _ _ h => h.noOrphan)
    (fun _ s _ _ hI hst k => by rw [step_blk s hst hI.noOrphan]; exact hI k) h s rfl hnb hS hr

/-- **With the sweep**: a whole run of `A2.Steps` (each step ends with the
    marking sweep and the settling of orphans) of a straight-line body runs its
    whole lowering between related frames. The invariant `I` the caller
    provides says no orphan waits; after each step the sweep
    keeps the relation (on a store in order, `frameRel_sweepD`; on one with no
    block, the sweep changes nothing, `sweepD_of_noBlk`), and the swept store
    keeps `I`, so settling changes nothing (`settle_of_noOrphan`). -/
theorem steps_low {P : Prog} {S : List Var} (I : Mem → SL → Prop)
    (hI : ∀ m s, I m s → ¬ Orphan m)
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
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      step_low s hst hS (hI _ _ hIs) hr
    obtain ⟨hsw, hI2⟩ := hpres _ _ _ _ hIs hst
    have hno : ¬ Orphan _ := hI _ _ hI2
    obtain ⟨rfl, rfl⟩ := settle_of_noOrphan hset hno
    obtain ⟨fr', live', ow', hrun2, hr'⟩ := ih hR s2 rfl hI2 hS2 (hsw hr1)
    refine ⟨fr', live', ow', ?_, hr'⟩
    rw [hlow, runOpsC_append, hrun]
    exact hrun2
  | panic => cases hR

/-- `steps_low` where every store after a step is in order (`HeapOK`). -/
theorem steps_low_heap {P : Prog} {S : List Var} (I : Mem → SL → Prop)
    (hI : ∀ m s, I m s → ¬ Orphan m)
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

/-- **A straight-line body, from a store with no block, with the sweep**: its
    whole lowering runs between related frames, with no run invariant left to
    the caller. Every step keeps the blocks as they are (`step_blk`), so there is
    never a block, the sweep changes nothing and no orphan waits. -/
theorem steps_low_noBlk {P : Prog} {S : List Var} {m m' : Mem} (s : SL)
    (h : Steps P m s.stmt (.ok m' .skip)) (hnb : NoBlk m)
    (hS : ∀ x ∈ s.vars, x ∈ S) {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hr : FrameRel S m fr live ownMap) :
    ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' := by
  refine steps_low (fun m _ => NoBlk m) (fun _ _ h => h.noOrphan) ?_ h s rfl hnb hS hr
  intro m s m' s2 hI hst
  have hnb' : NoBlk m' := fun k => by rw [step_blk s hst hI.noOrphan]; exact hI k
  rw [sweepD_of_noBlk hnb']
  exact ⟨fun hr => hr, hnb'⟩

/-! ## A well-typed body -/

/-- An `A2.Steps` run whose settling reaps nothing: no step leaves an orphan
    for the sweep, so no destructor runs (a destructor's run is a call, step
    2c-iii). -/
inductive StepsNR (P : Prog) : Mem → Stmt → Mem → Stmt → Prop
  | refl {m : Mem} {s : Stmt} : StepsNR P m s m s
  | step {m m' m'' : Mem} {s s' s'' : Stmt} :
      Step P m s (.ok m' s') → ¬ Orphan m'.sweepD → StepsNR P m'.sweepD s' m'' s'' →
      StepsNR P m s m'' s''

theorem StepsNR.steps {P : Prog} {m m' : Mem} {s s' : Stmt} (h : StepsNR P m s m' s') :
    Steps P m s (.ok m' s') := by
  induction h with
  | refl => exact .refl
  | step hst hno _ ih => exact .step hst (.done hno) ih

/-- **A well-typed straight-line body**: a run that reaps nothing, from a
    configuration A2's invariant holds of (`A2.Inv`, as every run from the
    empty store keeps, `A2.reach_ok`), runs its whole lowering between related
    frames. The stores the sweep sees are in order because A2's preservation
    says so (`A2.preservation`, `Inv.heap`); no other run invariant is asked. -/
theorem stepsNR_low_typed {P : Prog} {S : List Var} (hP : ProgOK P) (hPc : ProgCodes P) :
    ∀ {m m' : Mem} {t t' : Stmt}, StepsNR P m t m' t' → t' = .skip →
    ∀ (s : SL) {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx}, s.stmt = t →
      StmtT P ξ Γ F t Δ → MemCodes P m → t.codesOK P → A2.Inv m Γ F t → A2.Closed Γ t →
      A2.HZ m Γ t →
      ¬ Orphan m → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat},
      FrameRel S m fr live ownMap →
      ∃ fr' live' ownMap', runOpsC s.low fr live = some (fr', live') ∧
        FrameRel S m' fr' live' ownMap' := by
  intro m m' t t' h
  induction h with
  | refl =>
    intro ht' s _ _ _ _ hs _ _ _ _ _ _ _ _ fr live ownMap hr
    subst ht'
    obtain rfl := SL.stmt_skip hs
    exact ⟨fr, live, ownMap, rfl, hr⟩
  | step hst hno' _ ih =>
    intro ht' s ξ Γ F Δ hs ht hcd hsc hi hc hz hno hS fr live ownMap hr
    subst hs
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      step_low s hst hS hno hr
    obtain ⟨_, _, hi1, _, _⟩ := A2.preservation hP ht hcd hi hst hz
    obtain ⟨Γ'', ht'', hi'', hc'', hcd'', hsc'', hz''⟩ :=
      A2.reach_ok hP hPc ht hcd hsc hi hc hz (.step hst (.done hno') .refl)
    obtain ⟨fr', live', ow', hrun2, hr'⟩ :=
      ih ht' s2 rfl ht'' hcd'' hsc'' hi'' hc'' hz'' hno' hS2 (frameRel_sweepD hr1 hi1.heap)
    refine ⟨fr', live', ow', ?_, hr'⟩
    rw [hlow, runOpsC_append, hrun]
    exact hrun2

/-- A witness that the theorems are not vacuous: A2 runs `: 0 vec_new` to its
    end (the binding, then the scope's release) from the empty store, without
    the sweep and with it, and its lowering `[new 0, drop 0, off 0]` runs from
    `D.Fr.init` into a frame related to the store each run ends in, with no
    block left live. -/
theorem straight_witness (P : Prog) (t : Ty) :
    let m0 : Mem := ⟨fun _ => false, 0, 1, fun _ => none, fun _ => none, fun _ => none,
      fun _ => false⟩
    (SL.letNew 0 t .skip).low = [.new 0, .drop 0, .off 0] ∧
    ∃ m2 fr' live' ownMap',
      Steps0 P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) ∧
      Steps P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) ∧
      runOpsC [.new 0, .drop 0, .off 0] D.Fr.init [] = some (fr', live') ∧
      FrameRel [0] m2 fr' live' ownMap' ∧ live' = [] := by
  intro m0
  refine ⟨rfl, ?_⟩
  let m1 : Mem := ({ m0 with alloc := A2.upd (A2.upd m0.alloc 0 true) 1 true, nid := 2 }).set 0
    ⟨true, some (.node t 0 1 [])⟩
  let m2 : Mem := { m1 with alloc := A2.upd (A2.upd m1.alloc 0 false) 1 false }.remove 0
  have hnb1 : NoBlk m1 := fun _ => rfl
  have hnb2 : NoBlk m2 := fun _ => rfl
  have hno : ∀ {m : Mem}, NoBlk m → ¬ Orphan m := fun hnb => hnb.noOrphan
  have hfree : A2.Frees m1.alloc (.node t 0 1 [])
      (A2.upd (A2.upd m1.alloc 0 false) 1 false) :=
    .node (by simp [m1, m0, Mem.set, A2.upd]) (by simp [m1, m0, Mem.set, A2.upd]) .nil
  have hrun0 : Steps0 P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) :=
    .step (.letv rfl (.new (Or.inl rfl))) (.step (.scopeSkip rfl (.owned hfree)) .refl)
  have h2 : Steps P m1 (Stmt.scope 0 .skip) (.ok m2.sweepD .skip) := by
    refine .step (.scopeSkip rfl (.owned hfree)) (.done ?_) .refl
    rw [sweepD_of_noBlk hnb2]; exact hno hnb2
  have hrun : Steps P m0 (SL.letNew 0 t .skip).stmt (.ok m2 .skip) := by
    have h1 : Steps P m0 (SL.letNew 0 t .skip).stmt (.ok m2.sweepD .skip) := by
      refine .step (.letv rfl (.new (Or.inl rfl))) (.done ?_) ?_
      · rw [sweepD_of_noBlk hnb1]; exact hno hnb1
      · rw [sweepD_of_noBlk hnb1]; exact h2
    rwa [sweepD_of_noBlk hnb2] at h1
  obtain ⟨fr', live', ow', hops, hr'⟩ :=
    steps_low_noBlk (SL.letNew 0 t .skip) hrun (fun _ => rfl)
      (by simp [SL.vars]) (frameRel_empty [0] 1)
  refine ⟨m2, fr', live', ow', hrun0, hrun, hops, hr', ?_⟩
  cases hl : live' with
  | nil => rfl
  | cons b bs =>
    obtain ⟨x, hx, v, hxv, _⟩ := hr'.held b (by simp [hl])
    simp at hx
    subst hx
    simp [m2, Mem.remove, A2.upd] at hxv

end D.Tie
