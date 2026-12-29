module

public import D.EmbRun

@[expose] public section

/-!
# Where a run stands, on the graph

`FnEmb.Holds.sim` is about a run of a body that ends. A run that panics, or
that never ends, has no end to relate; it has the points it goes through. The
theorems here are about each of those.

A state of a run is one of four things (`FnEmb.Holds.sim_reach`), told by the
run and the text of the state, not by how the state is read:

* it **unwinds** a panic: at one of its steps the body was lost (`Unwinds`,
  `Lost`);
* a call, a destructor or a channel's making is **in flight**: the run took a
  step that begins one (`Starts`), and all it has done since are steps of what
  began, which is still there (`InFlight`);
* it **ends** scopes: what runs next is `skip`, all that is left of a
  statement that is done, or that an exit leaves (`Ending`);
* its own code **stands** in front of a statement (`SK.stands`), and the run
  is placed on the graph (`Placed`).

Where it stands, the operations it has behind it are a way through the body
that stops there (`LowK`'s `.stop`), the embedding places that way on the
graph (`EmbE.sound_out`), and so there is a path of the graph nurl-cert
extracts whose operations run to a state with the same live blocks, the same
borrowed ones and, where the journal is compared, the same registrations
(`FnEmb.Holds.sim_reach`; `FnEmb.ok_reach` from what a certificate decides and
a typed store alone). The panic journal of the ideal run, as registered
there, releases every live block of the frame once (`RelK` keeps `JReg`,
`tie_panicPt`), so a panic from that point leaks nothing of it and frees
nothing twice.

A run that panics comes to its panic from a state it reached without one
(`steps_panic`); the last state of its own code in which it stood is one these
theorems place: in front of the call that panicked, of the access out of
bounds, of the `panic` itself.
-/

namespace D.Tie

open A2 A3

/-! ## Standing in front of a statement -/

/-- Is this `skip`? -/
def SK.isSkip : SK → Bool
  | .skip => true
  | _ => false

theorem SK.isSkip_iff {s : SK} : s.isSkip = true ↔ s = .skip := by
  cases s <;> simp [SK.isSkip]

/-- The run stands in front of a statement of its own: no call is in flight,
    and what runs next is no scope's end. -/
def SK.stands : SK → Bool
  | .skip => false
  | .seq a b => if a.isSkip then b.stands else a.stands
  | .scope _ s | .rbind _ s | .block s | .scopeD _ _ s | .wrapEnd _ _ s => s.stands
  | .mid .. | .dtor .. | .chanNewMid .. | .dtorEnd .. => false
  | _ => true

/-- **What runs next is the end of a scope**, or of a statement that is done. -/
inductive Ending : Stmt → Prop
  | skip : Ending .skip
  | seqSkip {b : Stmt} : Ending b → Ending (.seq .skip b)
  | seqL {a : Stmt} (b : Stmt) : a ≠ .skip → Ending a → Ending (.seq a b)
  | scope (x : Var) {a : Stmt} : Ending a → Ending (.scope x a)
  | rbind (p : Var) {a : Stmt} : Ending a → Ending (.rbind p a)
  | scopeD (x : Var) (f : Nat) {a : Stmt} : Ending a → Ending (.scopeD x f a)
  | block {a : Stmt} : Ending a → Ending (.block a)
  | frozen (z io : List Var) {a : Stmt} : Ending a → Ending (.frozen z io a)

/-- A body stands, or ends scopes, or has something in flight. -/
theorem SK.stands_or : ∀ {s : SK}, s.WF →
    s.stands = true ∨ Ending s.stmt ∨ ∃ C K c, s.flight = some (C, K, c) := by
  intro s
  induction s with
  | seq a b iha ihb =>
    intro h
    simp only [SK.stands]
    split
    · rename_i ha
      obtain rfl := SK.isSkip_iff.mp ha
      rcases ihb (SK.WF.of_noMid h.2) with h1 | h1 | ⟨C, K, c, h1⟩
      · exact .inl h1
      · exact .inr (.inl (.seqSkip h1))
      · rw [SK.flight_of_noMid h.2] at h1; cases h1
    · rename_i ha
      rcases iha h.1 with h1 | h1 | ⟨C, K, c, h1⟩
      · exact .inl h1
      · exact .inr (.inl (.seqL _ (fun e => ha (SK.isSkip_iff.mpr (SK.stmt_skip e))) h1))
      · exact .inr (.inr ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
  | scope x s ih =>
    intro h
    exact (ih h).imp id (Or.imp (.scope x) fun ⟨_, K, c, h1⟩ => ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
  | rbind x s ih =>
    intro h
    exact (ih h).imp id (Or.imp (.rbind x) fun ⟨_, K, c, h1⟩ => ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
  | block s ih =>
    intro h
    exact (ih h).imp id (Or.imp .block fun ⟨_, K, c, h1⟩ => ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
  | scopeD x f s ih =>
    intro h
    exact (ih h).imp id (Or.imp (.scopeD x f) fun ⟨_, K, c, h1⟩ => ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
  | wrapEnd hd rb s ih =>
    intro h
    cases rb with
    | none =>
      exact (ih h).imp id (Or.imp (.frozen hd []) fun ⟨_, K, c, h1⟩ => ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
    | some p =>
      exact (ih h).imp id (Or.imp (fun h => .frozen hd [] (.rbind p h))
        fun ⟨_, K, c, h1⟩ => ⟨_, K, c, by simp only [SK.flight, h1]; rfl⟩)
  | mid | dtor | dtorEnd | chanNewMid => intro _; exact .inr (.inr ⟨_, _, _, rfl⟩)
  | skip => intro _; exact .inr (.inl .skip)
  | _ => intro _; exact .inl rfl

/-- Where a run stands, nothing is in flight. -/
theorem SK.stands_none : ∀ {s : SK}, s.WF → s.stands = true →
    s.call? = none ∧ s.dt? = none ∧ s.cn? = none ∧ s.de? = none := by
  intro s
  induction s with
  | seq a b iha _ =>
    intro hwf h
    simp only [SK.stands] at h
    split at h
    · rename_i ha
      obtain rfl := SK.isSkip_iff.mp ha
      exact ⟨rfl, rfl, rfl, rfl⟩
    · exact iha hwf.1 h
  | scope _ _ ih | rbind _ _ ih | block _ ih | scopeD _ _ _ ih | wrapEnd _ _ _ ih =>
    intro hwf h; exact ih hwf h
  | skip | mid | dtor | chanNewMid | dtorEnd => intro _ h; cases h
  | _ => intro _ _; exact ⟨rfl, rfl, rfl, rfl⟩

/-- What is in flight in a body related to its frame is what it has to be. -/
theorem RelK.flight {P : Prog} {own : Var → Bool} {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} : ∀ {s : SK}, RelK P own S R s m st ownMap →
    ∀ {C : Stmt → Stmt} {K : Stmt → Prop} {c : Stmt}, s.flight = some (C, K, c) → K c := by
  intro s
  induction s with
  | seq _ _ ih _ | scope _ _ ih | scopeD _ _ _ ih | rbind _ _ ih | block _ ih =>
    intro h C K c hf
    simp only [SK.flight, Option.map_eq_some_iff] at hf
    obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
    cases h2
    exact ih h h1
  | wrapEnd _ rb _ ih =>
    intro h C K c hf
    cases rb <;>
    · simp only [SK.flight, Option.map_eq_some_iff] at hf
      obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
      cases h2
      exact ih h h1
  | mid => intro h C K c hf; cases hf; exact h.2.2.2.2.2.2.1
  | dtor => intro h C K c hf; cases hf; exact h.2.2.2.1
  | dtorEnd x M c => intro _ C K c hf; cases hf; exact c.inCall
  | chanNewMid => intro _ C K c hf; cases hf; exact ⟨_, _, _, rfl⟩
  | _ => intro _ C K c hf; cases hf

/-- Where a run stands, a way stops, with nothing run yet. -/
theorem SK.stands_low {P : Prog} {own : Var → Bool} {rv : Var → Option Var} :
    ∀ {s : SK}, s.stands = true → LowK P own rv s .stop [] := by
  intro s
  induction s with
  | seq a b iha ihb =>
    intro h
    simp only [SK.stands] at h
    split at h
    · rename_i ha
      obtain rfl := SK.isSkip_iff.mp ha
      exact .seq .skip (ihb h)
    · exact .seqS (iha h)
  | scope _ _ ih => intro h; exact .scopeS (ih h)
  | rbind _ _ ih => intro h; exact .rbindS (ih h)
  | block _ ih => intro h; exact .blockS (ih h)
  | scopeD _ _ _ ih => intro h; exact .scopeDS (ih h)
  | wrapEnd _ _ _ ih => intro h; exact .wrapEnd (ih h)
  | skip | mid | dtor | chanNewMid | dtorEnd => intro h; cases h
  | _ => intro _; constructor!

/-! ## In flight -/

/-- **Something is in flight**: from `t`, the run came to a statement that
    begins a call, a destructor or a channel's making (`Starts`), and every
    step it took since is a step of what began (`Began`). It is still there, as
    `c` with the code `C` around it, and it is a callee's frames, a
    destructor's (`InCall`), or `chan_new`'s bindings (`K`). -/
def InFlight (P : Prog) (m : Mem) (t : Stmt) (m' : Mem) (t' : Stmt) : Prop :=
  ∃ C K c, Began P m t m' C K c ∧ K c ∧ t' = C c

/-! ## Every state of a run -/

/-- **Every state a run reaches** (`A2.Steps`), not only its end: it unwinds a
    panic, or it is a body whose every way continues the operations `ops` the
    run has behind it, and those lead to a state it is related to. -/
theorem stepsK_reach_hl {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2) :
    ∀ {m m' : Mem} {t t' : Stmt}, Steps P m t (.ok m' t') →
      ∀ (s : SK) (hl : List Var), s.stmt = t → I m s → s.WF → s.CallsHl P S R own hl →
      (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK P own S R s m st ownMap →
      RelChanHl hl s m → (∀ a ∈ hl, a ∈ S) →
      Unwinds P S m t m' t' ∨ ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧ Since P m s m' s2 ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  intro m m' t t' h
  generalize hR : (Res.ok m' t') = R0 at h
  induction h with
  | refl =>
    intro s hl hs hIs hwf _ _ st ownMap hr _ _
    cases hR
    exact .inr ⟨s, hs, hIs, hwf, .refl, [], st, ownMap, fun _ _ h => h, rfl, hr⟩
  | @step m1 m2 m3 t1 t2 t3 _ hst hset hrest ih =>
    intro s hl hs hIs hwf hcl hS st ownMap hr hch hhlS
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low_hl hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr hch hhlS with
      hd | ⟨s1, hl1, rfl, hwf1, htk1, hcl1, hS1, _, _, _, hhlS1, ops, st1, ow1, hlow, hrun, hr1, hch1⟩
    · subst hR
      exact .inl ⟨_, _, _, _, .refl, hst, hd, (Go.of_settle hset).trans (.of_steps hrest)⟩
    rcases settleK_hl hP hrv I hI hstep hpres hset s1 hl1 rfl (hpres _ _ _ _ hIs hst) hwf1 hcl1 hS1
        (hr1.sweepD hh) hch1.sweepD hhlS1 with
      hd | ⟨s2, hl2, rfl, hI2, hwf2, hsc2, hcl2, hS2, hhlS2, ops2, st2, ow2, hlow2, hrun2, hr2, hch2⟩
    · subst hR
      obtain ⟨m4, s4, m5, s5, h1, h2, h3, h4⟩ := hd
      exact .inl ⟨m4, s4, m5, s5, .step hst h1, h2, h3, h4.trans (.of_steps hrest)⟩
    rcases ih hR s2 hl2 rfl hI2 hwf2 hcl2 hS2 hr2 hch2 hhlS2 with
      hd | ⟨s3, h3, hI3, hwf3, hsc3, ops3, st3, ow3, hlow3, hrun3, hr3⟩
    · exact .inl (hd.after (.step hst (.of_settle hset)))
    refine .inr ⟨s3, h3, hI3, hwf3, ((htk1.since hst).trans (.step hst .refl) hsc2).trans
      (.step hst (.of_settle hset)) hsc3, ops ++ (ops2 ++ ops3), st3, ow3, fun o p2 h2 => ?_, ?_, hr3⟩
    · rw [List.append_assoc, List.append_assoc]
      exact hlow _ _ (hlow2 _ _ (hlow3 _ _ h2))
    · rw [runJOps_append, hrun]
      show runJOps (ops2 ++ ops3) st1 = some st3
      rw [runJOps_append, hrun2]
      exact hrun3
  | panic => cases hR

/-- `stepsK_reach_hl` with no channel handle tracked. -/
theorem stepsK_reach {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {m m' : Mem} {t' : Stmt} {s : SK} (hrun : Steps P m s.stmt (.ok m' t')) (hIs : I m s)
    (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : RelK P own S R s m st ownMap) :
    Unwinds P S m s.stmt m' t' ∨ ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧ Since P m s m' s2 ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' :=
  stepsK_reach_hl hP hrv I hI hstep hpres hrun s [] rfl hIs hwf hcl hS hr (RelChanHl.nil s m)
    (fun _ ha => by cases ha)

/-- **A run that panics** reached the state it panics from without one: its
    states are those of `stepsK_reach`. -/
theorem steps_panic {P : Prog} {m m' : Mem} {s : Stmt} (h : Steps P m s (.panic m')) :
    ∃ m1 s1 m2, Steps P m s (.ok m1 s1) ∧ Step P m1 s1 (.panic m2) ∧ m' = m2.sweep := by
  generalize hR : Res.panic m' = R0 at h
  induction h with
  | refl => cases hR
  | step hst hset _ ih =>
    obtain ⟨m1, s1, m2, h1, h2, h3⟩ := ih hR
    exact ⟨m1, s1, m2, .step hst hset h1, h2, h3⟩
  | panic hst => cases hR; exact ⟨_, _, _, .refl, hst, rfl⟩

/-- **The journal at a point of the caller's own code**: drained, it releases
    every live block of the frame, each once. -/
theorem drain_of_rel {S R : List Var} {own : Var → Bool} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st) :
    D.drainJ st.fr st.jr st.live = true := by
  refine (tie_panicPt hr fun x hx hf => ?_).1
  obtain ⟨⟨v, hv⟩, ho⟩ := (hj x hx).2.mp hf
  exact (hj x hx).1.mp ⟨by rw [hv]; rfl, ho⟩

/-! ## On the extracted graph -/

/-- What `stepsK_reach` gives where the run stands, on the graph: a path from
    the entry, whose operations run to a state `b'` that agrees with the ideal
    run's `a'` on the live blocks, the borrowed ones and, under `J`, the
    journal, and on every slot but those of `K`; `a'` is related to the store,
    and its journal drains. -/
def Placed (J : Bool) (own : Var → Bool) (S R : List Var) (cfg : D.CFG) (φ : D.Slot → D.Slot)
    (m : Mem) : Prop :=
  ∃ o b' a' ownMap K, D.PathPre cfg 0 o ∧
    runJOps (o.map (D.JOp.ren φ)) D.JState.init = some b' ∧ Ag J K a' b' ∧
    FrameRelR S R m a' ownMap ∧ JReg own S m a' ∧ OwnAgree own S m ∧
    D.drainJ a'.fr a'.jr a'.live = true

/-- **Every state of a run, on the graph nurl-cert extracts, through its slot
    map** (`stepsK_lowered_at`, for a run that need not end): the state unwinds
    a panic, or something is in flight since a step of the run, or it ends a
    scope, or it is placed on the graph. -/
theorem stepsK_lowered_reach {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {n : Nat} {cfg : D.CFG} {invs : List D.Abs} (hchk : D.checkCFG n cfg invs = true)
    {sm : D.SlotMap} (hl : D.Lowers sm = true)
    {pre : List D.JOp} {A : Nat × Nat} {st0 : D.JState} (hpre : Walk (cfg.ren sm.φ) (0, 0) pre A)
    (hst0 : runJOps pre D.JState.init = some st0)
    {J : Bool} {s : SK} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ} (hoff : Off Z0 st0)
    (he : EmbE J P (cfg.ren sm.φ) own rv [] s A ([], Z0) C KC)
    {m m' : Mem} {t' : Stmt} (hrun : Steps P m s.stmt (.ok m' t'))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {a0 : D.JState} (hag : Ag J [] a0 st0)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m a0 ownMap) (hnf : s.noMid) :
    Unwinds P S m s.stmt m' t' ∨ ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧
      (InFlight P m s.stmt m' t' ∨ Ending t' ∨ Placed J own S R cfg sm.φ m') := by
  obtain ⟨b0, hb0⟩ := checkCFG_entry_ren sm.φ hchk
  rcases stepsK_reach hP hrv I hI hstep hpres hrun hIs hwf hcl hS hr with
    hd | ⟨s2, h2, hI2, hwf2, hsc, ops, a', ow', hlow, hpa, hra⟩
  · exact .inl hd
  have hcase : InFlight P m s.stmt m' t' ∨ Ending t' ∨ s2.stands = true := by
    rcases SK.stands_or hwf2 with hs | hs | ⟨C, K, c, hs⟩
    · exact .inr (.inr hs)
    · exact .inr (.inl (h2 ▸ hs))
    · rcases hsc _ _ _ hs with ⟨_, h0, -⟩ | h0
      · rw [SK.flight_of_noMid hnf] at h0; cases h0
      · exact .inl ⟨C, K, c, h0, hra.flight hs, h2 ▸ SK.flight_stmt hs⟩
  refine .inr ⟨s2, h2, hI2, hwf2, hcase.imp id (Or.imp id fun hs => ?_)⟩
  have hl0 := hlow _ _ (SK.stands_low hs)
  rw [List.append_nil] at hl0
  obtain ⟨B, KB, q, hw, hsh⟩ := EmbE.sound_out hl0 he
  have hpq : D.PathPre (cfg.ren sm.φ) 0 (pre ++ q) := (hpre.trans hw).toPathPre hb0
  have hF := checkCFG_prefix_flags_ren (D.SlotMap.inj hl) hchk _ hpq
  obtain ⟨b', hqb⟩ := runJOps_of_runJCPreF hF
  obtain ⟨s1, h1, hq⟩ := runJOps_append_some.mp hqb
  have h1' : s1 = st0 := by rw [hst0] at h1; exact (Option.some.inj h1).symm
  rw [h1'] at hq
  have hrel : FrameRelR S R m' a' ow' ∧ JReg own S m' a' ∧ OwnAgree own S m' :=
    by
      obtain ⟨h1, h2, h3, h4⟩ := SK.stands_none hwf2 hs
      simpa only [RelK, h1, h2, h3, h4] using hra
  obtain ⟨o, ho, ho'⟩ := D.PathPre_ren hpq
  refine ⟨o, b', a', ow', KB.1, ho, by rw [← ho']; exact hqb, (hsh _ _ _ _ hag ?_ hpa hq ?_).1,
    hrel.1, hrel.2.1, hrel.2.2, drain_of_rel hrel.1 hrel.2.1⟩
  · exact fun x hx => by have := hoff x hx; rw [hag.flg x (by simp)]; exact this
  · exact (runJCPreF_append hF hst0).2

/-- **A record, run to any point** (`FnEmb.Holds.sim`, for a run that need not
    end): of every state a run of the function's body reaches, either

    * the run unwinds a panic there (`Unwinds`: it passed the step the body was
      lost at), or
    * a call, a destructor or a channel's making is in flight, since a step of
      this run (`InFlight`), or
    * what runs next is the end of a scope (`Ending`), or
    * there is a path of the extracted graph from the entry to that point: its
      operations, read through the map, run to a state with the live blocks,
      the borrowed ones and (under `E.J`) the registrations of an ideal state
      that the store is related to, and whose journal releases every live
      block once (`Placed`).

    None of the first three is about how the state is read: they are told by
    the run's own steps and the state's text. -/
theorem FnEmb.Holds.sim_reach {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm b st0, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧ (f.cfg.ren sm.φ)[0]? = some b ∧
      runJOps (b.ops.take E.k0) D.JState.init = some st0 ∧ Off E.z0 st0 ∧
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ s.ovars P, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s'.stmt ∧
          CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} {t' : Stmt} (_hrun : Steps P m (E.run fn) (.ok m' t')) (_hIs : I m s)
        {a0 : D.JState} (_hag : Ag E.J [] a0 st0)
        {ownMap : Nat → List Nat}
        (_hr : FrameRelR (s.ovars P) E.R m a0 ownMap ∧ JReg (ownOf E.own) (s.ovars P) m a0 ∧
          OwnAgree (ownOf E.own) (s.ovars P) m),
        Unwinds P (s.ovars P) m (E.run fn) m' t' ∨
          ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧
            (InFlight P m (E.run fn) m' t' ∨ Ending t' ∨
              Placed E.J (ownOf E.own) (s.ovars P) E.R f.cfg sm.φ m') := by
  obtain ⟨s, hs, hst, hmid, ⟨b, st0, hb, hpre, hst0, hoff⟩, he, hret, hend, hJ, hc, hrv, -⟩ :=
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
  intro hP I hI hstep hpres m m' t' hrun hIs a0 hag ownMap hr
  rw [← hst] at hrun ⊢
  exact stepsK_lowered_reach hP hrv I hI hstep hpres hfc hlw hpre hst0 hoff he hrun hIs
    (SK.WF.of_noMid hmid) (SK.callsB_sound hc) (fun _ h => h) hag ((RelK.of_noMid hmid).mpr hr) hmid

/-- **A certificate's record, run to any point, on a typed store**
    (`FnEmb.ok_run`, for a run that need not end). What a certificate decides
    of one function gives, for every state a run of its body reaches from a
    store as `FnEmb.ok_run` asks: it unwinds a panic (`Unwinds`), or it has
    A2's invariant (`RunInv`) and something is in flight there since a step of
    the run (`InFlight`), or a scope ends (`Ending`), or the run is placed on
    the extracted graph (`Placed`). With `steps_panic` this speaks of a run
    that ends in a panic: of each state on the way to it. -/
theorem FnEmb.ok_reach {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm as, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      ∀ (_hP : ProgOK P) (_hPc : ProgCodes P) {ξ Γ F Δ} {m m' : Mem} {t' : Stmt}
        (_ht : StmtT P ξ Γ F (E.run fn) Δ) (_hi : A2.Inv m Γ F (E.run fn)) (_hc : Closed Γ (E.run fn))
        (_hcd : MemCodes P m) (_hsc : (E.run fn).codesOK P) (_hz : HZ m Γ (E.run fn))
        (_hrun : Steps P m (E.run fn) (.ok m' t'))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st p = some ⟨true, some v⟩ ∧ ownOf E.own p = true ∧
          ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q → ∀ i ∈ idsAt m p, i ∉ idsAt m q)
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl, m.st y = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as → (m.st y).isSome = true →
          ownOf E.own y = false),
        Unwinds P (s.ovars P) m (E.run fn) m' t' ∨
          ∃ s2 : SK, s2.stmt = t' ∧ RunInv P (s.ovars P) m' s2 ∧ s2.WF ∧
            (InFlight P m (E.run fn) m' t' ∨ Ending t' ∨
              Placed E.J (ownOf E.own) (s.ovars P) E.R f.cfg sm.φ m') := by
  have hH := FnEmb.ok_sound hok
  have hR := hH
  obtain ⟨s0, hs0, -, -, -, -, hret, -, -, -, -, hd, b0, as, hb0, hpre, hn, has, har, hJ, -⟩ :=
    hR
  obtain ⟨s, f, sm, b, st0, hs, hst, hf, hsm, hb, hst0, -, hsim⟩ := hH.sim_reach hchk hl
  rw [hs0] at hs; cases hs
  obtain ⟨f', sm', hf', hsm', hcfg⟩ := embCfg_some hret.retAt.choose_spec
  rw [hf] at hf'; cases hf'
  rw [hsm] at hsm'; cases hsm'
  rw [hcfg, hb] at hb0
  obtain rfl : b = b0 := Option.some.inj hb0
  refine ⟨s0, f, sm, as, hs0, hst, hf, hsm, ⟨b, hb, hpre⟩, ?_⟩
  intro hP hPc ξ Γ F Δ m m' t' ht hi hc hcd hsc hz hrun hsk hdj hm hJm
  rw [hpre] at hst0
  have hd' : ∀ r ∈ E.R, r ∉ s0.ovars P := fun r hr hv => hd r hr (SK.ovars_sub P s0 r hv)
  obtain ⟨a0, ownMap, hag, hr⟩ := relStart_argsJ hd' has hn har hst0 hsk hdj hm hJ hJm
  refine hsim hP (RunInv P (s0.ovars P)) (fun _ _ h => h.facts)
    (fun _ _ _ _ h hst => h.step hP hst) (fun _ _ _ _ h hst => h.pres hP hPc hst) hrun ?_ hag hr
  rw [← hst] at ht hi hc hsc hz
  exact ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz,
    fun y hy => hi.nvS y (SK.vars_sub s0 y (SK.ovars_sub P s0 y hy))⟩

end D.Tie
