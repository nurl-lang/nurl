module

public import D.TieReg
public import A2.Invariant
public import A2.Sweep
public import A2.SweepD

@[expose] public section

/-!
# D5: toward the simulation of one frame (AGORA-1079, step 2)

`D.Tie` and `D.TieReg` relate one A2 step at a time to a fixed sequence of
the drop-path graph's operations (`FrameRel`, `FrameRelR`).  A2's run is
`Steps`: every step is followed by the marking sweep (`Mem.sweepD`) and the
reaping of its orphans (`Settle`); a panic no frame catches ends with
`Mem.sweep`.  The D frame runs no operation for a sweep, so the relation
has to survive it as it is.

It does, on a store whose heap is in order (`HeapOK`, which A2's soundness
keeps along every run): a sweep frees only addresses that the payload of a
block it removes owns (`Unreached`, `UnreachedD`), and no owned tree holds
an address a block's payload owns (`HeapOK.notPay`), so every address a
live D block stands for stays live.  The sweep leaves the slots as they are
(`Mem.sweep_st`, `Mem.sweepD_st`), so which variable owns which block does
not change.

- `frameRel_of_alloc_kept`: the relation holds of any store with the same
  slots and `nid` that keeps every live address no payload owns;
- `frameRel_sweepR` / `frameRel_sweepDR` (and `Mem.sweep`, `Mem.sweepD`):
  the two sweeps, from any roots;
- `frameRelR_sweep` / `frameRelR_sweepD`: the same for the relation with the
  extractor's register slots (`FrameRelR`), whose other parts name the D
  state alone;
- `settle_of_noOrphan`: with no orphan, settling changes nothing (a reap
  needs a `dead` block); so `frameRelR_step_end`: a relation one step's D
  operations leave holds at the end of that step of `Steps`, and
  `frameRelR_panic_end`: at the end of a run a panic ends;
- dead slots (a slot past its scope's end, whose `dropForce` leaves its flag
  set and its value naming the released block): `FrameRelD` is `FrameRelR`
  of the state with the dead slots wiped (`wipeSt`). An operation that names
  no dead slot steps the wiped state as it steps the frame (`stepJC_wipe`,
  `runJOps_wipe`), so every tie of `D.Tie` and `D.TieReg` chains on past a
  scope's end (`tie_dead_lift`), and the release at a scope's end itself
  leaves `FrameRelD` with the slot out of the variables and among the dead
  ones (`tie_dead_drop`), of the state the sequence returns, not one with
  its flag cleared by hand (`tie_reg_drop`).
-/

namespace D.Tie

open A2

/-- A store with the same slots and `nid` that keeps every live address no
    block's payload owns relates to the same frame. -/
theorem frameRel_of_alloc_kept {S : List Var} {m m' : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (hh : HeapOK m)
    (hst : m'.st = m.st) (hnid : m'.nid = m.nid)
    (ha : ∀ i, m.alloc i = true → ¬ PayAddr m i → m'.alloc i = true) :
    FrameRel S m' fr live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := h.valMade
  outside := h.outside
  addrLive := by
    intro b hb i hi
    obtain ⟨x, -, v, hx, -, -, hov⟩ := h.held b hb
    have hiv : i ∈ v.ids := hov ▸ hi
    obtain ⟨hai, hlt⟩ := h.addrLive b hb i hi
    exact ⟨ha i hai (hh.notPay hx hiv), hnid ▸ hlt⟩
  addrDisj := h.addrDisj
  ownIff := by
    intro x hx
    rw [hst]
    exact h.ownIff x hx
  held := by
    intro b hb
    obtain ⟨x, hxS, v, hx, hrest⟩ := h.held b hb
    exact ⟨x, hxS, v, hst ▸ hx, hrest⟩
  uniqOwner := h.uniqOwner

/-- The sweep (from any roots) keeps the relation. -/
theorem frameRel_sweepR {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (hh : HeapOK m)
    (R : Val → Prop) : FrameRel S (m.sweepR R) fr live ownMap :=
  frameRel_of_alloc_kept h hh rfl rfl fun _ ha hp =>
    sweepAlloc_true.mpr ⟨ha, fun ⟨k, bl, hk, _, hi⟩ => hp ⟨k, bl, hk, hi⟩⟩

/-- The marking sweep (from any roots) keeps the relation. -/
theorem frameRel_sweepDR {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (hh : HeapOK m)
    (R : Val → Prop) : FrameRel S (m.sweepDR R) fr live ownMap :=
  frameRel_of_alloc_kept h hh rfl rfl fun _ ha hp =>
    sweepAllocD_true.mpr ⟨ha, fun ⟨k, bl, hk, _, _, hi⟩ => hp ⟨k, bl, hk, hi⟩⟩

theorem frameRel_sweep {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (hh : HeapOK m) :
    FrameRel S m.sweep fr live ownMap :=
  frameRel_sweepR h hh m.vals

theorem frameRel_sweepD {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (hh : HeapOK m) :
    FrameRel S m.sweepD fr live ownMap :=
  frameRel_sweepDR h hh m.vals

/-- With the extractor's registers: the other parts of `FrameRelR` name the D
    state alone. -/
theorem frameRelR_of_rel {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) (hrel : FrameRel S m' (scrub R st.fr) st.live ownMap) :
    FrameRelR S R m' st ownMap :=
  ⟨h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup, hrel⟩

theorem frameRelR_sweep {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) (hh : HeapOK m) : FrameRelR S R m.sweep st ownMap :=
  frameRelR_of_rel h (frameRel_sweep h.rel hh)

theorem frameRelR_sweepD {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) (hh : HeapOK m) : FrameRelR S R m.sweepD st ownMap :=
  frameRelR_of_rel h (frameRel_sweepD h.rel hh)

/-- With no orphan to reap, settling changes nothing. -/
theorem settle_of_noOrphan {P : Prog} {m m2 : Mem} {s s2 : Stmt} (h : Settle P m s m2 s2)
    (hn : ¬ Orphan m) : m2 = m ∧ s2 = s := by
  cases h with
  | done _ => exact ⟨rfl, rfl⟩
  | reap _ hr _ =>
    obtain ⟨k, n, f, u, p, hk, -⟩ := hr
    exact absurd ⟨k, n, f, u, p, hk⟩ hn

/-- **One A2 step of `Steps`, end to end**: a relation the step's own D
    operations leave (`FrameRelR` of the store the step leaves) holds after
    the marking sweep that ends the step and the settling after it, when the
    sweep leaves no orphan (a function whose frame holds no destructor
    value's last share). -/
theorem frameRelR_step_end {P : Prog} {S R : List Var} {m1 m2 : Mem} {s1 s2 : Stmt}
    {st : D.JState} {ownMap : Nat → List Nat} (h : FrameRelR S R m1 st ownMap) (hh : HeapOK m1)
    (hset : Settle P m1.sweepD s1 m2 s2) (hn : ¬ Orphan m1.sweepD) :
    FrameRelR S R m2 st ownMap ∧ s2 = s1 := by
  obtain ⟨rfl, rfl⟩ := settle_of_noOrphan hset hn
  exact ⟨frameRelR_sweepD h hh, rfl⟩

/-- A panic that no frame catches ends the run with `Mem.sweep`
    (`Steps.panic`): the relation the panicking step's D operations leave
    holds of the store the run ends with. -/
theorem frameRelR_panic_end {S R : List Var} {m1 : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : FrameRelR S R m1 st ownMap) (hh : HeapOK m1) :
    FrameRelR S R m1.sweep st ownMap :=
  frameRelR_sweep h hh

/-! ## Dead slots: a slot past its scope's end

`tie_reg_drop` releases a slot's block at its scope's end with `dropForce`,
which leaves the slot's flag set and its value naming the released block.
Nothing names the slot again, but `FrameRelR` keeps it in `S`, where a set
flag must be a live owner's.  The slots past their scope's end are a set of
their own, `Dd`, which the relation sees wiped (no block, no flag,
`wipe`): an operation that names no dead slot steps the wiped state as it
steps the frame (`stepJC_wipe`, `runJOps_wipe`). -/

/-- The slots a `JOp` names. -/
def jopSlots : D.JOp → List D.Slot
  | .new s => [s]
  | .put s => [s]
  | .lent s => [s]
  | .clr s => [s]
  | .sink s => [s]
  | .copy d s => [d, s]
  | .off s => [s]
  | .drop s => [s]
  | .dropForce s => [s]
  | .read s => [s]
  | .jpush s f => [s, f]
  | .jforget s => [s]
  | .panicPt => []

/-- The frame with the slots `Dd` wiped: no block and no flag in them. -/
def wipe (Dd : List D.Slot) (fr : D.Fr) : D.Fr :=
  ⟨fun x => if x ∈ Dd then none else fr.val x, fun x => if x ∈ Dd then false else fr.flg x,
    fr.next⟩

/-- ... and the state with its frame wiped. -/
def wipeSt (Dd : List D.Slot) (st : D.JState) : D.JState :=
  ⟨wipe Dd st.fr, st.live, st.lentB, st.jr⟩

theorem upd_wipe {α : Type} (f : D.Slot → α) (dflt : α) {Dd : List D.Slot} {s : D.Slot}
    (hs : s ∉ Dd) (a : α) :
    D.upd (fun x => if x ∈ Dd then dflt else f x) s a =
      fun x => if x ∈ Dd then dflt else D.upd f s a x := by
  funext x
  by_cases hx : x ∈ Dd
  · have hxs : x ≠ s := fun e => hs (e ▸ hx)
    simp [D.upd, hx, hxs]
  · simp [D.upd, hx]

/-- A journal of live slots drains the wiped frame as it drains the frame. -/
theorem drainGo_wipe {Dd : List D.Slot} (fr : D.Fr) :
    ∀ (jr : List (D.Slot × D.Slot)) (live : List Nat), (∀ p ∈ jr, p.1 ∉ Dd ∧ p.2 ∉ Dd) →
      D.drainGo (wipe Dd fr) jr live = D.drainGo fr jr live
  | [], _, _ => rfl
  | (s, f) :: rest, live, h => by
    have h1 := h (s, f) (by simp)
    have hr : ∀ p ∈ rest, p.1 ∉ Dd ∧ p.2 ∉ Dd := fun p hp => h p (by simp [hp])
    simp only [D.drainGo, wipe, h1.1, h1.2, ite_false]
    cases fr.flg f with
    | false => simp only [Bool.false_eq_true, ite_false]; exact drainGo_wipe fr rest live hr
    | true =>
      simp only [ite_true]
      cases fr.val s with
      | none => rfl
      | some b =>
        simp only
        split
        · exact drainGo_wipe fr rest _ hr
        · rfl

/-- `upd` of a wiped flag, in the form `simp` leaves it. -/
theorem upd_wipe_flg (f : D.Slot → Bool) {Dd : List D.Slot} {s : D.Slot} (hs : s ∉ Dd) (a : Bool) :
    D.upd (fun x => !decide (x ∈ Dd) && f x) s a =
      fun x => !decide (x ∈ Dd) && D.upd f s a x := by
  funext x
  by_cases hx : x ∈ Dd
  · have hxs : x ≠ s := fun e => hs (e ▸ hx)
    simp [D.upd, hx, hxs]
  · simp [D.upd, hx]

/-- One operation that names no dead slot, from a state whose journal names
    none: the wipe commutes with it. -/
theorem stepJC_wipe {Dd : List D.Slot} (st : D.JState) (o : D.JOp)
    (ho : ∀ s ∈ jopSlots o, s ∉ Dd) (hjr : ∀ p ∈ st.jr, p.1 ∉ Dd ∧ p.2 ∉ Dd) :
    D.stepJC (wipeSt Dd st) o = (D.stepJC st o).map (wipeSt Dd) := by
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  cases o with
  | new s =>
    have hs := ho s (by simp [jopSlots])
    simp [D.stepJC, wipeSt, wipe, upd_wipe _ _ hs, upd_wipe_flg _ hs]
  | put s =>
    have hs := ho s (by simp [jopSlots])
    simp [D.stepJC, wipeSt, wipe, upd_wipe _ _ hs, upd_wipe_flg _ hs]
  | lent s =>
    have hs := ho s (by simp [jopSlots])
    simp [D.stepJC, wipeSt, wipe, upd_wipe _ _ hs, upd_wipe_flg _ hs]
  | clr s =>
    have hs := ho s (by simp [jopSlots])
    cases hf : flg s with
    | false => simp [D.stepJC, wipeSt, wipe, hs, hf]
    | true =>
      cases hv : val s with
      | none => simp [D.stepJC, wipeSt, wipe, hs, hf, hv]
      | some b =>
        by_cases hb : b ∈ live <;>
          simp [D.stepJC, wipeSt, wipe, hs, hf, hv, hb, upd_wipe_flg _ hs]
  | sink s =>
    have hs := ho s (by simp [jopSlots])
    cases hv : val s with
    | none => simp [D.stepJC, wipeSt, wipe, hs, hv]
    | some b => by_cases hb : b ∈ live <;> simp [D.stepJC, wipeSt, wipe, hs, hv, hb]
  | copy d s =>
    have hd := ho d (by simp [jopSlots])
    have hs := ho s (by simp [jopSlots])
    simp [D.stepJC, wipeSt, wipe, hs, upd_wipe _ _ hd, upd_wipe_flg _ hd]
  | off s =>
    have hs := ho s (by simp [jopSlots])
    simp [D.stepJC, wipeSt, wipe, upd_wipe_flg _ hs]
  | drop s =>
    have hs := ho s (by simp [jopSlots])
    cases hf : flg s with
    | false => simp [D.stepJC, wipeSt, wipe, hs, hf]
    | true =>
      cases hv : val s with
      | none => simp [D.stepJC, wipeSt, wipe, hs, hf, hv]
      | some b => by_cases hb : b ∈ live <;> simp [D.stepJC, wipeSt, wipe, hs, hf, hv, hb]
  | dropForce s =>
    have hs := ho s (by simp [jopSlots])
    cases hv : val s with
    | none => simp [D.stepJC, wipeSt, wipe, hs, hv]
    | some b => by_cases hb : b ∈ live <;> simp [D.stepJC, wipeSt, wipe, hs, hv, hb]
  | read s =>
    have hs := ho s (by simp [jopSlots])
    cases hv : val s with
    | none => simp [D.stepJC, wipeSt, wipe, hs, hv]
    | some b =>
      by_cases hb : (b ∈ live || b ∈ lentB) = true
      · simp only [D.stepJC, wipeSt, wipe, hs, hv, ite_false, hb, ite_true, Option.map_some]
      · simp only [D.stepJC, wipeSt, wipe, hs, hv, ite_false, hb, Bool.false_eq_true,
          Option.map_none]
  | jpush s f =>
    by_cases hj : jr.any (fun p => p.1 == s) = true
    · simp only [D.stepJC, wipeSt, hj, ite_true, Option.map_none]
    · simp only [D.stepJC, wipeSt, hj, Bool.false_eq_true, ite_false, Option.map_some]
  | jforget s => simp [D.stepJC, wipeSt]
  | panicPt =>
    have hd := drainGo_wipe ⟨val, flg, next⟩ jr live hjr
    by_cases hdj : D.drainJ ⟨val, flg, next⟩ jr live = true
    · have hdj' : D.drainJ (wipe Dd ⟨val, flg, next⟩) jr live = true := by
        unfold D.drainJ at hdj ⊢; rw [hd]; exact hdj
      simp only [D.stepJC, wipeSt, hdj, hdj', ite_true, Option.map_some]
    · have hdj' : ¬ D.drainJ (wipe Dd ⟨val, flg, next⟩) jr live = true := by
        unfold D.drainJ at hdj ⊢; rw [hd]; exact hdj
      simp only [D.stepJC, wipeSt, hdj, hdj', Bool.false_eq_true, ite_false, Option.map_none]

/-- A step keeps the journal within what it held and the slots the op names. -/
theorem stepJC_jr {st st' : D.JState} {o : D.JOp} (h : D.stepJC st o = some st') :
    ∀ p ∈ st'.jr, p ∈ st.jr ∨ (p.1 ∈ jopSlots o ∧ p.2 ∈ jopSlots o) := by
  obtain ⟨fr, live, lentB, jr⟩ := st
  intro p hp
  cases o <;> simp only [D.stepJC] at h <;> (repeat' split at h) <;>
    (try simp at h) <;> (try (subst h; simp_all [jopSlots]))
  all_goals (try (obtain rfl := Option.some.inj h; simp_all [jopSlots]))
  all_goals (rcases hp with rfl | hp
             · exact Or.inr (by simp)
             · exact Or.inl hp)

/-- A run of operations that name no dead slot: the wipe commutes with it. -/
theorem runJOps_wipe {Dd : List D.Slot} : ∀ (os : List D.JOp) (st : D.JState),
    (∀ o ∈ os, ∀ s ∈ jopSlots o, s ∉ Dd) → (∀ p ∈ st.jr, p.1 ∉ Dd ∧ p.2 ∉ Dd) →
    runJOps os (wipeSt Dd st) = (runJOps os st).map (wipeSt Dd)
  | [], _, _, _ => rfl
  | o :: os, st, ho, hjr => by
    simp only [runJOps]
    rw [stepJC_wipe st o (ho o (by simp)) hjr]
    cases hs : D.stepJC st o with
    | none => rfl
    | some st1 =>
      simp only [Option.map_some, Option.bind_some]
      refine runJOps_wipe os st1 (fun o' h => ho o' (by simp [h])) ?_
      intro p hp
      rcases stepJC_jr hs p hp with h | ⟨h1, h2⟩
      · exact hjr p h
      · exact ⟨ho o (by simp) _ h1, ho o (by simp) _ h2⟩

/-- A step leaves every slot it does not name holding what it held, and the
    fresh counter only grows. -/
theorem stepJC_keep {st st' : D.JState} {o : D.JOp} (h : D.stepJC st o = some st') :
    (∀ x, x ∉ jopSlots o → st'.fr.val x = st.fr.val x) ∧ st.fr.next ≤ st'.fr.next := by
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  cases o <;> simp only [D.stepJC] at h <;> (repeat' split at h) <;> (try simp at h) <;>
    (try (subst h; refine ⟨fun x hx => ?_, by simp⟩; simp_all [jopSlots, D.upd]))
  all_goals (try (obtain rfl := Option.some.inj h; refine ⟨fun x hx => ?_, by simp⟩; simp_all [jopSlots, D.upd]))

theorem runJOps_keep : ∀ {os : List D.JOp} {st st' : D.JState}, runJOps os st = some st' →
    (∀ x, (∀ o ∈ os, x ∉ jopSlots o) → st'.fr.val x = st.fr.val x) ∧ st.fr.next ≤ st'.fr.next
  | [], st, st', h => by simp only [runJOps, Option.some.injEq] at h; subst h; exact ⟨fun _ _ => rfl, Nat.le_refl _⟩
  | o :: os, st, st', h => by
    simp only [runJOps] at h
    cases hs : D.stepJC st o with
    | none => rw [hs] at h; cases h
    | some st1 =>
      rw [hs] at h
      obtain ⟨k1, n1⟩ := stepJC_keep hs
      obtain ⟨k2, n2⟩ := runJOps_keep h
      exact ⟨fun x hx => (k2 x (fun o' h' => hx o' (by simp [h']))).trans (k1 x (hx o (by simp))),
        Nat.le_trans n1 n2⟩

/-- **The relation with dead slots**: `FrameRelR` of the state with the dead
    slots `Dd` wiped; a dead slot is no variable and no register, and the
    block it still names was made before. -/
structure FrameRelD (S R Dd : List Var) (m : Mem) (st : D.JState) (ownMap : Nat → List Nat) :
    Prop where
  rel : FrameRelR S R m (wipeSt Dd st) ownMap
  deadOut : ∀ d ∈ Dd, d ∉ S ∧ d ∉ R
  deadMade : ∀ d ∈ Dd, ∀ b, st.fr.val d = some b → b < st.fr.next

/-- No dead slot yet: `FrameRelR` itself. -/
theorem frameRelD_nil {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) : FrameRelD S R [] m st ownMap where
  rel := by
    have : wipeSt [] st = st := by
      obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
      simp [wipeSt, wipe]
    rw [this]; exact h
  deadOut := fun _ h => by cases h
  deadMade := fun _ h => by cases h

/-- The journal names live variables only, never a dead slot. -/
theorem FrameRelD.jr_live {S R Dd : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : FrameRelD S R Dd m st ownMap) :
    ∀ p ∈ st.jr, p.1 ∉ Dd ∧ p.2 ∉ Dd := by
  intro p hp
  obtain ⟨h2, h1⟩ := h.rel.jrIn p hp
  have hn : p.1 ∉ Dd := fun hd => (h.deadOut _ hd).1 h1
  exact ⟨hn, h2 ▸ hn⟩

/-- **Every tie past a scope's end**: a run that names no dead slot and keeps
    `FrameRelR` of the wiped state keeps `FrameRelD` of the state itself. -/
theorem tie_dead_lift {S R Dd : List Var} {m m' : Mem} {st : D.JState}
    {ownMap ownMap' : Nat → List Nat} (h : FrameRelD S R Dd m st ownMap) {os : List D.JOp}
    (ho : ∀ o ∈ os, ∀ s ∈ jopSlots o, s ∉ Dd) {st1 : D.JState}
    (hrun : runJOps os (wipeSt Dd st) = some st1) (hrel : FrameRelR S R m' st1 ownMap') :
    ∃ st2, runJOps os st = some st2 ∧ wipeSt Dd st2 = st1 ∧ FrameRelD S R Dd m' st2 ownMap' := by
  rw [runJOps_wipe os st ho h.jr_live] at hrun
  cases hr : runJOps os st with
  | none => rw [hr] at hrun; cases hrun
  | some st2 =>
    rw [hr] at hrun
    simp only [Option.map_some, Option.some.injEq] at hrun
    obtain ⟨keep, nx⟩ := runJOps_keep hr
    refine ⟨st2, rfl, hrun, hrun ▸ hrel, h.deadOut, fun d hd b hb => ?_⟩
    have := keep d (fun o hoo hdo => ho o hoo d hdo hd)
    rw [this] at hb
    exact Nat.lt_of_lt_of_le (h.deadMade d hd b hb) nx

/-- A slot whose flag is off and that the journal does not name leaves the
    relation: the frame without its block is related with `S` without it. -/
theorem frameRel_forget {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} {s : Var} (h : FrameRel S m fr live ownMap)
    (hfs : fr.flg s = false) :
    FrameRel (S.filter (· ≠ s)) m ⟨D.upd fr.val s none, fr.flg, fr.next⟩ live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := by
    intro x b hx
    by_cases hxs : x = s
    · subst hxs; simp [D.upd] at hx
    · simp only [D.upd, hxs, ite_false] at hx; exact h.valMade x b hx
  outside := by
    intro x hx
    by_cases hxs : x = s
    · subst hxs; exact ⟨by simp [D.upd], hfs⟩
    · have hxS : x ∉ S := fun h' => hx (List.mem_filter.mpr ⟨h', by simpa using hxs⟩)
      have := h.outside x hxS
      exact ⟨by simp only [D.upd, hxs, ite_false]; exact this.1, this.2⟩
  addrLive := h.addrLive
  addrDisj := h.addrDisj
  ownIff := by
    intro x hx
    have hxS := (List.mem_filter.mp hx).1
    have hxs : x ≠ s := by simpa using (List.mem_filter.mp hx).2
    have := h.ownIff x hxS
    simpa only [D.upd, hxs, ite_false] using this
  held := by
    intro b hb
    obtain ⟨x, hxS, v, hx, hv, hf, ho⟩ := h.held b hb
    have hxs : x ≠ s := fun e => by subst e; rw [hfs] at hf; cases hf
    exact ⟨x, List.mem_filter.mpr ⟨hxS, by simpa using hxs⟩, v, hx,
      by simp only [D.upd, hxs, ite_false]; exact hv, hf, ho⟩
  uniqOwner := by
    intro x y b hx hy hb hvx hfx hvy hfy
    have hxs : x ≠ s := fun e => by subst e; simp only at hfx; rw [hfs] at hfx; cases hfx
    have hys : y ≠ s := fun e => by subst e; simp only at hfy; rw [hfs] at hfy; cases hfy
    simp only [D.upd, hxs, hys, ite_false] at hvx hvy
    exact h.uniqOwner x y b (List.mem_filter.mp hx).1 (List.mem_filter.mp hy).1 hb hvx hfx hvy hfy

theorem frameRelR_forget {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    {s : Var} (h : FrameRelR S R m st ownMap) (hsS : s ∈ S) (hfs : st.fr.flg s = false)
    (hjs : ∀ p ∈ st.jr, p.1 ≠ s) :
    FrameRelR (S.filter (· ≠ s)) R m
      ⟨⟨D.upd st.fr.val s none, st.fr.flg, st.fr.next⟩, st.live, st.lentB, st.jr⟩ ownMap := by
  have hsR : s ∉ R := fun hr => h.disj s hr hsS
  have hscr : scrub R ⟨D.upd st.fr.val s none, st.fr.flg, st.fr.next⟩ =
      ⟨D.upd (scrub R st.fr).val s none, (scrub R st.fr).flg, (scrub R st.fr).next⟩ := by
    simp only [scrub, D.Fr.mk.injEq, and_true]
    funext x
    by_cases hxs : x = s
    · subst hxs; simp [D.upd, hsR]
    · simp [D.upd, hxs]
  refine ⟨fun r hr hrS => h.disj r hr (List.mem_filter.mp hrS).1, h.regFlg, ?_, h.lentMade,
    ?_, h.jrNodup, ?_⟩
  · intro r hr b hb
    have hrs : r ≠ s := fun e => hsR (e ▸ hr)
    simp only [D.upd, hrs, ite_false] at hb
    exact h.regMade r hr b hb
  · intro p hp
    obtain ⟨h2, h1⟩ := h.jrIn p hp
    exact ⟨h2, List.mem_filter.mpr ⟨h1, by simpa using hjs p hp⟩⟩
  · rw [hscr]
    exact frameRel_forget h.rel (by simpa [scrub] using hfs)

/-- A step that is no `jpush` adds nothing to the journal. -/
theorem stepJC_jr_sub {st st' : D.JState} {o : D.JOp} (h : D.stepJC st o = some st')
    (hno : ∀ x y, o ≠ .jpush x y) : ∀ p ∈ st'.jr, p ∈ st.jr := by
  obtain ⟨fr, live, lentB, jr⟩ := st
  intro p hp
  cases o <;> simp only [D.stepJC] at h <;> (repeat' split at h) <;> (try simp at h) <;>
    (try (subst h; simp_all))
  all_goals (try (obtain rfl := Option.some.inj h; simp_all))
  all_goals exact absurd rfl (hno _ _)

theorem runJOps_jr_sub : ∀ {os : List D.JOp} {st st' : D.JState}, runJOps os st = some st' →
    (∀ o ∈ os, ∀ x y, o ≠ .jpush x y) → ∀ p ∈ st'.jr, p ∈ st.jr
  | [], st, st', h, _ => by simp only [runJOps, Option.some.injEq] at h; subst h; exact fun _ h => h
  | o :: os, st, st', h, hno => by
    simp only [runJOps] at h
    cases hs : D.stepJC st o with
    | none => rw [hs] at h; cases h
    | some st1 =>
      rw [hs] at h
      intro p hp
      exact stepJC_jr_sub hs (hno o (by simp)) p
        (runJOps_jr_sub h (fun o' h' => hno o' (by simp [h'])) p hp)

/-- **The release at a scope's end, and the slot dead after it**
    (`read s; copy r s; read r; dropForce s; off r`, `tie_reg_drop`): from
    `FrameRelD`, the sequence runs on the frame itself, releases exactly the
    block `s` holds, whose addresses are the ones A2's `DropSlot` frees, and
    leaves a state related to A2's store with `s` dropped by `FrameRelD`
    with `s` out of the variables and among the dead slots, so the next tie
    chains on from the state the sequence returns.  `s` must be out of the
    journal (its registration forgotten before its scope ends). -/
theorem tie_dead_drop {S R Dd : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelD S R Dd m st ownMap) {s r : Var} (hsS : s ∈ S) (hrR : r ∈ R) {v : Val}
    {a' : Nat → Bool} (hst : m.st s = some ⟨true, some v⟩) (hfs : st.fr.flg s = true)
    (hf : A2.Frees m.alloc v a')
    (hjs : ∀ p ∈ st.jr, p.1 ≠ s) :
    ∃ st2 b, b ∈ st.live ∧ st.fr.val s = some b ∧ ownMap b = v.ids ∧
      a' = clearIds m.alloc (ownMap b) ∧
      runJOps [.read s, .copy r s, .read r, .dropForce s, .off r] st = some st2 ∧
      st2.live = st.live.erase b ∧
      FrameRelD (S.filter (· ≠ s)) R (s :: Dd) ({ m with alloc := a' }.remove s) st2 ownMap := by
  have hsD : s ∉ Dd := fun hd => (h.deadOut s hd).1 hsS
  have hrD : r ∉ Dd := fun hd => (h.deadOut r hd).2 hrR
  have hsR : s ∉ R := fun hr => h.rel.disj s hr hsS
  have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
  have hfs' : (wipeSt Dd st).fr.flg s = true := by simpa [wipeSt, wipe, hsD] using hfs
  obtain ⟨st', b, hbL, hvs, hob, ha, hrun, hlive, hrel⟩ := tie_reg_drop h.rel hsS hrR hst hfs' hf
  have ho : ∀ o ∈ [D.JOp.read s, .copy r s, .read r, .dropForce s, .off r],
      ∀ x ∈ jopSlots o, x ∉ Dd := by
    intro o ho x hx
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
    rcases ho with rfl | rfl | rfl | rfl | rfl <;> simp [jopSlots] at hx <;>
      (try rcases hx with rfl | rfl) <;> (try subst hx) <;> assumption
  rw [runJOps_wipe _ st ho h.jr_live] at hrun
  cases hr : runJOps [.read s, .copy r s, .read r, .dropForce s, .off r] st with
  | none => rw [hr] at hrun; cases hrun
  | some st2 =>
    rw [hr] at hrun
    simp only [Option.map_some, Option.some.injEq] at hrun
    subst hrun
    have hvs' : st.fr.val s = some b := by simpa [wipeSt, wipe, hsD] using hvs
    have hjr2 : ∀ p ∈ st2.jr, p ∈ st.jr := by
      refine runJOps_jr_sub hr ?_
      intro o ho x y
      simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
      rcases ho with rfl | rfl | rfl | rfl | rfl <;> simp
    obtain ⟨keep, nx⟩ := runJOps_keep hr
    refine ⟨st2, b, by simpa [wipeSt] using hbL, hvs', hob, ha, rfl, by simpa [wipeSt] using hlive, ?_⟩
    have hforget := frameRelR_forget hrel hsS (by simp [D.upd])
      (fun p hp => hjs p (hjr2 p (by simpa [wipeSt] using hp)))
    have heq : wipeSt (s :: Dd) st2 =
        ⟨⟨D.upd (wipeSt Dd st2).fr.val s none, D.upd (wipeSt Dd st2).fr.flg s false,
          (wipeSt Dd st2).fr.next⟩, (wipeSt Dd st2).live, (wipeSt Dd st2).lentB,
          (wipeSt Dd st2).jr⟩ := by
      simp only [wipeSt, wipe, D.JState.mk.injEq, D.Fr.mk.injEq, and_true]
      constructor
      · funext x; by_cases hxs : x = s
        · subst hxs; simp [D.upd]
        · by_cases hxd : x ∈ Dd <;> simp [D.upd, hxs, hxd]
      · funext x; by_cases hxs : x = s
        · subst hxs; simp [D.upd]
        · by_cases hxd : x ∈ Dd <;> simp [D.upd, hxs, hxd]
    refine ⟨heq ▸ hforget, ?_, ?_⟩
    · intro d hd
      rcases List.mem_cons.mp hd with rfl | hd
      · exact ⟨fun h' => by simpa using (List.mem_filter.mp h').2, hsR⟩
      · exact ⟨fun h' => (h.deadOut d hd).1 (List.mem_filter.mp h').1, (h.deadOut d hd).2⟩
    · intro d hd b' hb'
      rcases List.mem_cons.mp hd with rfl | hd
      · have hv := hrel.rel.valMade d b' (by simpa [scrub, hsR, wipeSt, wipe, hsD] using hb')
        simpa [scrub, wipeSt, wipe] using hv
      · have hds : d ≠ s := fun e => hsD (e ▸ hd)
        have hdr : d ≠ r := fun e => hrD (e ▸ hd)
        have := keep d (by
          intro o ho hdo
          simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
          rcases ho with rfl | rfl | rfl | rfl | rfl <;> simp [jopSlots] at hdo <;> simp_all)
        rw [this] at hb'
        exact Nat.lt_of_lt_of_le (h.deadMade d hd b' hb') nx

end D.Tie
