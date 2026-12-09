module

public import D.ShadowEmb
public import D.EmbCert

@[expose] public section

/-!
# A certificate's record, run (AGORA-1100)

`FnEmb.Holds` is what a certificate's `drops_embedded` gives of one function:
its body read off what a call runs of it, placed in its graph read through its
map, with its calls, bindings and registers as the run theorem asks.
`FnEmb.Holds.sim` composes it with the certificate's other two checks (its
graphs, `D.checkCFGs`, and its maps, `D.Lowers`) and `stepsK_lowered_at`: there
is a prefix of the entry block, its parameters' arrival, from whose state every
run of the function's body that ends, from a store related to that state, has
a path of the extracted graph from the entry whose operations, read through the
map, run to a state the end store is related to, the registers off.

What it still takes as hypotheses is what holds of the program and of the run,
not of the record: the program's typing (`ProgOK`), an invariant of the run
with A2's preservation (`I`, `hI`, `hstep`, `hpres`), the caller's slots
(`S`), and the relation at the start. A certificate loads none of this; the
theorem is the library's, and a certificate's `drops_embedded` is what it
takes.
-/

namespace D.Tie

open A2 A3

/-- `embCfg` is graph `ix` read through map `ix` wherever it has a block. -/
theorem embCfg_some {cfgs : List D.FnCFG} {maps : List D.SlotMap} {ix : Nat} {C : Nat × Nat}
    (h : RetAt (embCfg cfgs maps ix) C) :
    ∃ f sm, cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ embCfg cfgs maps ix = f.cfg.ren sm.φ := by
  unfold embCfg at h ⊢
  split at h
  · rename_i f sm hf hsm
    exact ⟨f, sm, hf, hsm, rfl⟩
  · obtain ⟨b, hb, -⟩ := h
    simp at hb

/-- **A record, run.** Given a certificate's record of a function (`Holds`),
    its graphs' and maps' checks: the entry block's first `k0` operations
    (the parameters' arrival) run to `st0`, which leaves the slots
    promised off off; and every run of the function's body that ends, from a
    store related to `st0`, matches a path prefix of the extracted graph from
    the entry. -/
theorem FnEmb.Holds.sim {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm b st0, SK.ofStmt (regsOf E.regs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ (f.cfg.ren sm.φ)[0]? = some b ∧
      runJOps (b.ops.take E.k0) D.JState.init = some st0 ∧ Off E.z0 st0 ∧
      ∀ (_hP : ProgOK P) {S : List Var} (I : Mem → SK → Prop)
        (_hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
          CatchOK m s.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hS : ∀ x ∈ s.vars, x ∈ S) {ownMap : Nat → List Nat}
        (_hr : FrameRelR S E.R m st0 ownMap ∧ JReg S m st0 ∧ OwnAgree (ownOf E.own) S m),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧ FrameRelR S E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  obtain ⟨s, hs, hst, hmid, ⟨b, st0, hb, hpre, hst0, hoff⟩, -, he, hret, hend, hJ, hc, hrv, -⟩ :=
    hH
  obtain ⟨f, sm, hf, hsm, hcfg⟩ := embCfg_some hret
  rw [hcfg] at hb hpre he hJ
  have hfc : D.checkCFG f.slots f.cfg f.invs = true := by
    have hm : f ∈ cfgs := List.mem_iff_getElem?.mpr ⟨ix, hf⟩
    have := List.all_eq_true.mp hchk f hm
    rwa [D.checkCFGF_eq] at this
  have hlw : D.Lowers sm = true :=
    List.all_eq_true.mp hl sm (List.mem_iff_getElem?.mpr ⟨ix, hsm⟩)
  refine ⟨s, f, sm, b, st0, hs, hst, hf, hsm, hb, hst0, hoff, ?_⟩
  intro hP S I hI hstep hpres m m' hrun hIs hS ownMap hr
  rw [← hst] at hrun
  exact stepsK_lowered_at hP hrv I hI hstep hpres hfc hlw hpre hst0 hoff he hend hJ hrun hIs
    (SK.WF.of_noMid hmid) (SK.callsB_sound hc) hS ((RelK.of_noMid hmid).mpr hr)

/-- **A frame entered with nothing in it.** No slot of `S` holds anything
    yet and no register is a slot of `S`: the store relates to the journal's
    start (`D.JState.init`), with no block live. -/
theorem relStart_empty {S R : List Var} {m : Mem} {own : Var → Bool} {ownMap : Nat → List Nat}
    (hm : ∀ y ∈ S, m.st y = none) (hd : ∀ r ∈ R, r ∉ S) :
    FrameRelR S R m D.JState.init ownMap ∧ JReg S m D.JState.init ∧ OwnAgree own S m := by
  refine ⟨⟨hd, fun _ _ => rfl, fun _ _ _ h => by simp [D.JState.init, D.Fr.init] at h,
    fun _ h => by simp [D.JState.init] at h, fun _ h => by simp [D.JState.init] at h,
    by simp [D.JState.init], ?_⟩, fun y hy => ?_, fun y hy sl hsl => ?_⟩
  · rw [scrub_of_none (fun _ _ => rfl)]
    exact
      { nodup := List.nodup_nil
        liveMade := fun _ h => by cases h
        valMade := fun _ _ h => by simp [D.JState.init, D.Fr.init] at h
        outside := fun _ _ => ⟨rfl, rfl⟩
        addrLive := fun _ h => by cases h
        addrDisj := fun _ h => by cases h
        ownIff := fun x hx => by simp [hm x hx, D.JState.init, D.Fr.init]
        held := fun _ h => by cases h
        uniqOwner := fun _ _ _ _ _ h => by cases h }
  · simp [OwnBit, hm y hy, D.JState.init]
  · rw [hm y hy] at hsl; cases hsl

/-- What an arrival of borrows only (`lent p` per `in` parameter) leaves:
    no flag on, no block live, nothing registered, every number made, and
    no slot outside `S` given one. -/
def LentInv (S : List Var) (st : D.JState) : Prop :=
  (∀ x, st.fr.flg x = false) ∧ st.live = [] ∧ st.jr = [] ∧
    (∀ x b, st.fr.val x = some b → b < st.fr.next) ∧ (∀ b ∈ st.lentB, b < st.fr.next) ∧
    (∀ x, x ∉ S → st.fr.val x = none)

theorem LentInv.init (S : List Var) : LentInv S D.JState.init :=
  ⟨fun _ => rfl, rfl, rfl, fun _ _ h => by simp [D.JState.init, D.Fr.init] at h,
    fun _ h => by simp [D.JState.init] at h, fun _ _ => rfl⟩

theorem LentInv.run {S : List Var} :
    ∀ {ps : List Var} {st st' : D.JState}, (∀ p ∈ ps, p ∈ S) → LentInv S st →
      runJOps (ps.map .lent) st = some st' → LentInv S st'
  | [], _, _, _, hI, h => by cases h; exact hI
  | p :: ps, st, st', hps, ⟨hf, hl, hj, hv, hb, ho⟩, h => by
    simp only [List.map_cons, runJOps, D.stepJC, Option.bind_some] at h
    refine LentInv.run (fun q hq => hps q (List.mem_cons_of_mem _ hq)) ?_ h
    have hp := hps p List.mem_cons_self
    refine ⟨fun x => ?_, hl, hj, fun x b hx => ?_, fun b hx => ?_, fun x hx => ?_⟩
    · simp only [D.upd]; split <;> simp [hf]
    · simp only [D.upd] at hx ⊢
      split at hx
      · cases hx; omega
      · have := hv x b hx; omega
    · show b < st.fr.next + 1
      rcases List.mem_cons.mp hx with rfl | hx
      · omega
      · have := hb b hx; omega
    · have hxp : x ≠ p := fun h => hx (h ▸ hp)
      show D.upd st.fr.val p (some st.fr.next) x = none
      simp only [D.upd, hxp, ↓reduceIte]
      exact ho x hx

/-- **A frame entered by borrows.** The arrival is `lent p` for each `in`
    parameter `p` of `ps`, each a slot of `S`; no slot of `S` owns, nor does
    `own` say it does, where it holds anything; and no register is a slot of
    `S`: the store relates to the state the arrival runs to, no block live. -/
theorem relStart_lents {S R : List Var} {m : Mem} {own : Var → Bool}
    {ownMap : Nat → List Nat} {ps : List Var} {st0 : D.JState} (hps : ∀ p ∈ ps, p ∈ S)
    (hst0 : runJOps (ps.map .lent) D.JState.init = some st0)
    (hm : ∀ y ∈ S, ∀ sl, m.st y = some sl → sl.own = false ∧ own y = false)
    (hd : ∀ r ∈ R, r ∉ S) :
    FrameRelR S R m st0 ownMap ∧ JReg S m st0 ∧ OwnAgree own S m := by
  obtain ⟨hf, hl, hj, hv, hb, ho⟩ := LentInv.run hps (LentInv.init S) hst0
  have hno : ∀ y ∈ S, ¬ OwnBit m y := fun y hy ⟨v, hv'⟩ => by
    have := (hm y hy _ hv').1; cases this
  refine ⟨⟨hd, fun r _ => hf r, fun r _ b h => hv r b h,
    fun b h => ⟨hb b h, by simp [hl]⟩, fun q h => by simp [hj] at h, by simp [hj], ?_⟩,
    fun y hy => ⟨fun h => (hno y hy h).elim, fun h => by simp [hj] at h⟩,
    fun y hy sl hsl => by rw [(hm y hy sl hsl).1, (hm y hy sl hsl).2]⟩
  rw [hl]
  exact
    { nodup := List.nodup_nil
      liveMade := fun _ h => by cases h
      valMade := fun x b h => by
        simp only [scrub] at h ⊢
        split at h
        · cases h
        · exact hv x b h
      outside := fun x hx => by
        simp only [scrub]
        refine ⟨?_, hf x⟩
        split
        · rfl
        · exact ho x hx
      addrLive := fun _ h => by cases h
      addrDisj := fun _ h => by cases h
      ownIff := fun x hx => by
        split
        · rename_i v hxv
          have := (hm x hx _ hxv).1; cases this
        · exact hf x
      held := fun _ h => by cases h
      uniqOwner := fun _ _ _ _ _ h => by cases h }

/-- **A record, run from a frame entered by borrows.** A record whose
    arrival is `lent p` for each of its `in` parameters `ps` (the body's
    variables), run from a store in which none of its body's variables owns
    and `own` gives each that holds anything no drop: every run of its body
    that ends matches a path prefix of the extracted graph from the entry,
    with no further hypothesis on the start. `ps = []` is a function with no
    arrival. -/
theorem FnEmb.Holds.sim_lents {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG}
    {maps : List D.SlotMap} {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn)
    (hchk : D.checkCFGs cfgs = true) (hl : maps.all D.Lowers = true) :
    ∃ s f sm b, SK.ofStmt (regsOf E.regs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ (f.cfg.ren sm.φ)[0]? = some b ∧
      ∀ (ps : List Var), b.ops.take E.k0 = ps.map .lent → (∀ p ∈ ps, p ∈ s.vars) →
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.vars, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s'.stmt ∧
          CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hm : ∀ y ∈ s.vars, ∀ sl, m.st y = some sl → sl.own = false ∧ ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧ FrameRelR s.vars E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, -, -, -, -, -, -, hd⟩ := hR
  obtain ⟨s, f, sm, b, st0, hs, hst, hf, hsm, hb, hst0, -, hsim⟩ := hH.sim hchk hl
  rw [hs0] at hs; cases hs
  refine ⟨s0, f, sm, b, hs0, hst, hf, hsm, hb, ?_⟩
  intro ps hpre hps hP I hI hstep hpres m m' hrun hIs hm
  rw [hpre] at hst0
  exact hsim hP I hI hstep hpres hrun hIs (fun _ h => h) (ownMap := fun _ => [])
    (relStart_lents hps hst0 hm hd)

/-- **A record, run from an empty frame.** A function whose record has no
    arrival prefix (`k0 = 0`: no parameter arrives through the graph), run
    from a store in which none of its body's variables holds anything yet:
    every run of its body that ends matches a path prefix of the extracted
    graph from the entry, as `FnEmb.Holds.sim` says, the slots related its
    body's variables (`s.vars`), with no hypothesis on the start left. -/
theorem FnEmb.Holds.sim_empty {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG}
    {maps : List D.SlotMap} {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn)
    (hchk : D.checkCFGs cfgs = true) (hl : maps.all D.Lowers = true) (hk0 : E.k0 = 0) :
    ∃ s f sm, SK.ofStmt (regsOf E.regs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.vars, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s'.stmt ∧
          CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hm : ∀ y ∈ s.vars, m.st y = none),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧ FrameRelR s.vars E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, -, -, -, -, -, -, hd⟩ := hR
  obtain ⟨s, f, sm, b, st0, hs, hst, hf, hsm, -, hst0, -, hsim⟩ := hH.sim hchk hl
  rw [hs0] at hs; cases hs
  rw [hk0, List.take_zero] at hst0
  cases hst0
  refine ⟨s0, f, sm, hs0, hst, hf, hsm, ?_⟩
  intro hP I hI hstep hpres m m' hrun hIs hm
  exact hsim hP I hI hstep hpres hrun hIs (fun _ h => h) (ownMap := fun _ => [])
    (relStart_empty hm hd)

end D.Tie
