module

public import D.EmbAt
public import A3.SpawnOld
public import A2.DrainFrame

@[expose] public section

/-!
# A certificate's record, run while its call is in flight (AGORA-1199, steps b and c)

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

`FnEmb.ok_at_call` starts that run at the call's own step, with nothing
about the call's start assumed, and `letcall_settle` shows the step reaps
nothing. `FnEmb.ok_program` is the whole-program statement: every call
that a run of the program reaches, of a function the certificate embeds,
steps into a callee whose every ending run matches its graph.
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

/-- `A3.Redex.typed` with `HZ` too: the frames type their body in the
    context they are typed in, and what the context holds reaches nothing
    else there (`HeldZ`'s inversions, as `A2.preserve` takes them; AGORA-1274). -/
theorem _root_.A3.Redex.typedZ {s r : Stmt} {K : Stmt → Stmt} (hR : Redex s K r) {P : Prog} {m : Mem} :
    ∀ ξ Γ F Δ, StmtT P ξ Γ F s Δ → A2.Inv m Γ F s → HZ m Γ s →
      ∃ ξ' Γ' F' Δ', StmtT P ξ' Γ' F' r Δ' ∧ A2.Inv m Γ' F' r ∧ HZ m Γ' r := by
  induction hR with
  | here => exact fun ξ Γ F Δ ht hi hz => ⟨ξ, Γ, F, Δ, ht, hi, hz⟩
  | @seq a b r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.seq a b = S at ht hi hz
    induction ht with
    | seq _ ha _ _ _ => cases hS; exact ih _ _ _ _ ha hi.seqIn ⟨Z, hz.seqIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @scope x s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.scope x s = S at ht hi hz
    induction ht with
    | scope hxE _ hs _ _ =>
      cases hS
      obtain ⟨Ex, hx, hnrb⟩ := hxE
      exact ih _ _ _ _ hs (hi.scopeIn hx hnrb) ⟨Z, hz.scopeIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @rbind p s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.rbind p s = S at ht hi hz
    induction ht with
    | rbind hp _ _ hanch _ hs _ _ =>
      cases hS
      have hps : p ∉ s.spine := by
        have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
      exact ih _ _ _ _ hs (hi.rbindIn hp hanch) ⟨Z, hz.rbindIn hps⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @frozen z io s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hzz⟩
    generalize hS : Stmt.frozen z io s = S at ht hi hzz
    induction ht with
    | frozen hs hz _ _ => cases hS; exact ih _ _ _ _ hs (hi.frozenIn hz) ⟨Z, hzz.frozenIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hzz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @catchR x m0 s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.catchR x m0 s = S at ht hi hz
    induction ht with
    | catchR _ hs _ _ _ _ => cases hS; exact ih _ _ _ _ hs hi.catchIn ⟨Z, hz.catchRIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @scopeD x f s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.scopeD x f s = S at ht hi hz
    induction ht with
    | scopeD hxE _ hs _ _ _ _ _ _ =>
      cases hS
      obtain ⟨Ex, _, hx, hmo, _⟩ := hxE
      exact ih _ _ _ _ hs ((Inv.scopeD_iff.mp hi).scopeIn hx (by rw [hmo]; simp)) ⟨Z, hz.scopeDIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @scopeL k t x s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.scopeL k t x s = S at ht hi hz
    induction ht with
    | scopeL hxE _ hs _ _ =>
      cases hS
      obtain ⟨Ex, hx, hnrb, _⟩ := hxE
      exact ih _ _ _ _ hs (hi.scopeLIn hx hnrb) ⟨Z, hz.scopeLIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @block s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.block s = S at ht hi hz
    induction ht with
    | block hs _ =>
      cases hS
      exact ih _ _ _ _ hs (hi.respine rfl (fun v hv => hv) hi.catchOK hi.pinIn hi.dtorIn) ⟨Z, hz.blockIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS
  | @give w x n s r K _ ih =>
    intro ξ Γ F Δ ht hi ⟨Z, hz⟩
    generalize hS : Stmt.give w n x s = S at ht hi hz
    induction ht with
    | give _ hs _ _ _ _ =>
      cases hS
      exact ih _ _ _ _ hs (hi.respine rfl (fun v hv => by simp [Stmt.vars, hv]) hi.catchOK hi.pinIn hi.dtorIn)
        ⟨Z, hz.giveIn⟩
    | sub hw _ _ ih0 => exact ih0 hS (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
    | _ => cases hS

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
    (hσ : ∀ v ∈ (E.run fn).vars, ∀ w ∈ (E.run fn).vars,
      E.callR fn args base v = E.callR fn args base w → v = w) :
    ∃ s f sm as β, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      (∀ a ∈ as, a.1 ∈ s.ovars P) ∧ startB fn (ownOf E.own) E.J (s.ovars P) as = true ∧
      D.SlotInj β ∧ (∀ v ∈ (E.run fn).vars, β v = E.callR fn args base v) ∧
      ∀ (_hP : ProgOK P) (_hPc : ProgCodes P) (_hfn : fn ∈ P) {t : Stmt} {K : Stmt → Stmt} {z io : List Var}
        (_hR : Redex t K (.frozen z io (wrapParams fn.wps base 0 (fn.inB args base))))
        {ξ Γ F Δ} {m m' : Mem}
        (_ht : StmtT P ξ Γ F t Δ) (_hi : A2.Inv m Γ F t) (_hc : Closed Γ t)
        (_hcd : MemCodes P m) (_hsc : t.codesOK P) (_hz : HZ m Γ t)
        (_hrun : Steps P m (wrapParams fn.wps base 0 (fn.inB args base)) (.ok m' .skip))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st (E.callR fn args base p) = some ⟨true, some v⟩ ∧
          ownOf E.own p = true ∧ ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q →
          ∀ i ∈ idsAt m (E.callR fn args base p), i ∉ idsAt m (E.callR fn args base q))
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl,
          m.st (E.callR fn args base y) = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as →
          (m.st (E.callR fn args base y)).isSome = true → ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R.map β) ∧
          FrameRelR ((s.ovars P).map (E.callR fn args base)) (E.R.map β) m'
            (regsOff (E.R.map β) (wipeSt Dd b')) ownMap' ∧
          (∀ q C', E.fin = some (q, C') → fn.params.length ∈ s.ovars P ∧
            HandRun f.cfg (fun x => β (sm.φ x)) ((s.ovars P).map (E.callR fn args base))
              (E.R.map β) (E.callR fn args base fn.params.length) m') := by
  let σ := E.callR fn args base
  obtain ⟨L, hL⟩ := swps_ext σ (E.run fn).vars hσ
  have hβ := swps_bij L
  obtain ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hmid, has, hstB, hsim⟩ :=
    (FnEmb.ok_sound hok).sim_ren hchk hl hβ
  have hsv : ∀ v ∈ s.ovars P, swps L v = σ v := fun v hv =>
    hL v (hst ▸ SK.vars_sub s v (SK.ovars_sub P s v hv))
  have hbody (hsrc : fn.body.src = true) (hvars : ∀ v ∈ fn.body.vars, v < fn.nvars) :
      (E.run fn).rename (swps L) = wrapParams fn.wps base 0 (fn.inB args base) := by
    rw [← E.run_callR hsrc hvars, ← hst]
    exact SK.stmt_ren_congr s hmid (fun v hv => hL v (hst ▸ hv))
  have hsink : ∀ p ∈ sinksOf as, swps L p = σ p := fun p hp => by
    obtain ⟨r, hr⟩ := mem_sinksOf.mp hp
    exact hsv p (has _ hr)
  refine ⟨s, f, sm, as, swps L, hs, hst, hf, hsm, hb, has, hstB, hβ.inj, hL, ?_⟩
  intro hP hPc hfn t K z io hR ξ Γ F Δ m m' ht hi hc hcd hsc hz hrun hsk hdj hm hJ
  have hbody := hbody (hP fn hfn).1 (hP fn hfn).2.2.1
  have hRc := Redex.inFrozen hR
  have hK : K (.frozen z io (wrapParams fn.wps base 0 (fn.inB args base))) = t := hR.eq.symm
  let S := (s.ovars P).map (swps L)
  have hS : ∀ y ∈ S, y < m.nv := by
    intro y hy
    obtain ⟨ξ', Γ', F', Δ', -, hiB⟩ := (hRc (wrapParams fn.wps base 0 (fn.inB args base))).typed ξ Γ F Δ (hK ▸ ht) (hK ▸ hi)
    refine hiB.nvS y ?_
    obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
    have : swps L y0 ∈ ((E.run fn).rename (swps L)).vars := by
      rw [Stmt.vars_rename, ← hst]
      exact List.mem_map_of_mem (SK.vars_sub s y0 (SK.ovars_sub P s y0 h0))
    rwa [hbody] at this
  have hIs : RunInvS P S m (K (.frozen z io (s.ren (swps L)).stmt)) := by
    rw [SK.stmt_ren, hst, hbody, hK]
    exact ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, hS⟩
  obtain ⟨o, b', ow, Dd, h1, h2, h3, h4⟩ := hsim hP
    (fun m sk => RunInvS P S m (K (.frozen z io sk.stmt)))
    (fun m sk h => by
      obtain ⟨ξ, Γ, F, Δ, ht, hi, -, hcd, -, hz, hS⟩ := h
      obtain ⟨ξ', Γ', F', Δ', ht', hi', hz'⟩ := (hRc sk.stmt).typedZ ξ Γ F Δ ht hi hz
      exact ⟨hS, hcd, ⟨ξ', Γ', F', Δ', ht', hi', hz'⟩, hi'.catchOK⟩)
    (fun m sk m' s' h hst => h.step hP ((hRc sk.stmt).step hst))
    (fun m sk m' s2 h hst => h.pres hP hPc ((hRc sk.stmt).step hst))
    (by rw [hbody]; exact hrun) hIs
    (fun p hp => by rw [hsink p hp]; exact hsk p hp)
    (fun p hp q hq hpq => by rw [hsink p hp, hsink q hq]; exact hdj p hp q hq hpq)
    (fun y hy hny sl hsl => hm y hy hny sl (by
      have e := hsv y hy; simp only [σ] at e; rw [← e]; exact hsl))
    (hJ.imp id fun h y hy hny hs => h y hy hny (by
      have e := hsv y hy; simp only [σ] at e; rw [← e]; exact hs))
  obtain ⟨h4, h5⟩ := h4
  refine ⟨o, b', ow, Dd, h1, h2, h3, by rwa [List.map_congr_left hsv] at h4, ?_⟩
  intro q C' hf
  obtain ⟨hm, hh⟩ := h5 q C' hf
  refine ⟨hm, ?_⟩
  have e := hsv _ hm
  simp only [σ] at e
  rw [e, List.map_congr_left hsv] at hh
  exact hh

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
    obtain ⟨_, _, _, h4, _⟩ := h4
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
    (fn.params.length ∈ ov → own fn.params.length = true → fn.resOwn = true) ∧
    (J = true → own fn.params.length = false) := by
  unfold startB at h
  simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, List.mem_range] at h
  obtain ⟨⟨⟨hlt, hps⟩, hres⟩, hJ⟩ := h
  have hi : ∀ i, i < fn.params.length → _ := hps
  refine ⟨hlt, fun i t hi' => ?_, fun i t hi' => ?_, fun i b t hi' => ?_, fun hn ho => ?_, fun hj => ?_⟩
  · have := hps i (List.getElem?_eq_some_iff.mp hi').1
    rw [hi'] at this
    simpa [List.contains_iff_mem] using this
  · have := hps i (List.getElem?_eq_some_iff.mp hi').1
    rw [hi'] at this
    simpa [List.contains_iff_mem] using this
  · have := hps i (List.getElem?_eq_some_iff.mp hi').1
    rw [hi'] at this
    simpa [List.contains_iff_mem] using this
  · simp only [Bool.or_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hres
    rcases hres with (hr | hr) | hr
    · rw [List.contains_iff_mem.mpr hn] at hr; cases hr
    · rw [ho] at hr; cases hr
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
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k))
    (hb : BindParams m fn.params args m.nv 0 m1) (hx : x < m.nv)
    {own : Var → Bool} {J : Bool} {ov : List Var} {as : List (Var × Option Var)}
    (hsb : startB fn own J ov as = true) :
    (∀ p ∈ sinksOf as, ∃ v, (callStart m m1 fn x).st (callRen fn.params args m.nv p) =
        some ⟨true, some v⟩ ∧ own p = true) ∧
    (∀ y ∈ ov, y ∉ sinksOf as → ∀ sl, (callStart m m1 fn x).st (callRen fn.params args m.nv y) = some sl →
        (own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none) ∧
        (own y = true → y = fn.params.length)) := by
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
        exact ⟨hres hy, fun _ => rfl, fun _ => rfl⟩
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
        have ho := (hin y t hpy).2
        exact ⟨fun ht => (by rw [ho] at ht; cases ht), fun h => (by cases h),
          fun ht => (by rw [ho] at ht; cases ht)⟩

/-- An argument written back is passed as no other argument (`ThruArgsOK`). -/
theorem letcall_bk_other {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt} {fn : Fn}
    (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    ∀ p ∈ fn.thruBk, ∀ j < args.length, j ≠ p → args.getD j 0 ≠ args.getD p 0 := by
  intro p hp
  obtain ⟨_, Γ, F, Δ, ht, -⟩ := ht
  generalize hs : Stmt.letcall x f args k = s0 at ht
  induction ht with
  | letcall _ _ _ h4 =>
    cases hs
    obtain ⟨_, _, _, h4, _⟩ := h4
    obtain ⟨fn', hf', _, _, _, _, _, _, _, hthr⟩ := h4
    rw [hf] at hf'; cases hf'
    obtain ⟨_, _, _, _, _, _, _, _, _, hd, _⟩ := hthr.2 p (Fn.mem_thruBk.mp hp).1
    exact fun j hj hjp => (hd j hj hjp).2
  | letcallk _ _ _ h4 =>
    cases hs
    obtain ⟨fn', hf', _, _, _, _, _, _, _, hthr⟩ := h4
    rw [hf] at hf'; cases hf'
    obtain ⟨_, _, _, _, _, _, _, _, _, hd, _⟩ := hthr.2 p (Fn.mem_thruBk.mp hp).1
    exact fun j hj hjp => (hd j hj hjp).2
  | sub hw _ _ ih => exact ih hs
  | _ => cases hs

/-- What a direct call runs of its callee names a slot of the callee, or one
    of its write-back's. -/
theorem FnEmb.run_vars {E : FnEmb} {fn : Fn} (hvars : ∀ v ∈ fn.body.vars, v < fn.nvars) :
    ∀ v ∈ (E.run fn).vars, v < E.gb fn ∨ ∃ p ∈ fn.thruBk, v = E.gb fn + p := by
  have hgb := E.nvars_lt_gb fn
  have hw : ∀ (ps : List (PMode × Ty)) (i : Nat) (s : Stmt), ∀ v ∈ (wrapParams ps 0 i s).vars,
      v ∈ s.vars ∨ v < i + ps.length := by
    intro ps
    induction ps with
    | nil => intro i s v h; exact .inl h
    | cons p ps ih =>
      intro i s v h
      obtain ⟨v, rfl⟩ : ∃ w : Nat, w = v := ⟨_, rfl⟩
      rcases p with ⟨_ | _ | _, t⟩ <;> simp only [wrapParams, Stmt.vars, List.mem_cons] at h
      all_goals first
        | (rcases h with h | h
           · right; have h' : v = 0 + i := h; show v < i + (ps.length + 1); omega
           · exact (ih (i + 1) s v h).imp id fun h => by
               have h' : v < i + 1 + ps.length := h; show v < i + (ps.length + 1); omega)
        | exact (ih (i + 1) s v h).imp id fun h => by
            have h' : v < i + 1 + ps.length := h; show v < i + (ps.length + 1); omega
  intro v hv
  rcases hw _ _ _ v hv with h | h
  · rcases vars_backS _ _ v h with h | ⟨q, hq, h⟩
    · exact .inl (Nat.lt_trans (Nat.lt_of_lt_of_le (hvars v h) (Nat.le_add_left _ _)) hgb)
    · obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hq
      rcases h with rfl | rfl
      · exact .inr ⟨p, hp, rfl⟩
      · obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
        exact .inl (Nat.lt_trans (Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp ht).1 (Nat.le_add_right _ _)) hgb)
  · rw [Nat.zero_add, Fn.length_wps] at h
    exact .inl (Nat.lt_trans (Nat.lt_of_lt_of_le h (Nat.le_add_right _ _)) hgb)

/-- **The renaming of a direct call's inside tells its variables apart**
    (`letcall_callRen_inj`, and the arguments written back). -/
theorem letcall_callR_inj {P : Prog} (hP : ProgOK P) {m : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) (E : FnEmb) :
    ∀ v ∈ (E.run fn).vars, ∀ w ∈ (E.run fn).vars, E.callR fn args m.nv v = E.callR fn args m.nv w → v = w := by
  have hvars := (hP fn (List.mem_of_getElem? hf)).2.2.1
  obtain ⟨hlen, -⟩ := letcall_moves_ne ht hf
  have hlt := letcall_args_lt ht
  have hoth := letcall_bk_other ht hf
  have hpl : ∀ p ∈ fn.thruBk, p < args.length := fun p hp => by
    obtain ⟨t, h⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
    exact hlen ▸ (List.getElem?_eq_some_iff.mp h).1
  have hal : ∀ p, p < args.length → args.getD p 0 < m.nv := fun p hp => hlt _ (by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hp]; exact List.getElem_mem _)
  -- (a slot of the frame is no argument written back)
  have hmix : ∀ v < E.gb fn, ∀ p ∈ fn.thruBk, E.callR fn args m.nv v ≠ E.callR fn args m.nv (E.gb fn + p) := by
    intro v hv p hp e
    rw [E.callR_lt hv, E.callR_gb] at e
    rcases A2.callRen_cases fn.params args m.nv v with ⟨b, t, hvp, h⟩ | ⟨_, h⟩ <;> rw [h] at e
    · refine hoth p hp v (hlen ▸ (List.getElem?_eq_some_iff.mp hvp).1) (fun e' => ?_) e
      obtain ⟨t', h'⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
      rw [e', h'] at hvp; cases hvp
    · exact absurd (e ▸ hal p (hpl p hp)) (Nat.not_lt.mpr (Nat.le_add_right _ _))
  intro v hv w hw h
  rcases E.run_vars hvars v hv with hv | ⟨p, hp, rfl⟩ <;> rcases E.run_vars hvars w hw with hw | ⟨q, hq, rfl⟩
  · rw [E.callR_lt hv, E.callR_lt hw] at h; exact letcall_callRen_inj ht hf v w h
  · exact absurd h (hmix v hv q hq)
  · exact absurd h.symm (hmix w hw p hp)
  · rw [E.callR_gb, E.callR_gb] at h
    by_cases e : p = q
    · rw [e]
    · exact absurd h (hoth q hq p (hpl p hp) e)

/-- `callStart_frame`, on the slots of what a direct call runs (`E.run`): an
    argument written back is a borrow. -/
theorem callStart_frameR {P : Prog} (_hP : ProgOK P) {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) (hxn : m.st x = none)
    (hb : BindParams m fn.params args m.nv 0 m1) (hx : x < m.nv)
    {E : FnEmb} {J : Bool} {ov : List Var} {as : List (Var × Option Var)}
    (hsb : startB fn (ownOf E.own) J ov as = true)
    (hov : ∀ y ∈ ov, y < E.gb fn ∨ ∃ p ∈ fn.thruBk, y = E.gb fn + p) :
    (∀ p ∈ sinksOf as, ∃ v, (callStart m m1 fn x).st (E.callR fn args m.nv p) =
        some ⟨true, some v⟩ ∧ ownOf E.own p = true) ∧
    (∀ y ∈ ov, y ∉ sinksOf as → ∀ sl, (callStart m m1 fn x).st (E.callR fn args m.nv y) = some sl →
        (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none) ∧
        (ownOf E.own y = true → y = fn.params.length)) := by
  obtain ⟨h1, h2⟩ := callStart_frame ht hb hx hsb
  refine ⟨fun p hp => ?_, fun y hy hys sl hsl => ?_⟩
  · have hpl := (startB_sound hsb).1 p hp
    rw [E.callR_lt (Nat.lt_trans (Nat.lt_of_lt_of_le hpl (Nat.le_add_right _ _)) (E.nvars_lt_gb fn))]
    exact h1 p hp
  · rcases hov y hy with h | ⟨p, hp, rfl⟩
    · rw [E.callR_lt h] at hsl; exact h2 y hy hys sl hsl
    · rw [E.callR_gb] at hsl
      obtain ⟨v, hv⟩ := letcall_bk_start ht hf hxn hb (args.getD p 0) (List.mem_map.mpr ⟨p, hp, rfl⟩)
      rw [hsl] at hv; cases hv
      exact ⟨fun h => (by rw [E.own_gb] at h; cases h), fun h => (by cases h), fun h => (by rw [E.own_gb] at h; cases h)⟩

/-- The callee's body is the redex of what a call becomes, inside its
    parameters' scopes and the frozen caller (`A2.callStmt`). -/
theorem callStmt_redex (fn : Fn) (args : List Var) (base : Nat) (x : Var) (k : Stmt) :
    ∃ K0, Redex (callStmt fn args base x k) K0
      (.frozen ((List.range base).filter (fun v => !(fn.ownArgs args).contains v))
        (inoutArgs fn.params args)
        (wrapParams fn.wps base 0 (fn.inB args base))) := by
  unfold callStmt callIn resFrame
  split
  · exact ⟨_, .scope (.seq (.scopeD (.seq .here)))⟩
  · exact ⟨_, .scope (.seq (.scope (.seq .here)))⟩

/-! ### The sweep after a call marks nothing (AGORA-1199, step c)

`Steps` ends each step with the marking sweep and then settles: it reaps
the orphans the sweep marked. A call's step reaps nothing: the store it
steps from is settled (the sweep left no orphan), so every block of it is
reached from its slots (`Settled.reached`); binding the parameters moves a
`sink` argument's value to its parameter's slot and lends the `in` ones,
and the result slots are set to hold nothing, so every value the slots
rooted is still rooted (`bindParams_vals`, `callStart_vals`) and the blocks
are as they were: nothing is a candidate to mark (`Settled.noOrphan_of_roots`). -/

/-- Every block of a settled store is reached from its slots. -/
theorem settled_reached {m : Mem} (h : Settled m) {k : Nat} {bl : Blk} (hk : m.blk k = some bl) :
    Reached m.vals m.blk k := by
  obtain ⟨W, rfl, hn⟩ := h
  have hn' : ∀ k n f u p, sweepBlkD W.vals W.blk k ≠ some ⟨Ty.nest n (.dtor f u), .dead, some p⟩ :=
    fun k n f u p e => hn ⟨k, n, f, u, p, e⟩
  change sweepBlkD W.vals W.blk k = some bl at hk
  rcases sweepBlkD_some hk with ⟨_, hr⟩ | ⟨bl0, hk0, _, hp, rfl⟩
  · exact Reached.sweepBlkD (fun v hv => Or.inl (Or.inl hv)) (hr.roots (sweepBlkD_roots hn'))
  · exfalso
    rcases hp with ⟨⟨⟨n, f, u, p, kd, -, he⟩, -⟩, -⟩ | ⟨n, f, u, p, he⟩
    · rw [he] at hk0; cases hk0; exact hn' k n f u p hk
    · rw [he] at hk0; cases hk0; exact hn' k n f u p hk

/-- **A step that keeps the blocks and every root of a settled store leaves
    the marking sweep nothing to mark.** -/
theorem settled_noOrphan_of_roots {m m' : Mem} (h : Settled m) (hb : m'.blk = m.blk)
    (hv : ∀ v, m.vals v → m'.vals v) : ¬ Orphan m'.sweepD := by
  rintro ⟨k, n, f, u, p, hk⟩
  have hn : ¬ Orphan m := by obtain ⟨_, _, hn⟩ := h; exact hn
  change sweepBlkD m'.vals m'.blk k = _ at hk
  rcases sweepBlkD_some hk with ⟨hk1, _⟩ | ⟨bl0, hk0, _, hp, hbl⟩
  · exact hn ⟨k, n, f, u, p, hb ▸ hk1⟩
  · rcases hp with ⟨⟨⟨n0, f0, u0, p0, kd0, hkd0, he⟩, hnr⟩, -⟩ | ⟨n', f', u', p', he⟩
    · rw [hb] at he
      exact hnr ((settled_reached h he).mono (fun v hv' => Or.inl (hv v hv')) (fun k bl e => hb ▸ e))
    · exact hn ⟨k, n', f', u', p', hb ▸ he⟩

/-- Binding the parameters leaves a slot below the base that held nothing
    holding nothing. -/
theorem bindParams_none : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → m.st y = none → m'.st y = none := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ h => h
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy h
    exact ih hy (by simp [upd_ne _ _ (Nat.ne_of_lt (Nat.lt_of_lt_of_le hy (Nat.le_add_right _ _))), h])
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy h
    have hya : y ≠ a := fun e => by rw [e, ha] at h; cases h
    exact ih hy (by simp [upd_ne _ _ (Nat.ne_of_lt (Nat.lt_of_lt_of_le hy (Nat.le_add_right _ _))),
      upd_ne _ _ hya, h])
  | inout _ ih => exact ih

/-- **Binding the parameters keeps every root**: a `sink` argument's value
    moves to its parameter's slot, an `in` parameter's slot is a fresh one. -/
theorem bindParams_vals : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → (∀ a ∈ as, a < base) → (∀ j, m.st (base + i + j) = none) →
      ∀ v, m.vals v → m'.vals v := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ _ _ h => h
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro hlt hfr w ⟨y, sl', hy, hr⟩
    have hyi : y ≠ base + i := fun e => by
      have := hfr 0; rw [Nat.add_zero, ← e, hy] at this; cases this
    refine ih (fun a h => hlt a (List.mem_cons_of_mem _ h)) (fun j => ?_) w
      ⟨y, sl', by simp [upd_ne _ _ hyi, hy], hr⟩
    have := hfr (j + 1)
    simp only [Mem.set_st]
    rw [upd_ne _ _ (show base + (i + 1) + j ≠ base + i by omega),
      show base + (i + 1) + j = base + i + (j + 1) by omega]
    exact this
  | @sink m m' t ps a as base i v ha _ ih =>
    intro hlt hfr w ⟨y, sl', hy, hr⟩
    have hab : (a : Nat) < base := hlt a List.mem_cons_self
    have hyi : y ≠ base + i := fun e => by
      have := hfr 0; rw [Nat.add_zero, ← e, hy] at this; cases this
    have hai : a ≠ base + i := Nat.ne_of_lt (Nat.lt_of_lt_of_le hab (Nat.le_add_right _ _))
    refine ih (fun a h => hlt a (List.mem_cons_of_mem _ h)) (fun j => ?_) w ?_
    · have := hfr (j + 1)
      have hj : base + (i + 1) + j ≠ a :=
        Nat.ne_of_gt (Nat.lt_of_lt_of_le hab (by omega : base ≤ base + (i + 1) + j))
      simp only [Mem.set_st]
      rw [upd_ne _ _ (show base + (i + 1) + j ≠ base + i by omega), upd_ne _ _ hj,
        show base + (i + 1) + j = base + i + (j + 1) by omega]
      exact this
    · by_cases hya : y = a
      · subst hya
        rw [ha] at hy; cases hy
        rcases hr with e | ⟨_, _, _, _, e, -⟩
        · cases e; exact ⟨base + i, _, by simp, Or.inl rfl⟩
        · cases e
      · exact ⟨y, sl', by simp [upd_ne _ _ hyi, upd_ne _ _ hya, hy], hr⟩
  | @inout m m' b t0 ps a as base i _ ih =>
    intro hlt hfr
    exact ih (fun a h => hlt a (List.mem_cons_of_mem _ h)) (fun j => by
      have := hfr (j + 1); rwa [show base + (i + 1) + j = base + i + (j + 1) by omega])

/-- **A call's start keeps every root of the store it steps from.** -/
theorem callStart_vals {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} {Γ : Ctx} (ht : TypedAt P m (.letcall x f args k)) (hn : MInv m Γ)
    (hx : m.st x = none) (hxl : x < m.nv) (hb : BindParams m fn.params args m.nv 0 m1) :
    ∀ v, m.vals v → (callStart m m1 fn x).vals v := by
  have hlt := letcall_args_lt ht
  have hfr : ∀ j : Nat, m.st (m.nv + j) = none := by
    intro j
    cases e : m.st (m.nv + j) with
    | none => rfl
    | some _ =>
      have h1 := hn.nvSt (m.nv + j) (by rw [e]; rfl)
      exact absurd h1 (Nat.not_lt.mpr (Nat.le_add_right _ _))
  intro v hv
  obtain ⟨y, sl, hy, hr⟩ := bindParams_vals hb hlt (fun j => by rw [Nat.add_zero]; exact hfr j) v hv
  have hyx : y ≠ x := fun e => by
    rw [e, bindParams_none hb hxl hx] at hy; cases hy
  have hyn : y ≠ m.nv + fn.params.length := fun e => by
    have hno : m.nv + fn.params.length ∉ args := fun h => by
      have h' : m.nv + fn.params.length < m.nv := hlt _ h
      omega
    have hk : ∀ j, j < fn.params.length → m.nv + fn.params.length ≠ m.nv + 0 + j := by
      intro j hj; omega
    rw [e, bindParams_other hb hno hk, hfr] at hy
    cases hy
  exact ⟨y, sl, by simp [callStart, upd_ne _ _ hyn, upd_ne _ _ hyx, hy], hr⟩

/-- **The call's step reaps nothing**: from a settled store, the sweep
    after `A2.Step.letcall` marks no orphan, so the run goes on from the
    store that step and its sweep leave (`FnEmb.ok_at_call`'s start). -/
theorem letcall_settle {P : Prog} {m m1 m2 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} {s2 : Stmt} {Γ : Ctx} (ht : TypedAt P m (.letcall x f args k)) (hn : MInv m Γ)
    (hS : Settled m) (hx : m.st x = none) (hxl : x < m.nv)
    (hb : BindParams m fn.params args m.nv 0 m1) {s1 : Stmt}
    (hset : Settle P (callStart m m1 fn x).sweepD s1 m2 s2) :
    m2 = (callStart m m1 fn x).sweepD ∧ s2 = s1 :=
  settle_of_noOrphan hset (settled_noOrphan_of_roots hS (by simp [callStart, BindParams.blk hb])
    (callStart_vals ht hn hx hxl hb))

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
      (wrapParams fn.wps m.nv 0 (fn.inB args m.nv)) (.ok m' .skip)) :
    ∃ s fc sm, ∃ as : List (Var × Option Var), ∃ β o b' ownMap' Dd,
      SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧
      cfgs[ix]? = some fc ∧ maps[ix]? = some sm ∧
      (∃ b, (fc.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      D.SlotInj β ∧ (∀ v ∈ (E.run fn).vars, β v = E.callR fn args m.nv v) ∧
      D.PathPre fc.cfg 0 o ∧
      runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ E.R.map β) ∧
      FrameRelR ((s.ovars P).map (E.callR fn args m.nv)) (E.R.map β) m'
        (regsOff (E.R.map β) (wipeSt Dd b')) ownMap' ∧
      (∀ q C', E.fin = some (q, C') → fn.params.length ∈ s.ovars P ∧
        HandRun fc.cfg (fun x => β (sm.φ x)) ((s.ovars P).map (E.callR fn args m.nv))
          (E.R.map β) (E.callR fn args m.nv fn.params.length) m') := by
  obtain ⟨ξ0, Γ0, F0, Δ0, ht0, hi0⟩ := hR.typed ξ Γ F Δ ht hi
  have hT : TypedAt P m (.letcall x f args k) := ⟨ξ0, Γ0, F0, Δ0, ht0, hi0.toMInv⟩
  have hxl : x < m.nv := hi0.nvS x (by simp [Stmt.vars])
  have hst : Step P m t (.ok (callStart m m1 fn x) (C (callStmt fn args m.nv x k))) := by
    rw [hR.eq]; exact hR.step (Step.letcall hf hx hb)
  obtain ⟨ξ', Γ', F', Δ', ht', hi', hc', hcd', hsc', hz', -⟩ :=
    RunInvS.pres (S := []) hP hPc ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, by simp⟩ hst
  obtain ⟨K0, hK0⟩ := callStmt_redex fn args m.nv x k
  have hR' := Redex.trans (Redex.rehole hR (callStmt fn args m.nv x k)) hK0
  obtain ⟨s, fc, sm, as, β, hs, hst', hfc, hsm, hb0, has, hstB, hβ, hβv, hgo⟩ :=
    FnEmb.ok_inflight hok hchk hl args m.nv
      (letcall_callR_inj hP hT hf E)
  have hmem := List.mem_of_getElem? hf
  have hsinkv : ∀ p ∈ sinksOf as, p ∈ (E.run fn).vars := fun p hp => by
    obtain ⟨r, hr⟩ := mem_sinksOf.mp hp
    exact hst' ▸ SK.vars_sub s p (SK.ovars_sub P s p (has _ hr))
  obtain ⟨hsk, hfr⟩ := callStart_frameR hP hT hf hx hb hxl hstB
    (fun y hy => FnEmb.run_vars (E := E) (hP fn hmem).2.2.1 y (hst' ▸ SK.vars_sub s y (SK.ovars_sub P s y hy)))
  have hheap : HeapOK (callStart m m1 fn x).sweepD := hi'.heap
  obtain ⟨o, b', ow, Dd, h1, h2, h3, h4⟩ := hgo hP hPc hmem hR' ht' hi' hc' hcd' hsc' hz' hrun
    (fun p hp => by
      obtain ⟨v, hv, hown⟩ := hsk p hp
      exact ⟨v, by simpa using hv, hown,
        fun i hi => hheap.alloc _ v (by simpa [OwnedAt] using hv) i hi⟩)
    (fun p hp q hq hpq => by
      obtain ⟨v, hv, -⟩ := hsk p hp
      obtain ⟨w, hw, -⟩ := hsk q hq
      have hne : E.callR fn args m.nv p ≠ E.callR fn args m.nv q :=
        fun e => hpq (letcall_callR_inj hP hT hf E p (hsinkv p hp) q (hsinkv q hq) e)
      simp only [idsAt, Mem.sweepD_st, hv, hw]
      exact hheap.disj _ _ v w hne (by simpa [OwnedAt] using hv) (by simpa [OwnedAt] using hw))
    (fun y hy hys sl hsl => by
      obtain ⟨e1, e2, -⟩ := hfr y hy hys sl (by simpa using hsl)
      exact ⟨e1, e2⟩)
    (by
      cases hJ : E.J
      · exact Or.inl rfl
      · refine Or.inr fun y hy hys hs => ?_
        cases hmy : (callStart m m1 fn x).sweepD.st (E.callR fn args m.nv y) with
        | none => rw [hmy] at hs; cases hs
        | some sl =>
          cases ho : ownOf E.own y
          · rfl
          · have hyr := (hfr y hy hys sl (by simpa using hmy)).2.2 ho
            have hro := (startB_sound hstB).2.2.2.2.2 hJ
            rw [hyr, hro] at ho; cases ho)
  exact ⟨s, fc, sm, as, β, o, b', ow, Dd, hs, hfc, hsm, hb0, hβ, hβv, h1, h2, h3, h4.1, h4.2⟩

/-- A typed call's result is a name the context does not bind yet. -/
theorem letcall_ctx_none {P : Prog} {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx} {x : Var}
    {f : Nat} {args : List Var} {k : Stmt} (ht : StmtT P ξ Γ F (.letcall x f args k) Δ) :
    Γ x = none := by
  generalize hs : Stmt.letcall x f args k = s0 at ht
  induction ht with
  | letcall _ h2 _ _ => cases hs; exact h2
  | letcallk _ h2 _ _ => cases hs; exact h2
  | sub hw _ _ ih => exact ((hw.1 x).1).mpr (ih hs)
  | _ => cases hs

/-- **Every call a program makes of a function its certificate embeds**
    (AGORA-1199, step c). `embs` lists the functions a certificate embeds:
    function `f` with its record `E` and graph `ix`, each checked
    (`FnEmb.ok`). From a configuration A2's soundness starts from
    (`A2.soundness`'s hypotheses) at a settled store (the marking sweep left
    no orphan: the empty store, or any store a run reaches, `Settled`), take
    any state the program's run reaches whose redex is a call of an
    embedded function. A2 steps it to the call's inside (`A2.Step.letcall`,
    for the parameters bound as `A2.BindParams` binds them, which a typed
    call does, `A2.callProgress`), the settling after that step reaps
    nothing (`letcall_settle`), and every run of the callee's body from the
    store that leaves that ends matches a path prefix of the callee's
    extracted graph, related on its frame (`FnEmb.ok_at_call`). Nothing about
    the call is assumed but that the program reached it. -/
theorem FnEmb.ok_program {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    (embs : List (Nat × FnEmb × Nat))
    (hemb : ∀ e ∈ embs, ∃ fn, P[e.1]? = some fn ∧ e.2.1.ok P cfgs maps e.2.2 fn = true)
    (hchk : D.checkCFGs cfgs = true) (hl : maps.all D.Lowers = true)
    (hP : ProgOK P) (hPc : ProgCodes P)
    {ξ : Exits} {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem}
    (hcd : MemCodes P m) (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hc : Closed Γ s)
    (hz : HZ m Γ s) (hS : Settled m)
    {m1 : Mem} {t : Stmt} (hs : Steps P m s (.ok m1 t))
    {C : Stmt → Stmt} {x : Var} {f : Nat} {args : List Var} {k : Stmt}
    (hR : Redex t C (.letcall x f args k)) {E : FnEmb} {ix : Nat} (he : (f, E, ix) ∈ embs) :
    ∃ fn, P[f]? = some fn ∧ ∀ mb, BindParams m1 fn.params args m1.nv 0 mb →
      Step P m1 t (.ok (callStart m1 mb fn x) (C (callStmt fn args m1.nv x k))) ∧
      (∀ m2 s2, Settle P (callStart m1 mb fn x).sweepD (C (callStmt fn args m1.nv x k)) m2 s2 →
        m2 = (callStart m1 mb fn x).sweepD ∧ s2 = C (callStmt fn args m1.nv x k)) ∧
      ∀ m', Steps P (callStart m1 mb fn x).sweepD
          (wrapParams fn.wps m1.nv 0 (fn.inB args m1.nv))
          (.ok m' .skip) →
        ∃ s fc sm, ∃ as : List (Var × Option Var), ∃ β o b' ownMap' Dd,
          SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧
          cfgs[ix]? = some fc ∧ maps[ix]? = some sm ∧
          (∃ b, (fc.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
          D.SlotInj β ∧ (∀ v ∈ (E.run fn).vars, β v = E.callR fn args m1.nv v) ∧
          D.PathPre fc.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R.map β) ∧
          FrameRelR ((s.ovars P).map (E.callR fn args m1.nv)) (E.R.map β) m'
            (regsOff (E.R.map β) (wipeSt Dd b')) ownMap' ∧
          (∀ q C', E.fin = some (q, C') → fn.params.length ∈ s.ovars P ∧
            HandRun fc.cfg (fun x => β (sm.φ x)) ((s.ovars P).map (E.callR fn args m1.nv))
              (E.R.map β) (E.callR fn args m1.nv fn.params.length) m') := by
  obtain ⟨fn, hf, hok⟩ := hemb _ he
  refine ⟨fn, hf, fun mb hb => ?_⟩
  obtain ⟨Γ1, ht1, hi1, hc1, hcd1, hsc1, hz1⟩ := reach_ok hP hPc ht hcd hsc hi hc hz hs
  have hS1 : Settled m1 := Steps.settled hs hS
  obtain ⟨ξ0, Γ0, F0, Δ0, ht0, hi0⟩ := hR.typed ξ Γ1 F Δ ht1 hi1
  have hT : TypedAt P m1 (.letcall x f args k) := ⟨ξ0, Γ0, F0, Δ0, ht0, hi0.toMInv⟩
  have hx : m1.st x = none := by
    have := hi0.toMInv.dom x; rw [letcall_ctx_none ht0] at this
    cases h : m1.st x <;> simp_all
  have hxl : x < m1.nv := hi0.nvS x (by simp [Stmt.vars])
  have hst : Step P m1 t (.ok (callStart m1 mb fn x) (C (callStmt fn args m1.nv x k))) := by
    rw [hR.eq]; exact hR.step (Step.letcall hf hx hb)
  exact ⟨hst, fun m2 s2 hset => letcall_settle hT hi0.toMInv hS1 hx hxl hb hset,
    fun m' hrun => FnEmb.ok_at_call hok hchk hl hP hPc hR ht1 hi1 hc1 hcd1 hsc1 hz1 hf hx hb hrun⟩

end D.Tie
