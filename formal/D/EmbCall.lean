module

public import D.EmbAt
public import A3.SpawnOld

@[expose] public section

/-!
# A certificate's record, run while its call is in flight (AGORA-1199, step b)

`FnEmb.ok_call` runs the record of a callee from a store A2's soundness starts
from, its statement alone. In a program the callee runs inside its caller's
state: `K (frozen z io B)`, with `B` what A2 runs of the call and `K` the
caller's frames around it (`A3.Redex`). Each step of `B` is a step of the
whole state, in place (`A3.Redex.step`), so the invariant a run of `B` carries
is A2's of the whole state with `B`'s current statement in the hole
(`RunInvS`): A2's preservation keeps it, and the hole's typing and `Inv` are
read off it (`A3.Redex.typed`). `FnEmb.ok_inflight`: every run of the callee
that ends, from a reachable state of the caller (A2's invariant of the whole
state), matches a path of the callee's extracted graph.
-/

namespace D.Tie

open A2 A3

/-- `RunInv` of a statement: A2's invariant of a run, with the slots `S`
    made. -/
def RunInvS (P : Prog) (S : List Var) (m : Mem) (t : Stmt) : Prop :=
  ∃ ξ Γ F Δ, StmtT P ξ Γ F t Δ ∧ A2.Inv m Γ F t ∧ Closed Γ t ∧ MemCodes P m ∧
    t.codesOK P ∧ HZ m Γ t ∧ ∀ y ∈ S, y < m.nv

theorem RunInvS.step {P : Prog} (hP : ProgOK P) {S : List Var} {m m' : Mem} {t t' : Stmt}
    (h : RunInvS P S m t) (hst : Step P m t (.ok m' t')) : m.nv ≤ m'.nv ∧ HeapOK m' := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, -, hcd, -, ⟨Z, hz⟩, -⟩ := h
  obtain ⟨Γ', -, hi', hnv, -⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) (keptCase hP)
      ht hcd hi hst Z hz
  exact ⟨hnv, hi'.heap⟩

theorem RunInvS.pres {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {S : List Var} {m m' : Mem}
    {t t' : Stmt} (h : RunInvS P S m t) (hst : Step P m t (.ok m' t')) :
    RunInvS P S m'.sweepD t' := by
  have hnv := (h.step hP hst).1
  obtain ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, hS⟩ := h
  obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  exact ⟨ξ, Γ', F, Δ, ht', hi'.sweepD, hc.step hk, hcd'.sweepD, hsc', hz'.sweepD,
    fun y hy => Nat.lt_of_lt_of_le (hS y hy) hnv⟩

/-- A context is one for every hole. -/
theorem Redex.rehole {s r : Stmt} {K : Stmt → Stmt} (h : Redex s K r) : ∀ y, Redex (K y) K y := by
  induction h with
  | here => exact fun y => .here
  | seq _ ih => exact fun y => .seq (ih y)
  | scope _ ih => exact fun y => .scope (ih y)
  | rbind _ ih => exact fun y => .rbind (ih y)
  | frozen _ ih => exact fun y => .frozen (ih y)
  | catchR _ ih => exact fun y => .catchR (ih y)
  | scopeD _ ih => exact fun y => .scopeD (ih y)
  | scopeL _ ih => exact fun y => .scopeL (ih y)
  | block _ ih => exact fun y => .block (ih y)
  | give _ ih => exact fun y => .give (ih y)

/-- Contexts compose. -/
theorem Redex.trans {s r r' : Stmt} {K K' : Stmt → Stmt} (h : Redex s K r) (h' : Redex r K' r') :
    Redex s (fun y => K (K' y)) r' := by
  induction h with
  | here => exact h'
  | seq _ ih => exact .seq (ih h')
  | scope _ ih => exact .scope (ih h')
  | rbind _ ih => exact .rbind (ih h')
  | frozen _ ih => exact .frozen (ih h')
  | catchR _ ih => exact .catchR (ih h')
  | scopeD _ ih => exact .scopeD (ih h')
  | scopeL _ ih => exact .scopeL (ih h')
  | block _ ih => exact .block (ih h')
  | give _ ih => exact .give (ih h')

/-- The frozen node's body, in the caller's frames. -/
theorem Redex.inFrozen {s : Stmt} {K : Stmt → Stmt} {z io : List Var} {B : Stmt}
    (h : Redex s K (.frozen z io B)) (y : Stmt) :
    Redex (K (.frozen z io y)) (fun y => K (.frozen z io y)) y :=
  Redex.trans (Redex.rehole h (.frozen z io y)) (.frozen .here)

/-- **A certificate's record, run while its call is in flight.** What A2 runs
    of a call of `fn` on `args` at frame `base`, `B`, sits in its caller's
    state as `K (frozen z io B)` (`A3.Redex`). Where `callRen` tells the
    body's variables apart, every run of `B` that ends, from a state of the
    caller A2's invariant holds of (the whole state typed, `Inv`, `Closed`,
    the code, `HZ`: what `A2.reach_ok` gives of every reachable state), in
    which each moved-in parameter owns a value (ids allocated, no two sharing
    one) that `own` drops, and in which each other variable of its frame
    (`ovars`: the body's variables but the call's non-sink arguments, which
    stay the caller's) owns as `own` says, holding no value where it does
    (nothing under `J`), has a path prefix of the extracted graph from the
    entry whose operations, read through the map and then a bijection that is
    `callRen` on the body's variables, run to a state the end store is related
    to, on the callee's slots. The run's invariant is A2's of the caller's
    state, its hole the callee's current statement. -/
theorem FnEmb.ok_inflight {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) (args : List Var) (base : Nat)
    (hσ : ∀ v ∈ (fnRun fn).vars, ∀ w ∈ (fnRun fn).vars,
      callRen fn.params args base v = callRen fn.params args base w → v = w) :
    ∃ s f sm as β, SK.ofStmt (regsOf E.regs) (fnRun fn) = some s ∧ s.stmt = fnRun fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      D.SlotInj β ∧ (∀ v ∈ (fnRun fn).vars, β v = callRen fn.params args base v) ∧
      ∀ (_hP : ProgOK P) (_hPc : ProgCodes P) {t : Stmt} {K : Stmt → Stmt} {z io : List Var}
        (_hR : Redex t K (.frozen z io (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base)))))
        {ξ Γ F Δ} {m m' : Mem}
        (_ht : StmtT P ξ Γ F t Δ) (_hi : A2.Inv m Γ F t) (_hc : Closed Γ t)
        (_hcd : MemCodes P m) (_hsc : t.codesOK P) (_hz : HZ m Γ t)
        (_hrun : Steps P m (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base))) (.ok m' .skip))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st (callRen fn.params args base p) = some ⟨true, some v⟩ ∧
          ownOf E.own p = true ∧ ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q →
          ∀ i ∈ idsAt m (callRen fn.params args base p), i ∉ idsAt m (callRen fn.params args base q))
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl,
          m.st (callRen fn.params args base y) = some sl →
          sl.own = ownOf E.own y ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as →
          ¬ OwnBit m (callRen fn.params args base y)),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R.map β) ∧
          FrameRelR ((s.ovars P).map (callRen fn.params args base)) (E.R.map β) m'
            (regsOff (E.R.map β) (wipeSt Dd b')) ownMap' := by
  let σ := callRen fn.params args base
  obtain ⟨L, hL⟩ := swps_ext σ (fnRun fn).vars hσ
  have hβ := swps_bij L
  obtain ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hmid, has, -, hsim⟩ :=
    (FnEmb.ok_sound hok).sim_ren hchk hl hβ
  have hsv : ∀ v ∈ s.ovars P, swps L v = σ v := fun v hv =>
    hL v (hst ▸ SK.vars_sub s v (SK.ovars_sub P s v hv))
  have hbody : (fnRun fn).rename (swps L) = wrapParams fn.params base 0 (fn.body.rename σ) := by
    rw [← fnRun_callRen, ← hst]
    exact SK.stmt_ren_congr s hmid (fun v hv => hL v (hst ▸ hv))
  have hsink : ∀ p ∈ sinksOf as, swps L p = σ p := fun p hp => by
    obtain ⟨r, hr⟩ := mem_sinksOf.mp hp
    exact hsv p (has _ hr)
  refine ⟨s, f, sm, as, swps L, hs, hst, hf, hsm, hb, hβ.inj, hL, ?_⟩
  intro hP hPc t K z io hR ξ Γ F Δ m m' ht hi hc hcd hsc hz hrun hsk hdj hm hJ
  have hRc := Redex.inFrozen hR
  have hK : K (.frozen z io (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base)))) = t := hR.eq.symm
  let S := (s.ovars P).map (swps L)
  have hS : ∀ y ∈ S, y < m.nv := by
    intro y hy
    obtain ⟨ξ', Γ', F', Δ', -, hiB⟩ := (hRc (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base)))).typed ξ Γ F Δ (hK ▸ ht) (hK ▸ hi)
    refine hiB.nvS y ?_
    obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
    have : swps L y0 ∈ ((fnRun fn).rename (swps L)).vars := by
      rw [Stmt.vars_rename, ← hst]
      exact List.mem_map_of_mem (SK.vars_sub s y0 (SK.ovars_sub P s y0 h0))
    rwa [hbody] at this
  have hIs : RunInvS P S m (K (.frozen z io (s.ren (swps L)).stmt)) := by
    rw [SK.stmt_ren, hst, hbody, hK]
    exact ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, hS⟩
  obtain ⟨o, b', ow, Dd, h1, h2, h3, h4⟩ := hsim hP
    (fun m sk => RunInvS P S m (K (.frozen z io sk.stmt)))
    (fun m sk h => by
      obtain ⟨ξ, Γ, F, Δ, ht, hi, -, hcd, -, -, hS⟩ := h
      obtain ⟨ξ', Γ', F', Δ', ht', hi'⟩ := (hRc sk.stmt).typed ξ Γ F Δ ht hi
      exact ⟨hS, hcd, ⟨ξ', Γ', F', Δ', ht', hi'.toMInv⟩, hi'.catchOK⟩)
    (fun m sk m' s' h hst => h.step hP ((hRc sk.stmt).step hst))
    (fun m sk m' s2 h hst => h.pres hP hPc ((hRc sk.stmt).step hst))
    (by rw [hbody]; exact hrun) hIs
    (fun p hp => by rw [hsink p hp]; exact hsk p hp)
    (fun p hp q hq hpq => by rw [hsink p hp, hsink q hq]; exact hdj p hp q hq hpq)
    (fun y hy hny sl hsl => hm y hy hny sl (by
      have e := hsv y hy; simp only [σ] at e; rw [← e]; exact hsl))
    (hJ.imp id fun h y hy hny => by have e := hsv y hy; simp only [σ] at e; rw [e]; exact h y hy hny)
  refine ⟨o, b', ow, Dd, h1, h2, h3, ?_⟩
  rwa [List.map_congr_left hsv] at h4

end D.Tie
