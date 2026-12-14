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
    store related to an ideal start `a0` agreeing with `st0` (`Ag E.J []`),
    matches a path prefix of the extracted graph from the entry. -/
theorem FnEmb.Holds.sim {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm b st0, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ (f.cfg.ren sm.φ)[0]? = some b ∧
      runJOps (b.ops.take E.k0) D.JState.init = some st0 ∧ Off E.z0 st0 ∧
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.ovars P, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s'.stmt ∧
          CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        {a0 : D.JState} (_hag : Ag E.J [] a0 st0)
        {ownMap : Nat → List Nat}
        (_hr : FrameRelR (s.ovars P) E.R m a0 ownMap ∧ JReg (ownOf E.own) (s.ovars P) m a0 ∧
          OwnAgree (ownOf E.own) (s.ovars P) m),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧
          FrameRelR (s.ovars P) E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  obtain ⟨s, hs, hst, hmid, ⟨b, st0, hb, hpre, hst0, hoff⟩, -, he, hret, hend, hJ, hc, hrv, -⟩ :=
    hH
  obtain ⟨f, sm, hf, hsm, hcfg⟩ := embCfg_some hret.retAt.choose_spec
  rw [hcfg] at hb hpre he hJ
  have hfc : D.checkCFG f.slots f.cfg f.invs = true := by
    have hm : f ∈ cfgs := List.mem_iff_getElem?.mpr ⟨ix, hf⟩
    have := List.all_eq_true.mp hchk f hm
    rwa [D.checkCFGF_eq] at this
  have hlw : D.Lowers sm = true :=
    List.all_eq_true.mp hl sm (List.mem_iff_getElem?.mpr ⟨ix, hsm⟩)
  refine ⟨s, f, sm, b, st0, hs, hst, hf, hsm, hb, hst0, hoff, ?_⟩
  intro hP I hI hstep hpres m m' hrun hIs a0 hag ownMap hr
  rw [← hst] at hrun
  exact stepsK_lowered_at hP hrv I hI hstep hpres hfc hlw hpre hst0 hoff he hend hJ hrun hIs
    (SK.WF.of_noMid hmid) (SK.callsB_sound hc) (fun _ h => h) hag ((RelK.of_noMid hmid).mpr hr)

/-- **A frame entered with nothing in it.** No slot of `S` holds anything
    yet and no register is a slot of `S`: the store relates to the journal's
    start (`D.JState.init`), with no block live. -/
theorem relStart_empty {S R : List Var} {m : Mem} {own : Var → Bool} {ownMap : Nat → List Nat}
    (hm : ∀ y ∈ S, m.st y = none) (hd : ∀ r ∈ R, r ∉ S) :
    FrameRelR S R m D.JState.init ownMap ∧ JReg own S m D.JState.init ∧ OwnAgree own S m := by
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
  · simp [Owns, hm y hy, D.JState.init, D.Fr.init]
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
    FrameRelR S R m st0 ownMap ∧ JReg own S m st0 ∧ OwnAgree own S m := by
  obtain ⟨hf, hl, hj, hv, hb, ho⟩ := LentInv.run hps (LentInv.init S) hst0
  refine ⟨⟨hd, fun r _ => hf r, fun r _ b h => hv r b h,
    fun b h => ⟨hb b h, by simp [hl]⟩, fun q h => by simp [hj] at h, by simp [hj], ?_⟩,
    fun y hy => ⟨⟨fun ⟨hs, hoy⟩ => (by
        cases hmy : m.st y with
        | none => rw [hmy] at hs; cases hs
        | some sl => have := (hm y hy sl hmy).2; rw [hoy] at this; cases this),
      fun h => (by simp [hj] at h)⟩,
      ⟨fun h => (by rw [hf y] at h; cases h),
      fun ⟨⟨v, hv'⟩, _⟩ => (by have := (hm y hy _ hv').1; cases this)⟩⟩,
    fun y hy sl hsl => ⟨fun ht => (by rw [(hm y hy sl hsl).2] at ht; cases ht),
      fun _ ho' => (by rw [(hm y hy sl hsl).1] at ho'; cases ho')⟩⟩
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
    ∃ s f sm b, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ (f.cfg.ren sm.φ)[0]? = some b ∧
      ∀ (ps : List Var), b.ops.take E.k0 = ps.map .lent → (∀ p ∈ ps, p ∈ s.ovars P) →
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.ovars P, y < m.nv) ∧ MemCodes P m ∧
          InvAt P m s'.stmt ∧ CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hm : ∀ y ∈ s.ovars P, ∀ sl, m.st y = some sl → sl.own = false ∧ ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧
          FrameRelR (s.ovars P) E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, -, -, -, -, -, -, hd, -⟩ := hR
  obtain ⟨s, f, sm, b, st0, hs, hst, hf, hsm, hb, hst0, -, hsim⟩ := hH.sim hchk hl
  rw [hs0] at hs; cases hs
  refine ⟨s0, f, sm, b, hs0, hst, hf, hsm, hb, ?_⟩
  intro ps hpre hps hP I hI hstep hpres m m' hrun hIs hm
  rw [hpre] at hst0
  have hd' : ∀ r ∈ E.R, r ∉ s0.ovars P := fun r hr hv => hd r hr (SK.ovars_sub P s0 r hv)
  exact hsim hP I hI hstep hpres hrun hIs (Ag.refl _ _ _) (ownMap := fun _ => [])
    (relStart_lents hps hst0 hm hd')

/-- **A record, run from an empty frame.** A function whose record has no
    arrival prefix (`k0 = 0`: no parameter arrives through the graph), run
    from a store in which none of its frame's variables holds anything yet:
    every run of its body that ends matches a path prefix of the extracted
    graph from the entry, as `FnEmb.Holds.sim` says, the slots related its
    frame's variables (`s.ovars P`), with no hypothesis on the start left. -/
theorem FnEmb.Holds.sim_empty {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG}
    {maps : List D.SlotMap} {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn)
    (hchk : D.checkCFGs cfgs = true) (hl : maps.all D.Lowers = true) (hk0 : E.k0 = 0) :
    ∃ s f sm, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.ovars P, y < m.nv) ∧ MemCodes P m ∧
          InvAt P m s'.stmt ∧ CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hm : ∀ y ∈ s.ovars P, m.st y = none),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧
          FrameRelR (s.ovars P) E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, -, -, -, -, -, -, hd, -⟩ := hR
  obtain ⟨s, f, sm, b, st0, hs, hst, hf, hsm, -, hst0, -, hsim⟩ := hH.sim hchk hl
  rw [hs0] at hs; cases hs
  rw [hk0, List.take_zero] at hst0
  cases hst0
  refine ⟨s0, f, sm, hs0, hst, hf, hsm, ?_⟩
  intro hP I hI hstep hpres m m' hrun hIs hm
  have hd' : ∀ r ∈ E.R, r ∉ s0.ovars P := fun r hr hv => hd r hr (SK.ovars_sub P s0 r hv)
  exact hsim hP I hI hstep hpres hrun hIs (Ag.refl _ _ _) (ownMap := fun _ => [])
    (relStart_empty hm hd')

/-! ## Arrivals that move values in

A `sink` parameter `p` arrives as its value made in a register `r` and moved
in: `new r; copy p r; off r`. The emitted graph registers nothing there (the
journal is not compared), but the store's `p` owns, which `JReg` wants
registered: the frame is related to an ideal start, the emitted state with
each moved-in parameter registered, which agrees with it (`Ag false []`). -/

/-- The parameter a block was made for, the first pair holding it. -/
def ownerOf : List (Var × Nat) → Nat → Option Var
  | [], _ => none
  | (p, c) :: bs, b => if c = b then some p else ownerOf bs b

theorem ownerOf_of_mem : ∀ {bs : List (Var × Nat)} {p : Var} {b : Nat},
    (bs.map Prod.snd).Nodup → (p, b) ∈ bs → ownerOf bs b = some p
  | [], _, _, _, h => by cases h
  | (q, c) :: bs, p, b, hn, h => by
    simp only [List.map_cons, List.nodup_cons, List.mem_map] at hn
    rcases List.mem_cons.mp h with h | h
    · cases h; simp [ownerOf]
    · have hcb : c ≠ b := fun e => hn.1 ⟨(p, b), h, e.symm⟩
      simp only [ownerOf, hcb, ↓reduceIte]
      exact ownerOf_of_mem hn.2 h

/-- The heap ids of what slot `p` holds. -/
def idsAt (m : Mem) (p : Var) : List Nat :=
  match m.st p with
  | some ⟨_, some v⟩ => v.ids
  | _ => []

/-- What an arrival leaves: the moved-in parameters `bs`, each with the block
    made for it, live and the only live blocks; no other flag on; nothing
    registered; every number made, the borrowed ones not live; and no slot
    outside `S` and the registers `R` given one. -/
structure ArrInv (S R : List Var) (bs : List (Var × Nat)) (st : D.JState) : Prop where
  flg : ∀ x, st.fr.flg x = true → x ∈ bs.map Prod.fst
  live : st.live = bs.map Prod.snd
  jr : st.jr = []
  val : ∀ x b, st.fr.val x = some b → b < st.fr.next
  lent : ∀ b ∈ st.lentB, b < st.fr.next ∧ b ∉ st.live
  out : ∀ x, x ∉ S → x ∉ R → st.fr.val x = none
  own : ∀ pb ∈ bs, st.fr.val pb.1 = some pb.2 ∧ st.fr.flg pb.1 = true
  inS : ∀ pb ∈ bs, pb.1 ∈ S
  nd1 : (bs.map Prod.fst).Nodup
  nd2 : (bs.map Prod.snd).Nodup

theorem ArrInv.init (S R : List Var) : ArrInv S R [] D.JState.init where
  flg := fun _ h => by simp [D.JState.init, D.Fr.init] at h
  live := rfl
  jr := rfl
  val := fun _ _ h => by simp [D.JState.init, D.Fr.init] at h
  lent := fun _ h => by simp [D.JState.init] at h
  out := fun _ _ _ => rfl
  own := fun _ h => by cases h
  inS := fun _ h => by cases h
  nd1 := List.nodup_nil
  nd2 := List.nodup_nil

theorem ArrInv.lt {S R : List Var} {bs : List (Var × Nat)} {st : D.JState}
    (h : ArrInv S R bs st) {pb : Var × Nat} (hp : pb ∈ bs) : pb.2 < st.fr.next :=
  h.val _ _ (h.own pb hp).1

theorem ArrInv.step {S R : List Var} {bs : List (Var × Nat)} {st st' : D.JState}
    (hd : ∀ r ∈ R, r ∉ S) (h : ArrInv S R bs st) {a : Var × Option Var} (haS : a.1 ∈ S)
    (hab : a.1 ∉ bs.map Prod.fst) (haR : ∀ r, a.2 = some r → r ∈ R)
    (hrun : runJOps (arrOps a) st = some st') :
    ArrInv S R (match a.2 with | some _ => (a.1, st.fr.next) :: bs | none => bs) st' := by
  obtain ⟨p, o⟩ := a
  simp only at haS hab haR ⊢
  have hpb : ∀ pb ∈ bs, pb.1 ≠ p := fun pb hm e => hab (List.mem_map.mpr ⟨pb, hm, e⟩)
  cases o with
  | none =>
    simp only [arrOps, runJOps, D.stepJC, Option.bind_some] at hrun
    cases hrun
    refine
      { flg := fun x hx => ?_, live := h.live, jr := h.jr, val := fun x b hx => ?_,
        lent := fun b hb => ?_, out := fun x hx hxr => ?_, own := fun pb hm => ?_,
        inS := h.inS, nd1 := h.nd1, nd2 := h.nd2 }
    · simp only [D.upd] at hx
      split at hx
      · cases hx
      · exact h.flg x hx
    · show b < st.fr.next + 1
      simp only [D.upd] at hx
      split at hx
      · cases hx; omega
      · have := h.val x b hx; omega
    · show b < st.fr.next + 1 ∧ b ∉ st.live
      rcases List.mem_cons.mp hb with rfl | hb
      · refine ⟨by omega, fun hl => ?_⟩
        rw [h.live] at hl
        obtain ⟨pb, hm, e⟩ := List.mem_map.mp hl
        have := h.lt hm; omega
      · have := h.lent b hb; exact ⟨by omega, this.2⟩
    · have hxp : x ≠ p := fun e => hx (e ▸ haS)
      show D.upd st.fr.val p (some st.fr.next) x = none
      simp only [D.upd, hxp, ↓reduceIte]
      exact h.out x hx hxr
    · have hq := hpb pb hm
      show D.upd st.fr.val p _ pb.1 = _ ∧ D.upd st.fr.flg p _ pb.1 = _
      simp only [D.upd, hq, ↓reduceIte]
      exact h.own pb hm
  | some r =>
    have hr : r ∈ R := haR r rfl
    have hrS : r ∉ S := hd r hr
    have hrp : r ≠ p := fun e => hrS (e ▸ haS)
    have hpr : p ≠ r := fun e => hrp e.symm
    simp only [arrOps, runJOps, D.stepJC, Option.bind_some] at hrun
    cases hrun
    have hnb : ∀ pb ∈ bs, pb.2 ≠ st.fr.next := fun pb hm e => by
      have := h.lt hm; omega
    refine
      { flg := fun x hx => ?_, live := ?_, jr := h.jr, val := fun x b hx => ?_,
        lent := fun b hb => ?_, out := fun x hx hxr => ?_, own := fun pb hm => ?_,
        inS := fun pb hm => ?_, nd1 := ?_, nd2 := ?_ }
    · simp only [D.upd] at hx
      by_cases hxr : x = r
      · simp [hxr] at hx
      · simp only [hxr, ↓reduceIte] at hx
        by_cases hxp : x = p
        · simp [hxp]
        · simp only [hxp, ↓reduceIte] at hx
          exact List.mem_cons_of_mem _ (h.flg x hx)
    · show st.fr.next :: st.live = _
      rw [h.live]; rfl
    · show b < st.fr.next + 1
      simp only [D.upd] at hx
      by_cases hxp : x = p
      · simp only [hxp, ↓reduceIte] at hx; cases hx; omega
      · simp only [hxp, ↓reduceIte] at hx
        by_cases hxr : x = r
        · simp only [hxr, ↓reduceIte] at hx; cases hx; omega
        · simp only [hxr, ↓reduceIte] at hx
          have := h.val x b hx; omega
    · show b < st.fr.next + 1 ∧ b ∉ st.fr.next :: st.live
      have := h.lent b hb
      refine ⟨by omega, fun hl => ?_⟩
      rcases List.mem_cons.mp hl with e | hl
      · omega
      · exact this.2 hl
    · have hxp : x ≠ p := fun e => hx (e ▸ haS)
      have hxr' : x ≠ r := fun e => hxr (e ▸ hr)
      show D.upd (D.upd st.fr.val r (some st.fr.next)) p _ x = none
      simp only [D.upd, hxp, hxr', ↓reduceIte]
      exact h.out x hx hxr
    · rcases List.mem_cons.mp hm with rfl | hm
      · show D.upd (D.upd st.fr.val r (some st.fr.next)) p
            ((D.upd st.fr.val r (some st.fr.next)) r) p = some st.fr.next ∧
          D.upd (D.upd (D.upd st.fr.flg r true) p ((D.upd st.fr.flg r true) r)) r false p = true
        simp [D.upd, hpr]
      · have hq := hpb pb hm
        have hqr : pb.1 ≠ r := fun e => hrS (e ▸ h.inS pb hm)
        show D.upd (D.upd st.fr.val r _) p _ pb.1 = _ ∧
          D.upd (D.upd (D.upd st.fr.flg r true) p _) r false pb.1 = _
        simp only [D.upd, hq, hqr, ↓reduceIte]
        exact h.own pb hm
    · rcases List.mem_cons.mp hm with rfl | hm
      · exact haS
      · exact h.inS pb hm
    · exact List.nodup_cons.mpr ⟨hab, h.nd1⟩
    · refine List.nodup_cons.mpr ⟨fun hm => ?_, h.nd2⟩
      obtain ⟨pb, hm, e⟩ := List.mem_map.mp hm
      exact hnb pb hm e

theorem ArrInv.run {S R : List Var} (hd : ∀ r ∈ R, r ∉ S) :
    ∀ {as : List (Var × Option Var)} {bs : List (Var × Nat)} {st st' : D.JState},
      (∀ a ∈ as, a.1 ∈ S) → (as.map Prod.fst).Nodup → (∀ a ∈ as, a.1 ∉ bs.map Prod.fst) →
      (∀ a ∈ as, ∀ r, a.2 = some r → r ∈ R) → ArrInv S R bs st →
      runJOps (as.flatMap arrOps) st = some st' →
      ∃ bs', ArrInv S R bs' st' ∧ ∀ p, p ∈ bs'.map Prod.fst ↔ p ∈ bs.map Prod.fst ∨ p ∈ sinksOf as
  | [], bs, st, st', _, _, _, _, h, hrun => by
    cases hrun; exact ⟨bs, h, fun p => by simp [sinksOf]⟩
  | a :: as, bs, st, st', hS, hn, hb, hR, h, hrun => by
    rw [List.flatMap_cons] at hrun
    obtain ⟨s1, h1, h2⟩ := runJOps_append_some.mp hrun
    have hn' := List.nodup_cons.mp (List.map_cons ▸ hn)
    have hI := h.step hd (hS a List.mem_cons_self) (hb a List.mem_cons_self)
      (hR a List.mem_cons_self) h1
    obtain ⟨bs', hI', hbs'⟩ := ArrInv.run hd (fun a h => hS a (List.mem_cons_of_mem _ h)) hn'.2
      (fun c hc hcm => by
        have hc1 : c.1 ≠ a.1 := fun e => hn'.1 (List.mem_map.mpr ⟨c, hc, e⟩)
        revert hcm
        split
        · simp only [List.map_cons, List.mem_cons]
          rintro (e | hm)
          · exact hc1 e
          · exact hb c (List.mem_cons_of_mem _ hc) hm
        · exact hb c (List.mem_cons_of_mem _ hc))
      (fun c hc => hR c (List.mem_cons_of_mem _ hc)) hI h2
    refine ⟨bs', hI', fun p => ?_⟩
    rw [hbs' p]
    obtain ⟨q, o⟩ := a
    cases o with
    | none => simp [sinksOf]
    | some r =>
      simp only [sinksOf, List.filterMap_cons, Option.map_some, List.map_cons, List.mem_cons]
      constructor
      · rintro ((h | h) | h)
        · exact .inr (.inl h)
        · exact .inl h
        · exact .inr (.inr h)
      · rintro (h | h | h)
        · exact .inl (.inr h)
        · exact .inl (.inl h)
        · exact .inr h

/-- The ideal start of an arrival: its state with each moved-in parameter
    registered. -/
def arrIdeal (bs : List (Var × Nat)) (st : D.JState) : D.JState :=
  ⟨st.fr, st.live, st.lentB, bs.map (fun pb => (pb.1, pb.1))⟩

theorem arrIdeal_ag (bs : List (Var × Nat)) (st : D.JState) : Ag false [] (arrIdeal bs st) st :=
  ⟨rfl, rfl, rfl, fun _ _ => rfl, fun _ _ => rfl, fun h => by cases h⟩

/-- The ideal start of an arrival into slots `E` that own and hold nothing
    as well (a call's owned result, set to owning and empty before the
    callee runs): those registered too, after the moved-in parameters. -/
def arrIdealE (bs : List (Var × Nat)) (E : List Var) (st : D.JState) : D.JState :=
  ⟨st.fr, st.live, st.lentB, (bs.map Prod.fst ++ E).map (fun p => (p, p))⟩

theorem arrIdealE_ag (bs : List (Var × Nat)) (E : List Var) (st : D.JState) :
    Ag false [] (arrIdealE bs E st) st :=
  ⟨rfl, rfl, rfl, fun _ _ => rfl, fun _ _ => rfl, fun h => by cases h⟩

/-- With nothing moved in, the ideal start is the state, the journal
    compared or not. -/
theorem arrIdeal_nil_ag (J : Bool) {st : D.JState} (h : st.jr = []) :
    Ag J [] (arrIdeal [] st) st :=
  ⟨rfl, rfl, rfl, fun _ _ => rfl, fun _ _ => rfl, fun _ => h.symm⟩

/-- **A frame entered by borrows and moves.** The arrival is, per parameter
    of `as` (each a slot of `S`, no two alike), `lent p` for an `in` one and
    `new r; copy p r; off r` for a `sink` one, `r` a register. Each moved-in
    parameter owns a value whose ids are allocated, no two of them sharing
    an id, and `own` gives it a drop; every other slot of `S` that holds
    anything has the own bit `own` gives it, and owns no value: those whose
    bit is on are `E`, which the ideal start registers too, so where the
    journal is compared there are none (AGORA-1199: a call's owned result
    is such a slot when the callee starts); no register is a slot of
    `S`. Then the store relates to the ideal start of the state the arrival
    runs to: its blocks the moved-in values', each parameter registered. -/
theorem relStart_args {S R : List Var} {m : Mem} {own : Var → Bool}
    {as : List (Var × Option Var)} {st0 : D.JState} (hd : ∀ r ∈ R, r ∉ S)
    (has : ∀ a ∈ as, a.1 ∈ S) (hn : (as.map Prod.fst).Nodup)
    (hR : ∀ a ∈ as, ∀ r, a.2 = some r → r ∈ R)
    (hst0 : runJOps (as.flatMap arrOps) D.JState.init = some st0)
    (hsk : ∀ p ∈ sinksOf as, ∃ v, m.st p = some ⟨true, some v⟩ ∧ own p = true ∧
      ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q → ∀ i ∈ idsAt m p, i ∉ idsAt m q)
    (hm : ∀ y ∈ S, y ∉ sinksOf as → ∀ sl, m.st y = some sl →
      (own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
    {E : List Var} (hES : ∀ y ∈ E, y ∈ S) (hEn : E.Nodup) (hEs : ∀ y ∈ E, y ∉ sinksOf as)
    (hE : ∀ y ∈ S, y ∉ sinksOf as → (((m.st y).isSome ∧ own y = true) ↔ y ∈ E))
    {J : Bool} (hJ : J = false ∨ (sinksOf as = [] ∧ E = [])) :
    ∃ a0 ownMap, Ag J [] a0 st0 ∧
      FrameRelR S R m a0 ownMap ∧ JReg own S m a0 ∧ OwnAgree own S m := by
  obtain ⟨bs, h, hbs⟩ := ArrInv.run hd has hn (fun _ _ h => by cases h) hR (ArrInv.init S R) hst0
  have hbs' : ∀ p, p ∈ bs.map Prod.fst ↔ p ∈ sinksOf as := fun p => by simpa using hbs p
  have hpS : ∀ p ∈ bs.map Prod.fst, p ∈ S := fun p hp => by
    obtain ⟨pb, hm, rfl⟩ := List.mem_map.mp hp; exact h.inS pb hm
  have hpR : ∀ p ∈ bs.map Prod.fst, p ∉ R := fun p hp hr => hd p hr (hpS p hp)
  let ownMap : Nat → List Nat := fun b =>
    match ownerOf bs b with
    | some p => idsAt m p
    | none => []
  have hown : ∀ pb ∈ bs, ownMap pb.2 = idsAt m pb.1 := fun pb hm => by
    simp only [ownMap, ownerOf_of_mem h.nd2 hm]
  have hsk' : ∀ pb ∈ bs, ∃ v, m.st pb.1 = some ⟨true, some v⟩ ∧ own pb.1 = true ∧
      (∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid) ∧ idsAt m pb.1 = v.ids := fun pb hm => by
    obtain ⟨v, hv, ho, hi⟩ := hsk pb.1 ((hbs' _).mp (List.mem_map_of_mem hm))
    exact ⟨v, hv, ho, hi, by simp [idsAt, hv]⟩
  have hlive : ∀ b ∈ st0.live, ∃ pb ∈ bs, pb.2 = b := fun b hb => by
    rw [h.live] at hb; exact List.mem_map.mp hb
  have hvalb : ∀ pb ∈ bs, ∀ x b, x ∈ S → st0.fr.val x = some b → st0.fr.flg x = true →
      b = pb.2 → x = pb.1 := fun pb hm x b _ hx hf e => by
    obtain ⟨qb, hq, rfl⟩ := List.mem_map.mp (h.flg x hf)
    have h1 := (h.own qb hq).1
    rw [hx, e] at h1
    have h2 := ownerOf_of_mem h.nd2 hm
    have h3 := ownerOf_of_mem h.nd2 hq
    rw [← Option.some.inj h1] at h3
    exact Option.some.inj (h3.symm.trans h2)
  have hag : Ag J [] (arrIdealE bs E st0) st0 := by
    rcases hJ with rfl | ⟨hJ, rfl⟩
    · exact arrIdealE_ag bs E st0
    · have hbs0 : bs = [] := by
        cases bs with
        | nil => rfl
        | cons pb _ =>
          have := (hbs' pb.1).mp (List.mem_cons_self ..)
          rw [hJ] at this; cases this
      subst hbs0
      exact arrIdeal_nil_ag J h.jr
  have hEb : ∀ y ∈ E, y ∉ bs.map Prod.fst := fun y hy hb => hEs y hy ((hbs' y).mp hb)
  refine ⟨arrIdealE bs E st0, ownMap, hag, ⟨hd, fun r hr => ?_,
    fun r _ b hb => h.val r b hb, h.lent, fun q hq => ?_, ?_, ?_⟩, fun y hy => ?_,
    fun y hy sl hsl => ?_⟩
  · show st0.fr.flg r = false
    cases e : st0.fr.flg r
    · rfl
    · exact absurd hr (hpR r (h.flg r e))
  · obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hq
    rcases List.mem_append.mp hp with hp | hp
    · exact ⟨rfl, hpS p hp⟩
    · exact ⟨rfl, hES p hp⟩
  · show (List.map Prod.fst ((bs.map Prod.fst ++ E).map (fun p => (p, p)))).Nodup
    rw [List.map_map]
    have : (Prod.fst ∘ fun p : Var => (p, p)) = id := rfl
    rw [this, List.map_id]
    exact List.nodup_append.mpr ⟨h.nd1, hEn, fun a ha b hb e => hEb b hb (e ▸ ha)⟩
  · show FrameRel S m (scrub R st0.fr) st0.live ownMap
    exact
      { nodup := h.live ▸ h.nd2
        liveMade := fun b hb => by
          obtain ⟨pb, hm, rfl⟩ := hlive b hb; exact h.lt hm
        valMade := fun x b hx => by
          simp only [scrub] at hx
          split at hx
          · cases hx
          · exact h.val x b hx
        outside := fun x hx => by
          simp only [scrub]
          refine ⟨?_, ?_⟩
          · split
            · rfl
            · exact h.out x hx ‹_›
          · cases e : st0.fr.flg x
            · rfl
            · exact absurd (hpS x (h.flg x e)) hx
        addrLive := fun b hb i hi => by
          obtain ⟨pb, hm, rfl⟩ := hlive b hb
          obtain ⟨v, -, -, hv, hids⟩ := hsk' pb hm
          rw [hown pb hm, hids] at hi
          exact hv i hi
        addrDisj := fun b1 hb1 b2 hb2 hne i hi1 hi2 => by
          obtain ⟨p1, hm1, rfl⟩ := hlive b1 hb1
          obtain ⟨p2, hm2, rfl⟩ := hlive b2 hb2
          rw [hown p1 hm1] at hi1
          rw [hown p2 hm2] at hi2
          have hne' : p1.1 ≠ p2.1 := fun e => by
            have a1 := (h.own p1 hm1).1
            have a2 := (h.own p2 hm2).1
            rw [e, a2] at a1
            exact hne (Option.some.inj a1).symm
          exact hdj p1.1 ((hbs' _).mp (List.mem_map_of_mem hm1)) p2.1
            ((hbs' _).mp (List.mem_map_of_mem hm2)) hne' i hi1 hi2
        ownIff := fun x hx => by
          by_cases hxs : x ∈ bs.map Prod.fst
          · obtain ⟨pb, hm, rfl⟩ := List.mem_map.mp hxs
            obtain ⟨v, hv, -, -, hids⟩ := hsk' pb hm
            rw [hv]
            have hxR : pb.1 ∉ R := hpR _ hxs
            refine .inr ⟨pb.2, h.live ▸ List.mem_map_of_mem hm, ?_, (h.own pb hm).2, ?_⟩
            · simp only [scrub, hxR, ↓reduceIte]; exact (h.own pb hm).1
            · rw [hown pb hm, hids]
          · have hfx : st0.fr.flg x = false := by
              cases e : st0.fr.flg x
              · rfl
              · exact absurd (h.flg x e) hxs
            have hno := hm x hx (fun h' => hxs ((hbs' x).mpr h'))
            split
            · rename_i v hxv
              have := (hno _ hxv).2 rfl; cases this
            · exact hfx
        held := fun b hb => by
          obtain ⟨pb, hm, rfl⟩ := hlive b hb
          obtain ⟨v, hv, -, -, hids⟩ := hsk' pb hm
          have hxR : pb.1 ∉ R := hpR _ (List.mem_map_of_mem hm)
          refine ⟨pb.1, h.inS pb hm, v, hv, ?_, (h.own pb hm).2, by rw [hown pb hm, hids]⟩
          simp only [scrub, hxR, ↓reduceIte]; exact (h.own pb hm).1
        uniqOwner := fun x y b hx hy hb hxv hxf hyv hyf => by
          obtain ⟨pb, hm, rfl⟩ := hlive b hb
          have hxR : x ∉ R := fun hr => hd x hr hx
          have hyR : y ∉ R := fun hr => hd y hr hy
          simp only [scrub, hxR, hyR, ↓reduceIte] at hxv hyv
          exact (hvalb pb hm x _ hx hxv hxf rfl).trans (hvalb pb hm y _ hy hyv hyf rfl).symm }
  · show (((m.st y).isSome = true ∧ own y = true) ↔
        (y, y) ∈ (bs.map Prod.fst ++ E).map (fun p => (p, p))) ∧
      (st0.fr.flg y = true ↔ Owns m y ∧ own y = true)
    have hj : (y, y) ∈ (bs.map Prod.fst ++ E).map (fun p => (p, p)) ↔
        y ∈ bs.map Prod.fst ∨ y ∈ E := by
      simp only [List.mem_map, Prod.mk.injEq, and_self, List.mem_append, exists_eq_right]
    rw [hj]
    by_cases hxs : y ∈ sinksOf as
    · have hyb := (hbs' y).mpr hxs
      obtain ⟨pb, hpb, e⟩ := List.mem_map.mp hyb
      obtain ⟨v, hv, ho, -⟩ := hsk' pb hpb
      rw [e] at hv ho
      refine ⟨⟨fun _ => .inl hyb, fun _ => ⟨by simp [hv], ho⟩⟩,
        ⟨fun _ => ⟨⟨v, hv⟩, ho⟩, fun _ => e ▸ (h.own pb hpb).2⟩⟩
    · have hyb : y ∉ bs.map Prod.fst := fun h' => hxs ((hbs' y).mp h')
      have hfy : st0.fr.flg y = false := by
        cases e : st0.fr.flg y
        · rfl
        · exact absurd (h.flg y e) hyb
      rw [hE y hy hxs]
      refine ⟨⟨.inr, fun h' => h'.resolve_left hyb⟩,
        ⟨fun hf => (by rw [hfy] at hf; cases hf), fun ⟨⟨v, hv⟩, _⟩ => (by
          have := (hm y hy hxs _ hv).2 rfl; cases this)⟩⟩
  · by_cases hxs : y ∈ sinksOf as
    · obtain ⟨v, hv, ho, -⟩ := hsk y hxs
      rw [hv] at hsl; cases hsl
      exact ⟨fun _ => rfl, fun hf => (by rw [ho] at hf; cases hf)⟩
    · exact ⟨(hm y hy hxs sl hsl).1, fun _ ho' v hv => (by
        rw [(hm y hy hxs sl hsl).2 ho'] at hv; cases hv)⟩

/-- A list's members, each once. -/
def nubV : List Var → List Var
  | [] => []
  | x :: l => if x ∈ nubV l then nubV l else x :: nubV l

theorem mem_nubV : ∀ {l : List Var} {y : Var}, y ∈ nubV l ↔ y ∈ l
  | [], _ => by simp [nubV]
  | x :: l, y => by
    unfold nubV
    split
    · rename_i h
      rw [mem_nubV, List.mem_cons]
      exact ⟨.inr, fun h' => h'.elim (fun e => e ▸ mem_nubV.mp h) id⟩
    · rw [List.mem_cons, mem_nubV, List.mem_cons]

theorem nodup_nubV : ∀ (l : List Var), (nubV l).Nodup
  | [] => List.nodup_nil
  | x :: l => by
    unfold nubV
    split
    · exact nodup_nubV l
    · rename_i h; exact List.nodup_cons.mpr ⟨h, nodup_nubV l⟩

/-- `relStart_args` with the slots that own and hold nothing read off the
    store: where the journal is not compared, the ideal start registers
    them; where it is, there are none. -/
theorem relStart_argsJ {S R : List Var} {m : Mem} {own : Var → Bool}
    {as : List (Var × Option Var)} {st0 : D.JState} (hd : ∀ r ∈ R, r ∉ S)
    (has : ∀ a ∈ as, a.1 ∈ S) (hn : (as.map Prod.fst).Nodup)
    (hR : ∀ a ∈ as, ∀ r, a.2 = some r → r ∈ R)
    (hst0 : runJOps (as.flatMap arrOps) D.JState.init = some st0)
    (hsk : ∀ p ∈ sinksOf as, ∃ v, m.st p = some ⟨true, some v⟩ ∧ own p = true ∧
      ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q → ∀ i ∈ idsAt m p, i ∉ idsAt m q)
    (hm : ∀ y ∈ S, y ∉ sinksOf as → ∀ sl, m.st y = some sl →
      (own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
    {J : Bool} (hJ : J = false ∨ sinksOf as = [])
    (hJm : J = false ∨ ∀ y ∈ S, y ∉ sinksOf as → (m.st y).isSome = true → own y = false) :
    ∃ a0 ownMap, Ag J [] a0 st0 ∧
      FrameRelR S R m a0 ownMap ∧ JReg own S m a0 ∧ OwnAgree own S m := by
  let Ex := (nubV S).filter (fun y => (m.st y).isSome && own y && !(sinksOf as).contains y)
  have hEx : ∀ y, y ∈ Ex ↔ y ∈ S ∧ ((m.st y).isSome = true ∧ own y = true) ∧ y ∉ sinksOf as := fun y => by
    simp only [Ex, List.mem_filter, mem_nubV, Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true]
    simp [and_assoc]
  have hJ' : J = false ∨ (sinksOf as = [] ∧ Ex = []) := by
    rcases hJ with hJ | hJ
    · exact .inl hJ
    · rcases hJm with hJm | hJm
      · exact .inl hJm
      · refine .inr ⟨hJ, List.eq_nil_iff_forall_not_mem.mpr fun y hy => ?_⟩
        obtain ⟨h1, ⟨h2a, h2b⟩, h3⟩ := (hEx y).mp hy
        have := hJm y h1 h3 h2a; rw [h2b] at this; cases this
  exact relStart_args hd has hn hR hst0 hsk hdj hm
    (E := Ex) (fun y hy => ((hEx y).mp hy).1) ((nodup_nubV _).filter _)
    (fun y hy => ((hEx y).mp hy).2.2)
    (fun y hy hs => ⟨fun ho => (hEx y).mpr ⟨hy, ho, hs⟩, fun h => ((hEx y).mp h).2.1⟩) hJ'

/-- **A record, run from a frame entered by borrows and moves.** A record
    whose arrival is, per parameter of
    `as` (the body's variables, no two alike), `lent p` for an `in` one and
    its value made in a register and moved in for a `sink` one, run from a
    store in which each moved-in parameter owns a value (ids allocated, no
    two sharing one) that `own` drops and no other body variable owns: every
    run of its body that ends matches a path prefix of the extracted graph
    from the entry. Where the journal is compared, nothing is moved in. -/
theorem FnEmb.Holds.sim_args {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG}
    {maps : List D.SlotMap} {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn)
    (hchk : D.checkCFGs cfgs = true) (hl : maps.all D.Lowers = true) :
    ∃ s f sm b, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ (f.cfg.ren sm.φ)[0]? = some b ∧
      ∀ (as : List (Var × Option Var)), b.ops.take E.k0 = as.flatMap arrOps →
      (∀ a ∈ as, a.1 ∈ s.ovars P) → (as.map Prod.fst).Nodup →
      (∀ a ∈ as, ∀ r, a.2 = some r → r ∈ E.R) → (E.J = false ∨ sinksOf as = []) →
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.ovars P, y < m.nv) ∧ MemCodes P m ∧
          InvAt P m s'.stmt ∧ CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st p = some ⟨true, some v⟩ ∧ ownOf E.own p = true ∧
          ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q → ∀ i ∈ idsAt m p, i ∉ idsAt m q)
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl, m.st y = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as → (m.st y).isSome = true →
          ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧
          FrameRelR (s.ovars P) E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, -, -, -, -, -, -, hd, -⟩ := hR
  obtain ⟨s, f, sm, b, st0, hs, hst, hf, hsm, hb, hst0, -, hsim⟩ := hH.sim hchk hl
  rw [hs0] at hs; cases hs
  refine ⟨s0, f, sm, b, hs0, hst, hf, hsm, hb, ?_⟩
  intro as hpre has hn har hJ hP I hI hstep hpres m m' hrun hIs hsk hdj hm hJm
  rw [hpre] at hst0
  have hd' : ∀ r ∈ E.R, r ∉ s0.ovars P := fun r hr hv => hd r hr (SK.ovars_sub P s0 r hv)
  obtain ⟨a0, ownMap, hag, hr⟩ := relStart_argsJ hd' has hn har hst0 hsk hdj hm hJ hJm
  exact hsim hP I hI hstep hpres hrun hIs hag hr

/-- **A certificate's record, run.** What a certificate decides of one
    function (`FnEmb.ok`, with its graphs' and maps' checks) gives the body
    read off its term, its graph and map, and its parameters' arrival (`as`,
    read off the entry block: `lent p` per `in` parameter, `new r; copy p r;
    off r` per `sink` one): every run of the body that ends, under the
    program's typing and an A2 invariant of the run, from a store in which
    each moved-in parameter owns a value (ids allocated, no two sharing one)
    that `own` drops, and in which each other variable of its frame (`ovars`:
    the body's variables but the call's non-sink arguments, which stay the
    caller's) owns as `own` says, holding no value where it does (nothing
    under `J`), has a path prefix of the extracted graph from the entry whose
    operations, read through the map, run to a state the end store is related
    to, the registers off and the dead slots wiped. Nothing about the record
    is left to assume. -/
theorem FnEmb.ok_tied {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm as, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.ovars P, y < m.nv) ∧ MemCodes P m ∧
          InvAt P m s'.stmt ∧ CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m (fnRun fn) (.ok m' .skip)) (_hIs : I m s)
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st p = some ⟨true, some v⟩ ∧ ownOf E.own p = true ∧
          ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q → ∀ i ∈ idsAt m p, i ∉ idsAt m q)
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl, m.st y = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as → (m.st y).isSome = true →
          ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧
          FrameRelR (s.ovars P) E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  have hH := FnEmb.ok_sound hok
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, -, hret, -, -, -, -, -, b0, as, hb0, hpre, hn, has, har, hJ, -⟩ :=
    hR
  obtain ⟨s, f, sm, b, hs, hst, hf, hsm, hb, hsim⟩ := hH.sim_args hchk hl
  rw [hs0] at hs; cases hs
  obtain ⟨f', sm', hf', hsm', hcfg⟩ := embCfg_some hret.retAt.choose_spec
  rw [hf] at hf'; cases hf'
  rw [hsm] at hsm'; cases hsm'
  rw [hcfg, hb] at hb0
  have e : b = b0 := Option.some.inj hb0
  subst e
  refine ⟨s0, f, sm, as, hs0, hst, hf, hsm, ⟨b, hb, hpre⟩, ?_⟩
  intro hP I hI hstep hpres m m' hrun hIs hsk hdj hm hJm
  exact hsim as hpre has hn har hJ hP I hI hstep hpres hrun hIs hsk hdj hm hJm

end D.Tie
