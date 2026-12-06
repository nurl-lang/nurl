module

public import D.CallStep
public import D.ForceFlag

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
of `K`, and on the journal unless `J` is false. `Shadow J K p q K'`: the
operations `q` shadow `p`, from slots `K` that may differ to slots `K'`. An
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
`off`, at a function's end (`runJOps_offs`).

The differences this covers: a call's sinks back to back with the registers
cleared later; a panic point only where the callee may panic; a borrowed
argument read through a register; no journal operations where the journal is
off (`J = false`); a registration ahead of the slot's `new`. The checks below
run them on the shapes AGORA-1130 observed. A scope end that runs `dropForce`
only while the slot still owns: the checker takes `dropForce` only on a set
flag (`D.checkCFG_prefix_flags`, D/ForceFlag.lean), so `force` pairs the ideal
`drop x` with the emitted `dropForce x` (`dropForce_step`); `Shadow.run` takes
the emitted run's `D.runJCPreF`. A slot handed on, where the emitted graph has
no operation and the ideal `drop` runs on a cleared flag (`drop_off_id`), is a
fact of the run, left to the simulation.

**`stepsK_emitted`**: the simulation of a whole run (`stepsK_low`) carried to
the emitted graph. If the graph has an execution from its entry that shadows
each lowering of the body, that execution runs (the checker's verdict) and
ends related to the run's last store once its registers are cleared. Still to
come: that execution, from an embedding (`Emb`) of the emitted shapes, and
the scope end of a slot handed on.
-/

namespace D.Tie

open A2 A3

/-! ## Two states that agree but on some slots -/

/-- `a` and `b` agree but on the values and drop flags of the slots of `K`,
    and on the journal unless `J` is false. -/
structure Ag (J : Bool) (K : List D.Slot) (a b : D.JState) : Prop where
  live : a.live = b.live
  lentB : a.lentB = b.lentB
  next : a.fr.next = b.fr.next
  val : ∀ x, x ∉ K → a.fr.val x = b.fr.val x
  flg : ∀ x, x ∉ K → a.fr.flg x = b.fr.flg x
  jr : J = true → a.jr = b.jr

theorem Ag.refl (J : Bool) (K : List D.Slot) (a : D.JState) : Ag J K a a :=
  ⟨rfl, rfl, rfl, fun _ _ => rfl, fun _ _ => rfl, fun _ => rfl⟩

theorem Ag.symm {J : Bool} {K : List D.Slot} {a b : D.JState} (h : Ag J K a b) : Ag J K b a :=
  ⟨h.live.symm, h.lentB.symm, h.next.symm, fun x hx => (h.val x hx).symm,
    fun x hx => (h.flg x hx).symm, fun hj => (h.jr hj).symm⟩

theorem Ag.mono {J : Bool} {K K' : List D.Slot} {a b : D.JState} (h : Ag J K a b)
    (hK : ∀ x ∈ K, x ∈ K') : Ag J K' a b :=
  ⟨h.live, h.lentB, h.next, fun x hx => h.val x (fun h' => hx (hK x h')),
    fun x hx => h.flg x (fun h' => hx (hK x h')), h.jr⟩

/-! ## What an operation reads and writes -/

/-- The slots whose value or flag decides what an operation does to the live
    blocks or the frame. A `read` and a panic point change nothing when they
    pass, so they read none here. -/
def _root_.D.JOp.rd : D.JOp → List D.Slot
  | .clr s | .sink s | .drop s | .dropForce s => [s]
  | .copy _ s => [s]
  | _ => []

/-- The slot an operation makes afresh: its value and flag after it do not
    depend on what they were. -/
def _root_.D.JOp.made : D.JOp → Option D.Slot
  | .new s | .put s | .lent s => some s
  | .copy d _ => some d
  | _ => none

/-- The slots that may differ after the operation runs on both sides. -/
def _root_.D.JOp.after (o : D.JOp) (K : List D.Slot) : List D.Slot :=
  match o.made with
  | some d => K.filter (· != d)
  | none => K

/-- An operation that changes no live or lent block, no counter and (when
    `J`) no journal entry: it may run on one side only. -/
def _root_.D.JOp.quiet (J : Bool) : D.JOp → Bool
  | .copy _ _ | .off _ | .put _ | .read _ | .panicPt => true
  | .jpush _ _ | .jforget _ => !J
  | _ => false

/-- The slot a quiet operation writes. -/
def _root_.D.JOp.wr : D.JOp → Option D.Slot
  | .copy d _ | .off d | .put d => some d
  | _ => none

/-- The slots that may differ after a quiet operation runs on one side. -/
def _root_.D.JOp.taint (o : D.JOp) (K : List D.Slot) : List D.Slot :=
  match o.wr with
  | some d => d :: K
  | none => K

/-- An operation that neither reads nor writes the journal. -/
def _root_.D.JOp.jfree : D.JOp → Bool
  | .jpush _ _ | .jforget _ | .panicPt => false
  | _ => true

/-! ## One operation -/

/-- A `read` that passes changes nothing. -/
theorem read_id {st st' : D.JState} {s : D.Slot} (h : D.stepJC st (.read s) = some st') :
    st' = st := by
  simp only [D.stepJC] at h
  split at h
  · split at h
    · exact (Option.some.inj h).symm
    · cases h
  · exact (Option.some.inj h).symm

/-- A panic point that passes changes nothing. -/
theorem panicPt_id {st st' : D.JState} (h : D.stepJC st .panicPt = some st') : st' = st := by
  simp only [D.stepJC] at h
  split at h
  · exact (Option.some.inj h).symm
  · cases h

/-- **A quiet operation on one side** keeps the states agreeing, but on the
    slot it writes. -/
theorem quiet_step {J : Bool} {K : List D.Slot} {a a' b : D.JState} {o : D.JOp}
    (hq : o.quiet J = true) (ha : D.stepJC a o = some a') (h : Ag J K a b) :
    Ag J (o.taint K) a' b := by
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := a
  cases o with
  | copy d s =>
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    refine ⟨h.live, h.lentB, h.next, fun x hx => ?_, fun x hx => ?_, h.jr⟩ <;>
      simp only [JOp.taint, JOp.wr, List.mem_cons, not_or] at hx <;>
      simp only [D.upd, hx.1, ↓reduceIte] <;> first | exact h.val x hx.2 | exact h.flg x hx.2
  | off d =>
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    refine ⟨h.live, h.lentB, h.next, fun x hx => ?_, fun x hx => ?_, h.jr⟩ <;>
      simp only [JOp.taint, JOp.wr, List.mem_cons, not_or] at hx
    · exact h.val x hx.2
    · simp only [D.upd, hx.1, ↓reduceIte]; exact h.flg x hx.2
  | put d =>
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    refine ⟨h.live, h.lentB, h.next, fun x hx => ?_, fun x hx => ?_, h.jr⟩ <;>
      simp only [JOp.taint, JOp.wr, List.mem_cons, not_or] at hx <;>
      simp only [D.upd, hx.1, ↓reduceIte] <;> first | exact h.val x hx.2 | exact h.flg x hx.2
  | read s => rw [read_id ha]; exact h
  | panicPt => rw [panicPt_id ha]; exact h
  | jpush s f =>
    have hJ : J = false := by simpa [JOp.quiet] using hq
    simp only [D.stepJC] at ha
    split at ha
    · cases ha
    · simp only [Option.some.injEq] at ha; subst ha
      exact ⟨h.live, h.lentB, h.next, h.val, h.flg, fun hj => by simp [hJ] at hj⟩
  | jforget s =>
    have hJ : J = false := by simpa [JOp.quiet] using hq
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    exact ⟨h.live, h.lentB, h.next, h.val, h.flg, fun hj => by simp [hJ] at hj⟩
  | new _ | lent _ | clr _ | sink _ | drop _ | dropForce _ => simp [JOp.quiet] at hq

private theorem upd_ag {α : Type} {K : List D.Slot} {f g : D.Slot → α} {d : D.Slot} {v : α}
    (h : ∀ x, x ∉ K → f x = g x) :
    ∀ x, x ∉ K.filter (· != d) → D.upd f d v x = D.upd g d v x := by
  intro x hx
  by_cases hxd : x = d
  · simp [D.upd, hxd]
  · simp only [D.upd, hxd, ↓reduceIte]
    exact h x (fun hk => hx (List.mem_filter.mpr ⟨hk, by simpa using hxd⟩))

private theorem upd_ag' {α : Type} {K : List D.Slot} {f g : D.Slot → α} {d : D.Slot} {v : α}
    (h : ∀ x, x ∉ K → f x = g x) :
    ∀ x, x ∉ K → D.upd f d v x = D.upd g d v x := by
  intro x hx
  simp only [D.upd]
  split
  · rfl
  · exact h x hx

/-- **An operation on both sides** that reads no slot of `K` keeps the states
    agreeing, and a slot it makes afresh agrees again. -/
theorem both_step {J : Bool} {K : List D.Slot} {a a' b b' : D.JState} {o : D.JOp}
    (hrd : ∀ s ∈ o.rd, s ∉ K) (h : Ag J K a b)
    (ha : D.stepJC a o = some a') (hb : D.stepJC b o = some b') : Ag J (o.after K) a' b' := by
  obtain ⟨⟨va, fa, na⟩, la, lba, ja⟩ := a
  obtain ⟨⟨vb, fb, nb⟩, lb, lbb, jb⟩ := b
  obtain ⟨hl, hlb, hn, hv, hf, hj⟩ := h
  simp only at hl hlb hn hv hf hj
  subst hl hlb hn
  cases o with
  | new s =>
    simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
    exact ⟨rfl, rfl, rfl, upd_ag hv, upd_ag hf, hj⟩
  | put s =>
    simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
    exact ⟨rfl, rfl, rfl, upd_ag hv, upd_ag hf, hj⟩
  | lent s =>
    simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
    exact ⟨rfl, rfl, rfl, upd_ag hv, upd_ag hf, hj⟩
  | copy d s =>
    have hs : s ∉ K := hrd s (by simp [JOp.rd])
    simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
    simp only [JOp.after, JOp.made]
    refine ⟨rfl, rfl, rfl, ?_, ?_, hj⟩
    · simp only [hv s hs]; exact upd_ag hv
    · simp only [hf s hs]; exact upd_ag hf
  | off s =>
    simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
    exact ⟨rfl, rfl, rfl, hv, upd_ag' hf, hj⟩
  | clr s =>
    have hs : s ∉ K := hrd s (by simp [JOp.rd])
    simp only [D.stepJC] at ha hb
    rw [← hf s hs, ← hv s hs] at hb
    simp only [JOp.after, JOp.made]
    split at ha
    · split at ha
      · rename_i bk _
        simp only [*] at hb
        split at ha
        · simp only [*, ite_true, Option.some.injEq] at hb ha; subst ha hb
          exact ⟨rfl, rfl, rfl, hv, upd_ag' hf, hj⟩
        · cases ha
      · cases ha
    · rename_i hfl
      simp only [hfl, Bool.false_eq_true, ite_false, Option.some.injEq] at hb ha; subst ha hb
      exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
  | sink s =>
    have hs : s ∉ K := hrd s (by simp [JOp.rd])
    simp only [D.stepJC] at ha hb
    rw [← hv s hs] at hb
    simp only [JOp.after, JOp.made]
    split at ha
    · rename_i bk _
      simp only [*] at hb
      split at ha
      · simp only [*, ite_true, Option.some.injEq] at hb ha; subst ha hb
        exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
      · cases ha
    · cases ha
  | drop s =>
    have hs : s ∉ K := hrd s (by simp [JOp.rd])
    simp only [D.stepJC] at ha hb
    rw [← hf s hs, ← hv s hs] at hb
    simp only [JOp.after, JOp.made]
    split at ha
    · split at ha
      · rename_i bk _
        simp only [*] at hb
        split at ha
        · simp only [*, ite_true, Option.some.injEq] at hb ha; subst ha hb
          exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
        · cases ha
      · cases ha
    · rename_i hfl
      simp only [hfl, Bool.false_eq_true, ite_false, Option.some.injEq] at hb ha; subst ha hb
      exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
  | dropForce s =>
    have hs : s ∉ K := hrd s (by simp [JOp.rd])
    simp only [D.stepJC] at ha hb
    rw [← hv s hs] at hb
    simp only [JOp.after, JOp.made]
    split at ha
    · rename_i bk _
      simp only [*] at hb
      split at ha
      · simp only [*, ite_true, Option.some.injEq] at hb ha; subst ha hb
        exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
      · cases ha
    · cases ha
  | read s =>
    rw [read_id ha, read_id hb]; exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
  | panicPt =>
    rw [panicPt_id ha, panicPt_id hb]; exact ⟨rfl, rfl, rfl, hv, hf, hj⟩
  | jpush s f =>
    simp only [D.stepJC] at ha hb
    split at ha
    · cases ha
    · split at hb
      · cases hb
      · simp only [Option.some.injEq] at ha hb; subst ha hb
        exact ⟨rfl, rfl, rfl, hv, hf, fun hj' => by simp [hj hj']⟩
  | jforget s =>
    simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
    exact ⟨rfl, rfl, rfl, hv, hf, fun hj' => by simp [hj hj']⟩

/-- **A registration moves ahead** of an operation that does not touch the
    journal: the operation does not read the journal, and the registration
    reads only the journal. -/
theorem jswap_run {o : D.JOp} (ho : o.jfree = true) {s f : D.Slot} {p : List D.JOp}
    {a a' : D.JState} (h : runJOps (o :: .jpush s f :: p) a = some a') :
    runJOps (.jpush s f :: o :: p) a = some a' := by
  obtain ⟨a1, h1, h⟩ := runJOps_cons_some.mp h
  obtain ⟨a2, h2, h⟩ := runJOps_cons_some.mp h
  -- `o` leaves the journal as it is, and its effect does not depend on it
  have hjr : a1.jr = a.jr ∧ ∀ jr', D.stepJC { a with jr := jr' } o = some { a1 with jr := jr' } := by
    obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := a
    cases o <;> simp only [JOp.jfree] at ho <;> simp only [D.stepJC] at h1 ⊢ <;>
      (repeat' split at h1) <;> (try cases h1) <;>
      (try (simp only [Option.some.injEq] at h1; subst h1)) <;> simp_all
  simp only [D.stepJC] at h2
  split at h2
  · cases h2
  · rename_i hnot
    simp only [Option.some.injEq] at h2; subst h2
    refine runJOps_cons_some.mpr ⟨{ a with jr := (s, f) :: a.jr }, ?_, ?_⟩
    · simp only [D.stepJC, ← hjr.1, hnot]; rfl
    · refine runJOps_cons_some.mpr ⟨{ a1 with jr := (s, f) :: a.jr }, hjr.2 _, ?_⟩
      rw [← hjr.1]; exact h

/-! ## A scope end, by the drop flag

Where a scope ends the ideal run drops the slot by its flag (`drop x`) and the
emitted one by what the checker knows of the path: `dropForce x` while the slot
still owns, nothing once it has been handed on. Which one runs is a fact of the
run, the slot's flag, so these are steps for the simulation, which knows it
(`FrameRelR`'s `ownIff`), not rules of `Shadow`. -/

/-- **A slot that still owns**: the ideal `drop` and the emitted `dropForce`
    free the same block. -/
theorem dropForce_step {J : Bool} {K : List D.Slot} {a a' b b' : D.JState} {x : D.Slot}
    (hx : x ∉ K) (hf : a.fr.flg x = true) (h : Ag J K a b)
    (ha : D.stepJC a (.drop x) = some a') (hb : D.stepJC b (.dropForce x) = some b') :
    Ag J K a' b' := by
  have hd : D.stepJC a (.drop x) = D.stepJC a (.dropForce x) := by
    simp only [D.stepJC, hf, ite_true]
  rw [hd] at ha
  have := both_step (o := .dropForce x) (fun s hs => by simp [JOp.rd] at hs; subst hs; exact hx)
    h ha hb
  simpa [JOp.after, JOp.made] using this

/-- **A slot handed on**: the ideal `drop` of a slot whose flag is off
    changes nothing, so the emitted run may leave it out. -/
theorem drop_off_id {a a' : D.JState} {x : D.Slot} (hf : a.fr.flg x = false)
    (ha : D.stepJC a (.drop x) = some a') : a' = a := by
  simp only [D.stepJC, hf, Bool.false_eq_true, ite_false, Option.some.injEq] at ha
  exact ha.symm

/-! ## Whole runs -/

/-- `Shadow J K p q K'`: the emitted operations `q` shadow the ideal ones `p`,
    from slots `K` that may differ to slots `K'`. -/
inductive Shadow (J : Bool) : List D.Slot → List D.JOp → List D.JOp → List D.Slot → Prop
  | nil {K : List D.Slot} : Shadow J K [] [] K
  /-- the same operation on both sides, reading no slot that may differ -/
  | both {K K' : List D.Slot} {o : D.JOp} {p q : List D.JOp} :
      (∀ s ∈ o.rd, s ∉ K) → Shadow J (o.after K) p q K' → Shadow J K (o :: p) (o :: q) K'
  /-- a quiet operation of the ideal run only -/
  | left {K K' : List D.Slot} {o : D.JOp} {p q : List D.JOp} :
      o.quiet J = true → Shadow J (o.taint K) p q K' → Shadow J K (o :: p) q K'
  /-- a quiet operation of the emitted run only -/
  | right {K K' : List D.Slot} {o : D.JOp} {p q : List D.JOp} :
      o.quiet J = true → Shadow J (o.taint K) p q K' → Shadow J K p (o :: q) K'
  /-- a scope end: the ideal run's `drop` by the flag, the emitted run's
      `dropForce`, which the checker runs only on a set flag
      (`D.checkCFG_prefix_flags`) -/
  | force {K K' : List D.Slot} {x : D.Slot} {p q : List D.JOp} :
      x ∉ K → Shadow J K p q K' → Shadow J K (.drop x :: p) (.dropForce x :: q) K'
  /-- the ideal run's registration, moved ahead of the operation before it -/
  | jswap {K K' : List D.Slot} {o : D.JOp} {s f : D.Slot} {p q : List D.JOp} :
      o.jfree = true → Shadow J K (.jpush s f :: o :: p) q K' →
      Shadow J K (o :: .jpush s f :: p) q K'

theorem runJCPreF_cons {o : D.JOp} {q : List D.JOp} {b b1 : D.JState}
    (h : D.runJCPreF (o :: q) b = true) (hs : D.stepJC b o = some b1) :
    D.forceOK b o = true ∧ D.runJCPreF q b1 = true := by
  simp only [D.runJCPreF, hs, Bool.and_eq_true] at h
  exact h

/-- **The emitted run shadows the ideal one**: from agreeing states, if both
    succeed, and every `dropForce` of the emitted run is on a set flag (the
    checker's, `D.checkCFG_prefix_flags`), they end agreeing but on `K'`. -/
theorem Shadow.run {J : Bool} {K K' : List D.Slot} {p q : List D.JOp}
    (hs : Shadow J K p q K') :
    ∀ {a b a' b' : D.JState}, Ag J K a b → runJOps p a = some a' → runJOps q b = some b' →
      D.runJCPreF q b = true → Ag J K' a' b' := by
  induction hs with
  | nil =>
    intro a b a' b' h ha hb _
    simp only [runJOps, Option.some.injEq] at ha hb; subst ha hb; exact h
  | both hrd _ ih =>
    intro a b a' b' h ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
    exact ih (both_step hrd h h1 h2) ha hb (runJCPreF_cons hf h2).2
  | left hq _ ih =>
    intro a b a' b' h ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    exact ih (quiet_step hq h1 h) ha hb hf
  | right hq _ ih =>
    intro a b a' b' h ha hb hf
    obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
    exact ih (quiet_step hq h2 h.symm).symm ha hb (runJCPreF_cons hf h2).2
  | force hx _ ih =>
    intro a b a' b' h ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
    obtain ⟨hok, hf'⟩ := runJCPreF_cons hf h2
    have hfb : b.fr.flg _ = true := hok
    exact ih (dropForce_step hx ((h.flg _ hx).trans hfb) h h1 h2) ha hb hf'
  | jswap ho _ ih =>
    intro a b a' b' h ha hb hf
    exact ih h (jswap_run ho ha) hb hf

/-! ## The check nurl-cert's chunks go through -/

/-- The ideal run's `drop x` against the emitted run's `dropForce x`, on a
    slot that may not differ. -/
def forceB (K : List D.Slot) : D.JOp → D.JOp → Bool
  | .drop x, .dropForce y => x == y && !K.contains x
  | _, _ => false

theorem forceB_sound {K : List D.Slot} {o o' : D.JOp} (h : forceB K o o' = true) :
    ∃ x, o = .drop x ∧ o' = .dropForce x ∧ x ∉ K := by
  cases o <;> cases o' <;> simp only [forceB, Bool.false_eq_true] at h
  simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_eq_eq_not, Bool.not_true] at h
  obtain ⟨rfl, h2⟩ := h
  exact ⟨_, rfl, rfl, by simpa using h2⟩

/-- A shadow, decided in one pass with at most `n` moves: the same operation
    on both sides where it may run there, else the emitted side's quiet
    operation, else the ideal side's, else a registration moved ahead. The
    slots that may differ at the end, if it finds one. -/
def shadowB (J : Bool) : Nat → List D.Slot → List D.JOp → List D.JOp → Option (List D.Slot)
  | _, K, [], [] => some K
  | 0, _, _, _ => none
  | n + 1, K, p, q =>
    match p, q with
    | o :: p', o' :: q' =>
      if o = o' ∧ o.rd.all (fun s => !K.contains s) then shadowB J n (o.after K) p' q'
      else if forceB K o o' then shadowB J n K p' q'
      else if o'.quiet J then shadowB J n (o'.taint K) p q'
      else if o.quiet J then shadowB J n (o.taint K) p' q
      else match p' with
        | .jpush s f :: p'' => if o.jfree then shadowB J n K (.jpush s f :: o :: p'') q else none
        | _ => none
    | [], o' :: q' => if o'.quiet J then shadowB J n (o'.taint K) [] q' else none
    | o :: p', [] => if o.quiet J then shadowB J n (o.taint K) p' [] else none
    | [], [] => some K

theorem shadowB_sound {J : Bool} :
    ∀ {n : Nat} {K K' : List D.Slot} {p q : List D.JOp},
      shadowB J n K p q = some K' → Shadow J K p q K'
  | _, K, K', [], [], h => by
    cases n_ : (0 : Nat) <;> simp only [shadowB] at h <;> (cases h; exact .nil)
  | 0, K, K', o :: p, q, h => by simp [shadowB] at h
  | 0, K, K', [], o :: q, h => by simp [shadowB] at h
  | n + 1, K, K', o :: p', o' :: q', h => by
    simp only [shadowB] at h
    split at h
    · rename_i hc
      obtain ⟨rfl, hall⟩ := hc
      refine .both (fun s hs hk => ?_) (shadowB_sound h)
      have := List.all_eq_true.mp hall s hs
      simp [hk] at this
    · split at h
      · rename_i hfb
        obtain ⟨x, rfl, rfl, hx⟩ := forceB_sound hfb
        exact .force hx (shadowB_sound h)
      · split at h
        · rename_i hq; exact .right hq (shadowB_sound h)
        · split at h
          · rename_i hq; exact .left hq (shadowB_sound h)
          · split at h
            · split at h
              · rename_i hj; exact .jswap hj (shadowB_sound h)
              · cases h
            · cases h
  | n + 1, K, K', [], o' :: q', h => by
    simp only [shadowB] at h
    split at h
    · rename_i hq; exact .right hq (shadowB_sound h)
    · cases h
  | n + 1, K, K', o :: p', [], h => by
    simp only [shadowB] at h
    split at h
    · rename_i hq; exact .left hq (shadowB_sound h)
    · cases h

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

/-- **An emitted run that shadows an ideal one is related** where the ideal
    run is, once its registers are cleared: the slots that may differ are
    registers at the end. With the journal compared (`J`), its entries are
    the ideal run's; with the journal off, the emitted run registers nothing
    and its journal stays empty. -/
theorem frameRelR_shadow {J : Bool} {S R K K' : List D.Slot} {m : A2.Mem} {p q : List D.JOp}
    {a b a' b' : D.JState} {ownMap : Nat → List Nat}
    (hs : Shadow J K p q K') (hK' : ∀ x ∈ K', x ∈ R)
    (h : Ag J K a b) (hvm : ValsMade b)
    (hj : J = true ∨ (b.jr = [] ∧ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f))
    (ha : runJOps p a = some a') (hb : runJOps q b = some b') (hf : D.runJCPreF q b = true)
    (hr : FrameRelR S R m a' ownMap) : FrameRelR S R m (regsOff R b') ownMap :=
  frameRelR_ag hK' hr (hs.run h ha hb hf)
    (hj.imp id (fun hj => runJOps_jr_nil hj.2 hj.1 hb)) (runJOps_valsMade hvm hb)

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
    entry that shadows each lowering, with the registers the slots that may
    differ at its end, then that execution runs (the checker's verdict,
    `D.checkCFG_prefix_sound`) and ends related to the run's last store once
    its registers are cleared. What is left to the embedding is that
    execution: `hem`. -/
theorem stepsK_emitted {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {cfg : D.CFG} (hchk : ∀ ops, D.PathPre cfg 0 ops → D.runJCPreF ops D.JState.init = true)
    {J : Bool} {m m' : Mem} {s : SK} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P R own) (hS : ∀ x ∈ s.vars, x ∈ S)
    {ownMap : Nat → List Nat} (hr : RelK own S R s m D.JState.init ownMap)
    (hem : ∀ p, LowK P own rv s p → ∃ q K', D.PathPre cfg 0 q ∧ Shadow J [] p q K' ∧
      (∀ x ∈ K', x ∈ R) ∧ (J = true ∨ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f)) :
    ∃ q b' ownMap', D.PathPre cfg 0 q ∧ runJOps q D.JState.init = some b' ∧
      FrameRelR S R m' (regsOff R b') ownMap' := by
  obtain ⟨p, a', ow', hlow, hpa, hra, -⟩ :=
    stepsK_low hP hrv I hI hstep hpres hrun s rfl hIs hwf hcl hS hr
  obtain ⟨q, K', hpq, hsh, hK', hj⟩ := hem p hlow
  obtain ⟨b', hqb⟩ := runJOps_of_runJCPreF (hchk q hpq)
  exact ⟨q, b', ow', hpq, hqb, frameRelR_shadow hsh hK' (Ag.refl J [] _) valsMade_init
    (hj.imp id (fun h => ⟨rfl, h⟩)) hpa hqb (hchk q hpq) hra⟩

/-! ## The shapes AGORA-1130 observed

`work`'s calls, slots `0`–`3` its bindings and `4`–`10` registers, in a module
with `recover` (the journal on). -/

/-- `eat2(sink, sink)`: the sinks back to back, the registers cleared later. -/
example : shadowB true 32 []
    (loadsR [(.sink, .int), (.sink, .int)] [3, 2] [5, 6] ++
      (sinksR [(.sink, .int), (.sink, .int)] [3, 2] [5, 6] ++ [.panicPt]))
    [.read 3, .copy 5 3, .off 3, .read 2, .copy 6 2, .off 2, .sink 5, .sink 6, .panicPt] =
    some [6, 5] := by decide

/-- `look(borrow)`, which may panic: its panic point ahead of the borrowed
    argument's read through a register. -/
example : shadowB true 32 []
    (loadsR [(.inp, .int)] [1] [7] ++ (sinksR [(.inp, .int)] [1] [7] ++ [.panicPt]))
    [.read 1, .copy 7 1, .panicPt, .read 7] = some [7] := by decide

/-- `quiet(borrow)`, which cannot panic: no panic point. -/
example : shadowB true 32 []
    (loadsR [(.inp, .int)] [1] [8] ++ (sinksR [(.inp, .int)] [1] [8] ++ [.panicPt]))
    [.read 1, .copy 8 1, .read 8] = some [8] := by decide

/-- `mix(borrow, sink)`: the borrowed argument through its register, the
    sink's load, the read, the sink. -/
example : shadowB true 32 []
    (loadsR [(.inp, .int), (.sink, .int)] [1, 0] [9, 10] ++
      (sinksR [(.inp, .int), (.sink, .int)] [1, 0] [9, 10] ++ [.panicPt]))
    [.read 1, .copy 9 1, .read 0, .copy 10 0, .off 0, .read 9, .sink 10, .panicPt] =
    some [10, 9] := by decide

/-- A binding registered ahead of its `new`. -/
example : shadowB true 8 [] [.new 3, .jpush 3 3] [.jpush 3 3, .new 3] = some [] := by decide

/-- The journal off: no registration, no forgetting, no panic point. -/
example : shadowB false 16 [] [.new 3, .jpush 3 3, .panicPt, .jforget 3, .drop 3, .off 3]
    [.new 3, .drop 3, .off 3] = some [] := by decide

/-- A scope end of a slot that still owns: `dropForce`, its flag left set. -/
example : shadowB true 8 [] [.jforget 1, .drop 1, .off 1] [.jforget 1, .dropForce 1] =
    some [1] := by decide

/-- What may not be shadowed: a sink of a register the ideal run has
    cleared, and a drop the ideal run does not make. -/
example : shadowB true 16 [] [.copy 5 3, .off 5, .sink 5] [.copy 5 3, .sink 5] = none := by decide
example : shadowB true 16 [] [.new 3] [.new 3, .drop 3] = none := by decide

end D.Tie
