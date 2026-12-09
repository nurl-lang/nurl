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
    (`pre`, the parameters' arrival) run to `st0`, which leaves the slots
    promised off off; and every run of the function's body that ends, from a
    store related to `st0`, matches a path prefix of the extracted graph from
    the entry. -/
theorem FnEmb.Holds.sim {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm pre st0, SK.ofStmt (regsOf E.regs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      Walk (f.cfg.ren sm.φ) (0, 0) pre (0, E.k0) ∧ runJOps pre D.JState.init = some st0 ∧
      Off E.z0 st0 ∧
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
  obtain ⟨s, hs, hst, hmid, ⟨pre, st0, hpre, hst0, hoff⟩, -, he, hret, hend, hJ, hc, hrv⟩ := hH
  obtain ⟨f, sm, hf, hsm, hcfg⟩ := embCfg_some hret
  rw [hcfg] at hpre he hJ
  have hfc : D.checkCFG f.slots f.cfg f.invs = true := by
    have hm : f ∈ cfgs := List.mem_iff_getElem?.mpr ⟨ix, hf⟩
    have := List.all_eq_true.mp hchk f hm
    rwa [D.checkCFGF_eq] at this
  have hlw : D.Lowers sm = true :=
    List.all_eq_true.mp hl sm (List.mem_iff_getElem?.mpr ⟨ix, hsm⟩)
  refine ⟨s, f, sm, pre, st0, hs, hst, hf, hsm, hpre, hst0, hoff, ?_⟩
  intro hP S I hI hstep hpres m m' hrun hIs hS ownMap hr
  rw [← hst] at hrun
  exact stepsK_lowered_at hP hrv I hI hstep hpres hfc hlw hpre hst0 hoff he hend hJ hrun hIs
    (SK.WF.of_noMid hmid) (SK.callsB_sound hc) hS ((RelK.of_noMid hmid).mpr hr)

end D.Tie
