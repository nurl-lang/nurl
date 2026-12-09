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
      startB fn (ownOf E.own) E.J (s.ovars P) as = true ∧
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
  obtain ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hmid, has, hstB, hsim⟩ :=
    (FnEmb.ok_sound hok).sim_ren hchk hl hβ
  have hsv : ∀ v ∈ s.ovars P, swps L v = σ v := fun v hv =>
    hL v (hst ▸ SK.vars_sub s v (SK.ovars_sub P s v hv))
  have hbody : (fnRun fn).rename (swps L) = wrapParams fn.params base 0 (fn.body.rename σ) := by
    rw [← fnRun_callRen, ← hst]
    exact SK.stmt_ren_congr s hmid (fun v hv => hL v (hst ▸ hv))
  have hsink : ∀ p ∈ sinksOf as, swps L p = σ p := fun p hp => by
    obtain ⟨r, hr⟩ := mem_sinksOf.mp hp
    exact hsv p (has _ hr)
  refine ⟨s, f, sm, as, swps L, hs, hst, hf, hsm, hb, hstB, hβ.inj, hL, ?_⟩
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

/-! ## The record at a call (AGORA-1199)

What a caller state A2's invariant holds of gives the callee's start: the
parameters bound (`BindParams`), the result slot fresh, the `inout`
arguments the caller's, below the frame and told apart (`CallT`). -/


/-- A typed call passes each argument that moves or changes (a `sink` or an
    `inout` one) as no other argument (`CallT`). -/
theorem letcall_moves_ne {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    args.length = fn.params.length ∧ ∀ i (hi : i < fn.params.length), fn.params[i].1.moves = true →
      ∀ j < fn.params.length, j ≠ i → args.getD j 0 ≠ args.getD i 0 := by
  obtain ⟨_, Γ, F, Δ, ht, -⟩ := ht
  generalize hs : Stmt.letcall x f args k = s0 at ht
  induction ht with
  | letcall _ _ _ h4 =>
    cases hs
    obtain ⟨fn', hf', hlen, harg, -⟩ := h4
    rw [hf] at hf'; cases hf'
    refine ⟨hlen, fun i hi hm j hj hji => ?_⟩
    obtain ⟨Ea, -, -, -, hmv, -⟩ := harg i hi
    exact ((hmv hm).2.2.2.2 j hj hji).1
  | letcallk _ _ _ h4 =>
    cases hs
    obtain ⟨fn', hf', hlen, harg, -⟩ := h4
    rw [hf] at hf'; cases hf'
    refine ⟨hlen, fun i hi hm j hj hji => ?_⟩
    obtain ⟨Ea, -, -, -, hmv, -⟩ := harg i hi
    exact ((hmv hm).2.2.2.2 j hj hji).1
  | sub hw _ _ ih => exact ih hs
  | _ => cases hs

/-- Binding the parameters leaves a slot that is no argument and no
    parameter's slot. -/
theorem bindParams_other : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y ∉ as →
      (∀ k, k < ps.length → y ≠ base + i + k) → m'.st y = m.st y := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ _ => rfl
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hya hyk
    have hne : y ≠ base + i := by have := hyk 0 (by simp); simpa using this
    rw [ih (y := y) (fun h => hya (List.mem_cons_of_mem _ h)) (fun k hk => by
      have := hyk (k + 1) (Nat.succ_lt_succ hk)
      exact fun h => this (h.trans (show (base + (i + 1) + k : Nat) = base + i + (k + 1) by omega)))]
    simp [Mem.set, upd_ne _ _ hne]
  | @sink m m' t ps a as base i v _ _ ih =>
    intro y hya hyk
    have hne : y ≠ base + i := by have := hyk 0 (by simp); simpa using this
    have hya' : y ≠ a := fun e => hya (e ▸ List.mem_cons_self)
    rw [ih (y := y) (fun h => hya (List.mem_cons_of_mem _ h)) (fun k hk => by
      have := hyk (k + 1) (Nat.succ_lt_succ hk)
      exact fun h => this (h.trans (show (base + (i + 1) + k : Nat) = base + i + (k + 1) by omega)))]
    simp [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya']
  | @inout m m' b t0 ps a as base i _ ih =>
    intro y hya hyk
    exact ih (y := y) (fun h => hya (List.mem_cons_of_mem _ h)) (fun k hk => by
      have := hyk (k + 1) (Nat.succ_lt_succ hk)
      exact fun h => this (h.trans (show (base + (i + 1) + k : Nat) = base + i + (k + 1) by omega)))

/-- Binding the parameters takes one argument per parameter. -/
theorem bindParams_len : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ps.length = as.length := by
  intro m m' ps as base i hb
  induction hb with
  | nil => rfl
  | inp _ _ _ ih => simp [ih]
  | sink _ _ ih => simp [ih]
  | inout _ ih => simp [ih]

/-- An `in` parameter's slot is bound to a borrow. -/
theorem bindParams_inpAt : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → (∀ a ∈ as, a < base) → ∀ {j : Nat} {t : Ty},
      ps[j]? = some (.inp, t) → ∃ v, m'.st (base + i + j) = some ⟨false, some v⟩ := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro _ j t h; simp at h
  | @inp m m' t0 ps a as base i sl v _ _ hb' ih =>
    intro hlt j t hj
    cases j with
    | zero =>
      refine ⟨v, ?_⟩
      rw [Nat.add_zero, bindParams_other hb' (y := base + i) (fun h => Nat.lt_irrefl _ (Nat.lt_of_lt_of_le
        (hlt _ (List.mem_cons_of_mem _ h)) (by omega))) (fun k _ h => by have h' : (base + i : Nat) = base + (i + 1) + k := h; omega)]
      simp [Mem.set]
    | succ j =>
      obtain ⟨w, hw⟩ := ih (fun a' h => hlt a' (List.mem_cons_of_mem _ h)) (j := j) (t := t) (by simpa using hj)
      exact ⟨w, by rw [show base + i + (j + 1) = base + (i + 1) + j by omega]; exact hw⟩
  | @sink m m' t0 ps a as base i v _ _ ih =>
    intro hlt j t hj
    cases j with
    | zero => simp at hj
    | succ j =>
      obtain ⟨w, hw⟩ := ih (fun a' h => hlt a' (List.mem_cons_of_mem _ h)) (j := j) (t := t) (by simpa using hj)
      exact ⟨w, by rw [show base + i + (j + 1) = base + (i + 1) + j by omega]; exact hw⟩
  | @inout m m' b t0 ps a as base i _ ih =>
    intro hlt j t hj
    cases j with
    | zero => simp at hj
    | succ j =>
      obtain ⟨w, hw⟩ := ih (fun a' h => hlt a' (List.mem_cons_of_mem _ h)) (j := j) (t := t) (by simpa using hj)
      exact ⟨w, by rw [show base + i + (j + 1) = base + (i + 1) + j by omega]; exact hw⟩

/-- A `sink` parameter's slot owns the value its argument owned. -/
theorem bindParams_sinkAt : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → (∀ a ∈ as, a < base) → ∀ {j : Nat} {t : Ty},
      ps[j]? = some (.sink, t) → ∃ v, m'.st (base + i + j) = some ⟨true, some v⟩ ∧
        m.st (as.getD j 0) = some ⟨true, some v⟩ := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro _ j t h; simp at h
  | @inp m m' t0 ps a as base i sl v _ _ hb' ih =>
    intro hlt j t hj
    cases j with
    | zero => simp at hj
    | succ j =>
      obtain ⟨w, hw, ha⟩ := ih (fun a' h => hlt a' (List.mem_cons_of_mem _ h)) (j := j) (t := t) (by simpa using hj)
      refine ⟨w, by rw [show base + i + (j + 1) = base + (i + 1) + j by omega]; exact hw, ?_⟩
      have hjl : j < as.length := by
        rw [← bindParams_len hb']
        exact (List.getElem?_eq_some_iff.mp (by simpa using hj)).1
      have hmem : as.getD j 0 ∈ as := by
        rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hjl]; exact List.getElem_mem _
      have hne : as.getD j 0 ≠ base + i := fun e =>
        Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (e ▸ hlt _ (List.mem_cons_of_mem _ hmem)) (by omega))
      show m.st (as.getD j 0) = _
      simp only [Mem.set] at ha; rwa [upd_ne _ _ hne] at ha
  | @sink m m' t0 ps a as base i v hav hb' ih =>
    intro hlt j t hj
    cases j with
    | zero =>
      refine ⟨v, ?_, by simpa using hav⟩
      rw [Nat.add_zero, bindParams_other hb' (y := base + i) (fun h => Nat.lt_irrefl _ (Nat.lt_of_lt_of_le
        (hlt _ (List.mem_cons_of_mem _ h)) (by omega))) (fun k _ h => by have h' : (base + i : Nat) = base + (i + 1) + k := h; omega)]
      simp [Mem.set]
    | succ j =>
      obtain ⟨w, hw, ha⟩ := ih (fun a' h => hlt a' (List.mem_cons_of_mem _ h)) (j := j) (t := t) (by simpa using hj)
      refine ⟨w, by rw [show base + i + (j + 1) = base + (i + 1) + j by omega]; exact hw, ?_⟩
      have hjl : j < as.length := by
        rw [← bindParams_len hb']
        exact (List.getElem?_eq_some_iff.mp (by simpa using hj)).1
      have hmem : as.getD j 0 ∈ as := by
        rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hjl]; exact List.getElem_mem _
      have hne : as.getD j 0 ≠ base + i := fun e =>
        Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (e ▸ hlt _ (List.mem_cons_of_mem _ hmem)) (by omega))
      by_cases hea : as.getD j 0 = a
      · simp only [Mem.set] at ha; rw [upd_ne _ _ hne, hea, upd_same] at ha; cases ha
      · show m.st (as.getD j 0) = _
        simp only [Mem.set] at ha; rwa [upd_ne _ _ hne, upd_ne _ _ hea] at ha
  | @inout m m' b t0 ps a as base i _ ih =>
    intro hlt j t hj
    cases j with
    | zero => simp at hj
    | succ j =>
      obtain ⟨w, hw, ha⟩ := ih (fun a' h => hlt a' (List.mem_cons_of_mem _ h)) (j := j) (t := t) (by simpa using hj)
      exact ⟨w, by rw [show base + i + (j + 1) = base + (i + 1) + j by omega]; exact hw, ha⟩

/-- What `startB` checks, as propositions. -/
theorem startB_sound {fn : Fn} {own : Var → Bool} {J : Bool} {ov : List Var}
    {as : List (Var × Option Var)} (h : startB fn own J ov as = true) :
    (∀ p ∈ sinksOf as, p < fn.params.length) ∧
    (∀ i t, fn.params[i]? = some (.sink, t) → i ∈ sinksOf as ∧ own i = true) ∧
    (∀ i t, fn.params[i]? = some (.inp, t) → i ∉ sinksOf as ∧ own i = false) ∧
    (∀ i b t, fn.params[i]? = some (.inout b, t) → i ∉ sinksOf as ∧ i ∉ ov) ∧
    (fn.params.length ∈ ov → own fn.params.length = fn.resOwn) ∧
    (J = true → fn.resOwn = false) := by
  unfold startB at h
  simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, List.mem_range] at h
  obtain ⟨⟨⟨hlt, hps⟩, hres⟩, hJ⟩ := h
  have hi : ∀ i, i < fn.params.length → _ := hps
  refine ⟨hlt, fun i t hi' => ?_, fun i t hi' => ?_, fun i b t hi' => ?_, fun hn => ?_, fun hj => ?_⟩
  · have := hps i (List.getElem?_eq_some_iff.mp hi').1
    rw [hi'] at this
    simpa [List.contains_iff_mem] using this
  · have := hps i (List.getElem?_eq_some_iff.mp hi').1
    rw [hi'] at this
    simpa [List.contains_iff_mem] using this
  · have := hps i (List.getElem?_eq_some_iff.mp hi').1
    rw [hi'] at this
    simpa [List.contains_iff_mem] using this
  · simp only [Bool.or_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true, beq_iff_eq] at hres
    rcases hres with hr | hr
    · rw [List.contains_iff_mem.mpr hn] at hr; cases hr
    · exact hr
  · subst hj; simpa using hJ

/-- The parameters moved in are the `sink` ones. -/
theorem startB_sink {fn : Fn} {own : Var → Bool} {J : Bool} {ov : List Var}
    {as : List (Var × Option Var)} (h : startB fn own J ov as = true) {p : Var}
    (hp : p ∈ sinksOf as) : ∃ t, fn.params[p]? = some (.sink, t) := by
  obtain ⟨hlt, -, hin, hio, -⟩ := startB_sound h
  obtain ⟨⟨md, t⟩, hpt⟩ : ∃ q, fn.params[p]? = some q :=
    ⟨_, List.getElem?_eq_getElem (hlt p hp)⟩
  cases md with
  | sink => exact ⟨t, hpt⟩
  | inp => exact absurd hp (hin p t hpt).1
  | inout b => exact absurd hp (hio p b t hpt).1

/-- A callee slot past the caller's store is the bound parameters' store's
    there, but the result slot. -/
theorem callStart_st_hi {m m1 : Mem} {fn : Fn} {x : Var} (hx : x < m.nv) {y : Nat}
    (hy : y ≠ fn.params.length) :
    (callStart m m1 fn x).st (m.nv + y) = m1.st (m.nv + y) := by
  have h1 : m.nv + y ≠ m.nv + fn.params.length := fun e => hy (Nat.add_left_cancel e)
  have h2 : m.nv + y ≠ x := fun e => by
    have : (m.nv + y : Nat) < m.nv := e ▸ hx
    omega
  simp [callStart, Mem.set, upd_ne _ _ h1, upd_ne _ _ h2]

/-- A typed call's renaming tells its callee's variables apart: an `inout`
    argument is a caller slot, below the frame, and no two `inout`
    parameters share one (`CallT`). -/
theorem letcall_callRen_inj {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    ∀ v w, callRen fn.params args m.nv v = callRen fn.params args m.nv w → v = w := by
  obtain ⟨hlen, hne⟩ := letcall_moves_ne ht hf
  have hlt := letcall_args_lt ht
  have hin : ∀ v b t, fn.params[v]? = some (.inout b, t) →
      ∃ hv : v < fn.params.length, args.getD v 0 < m.nv ∧ fn.params[v].1.moves = true := by
    intro v b t h
    obtain ⟨hv, hve⟩ := List.getElem?_eq_some_iff.mp h
    refine ⟨hv, hlt _ ?_, by rw [hve]; rfl⟩
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (hlen ▸ hv)]
    exact List.getElem_mem _
  have key : ∀ u, (∃ b t, fn.params[u]? = some (.inout b, t) ∧
      callRen fn.params args m.nv u = args.getD u 0) ∨
      callRen fn.params args m.nv u = m.nv + u := by
    intro u; unfold callRen; split
    · rename_i b t hu; exact Or.inl ⟨b, t, hu, rfl⟩
    · exact Or.inr rfl
  have hbig : ∀ u w, args.getD u 0 < m.nv → args.getD u 0 ≠ m.nv + w := fun u w hu e =>
    absurd (e ▸ hu) (Nat.not_lt.mpr (Nat.le_add_right _ _))
  intro v w h
  rcases key v with ⟨b, t, hv, ev⟩ | ev <;> rcases key w with ⟨b', t', hw, ew⟩ | ew <;>
    rw [ev, ew] at h
  · obtain ⟨hvl, -, hvm⟩ := hin v b t hv
    obtain ⟨hwl, -, -⟩ := hin w b' t' hw
    exact Decidable.byContradiction fun hvw => hne v hvl hvm w hwl (Ne.symm hvw) h.symm
  · exact absurd h (hbig v w (hin v b t hv).2.1)
  · exact absurd h.symm (hbig w v (hin w b' t' hw).2.1)
  · exact Nat.add_left_cancel h

/-- The callee's slots when its body starts, against a record's `startB`: a
    moved-in parameter owns the value its argument owned; any other slot of
    the frame owns as `own` says, and owns only where it is the result slot,
    empty, of a function whose result is owned. -/
theorem callStart_frame {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn)
    (hb : BindParams m fn.params args m.nv 0 m1) (hx : x < m.nv)
    {own : Var → Bool} {J : Bool} {ov : List Var} {as : List (Var × Option Var)}
    (hsb : startB fn own J ov as = true) :
    (∀ p ∈ sinksOf as, ∃ v, (callStart m m1 fn x).st (callRen fn.params args m.nv p) =
        some ⟨true, some v⟩ ∧ own p = true) ∧
    (∀ y ∈ ov, y ∉ sinksOf as → ∀ sl, (callStart m m1 fn x).st (callRen fn.params args m.nv y) = some sl →
        sl.own = own y ∧ (sl.own = true → sl.val = none ∧ fn.resOwn = true)) := by
  obtain ⟨hslt, hsk, hin, hio, hres, -⟩ := startB_sound hsb
  have hlt := letcall_args_lt ht
  obtain ⟨_, Γ, -, -, -, hmi⟩ := ht
  have hren : ∀ y, (∀ b t, fn.params[y]? ≠ some (.inout b, t)) →
      callRen fn.params args m.nv y = m.nv + y := by
    intro y hy; unfold callRen; split
    · rename_i b t h; exact absurd h (hy b t)
    · rfl
  refine ⟨fun p hp => ?_, fun y hy hys sl hsl => ?_⟩
  · obtain ⟨p, rfl⟩ : ∃ q : Nat, q = p := ⟨_, rfl⟩
    obtain ⟨t, hpt⟩ := startB_sink hsb hp
    obtain ⟨v, hv, -⟩ := bindParams_sinkAt hb hlt hpt
    refine ⟨v, ?_, (hsk p t hpt).2⟩
    have hpn : p ≠ fn.params.length := fun e => by
      have h1 : p < fn.params.length := hslt p hp
      omega
    rw [hren p (fun b t' h => by rw [hpt] at h; cases h), callStart_st_hi hx hpn]
    simpa using hv
  · obtain ⟨y, rfl⟩ : ∃ q : Nat, q = y := ⟨_, rfl⟩
    rcases hpy : fn.params[y]? with _ | ⟨md, t⟩
    · -- no parameter: the result slot, or a local, empty in the caller's store
      rw [hren y (fun b t h => by rw [hpy] at h; cases h)] at hsl
      by_cases hyn : y = fn.params.length
      · subst hyn
        simp [callStart, Mem.set] at hsl
        subst hsl
        exact ⟨(hres hy).symm, fun h => ⟨rfl, h⟩⟩
      · rw [callStart_st_hi hx hyn] at hsl
        have hge : fn.params.length ≤ y := List.getElem?_eq_none_iff.mp hpy
        rw [bindParams_other hb (y := m.nv + y) (fun h => by
            have h2 : m.nv + y < m.nv := hlt _ h
            omega) (fun j hj h => by
            have h' : (m.nv + y : Nat) = m.nv + 0 + j := h; omega)] at hsl
        have h3 : m.nv + y < m.nv := hmi.nvSt (m.nv + y) (by rw [hsl]; rfl)
        omega
    · cases md with
      | sink => exact absurd (hsk y t hpy).1 hys
      | inout b => exact absurd hy (hio y b t hpy).2
      | inp =>
        obtain ⟨v, hv⟩ := bindParams_inpAt hb hlt hpy
        have hyn : y ≠ fn.params.length := fun e => by
          have h4 : y < fn.params.length := (List.getElem?_eq_some_iff.mp hpy).1
          omega
        rw [hren y (fun b t' h => by rw [hpy] at h; cases h), callStart_st_hi hx hyn] at hsl
        rw [show m.nv + 0 + y = m.nv + y by omega, hsl] at hv
        cases hv
        exact ⟨(hin y t hpy).2.symm, fun h => by cases h⟩

/-- The callee's body is the redex of what a call becomes, inside its
    parameters' scopes and the frozen caller (`A2.callStmt`). -/
theorem callStmt_redex (fn : Fn) (args : List Var) (base : Nat) (x : Var) (k : Stmt) :
    ∃ K0, Redex (callStmt fn args base x k) K0
      (.frozen ((List.range base).filter (fun v => !(inoutArgs fn.params args).contains v))
        (inoutArgs fn.params args)
        (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base)))) := by
  unfold callStmt callIn resFrame
  split
  · exact ⟨_, .scope (.seq (.scopeD (.seq .here)))⟩
  · exact ⟨_, .scope (.seq (.scope (.seq .here)))⟩

/-- **A certificate's record at a call** (AGORA-1199). A caller state that
    A2's invariant holds of (what `A2.reach_ok` gives of every reachable
    state: typed, `Inv`, `Closed`, the code, `HZ`) whose redex is a call of
    `fn` steps to the call's inside (`A2.Step.letcall`), whose body runs
    from the store that step and its sweep leave. Every run of that body
    that ends has a path prefix of the extracted graph from the entry whose
    operations, read through the map and then a bijection of the slots that
    is `callRen` on the body's variables, run to a state the end store is
    related to on the callee's frame (`SK.ovars`, renamed). Nothing about
    the call's start is left to assume: the arguments a `sink` parameter
    receives are owned and moved, their ids allocated and disjoint
    (`HeapOK` of that state); the `in` parameters borrow, the `inout` ones
    stay the caller's, the result slot owns as the result does
    (`startB`), and `callRen` tells the body's variables apart (`CallT`). -/
theorem FnEmb.ok_at_call {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) (hP : ProgOK P) (hPc : ProgCodes P)
    {t : Stmt} {C : Stmt → Stmt} {x : Var} {f : Nat} {args : List Var} {k : Stmt}
    (hR : Redex t C (.letcall x f args k)) {ξ Γ F Δ} {m m1 m' : Mem}
    (ht : StmtT P ξ Γ F t Δ) (hi : A2.Inv m Γ F t) (hc : Closed Γ t)
    (hcd : MemCodes P m) (hsc : t.codesOK P) (hz : HZ m Γ t)
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    (hrun : Steps P (callStart m m1 fn x).sweepD
      (wrapParams fn.params m.nv 0 (fn.body.rename (callRen fn.params args m.nv))) (.ok m' .skip)) :
    ∃ s fc sm, ∃ as : List (Var × Option Var), ∃ β o b' ownMap' Dd,
      SK.ofStmt (regsOf E.regs) (fnRun fn) = some s ∧
      cfgs[ix]? = some fc ∧ maps[ix]? = some sm ∧
      (∃ b, (fc.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      D.SlotInj β ∧ (∀ v ∈ (fnRun fn).vars, β v = callRen fn.params args m.nv v) ∧
      D.PathPre fc.cfg 0 o ∧
      runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ E.R.map β) ∧
      FrameRelR ((s.ovars P).map (callRen fn.params args m.nv)) (E.R.map β) m'
        (regsOff (E.R.map β) (wipeSt Dd b')) ownMap' := by
  obtain ⟨ξ0, Γ0, F0, Δ0, ht0, hi0⟩ := hR.typed ξ Γ F Δ ht hi
  have hT : TypedAt P m (.letcall x f args k) := ⟨ξ0, Γ0, F0, Δ0, ht0, hi0.toMInv⟩
  have hxl : x < m.nv := hi0.nvS x (by simp [Stmt.vars])
  have hst : Step P m t (.ok (callStart m m1 fn x) (C (callStmt fn args m.nv x k))) := by
    rw [hR.eq]; exact hR.step (Step.letcall hf hx hb)
  obtain ⟨ξ', Γ', F', Δ', ht', hi', hc', hcd', hsc', hz', -⟩ :=
    RunInvS.pres (S := []) hP hPc ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, by simp⟩ hst
  obtain ⟨K0, hK0⟩ := callStmt_redex fn args m.nv x k
  have hR' := Redex.trans (Redex.rehole hR (callStmt fn args m.nv x k)) hK0
  obtain ⟨s, fc, sm, as, β, hs, -, hfc, hsm, hb0, hstB, hβ, hβv, hgo⟩ :=
    FnEmb.ok_inflight hok hchk hl args m.nv
      (fun v _ w _ h => letcall_callRen_inj hT hf v w h)
  obtain ⟨hsk, hfr⟩ := callStart_frame hT hf hb hxl hstB
  have hheap : HeapOK (callStart m m1 fn x).sweepD := hi'.heap
  obtain ⟨o, b', ow, Dd, h1, h2, h3, h4⟩ := hgo hP hPc hR' ht' hi' hc' hcd' hsc' hz' hrun
    (fun p hp => by
      obtain ⟨v, hv, hown⟩ := hsk p hp
      exact ⟨v, by simpa using hv, hown,
        fun i hi => hheap.alloc _ v (by simpa [OwnedAt] using hv) i hi⟩)
    (fun p hp q hq hpq => by
      obtain ⟨v, hv, -⟩ := hsk p hp
      obtain ⟨w, hw, -⟩ := hsk q hq
      have hne : callRen fn.params args m.nv p ≠ callRen fn.params args m.nv q :=
        fun e => hpq (letcall_callRen_inj hT hf p q e)
      simp only [idsAt, Mem.sweepD_st, hv, hw]
      exact hheap.disj _ _ v w hne (by simpa [OwnedAt] using hv) (by simpa [OwnedAt] using hw))
    (fun y hy hys sl hsl => by
      obtain ⟨e1, e2⟩ := hfr y hy hys sl (by simpa using hsl)
      exact ⟨e1, fun h => (e2 h).1⟩)
    (by
      cases hJ : E.J
      · exact Or.inl rfl
      · refine Or.inr fun y hy hys ⟨v, hv⟩ => ?_
        have hro := (startB_sound hstB).2.2.2.2.2 hJ
        have := ((hfr y hy hys _ (by simpa using hv)).2 rfl).2
        rw [hro] at this; cases this)
  exact ⟨s, fc, sm, as, β, o, b', ow, Dd, hs, hfc, hsm, hb0, hβ, hβv, h1, h2, h3, h4⟩

end D.Tie
