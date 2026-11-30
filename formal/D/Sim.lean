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
  `frameRelR_panic_end`: at the end of a run a panic ends.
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

end D.Tie
