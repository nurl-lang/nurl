module

public import D.EmbRun

@[expose] public section

/-!
# Where a run stands, on the graph

`FnEmb.Holds.sim` is about a run of a body that ends. A run that panics, or
that never ends, has no end to relate; it has the points it goes through. The
theorems here are about each of those.

A state of a run is one of four things (`stepsK_reach`, `SK.stands_or_ends`):

* it unwinds a panic: at one of its steps the body was lost (`Unwinds`, `Lost`);
* a call, a destructor or a channel's making is in flight (`¬ noMid`): the
  caller's own code waits, and what runs names none of its slots
  (`SK.Apart`), so no code of the body's own can pass for it;
* its own code **stands** in front of a statement (`SK.stands`);
* it ends scopes: what is left of a statement that is done, or that an exit
  leaves (`SK.ends`).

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
  | .scope _ s | .rbind _ s | .block s | .scopeD _ _ s => s.stands
  | .mid .. | .wrapEnd .. | .dtor .. | .chanNewMid .. | .dtorEnd .. => false
  | _ => true

/-- What is left are ends of scopes, up to the next statement if there is
    one after them. -/
def SK.ends : SK → Bool
  | .skip => true
  | .seq a b => if a.isSkip then b.ends else a.ends
  | .scope _ s | .rbind _ s | .block s | .scopeD _ _ s => s.ends
  | _ => false

/-- With nothing in flight, a run stands or ends scopes. -/
theorem SK.stands_or_ends : ∀ {s : SK}, s.noMid → s.stands = true ∨ s.ends = true := by
  intro s
  induction s with
  | seq a b iha ihb =>
    intro h
    simp only [SK.stands, SK.ends]
    split
    · exact ihb h.2
    · exact iha h.1
  | scope _ _ ih | rbind _ _ ih | block _ ih | scopeD _ _ _ ih => intro h; exact ih h
  | mid | wrapEnd | dtor | chanNewMid | dtorEnd => intro h; cases h
  | skip => intro _; exact .inr rfl
  | _ => intro _; exact .inl rfl

/-- Where a run stands, nothing is in flight. -/
theorem SK.stands_noMid : ∀ {s : SK}, s.WF → s.stands = true → s.noMid := by
  intro s
  induction s with
  | seq a b iha _ =>
    intro hwf h
    simp only [SK.stands] at h
    split at h
    · rename_i ha
      obtain rfl := SK.isSkip_iff.mp ha
      exact ⟨trivial, hwf.2⟩
    · exact ⟨iha hwf.1 h, hwf.2⟩
  | scope _ _ ih | rbind _ _ ih | block _ ih | scopeD _ _ _ ih =>
    intro hwf h; exact ih hwf h
  | skip | mid | wrapEnd | dtor | chanNewMid | dtorEnd => intro _ h; cases h
  | _ => intro hwf _; exact hwf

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
  | skip | mid | wrapEnd | dtor | chanNewMid | dtorEnd => intro h; cases h
  | _ => intro _; constructor

/-! ## What is in flight is not the body's own code -/

/-- **What is in flight names no slot of the body's**: a call's inside none but
    the result's and those that hold a borrow, which an `inout` argument is
    written back to; the destructors reaps put there none, in `chan_new`'s
    making neither; a scope's end none but the slot it ends. -/
def SK.Apart (S : List Var) (m : Mem) : SK → Prop
  | .seq a _ => a.Apart S m
  | .scope _ s | .scopeD _ _ s | .rbind _ s | .block s | .wrapEnd _ _ s => s.Apart S m
  | .mid x _ _ _ c _ =>
      InCall c ∧ ∀ y ∈ S, y ≠ x → y ∉ c.nmx ∨ BorSl (m.st y) ∧ y ∉ c.spine
  | .dtor _ c _ => InCall c ∧ ∀ y ∈ S, y ∉ c.nmx
  | .chanNewMid _ _ _ _ _ _ _ c _ => ∀ d ∈ c, ∀ y ∈ S, y ∉ d.nmx
  | .dtorEnd x _ c => ∀ y ∈ S, y ≠ x → y ∉ c.stmt.nmx
  | _ => True

theorem RelK.apart {P : Prog} {own : Var → Bool} {S R : List Var} {m : Mem}
    {st : D.JState} {ownMap : Nat → List Nat} :
    ∀ {s : SK}, RelK P own S R s m st ownMap → s.Apart S m := by
  intro s
  induction s with
  | seq _ _ ih _ => intro h; exact ih h
  | scope _ _ ih | scopeD _ _ _ ih | rbind _ _ ih | block _ ih | wrapEnd _ _ _ ih =>
    intro h; exact ih h
  | mid x fn M w c k =>
    intro h
    exact ⟨h.2.2.2.2.2.2.1, fun y hy hyx =>
      (h.2.2.2.1 y hy hyx).imp (fun h => h.2.1) (fun h => ⟨h.2.1, h.2.2.1⟩)⟩
  | dtor M c k => intro h; exact ⟨h.2.2.2.1, fun y hy => (h.2.2.1 y hy).2.1⟩
  | chanNewMid stg q k p x el M c b =>
    intro h d hd y hy
    simp only [RelK, SK.call?, SK.dt?, SK.cn?] at h
    cases c with
    | nil => cases hd
    | cons d0 ds =>
      obtain ⟨-, -, -, -, -, M0, -, h1⟩ := h
      exact (h1 y hy).2.1 d hd
  | dtorEnd x M c =>
    intro h y hy hyx
    simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?] at h
    exact (h.2.2.1 y hy hyx).2.1
  | _ => intro _; trivial

/-- `y` is bound next: the statement about to run, inside the scopes the body
    is in, is a `let` of `y`. -/
inductive BindsNext (y : Var) : Stmt → Prop
  | letv (r : Rhs) (b : Stmt) : BindsNext y (.letv y r b)
  | letd (f : Nat) (r : Rhs) (b : Stmt) : BindsNext y (.letd y f r b)
  | letcall (f : Nat) (args : List Var) (b : Stmt) : BindsNext y (.letcall y f args b)
  | callc (c : Var) (j σ : Nat) (zs : List Var) (b : Stmt) : BindsNext y (.callc y c j σ zs b)
  | seqL {a : Stmt} (b : Stmt) : BindsNext y a → BindsNext y (.seq a b)
  | scope (x : Var) {a : Stmt} : BindsNext y a → BindsNext y (.scope x a)
  | rbind (p : Var) {a : Stmt} : BindsNext y a → BindsNext y (.rbind p a)
  | scopeD (x : Var) (f : Nat) {a : Stmt} : BindsNext y a → BindsNext y (.scopeD x f a)
  | block {a : Stmt} : BindsNext y a → BindsNext y (.block a)

theorem BindsNext.nmx {y : Var} {s : Stmt} (h : BindsNext y s) : y ∈ s.nmx := by
  induction h <;> simp_all [Stmt.nmx]

/-- **A state that binds a slot of the body's next is the body's own**: read as
    any `SK` that what is in flight is apart from, it stands there, or makes a
    channel. So the reading `s2` that `FnEmb.ok_reach` gives cannot take the
    body's own allocation for a destructor's. (`y` is not bound yet, as a `let`
    asks: it holds no slot, and none of the scopes the state is in is its.) -/
theorem SK.Apart.stands {S : List Var} {m : Mem} {y : Var} (hy : y ∈ S) (hn : m.st y = none) :
    ∀ {s : SK}, s.WF → s.Apart S m → y ∉ s.stmt.spine → BindsNext y s.stmt →
      s.stands = true ∨ s.cn? ≠ none := by
  intro s
  induction s with
  | seq a b iha ihb =>
    intro hwf ha hsp hb
    cases hb with
    | seqL _ hb =>
      rcases iha hwf.1 ha hsp hb with h | h
      · refine .inl ?_
        have : a.isSkip = false := by cases a <;> simp_all [SK.isSkip, SK.stands]
        simp [SK.stands, this, h]
      · exact .inr h
  | scope x s ih =>
    intro hwf ha hsp hb
    cases hb with
    | scope _ hb => exact ih hwf ha (fun h => hsp (List.mem_cons_of_mem _ h)) hb
  | scopeD x f s ih =>
    intro hwf ha hsp hb
    cases hb with
    | scopeD _ _ hb => exact ih hwf ha (fun h => hsp (List.mem_cons_of_mem _ h)) hb
  | rbind x s ih =>
    intro hwf ha hsp hb
    cases hb with
    | rbind _ hb => exact ih hwf ha (fun h => hsp (List.mem_cons_of_mem _ h)) hb
  | block s ih =>
    intro hwf ha hsp hb
    cases hb with
    | block hb => exact ih hwf ha hsp hb
  | mid x fn M w c k =>
    intro _ ha hsp hb
    have hyx : y ≠ x := fun e => hsp (e ▸ List.mem_cons_self)
    cases hb with
    | scope _ hb =>
      cases hb with
      | seqL _ hb =>
        cases w with
        | none =>
          rcases ha.2 y hy hyx with h | ⟨⟨v, h⟩, _⟩
          · exact absurd hb.nmx h
          · rw [hn] at h; cases h
        | some w => cases hb
  | wrapEnd => intro _ _ _ hb; cases hb
  | dtor M c k =>
    intro _ ha _ hb
    cases hb with
    | seqL _ hb => exact absurd hb.nmx (ha.2 y hy)
  | dtorEnd x M c =>
    intro _ ha hsp hb
    exact absurd hb.nmx (ha y hy fun e => hsp (by subst e; cases c <;> exact List.mem_cons_self))
  | chanNewMid => intro _ _ _ _; exact .inr (by simp [SK.cn?])
  | skip => intro _ _ _ hb; cases hb
  | _ => intro _ _ _ _; exact .inl rfl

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
      Unwinds P S m t m' t' ∨ ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  intro m m' t t' h
  generalize hR : (Res.ok m' t') = R0 at h
  induction h with
  | refl =>
    intro s hl hs hIs hwf _ _ st ownMap hr _ _
    cases hR
    exact .inr ⟨s, hs, hIs, hwf, [], st, ownMap, fun _ _ h => h, rfl, hr⟩
  | @step m1 m2 m3 t1 t2 t3 _ hst hset hrest ih =>
    intro s hl hs hIs hwf hcl hS st ownMap hr hch hhlS
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low_hl hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr hch hhlS with
      hd | ⟨s1, hl1, rfl, hwf1, hcl1, hS1, _, _, _, hhlS1, ops, st1, ow1, hlow, hrun, hr1, hch1⟩
    · subst hR
      exact .inl ⟨_, _, _, _, .refl, hst, hd, (Go.of_settle hset).trans (.of_steps hrest)⟩
    rcases settleK_hl hP hrv I hI hstep hpres hset s1 hl1 rfl (hpres _ _ _ _ hIs hst) hwf1 hcl1 hS1
        (hr1.sweepD hh) hch1.sweepD hhlS1 with
      hd | ⟨s2, hl2, rfl, hI2, hwf2, hcl2, hS2, hhlS2, ops2, st2, ow2, hlow2, hrun2, hr2, hch2⟩
    · subst hR
      obtain ⟨m4, s4, m5, s5, h1, h2, h3, h4⟩ := hd
      exact .inl ⟨m4, s4, m5, s5, .step hst h1, h2, h3, h4.trans (.of_steps hrest)⟩
    rcases ih hR s2 hl2 rfl hI2 hwf2 hcl2 hS2 hr2 hch2 hhlS2 with
      hd | ⟨s3, h3, hI3, hwf3, ops3, st3, ow3, hlow3, hrun3, hr3⟩
    · exact .inl (hd.after (.step hst (.of_settle hset)))
    refine .inr ⟨s3, h3, hI3, hwf3, ops ++ (ops2 ++ ops3), st3, ow3, fun o p2 h2 => ?_, ?_, hr3⟩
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
    Unwinds P S m s.stmt m' t' ∨ ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧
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
    a panic, or it is a body's, and where that body stands in front of a
    statement the run is placed on the graph. -/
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
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m a0 ownMap) :
    Unwinds P S m s.stmt m' t' ∨ ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧ s2.Apart S m' ∧
      (s2.stands = true → Placed J own S R cfg sm.φ m') := by
  obtain ⟨b0, hb0⟩ := checkCFG_entry_ren sm.φ hchk
  rcases stepsK_reach hP hrv I hI hstep hpres hrun hIs hwf hcl hS hr with
    hd | ⟨s2, h2, hI2, hwf2, ops, a', ow', hlow, hpa, hra⟩
  · exact .inl hd
  refine .inr ⟨s2, h2, hI2, hwf2, hra.apart, fun hs => ?_⟩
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
    (RelK.of_noMid (SK.stands_noMid hwf2 hs)).mp hra
  obtain ⟨o, ho, ho'⟩ := D.PathPre_ren hpq
  refine ⟨o, b', a', ow', KB.1, ho, by rw [← ho']; exact hqb, (hsh _ _ _ _ hag ?_ hpa hq ?_).1,
    hrel.1, hrel.2.1, hrel.2.2, drain_of_rel hrel.1 hrel.2.1⟩
  · exact fun x hx => by have := hoff x hx; rw [hag.flg x (by simp)]; exact this
  · exact (runJCPreF_append hF hst0).2

/-- **A record, run to any point** (`FnEmb.Holds.sim`, for a run that need not
    end): of every state a run of the function's body reaches, one that unwinds
    a panic apart (`Unwinds`: the run passed the step the body was lost at),
    either the caller's own code does not stand there (a call or a destructor
    is in flight, whose code is not the body's, `SK.Apart`, or scopes end), or
    there is a path of the
    extracted graph from the entry to that point: its operations, read through
    the map, run to a state with the live blocks, the borrowed ones and (under
    `E.J`) the registrations of an ideal state that the store is related to,
    and whose journal releases every live block once. -/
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
          ∃ s2 : SK, s2.stmt = t' ∧ I m' s2 ∧ s2.WF ∧ s2.Apart (s.ovars P) m' ∧
          (s2.stands = true → Placed E.J (ownOf E.own) (s.ovars P) E.R f.cfg sm.φ m') := by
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
    (SK.WF.of_noMid hmid) (SK.callsB_sound hc) (fun _ h => h) hag ((RelK.of_noMid hmid).mpr hr)

/-- **A certificate's record, run to any point, on a typed store**
    (`FnEmb.ok_run`, for a run that need not end). What a certificate decides
    of one function gives, for every state a run of its body reaches from a
    store as `FnEmb.ok_run` asks: it unwinds a panic (`Unwinds`), or it is a
    body's with A2's invariant (`RunInv`), what is in flight there is no code
    of the body's own (`SK.Apart`), and where that body stands in front of a
    statement of its own the run is placed on the extracted graph
    (`Placed`). With `steps_panic` this speaks of a run that ends in a panic:
    of each state on the way to it. -/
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
          ∃ s2 : SK, s2.stmt = t' ∧ RunInv P (s.ovars P) m' s2 ∧ s2.WF ∧ s2.Apart (s.ovars P) m' ∧
          (s2.stands = true → Placed E.J (ownOf E.own) (s.ovars P) E.R f.cfg sm.φ m') := by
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
