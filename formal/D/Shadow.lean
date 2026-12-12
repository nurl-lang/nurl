module

public import D.CallStep
public import D.ForceFlag
public import D.EmbDefs
public import D.EmbCheck

@[expose] public section

/-!
# The emitted order against the ideal one (AGORA-1130, step 2c-iv)

`LowK` (D/CallStep.lean) is an ideal lowering, and the graph nurl-cert emits
runs other operations in another order. Each difference listed in AGORA-1130
touches only slots the frame relation does not read at a step's end: a call's
registers, which `FrameRelR` wipes, or the panic journal where nothing reads
it. This file shows that a run of the emitted operations ends where the ideal
run ends, but for those slots.

`Ag J K a b`: two states agree but on the values and drop flags of the slots
of `K`, and on the journal unless `J` is false. `Shadow J K Z p q K' Z'`: the
operations `q` shadow `p`, from slots `K` that may differ to slots `K'`, with
`Z` and `Z'` slots whose flag is off on the ideal side (`Off`). An
operation runs on both sides when it reads no slot of `K`; one that makes its
slot afresh (`new`, `put`, `lent`, `copy` from an agreeing slot) makes them
agree there again. A quiet operation (a `copy`, `off` or `put`, a `read`, a
panic point, a journal operation when the journal is not compared) runs on one
side only; it changes no live block, so the slot it writes joins `K`. A
journal registration may move ahead of an operation that does not read the
journal (`jswap`).

**`Shadow.run`**: if both runs succeed from agreeing states, they end in
agreeing states. Success is the checker's (`D.checkCFG_prefix_sound`): every
finite execution of an accepted graph succeeds. `shadowB` decides a shadow by
evaluation, in one pass (`shadowB_sound`).

**`frameRelR_shadow`**: an ideal run that ends related to A2's store
(`FrameRelR`) is shadowed by an emitted run that ends related once its
registers are cleared (`regsOff`), as the emitted graph clears them, with
`off`, at a function's end (`runJOps_offs`), and its dead slots wiped
(`wipeSt`, as D/Sim.lean's `FrameRelD`): a slot whose scope ended with a
`dropForce` keeps its flag set on the emitted side, where the ideal run has
it off (`frameRelR_end`).

The differences this covers: a call's sinks back to back with the registers
cleared later; a panic point only where the callee may panic; a borrowed
argument read through a register; no journal operations where the journal is
off (`J = false`); a registration ahead of the slot's `new`. The checks below
run them on the shapes AGORA-1130 observed. A scope end that runs `dropForce`
only while the slot still owns: the checker takes `dropForce` only on a set
flag (`D.checkCFG_prefix_flags`, D/ForceFlag.lean), so `force` pairs the ideal
`drop x` with the emitted `dropForce x` (`dropForce_step`); `Shadow.run` takes
the emitted run's `D.runJCPreF`. A slot handed on: its flag was cleared on the
ideal side (`off`, which a move and a call's sink make) and nothing has set it again, so
the ideal `drop` changes nothing (`drop_off_id`) and the emitted graph has no
operation there (`gone`). `Shadow` follows the slots with their flag off
(`JOp.zs`, `zs_step`).

**`stepsK_emitted`**: the simulation of a whole run (`stepsK_low`) carried to
the emitted graph. If the graph has an execution from its entry that shadows
each lowering of the body, that execution runs (the checker's verdict) and
ends related to the run's last store once its registers are cleared and its
dead slots wiped. That execution comes from an embedding of the emitted shapes (D/ShadowEmb.lean).
-/

namespace D.Tie

open A2 A3

/-! `Ag`, the shadow of one operation and of a run (`Shadow`, `Shadow.run`) and its
check by evaluation (`shadowB_sound`) are in D/EmbCheck.lean, which a
certificate's check needs without the rest of this file. -/

/-! ## Back to the frame relation -/

/-- The state with the drop flags of the registers `R` cleared. -/
def regsOff (R : List D.Slot) (st : D.JState) : D.JState :=
  ⟨⟨st.fr.val, fun x => if x ∈ R then false else st.fr.flg x, st.fr.next⟩, st.live, st.lentB, st.jr⟩

/-- **Clearing the registers** one `off` each, as the emitted graph does at a
    function's end, is `regsOff`. -/
theorem runJOps_offs (R : List D.Slot) (st : D.JState) :
    runJOps (R.map .off) st = some (regsOff R st) := by
  induction R generalizing st with
  | nil =>
    obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
    simp [runJOps, regsOff]
  | cons r R ih =>
    simp only [List.map_cons, runJOps, D.stepJC, Option.bind_some, ih]
    simp only [regsOff, D.upd, List.mem_cons]
    congr 2
    congr 1
    funext x
    by_cases h1 : x ∈ R <;> by_cases h2 : x = r <;> simp [h1, h2]

/-- Every value a frame holds names a block it has made. -/
def ValsMade (st : D.JState) : Prop := ∀ s b, st.fr.val s = some b → b < st.fr.next

theorem stepJC_valsMade {st st' : D.JState} {o : D.JOp} (h : ValsMade st)
    (hs : D.stepJC st o = some st') : ValsMade st' := by
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  cases o <;> simp only [D.stepJC] at hs <;> (repeat' split at hs) <;> (try cases hs) <;>
    (try (simp only [Option.some.injEq] at hs; subst hs)) <;>
    first
    | exact h
    | (intro s b hb
       simp only [D.upd] at hb ⊢
       split at hb
       · first
         | (simp only [Option.some.injEq] at hb; omega)
         | cases hb
         | exact h _ _ hb
       · first | exact h s b hb | exact Nat.lt_succ_of_lt (h s b hb))

theorem runJOps_valsMade {p : List D.JOp} :
    ∀ {st st' : D.JState}, ValsMade st → runJOps p st = some st' → ValsMade st' := by
  induction p with
  | nil => intro st st' h hs; simp only [runJOps, Option.some.injEq] at hs; subst hs; exact h
  | cons o p ih =>
    intro st st' h hs
    obtain ⟨s1, h1, hs⟩ := runJOps_cons_some.mp hs
    exact ih (stepJC_valsMade h h1) hs

/-- A run with no registration leaves an empty journal empty. -/
theorem runJOps_jr_nil {q : List D.JOp} (hq : ∀ o ∈ q, ∀ s f, o ≠ .jpush s f) :
    ∀ {st st' : D.JState}, st.jr = [] → runJOps q st = some st' → st'.jr = [] := by
  induction q with
  | nil => intro st st' h hs; simp only [runJOps, Option.some.injEq] at hs; subst hs; exact h
  | cons o q ih =>
    intro st st' h hs
    obtain ⟨s1, h1, hs⟩ := runJOps_cons_some.mp hs
    refine ih (fun o' ho' => hq o' (List.mem_cons_of_mem _ ho')) ?_ hs
    have ho := hq o List.mem_cons_self
    obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
    simp only at h; subst h
    cases o <;> simp only [D.stepJC] at h1 <;> (repeat' split at h1) <;> (try cases h1) <;>
      (try (simp only [Option.some.injEq] at h1; subst h1)) <;> simp_all

/-! ## Dead slots at the end

A scope end of a slot that still owns runs `dropForce` in the emitted graph,
which leaves the slot's flag set, where the ideal run clears it (`off`): the
slot differs at the end but its flag is off on the ideal side. As in
D/Sim.lean (`FrameRelD`), such a dead slot is wiped (`wipeSt`): wiping slots
whose flag is off keeps a frame related (`frameRelR_wipe`), and the wiped
states agree there (`Ag.wipe`). -/

/-- **Wiping slots whose flag is off** keeps a frame related: `FrameRel` reads
    a slot's value only where its flag is set, and outside the variables,
    where the wipe leaves none. -/
theorem frameRel_wipe {S : List Var} {m : A2.Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} {Dd : List D.Slot} (h : FrameRel S m fr live ownMap)
    (hd : ∀ d ∈ Dd, fr.flg d = false) : FrameRel S m (wipe Dd fr) live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := fun s b hb => by
    simp only [wipe] at hb ⊢
    split at hb
    · cases hb
    · exact h.valMade s b hb
  outside := fun x hx => by
    simp only [wipe]
    by_cases hxd : x ∈ Dd
    · simp [hxd]
    · simp only [hxd, ite_false]; exact h.outside x hx
  addrLive := h.addrLive
  addrDisj := h.addrDisj
  ownIff := fun x hx => by
    have := h.ownIff x hx
    by_cases hxd : x ∈ Dd
    · have hf := hd x hxd
      simp only [wipe, hxd, ite_true]
      split
      · rename_i v hv
        rw [hv] at this
        rcases this with ⟨hv0, _⟩ | ⟨b, _, _, hf', _⟩
        · exact .inl ⟨hv0, trivial⟩
        · rw [hf] at hf'; cases hf'
      · trivial
    · simp only [wipe, hxd, ite_false]; exact this
  held := fun b hb => by
    obtain ⟨x, hx, v, hv, hval, hf, ho⟩ := h.held b hb
    have hxd : x ∉ Dd := fun hxd => by rw [hd x hxd] at hf; cases hf
    exact ⟨x, hx, v, hv, by simp [wipe, hxd, hval], by simp [wipe, hxd, hf], ho⟩
  uniqOwner := fun x y b hx hy hb hvx hfx hvy hfy => by
    by_cases hxd : x ∈ Dd
    · simp [wipe, hxd] at hfx
    · by_cases hyd : y ∈ Dd
      · simp [wipe, hyd] at hfy
      · simp only [wipe, hxd, hyd, ite_false] at hvx hfx hvy hfy
        exact h.uniqOwner x y b hx hy hb hvx hfx hvy hfy

theorem frameRelR_wipe {S R Dd : List D.Slot} {m : A2.Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : FrameRelR S R m st ownMap)
    (hd : ∀ d ∈ Dd, st.fr.flg d = false) : FrameRelR S R m (wipeSt Dd st) ownMap where
  disj := h.disj
  regFlg := fun r hr => by
    simp only [wipeSt, wipe]
    split
    · rfl
    · exact h.regFlg r hr
  regMade := fun r hr b hb => by
    simp only [wipeSt, wipe] at hb ⊢
    split at hb
    · cases hb
    · exact h.regMade r hr b hb
  lentMade := h.lentMade
  jrIn := h.jrIn
  jrNodup := h.jrNodup
  rel := by
    have he : scrub R (wipeSt Dd st).fr = wipe Dd (scrub R st.fr) := by
      simp only [scrub, wipeSt, wipe]
      congr 1
      funext x
      by_cases h1 : x ∈ R <;> by_cases h2 : x ∈ Dd <;> simp [h1, h2]
    rw [he]
    exact frameRel_wipe h.rel hd

/-- Wiped on both sides, the wiped slots agree. -/
theorem Ag.wipe {J : Bool} {K Dd : List D.Slot} {a b : D.JState} (h : Ag J K a b) :
    Ag J (K.filter (fun x => !Dd.contains x)) (wipeSt Dd a) (wipeSt Dd b) := by
  refine ⟨h.live, h.lentB, h.next, fun x hx => ?_, fun x hx => ?_, h.jr⟩ <;>
    simp only [wipeSt, D.Tie.wipe] <;> by_cases hd : x ∈ Dd <;> simp only [hd, ite_true, ite_false]
  · exact h.val x (fun hk => hx (List.mem_filter.mpr ⟨hk, by simpa using hd⟩))
  · exact h.flg x (fun hk => hx (List.mem_filter.mpr ⟨hk, by simpa using hd⟩))

theorem valsMade_wipe {Dd : List D.Slot} {st : D.JState} (h : ValsMade st) :
    ValsMade (wipeSt Dd st) := by
  intro s b hb
  simp only [wipeSt, D.Tie.wipe] at hb ⊢
  split at hb
  · cases hb
  · exact h s b hb

/-- The slots that may differ at the end that are not registers: the dead
    ones. -/
def dead (R K : List D.Slot) : List D.Slot := K.filter (fun x => !R.contains x)

/-- **The frame relation carries over**: a state agreeing with a related one
    but on registers is related once its registers are cleared, if it agrees
    on the journal too or has none. -/
theorem frameRelR_ag {J : Bool} {S R K : List D.Slot} {m : A2.Mem} {a b : D.JState}
    {ownMap : Nat → List Nat} (hK : ∀ x ∈ K, x ∈ R) (ha : FrameRelR S R m a ownMap)
    (h : Ag J K a b) (hj : J = true ∨ b.jr = []) (hvm : ValsMade b) :
    FrameRelR S R m (regsOff R b) ownMap where
  disj := ha.disj
  regFlg := fun r hr => by simp [regsOff, hr]
  regMade := fun r _ x hx => hvm r x hx
  lentMade := fun x hx => by
    have := ha.lentMade x (by rw [h.lentB]; exact hx)
    simp only [regsOff]; rw [← h.next, ← h.live]; exact this
  jrIn := fun p hp => by
    simp only [regsOff] at hp
    rcases hj with hj | hj
    · exact ha.jrIn p (by rw [h.jr hj]; exact hp)
    · rw [hj] at hp; cases hp
  jrNodup := by
    simp only [regsOff]
    rcases hj with hj | hj
    · rw [← h.jr hj]; exact ha.jrNodup
    · rw [hj]; exact List.nodup_nil
  rel := by
    have he : scrub R (regsOff R b).fr = scrub R a.fr := by
      simp only [scrub, regsOff]
      congr 1
      · funext x
        by_cases hx : x ∈ R
        · simp [hx]
        · simp only [hx, ite_false]
          exact (h.val x (fun hk => hx (hK x hk))).symm
      · funext x
        by_cases hx : x ∈ R
        · simp only [hx, ite_true]; exact (ha.regFlg x hx).symm
        · simp only [hx, ite_false]
          exact (h.flg x (fun hk => hx (hK x hk))).symm
      · exact h.next.symm
    simp only [regsOff] at he ⊢
    rw [he, ← h.live]
    exact ha.rel

/-- **The end of a shadow is related**: an emitted state agreeing with a
    related ideal one but on registers and on slots whose flag is off on the
    ideal side is related once its registers are cleared and those dead slots
    wiped. -/
theorem frameRelR_end {J : Bool} {S R K Z : List D.Slot} {m : A2.Mem} {a b : D.JState}
    {ownMap : Nat → List Nat} (hK : ∀ x ∈ K, x ∈ R ∨ x ∈ Z) (h : Ag J K a b) (hz : Off Z a)
    (hj : J = true ∨ b.jr = []) (hvm : ValsMade b) (hr : FrameRelR S R m a ownMap) :
    FrameRelR S R m (regsOff R (wipeSt (dead R K) b)) ownMap := by
  have hd : ∀ d ∈ dead R K, a.fr.flg d = false := fun d hd => by
    obtain ⟨hk, hnr⟩ := List.mem_filter.mp hd
    exact hz d ((hK d hk).resolve_left (by simpa using hnr))
  refine frameRelR_ag (K := K.filter (fun x => !(dead R K).contains x)) (fun x hx => ?_)
    (frameRelR_wipe hr hd) h.wipe hj (valsMade_wipe hvm)
  obtain ⟨hk, hnd⟩ := List.mem_filter.mp hx
  by_cases hxr : x ∈ R
  · exact hxr
  · have hnd' : x ∉ dead R K := by simpa using hnd
    exact absurd (List.mem_filter.mpr ⟨hk, by simpa using hxr⟩ : x ∈ dead R K) hnd'

/-- **An emitted run that shadows an ideal one is related** where the ideal
    run is, once its registers are cleared and its dead slots wiped: a slot
    that may differ at the end is a register, or its flag is off on the ideal
    side (a scope end's `dropForce` leaves it set on the emitted side). With
    the journal compared (`J`), its entries are the ideal run's; with the
    journal off, the emitted run registers nothing and its journal stays
    empty. -/
theorem frameRelR_shadow {J : Bool} {S R K Z K' Z' : List D.Slot} {m : A2.Mem}
    {p q : List D.JOp} {a b a' b' : D.JState} {ownMap : Nat → List Nat}
    (hs : Shadow J K Z p q K' Z') (hK' : ∀ x ∈ K', x ∈ R ∨ x ∈ Z')
    (h : Ag J K a b) (hz : Off Z a) (hvm : ValsMade b)
    (hj : J = true ∨ (b.jr = [] ∧ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f))
    (ha : runJOps p a = some a') (hb : runJOps q b = some b') (hf : D.runJCPreF q b = true)
    (hr : FrameRelR S R m a' ownMap) :
    FrameRelR S R m (regsOff R (wipeSt (dead R K') b')) ownMap :=
  have hab := hs.run h hz ha hb hf
  frameRelR_end hK' hab.1 hab.2 (hj.imp id (fun hj => runJOps_jr_nil hj.2 hj.1 hb))
    (runJOps_valsMade hvm hb) hr

/-! ## The emitted graph's run -/

/-- A run the checker accepts runs. -/
theorem runJOps_of_runJCPreF {ops : List D.JOp} :
    ∀ {st : D.JState}, D.runJCPreF ops st = true → ∃ st', runJOps ops st = some st' := by
  induction ops with
  | nil => intro st _; exact ⟨st, rfl⟩
  | cons o os ih =>
    intro st h
    cases hs : D.stepJC st o with
    | none => simp [D.runJCPreF, hs] at h
    | some s1 =>
      obtain ⟨-, h'⟩ := runJCPreF_cons h hs
      obtain ⟨st', h''⟩ := ih h'
      exact ⟨st', runJOps_cons_some.mpr ⟨s1, hs, h''⟩⟩

theorem valsMade_init : ValsMade D.JState.init := by
  intro s b h; simp [D.JState.init, D.Fr.init] at h

/-- **A whole run of the body, on the emitted graph.** A run of the body
    (`A2.Steps`, to `skip`) from a frame related to the graph's entry state
    has a lowering (`stepsK_low`); if the graph has an execution from its
    entry that shadows each lowering, where a slot that may differ at its end
    is a register or has its flag off on the ideal side, then that execution
    runs (the checker's verdict, `D.checkCFG_prefix_sound`) and ends related
    to the run's last store once its registers are cleared and its dead slots
    (none of them a register) wiped. What is left to the embedding is that
    execution: `hem`. -/
theorem stepsK_emitted {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {cfg : D.CFG} (hchk : ∀ ops, D.PathPre cfg 0 ops → D.runJCPreF ops D.JState.init = true)
    {J : Bool} {m m' : Mem} {s : SK} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK own S R s m D.JState.init ownMap)
    (hem : ∀ p, LowK P own rv s none p → ∃ q Z0 K' Z', D.PathPre cfg 0 q ∧ Shadow J [] Z0 p q K' Z' ∧
      (∀ x ∈ K', x ∈ R ∨ x ∈ Z') ∧ (J = true ∨ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f)) :
    ∃ q b' ownMap' Dd, D.PathPre cfg 0 q ∧ runJOps q D.JState.init = some b' ∧
      (∀ d ∈ Dd, d ∉ R) ∧ FrameRelR S R m' (regsOff R (wipeSt Dd b')) ownMap' := by
  obtain ⟨p, a', ow', hlow, hpa, hra, -⟩ :=
    stepsK_low hP hrv I hI hstep hpres hrun s rfl hIs hwf hcl hS hr
  obtain ⟨q, Z0, K', Z', hpq, hsh, hK', hj⟩ := hem p hlow
  obtain ⟨b', hqb⟩ := runJOps_of_runJCPreF (hchk q hpq)
  exact ⟨q, b', ow', dead R K', hpq, hqb,
    fun d hd => by simpa using (List.mem_filter.mp hd).2,
    frameRelR_shadow hsh hK' (Ag.refl J [] _) (fun _ _ => rfl) valsMade_init
      (hj.imp id (fun h => ⟨rfl, h⟩)) hpa hqb (hchk q hpq) hra⟩

/-! ## The shapes AGORA-1130 observed

`work`'s calls, slots `0`–`3` its bindings and `4`–`10` registers, in a module
with `recover` (the journal on). -/

/-- `eat2(sink, sink)`: the sinks back to back, the registers cleared later. -/
example : shadowB true 32 [] []
    (loadsR [(.sink, .int), (.sink, .int)] [3, 2] [5, 6] ++
      (sinksR [(.sink, .int), (.sink, .int)] [3, 2] [5, 6] ++ [.panicPt]))
    [.read 3, .copy 5 3, .off 3, .read 2, .copy 6 2, .off 2, .sink 5, .sink 6, .panicPt] =
    some ([6, 5], [6, 5, 2, 3]) := by decide

/-- `look(borrow)`, which may panic: its panic point ahead of the borrowed
    argument's read through a register. -/
example : shadowB true 32 [] []
    (loadsR [(.inp, .int)] [1] [7] ++ (sinksR [(.inp, .int)] [1] [7] ++ [.panicPt]))
    [.read 1, .copy 7 1, .panicPt, .read 7] = some ([7], []) := by decide

/-- `quiet(borrow)`, which cannot panic: no panic point. -/
example : shadowB true 32 [] []
    (loadsR [(.inp, .int)] [1] [8] ++ (sinksR [(.inp, .int)] [1] [8] ++ [.panicPt]))
    [.read 1, .copy 8 1, .read 8] = some ([8], []) := by decide

/-- `mix(borrow, sink)`: the borrowed argument through its register, the
    sink's load, the read, the sink. -/
example : shadowB true 32 [] []
    (loadsR [(.inp, .int), (.sink, .int)] [1, 0] [9, 10] ++
      (sinksR [(.inp, .int), (.sink, .int)] [1, 0] [9, 10] ++ [.panicPt]))
    [.read 1, .copy 9 1, .read 0, .copy 10 0, .off 0, .read 9, .sink 10, .panicPt] =
    some ([10, 9], [10, 0]) := by decide

/-- A binding registered ahead of its `new`. -/
example : shadowB true 8 [] [] [.new 3, .jpush 3 3] [.jpush 3 3, .new 3] = some ([], []) := by
  decide

/-- The journal off: no registration, no forgetting, no panic point. -/
example : shadowB false 16 [] [] [.new 3, .jpush 3 3, .panicPt, .jforget 3, .drop 3, .off 3]
    [.new 3, .drop 3, .off 3] = some ([], [3]) := by decide

/-- A scope end of a slot that still owns: `dropForce`, its flag left set. -/
example : shadowB true 8 [] [] [.jforget 1, .drop 1, .off 1] [.jforget 1, .dropForce 1] =
    some ([1], [1]) := by decide

/-- A scope end of a slot handed on (`let 0 = 2`, `2`'s scope ends): the
    ideal `drop` on the flag the move cleared, no emitted `drop`. -/
example : shadowB true 16 [] [] [.copy 0 2, .off 2, .jpush 0 0, .jforget 2, .drop 2, .off 2]
    [.copy 0 2, .off 2, .jpush 0 0, .jforget 2] = some ([2], [2, 2]) := by decide

/-- A plain emitted `drop` of a slot handed on, after a quiet operation: the
    quiet operation is skipped before the ideal `drop` is taken as `gone`, so
    the two `drop`s still pair (`both`). -/
example : shadowB true 8 [] [2] [.drop 2] [.off 5, .drop 2] = some ([5], [2]) := by decide
example : shadowB true 16 [] [] [.copy 0 2, .off 2, .jforget 2, .drop 2, .off 2]
    [.copy 0 2, .off 2, .jforget 2, .off 4, .drop 2] = some ([2, 4], [2, 2]) := by decide

/-- What may not be shadowed: a sink of a register the ideal run has
    cleared, and a drop the ideal run does not make. -/
example : shadowB true 16 [] [] [.copy 5 3, .off 5, .sink 5] [.copy 5 3, .sink 5] = none := by decide
example : shadowB true 16 [] [] [.new 3] [.new 3, .drop 3] = none := by decide
/-- Nor a `drop` left out where the flag may be set. -/
example : shadowB true 16 [] [] [.new 3, .drop 3] [.new 3] = none := by decide

/-- An owner given another binding's value through a register (`= t a`,
    owners_rotated_in_a_loop, AGORA-1196): the emitted run loads `a` into the
    register `7` and copies the register on, the ideal run copies `a`.
    `shadowB` cannot pair the copies; `shadowAl` can, through the alias
    `(7, 2)` the load makes, and only the register differs at the end. -/
example : shadowB true 32 [] [] (asgOps (fun _ => true) 6 2)
    [.read 2, .copy 7 2, .drop 6, .copy 6 7, .off 2] = some ([2, 6, 6, 2, 6, 7], [2]) := by decide
example : shadowAl true 32 [] [] [] (asgOps (fun _ => true) 6 2)
    [.read 2, .copy 7 2, .drop 6, .copy 6 7, .off 2] = some ([7], [2]) := by decide
/-- No alias where the register was written after the load. -/
example : shadowAl true 32 [] [] [] (asgOps (fun _ => true) 6 2)
    [.read 2, .copy 7 2, .off 7, .drop 6, .copy 6 7, .off 2] = some ([2, 6, 2, 6, 6, 7, 7], [2]) := by
  decide
/-- Nor where the source was. -/
example : shadowAl true 32 [] [] [] (asgOps (fun _ => true) 6 2)
    [.read 2, .copy 7 2, .put 2, .drop 6, .copy 6 7, .off 2] = some ([2, 6, 2, 6, 6, 2, 7], [2]) := by
  decide

end D.Tie
