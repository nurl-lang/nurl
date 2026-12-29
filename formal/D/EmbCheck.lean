module

public import D.EmbDefs

@[expose] public section

/-!
# What a record's check rests on (AGORA-1127)

`D.Tie.FnEmb.ok_sound` (D/EmbCert.lean) needs, of everything D proves, only
what this module holds: a shadow decided by evaluation is a shadow
(`shadowB_sound`, `shadowM_toMask`) and runs as one (`Shadow.run`), a walk
decided by evaluation is a walk (`wk_sound`), positions `embBE` accepts embed
the body (`embBE_sound`), and the body read off a term is that term
(`SK.ofStmt_sound`). They are here, moved with their names and text from the
modules listed at each part, so that a certificate's check builds only what
they rest on: `D.EmbCert` imports this module privately, and none of the
modules about A2's steps and their lowering (`D.ShadowEmb`, `D.Shadow`,
`D.Embed`, `D.CallStep`, `D.HandOver`, `D.CallWhole`, `D.ForceFlag`,
`D.TieReg`).
-/

namespace D.Tie

open A2

/-! ### From `D.TieReg` -/

theorem runJOps_append (os1 os2 : List D.JOp) (st : D.JState) :
    runJOps (os1 ++ os2) st = (runJOps os1 st).bind (runJOps os2) := by
  induction os1 generalizing st with
  | nil => rfl
  | cons o os ih =>
    simp only [List.cons_append, runJOps]
    cases D.stepJC st o with
    | none => rfl
    | some st' => exact ih st'

/-! ### From `D.HandOver` -/

theorem runJOps_append_some {A B : List D.JOp} {st st' : D.JState} :
    runJOps (A ++ B) st = some st' ↔ ∃ s, runJOps A st = some s ∧ runJOps B s = some st' := by
  rw [runJOps_append, Option.bind_eq_some_iff]

theorem runJOps_cons_some {o : D.JOp} {os : List D.JOp} {st st' : D.JState} :
    runJOps (o :: os) st = some st' ↔ ∃ s, D.stepJC st o = some s ∧ runJOps os s = some st' := by
  simp [runJOps, Option.bind_eq_some_iff]

/-! ### From `D.Shadow` -/

/-! ## Two states that agree but on some slots -/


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
still owns, nothing once it has been handed on. The first is on a set flag by
the checker's verdict (`D.checkCFG_prefix_flags`), the second on a cleared
one by the ideal side's own operations (`Off`, below). -/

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

/-! ## Slots whose flag is off

A slot handed on has its flag cleared (`off`) on the ideal side, and nothing
sets it again until its scope ends. `Off Z a`: the slots of `Z` have their
flag off in `a`. `JOp.zs` follows them through an operation on that side, and
the ideal `drop` of such a slot changes nothing (`drop_off_id`), so the
emitted run may leave it out (`Shadow.gone`). -/


/-- **The slots with their flag off**, through one operation. -/
theorem zs_step {Z : List D.Slot} {a a' : D.JState} {o : D.JOp} (hz : Off Z a)
    (ha : D.stepJC a o = some a') : Off (o.zs Z) a' := by
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := a
  cases o with
  | new s =>
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    intro x hx
    simp only [JOp.zs, List.mem_filter, bne_iff_ne, ne_eq] at hx
    simp only [D.upd, hx.2, ↓reduceIte]; exact hz x hx.1
  | put s | lent s | off s =>
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    intro x hx
    simp only [JOp.zs, List.mem_cons] at hx
    simp only [D.upd]
    split
    · rfl
    · rcases hx with rfl | hx
      · contradiction
      · exact hz x hx
  | clr s =>
    simp only [D.stepJC] at ha
    intro x hx
    simp only [JOp.zs, List.mem_cons] at hx
    split at ha
    · split at ha
      · split at ha
        · simp only [Option.some.injEq] at ha; subst ha
          simp only [D.upd]
          split
          · rfl
          · rcases hx with rfl | hx
            · contradiction
            · exact hz x hx
        · cases ha
      · cases ha
    · rename_i hfl
      simp only [Option.some.injEq] at ha; subst ha
      rcases hx with rfl | hx
      · simpa using hfl
      · exact hz x hx
  | copy d s =>
    simp only [D.stepJC, Option.some.injEq] at ha; subst ha
    intro x hx
    simp only [JOp.zs] at hx
    split at hx
    · rename_i hs
      simp only [List.mem_cons] at hx
      simp only [D.upd]
      split
      · exact hz s (by simpa using hs)
      · rcases hx with rfl | hx
        · contradiction
        · exact hz x hx
    · simp only [List.mem_filter, bne_iff_ne, ne_eq] at hx
      simp only [D.upd, hx.2, ↓reduceIte]; exact hz x hx.1
  | sink _ | drop _ | dropForce _ | read _ | jpush _ _ | jforget _ | panicPt =>
    simp only [D.stepJC] at ha
    (repeat' split at ha) <;> (try cases ha) <;>
      (try (simp only [Option.some.injEq] at ha; subst ha)) <;> exact hz

/-! ## Whole runs -/

/-- `Shadow J K Z p q K' Z'`: the emitted operations `q` shadow the ideal ones
    `p`, from slots `K` that may differ and slots `Z` whose flag is off on the
    ideal side, to `K'` and `Z'`. -/
inductive Shadow (J : Bool) :
    List D.Slot → List D.Slot → List D.JOp → List D.JOp → List D.Slot → List D.Slot → Prop
  | nil {K Z : List D.Slot} : Shadow J K Z [] [] K Z
  /-- the same operation on both sides, reading no slot that may differ -/
  | both {K Z K' Z' : List D.Slot} {o : D.JOp} {p q : List D.JOp} :
      (∀ s ∈ o.rd, s ∉ K) → Shadow J (o.after K) (o.zs Z) p q K' Z' →
      Shadow J K Z (o :: p) (o :: q) K' Z'
  /-- a quiet operation of the ideal run only -/
  | left {K Z K' Z' : List D.Slot} {o : D.JOp} {p q : List D.JOp} :
      o.quiet J = true → Shadow J (o.taint K) (o.zs Z) p q K' Z' → Shadow J K Z (o :: p) q K' Z'
  /-- a quiet operation of the emitted run only -/
  | right {K Z K' Z' : List D.Slot} {o : D.JOp} {p q : List D.JOp} :
      o.quiet J = true → Shadow J (o.taint K) Z p q K' Z' → Shadow J K Z p (o :: q) K' Z'
  /-- a scope end of a slot that still owns: the ideal run's `drop` by the
      flag, the emitted run's `dropForce`, which the checker runs only on a set
      flag (`D.checkCFG_prefix_flags`) -/
  | force {K Z K' Z' : List D.Slot} {x : D.Slot} {p q : List D.JOp} :
      x ∉ K → Shadow J K Z p q K' Z' → Shadow J K Z (.drop x :: p) (.dropForce x :: q) K' Z'
  /-- a scope end of a slot handed on: the ideal run's `drop` on a cleared
      flag, which changes nothing, and no emitted operation -/
  | gone {K Z K' Z' : List D.Slot} {x : D.Slot} {p q : List D.JOp} :
      x ∈ Z → Shadow J K Z p q K' Z' → Shadow J K Z (.drop x :: p) q K' Z'
  /-- the ideal run's registration, moved ahead of the operation before it -/
  | jswap {K Z K' Z' : List D.Slot} {o : D.JOp} {s f : D.Slot} {p q : List D.JOp} :
      o.jfree = true → Shadow J K Z (.jpush s f :: o :: p) q K' Z' →
      Shadow J K Z (o :: .jpush s f :: p) q K' Z'

theorem runJCPreF_cons {o : D.JOp} {q : List D.JOp} {b b1 : D.JState}
    (h : D.runJCPreF (o :: q) b = true) (hs : D.stepJC b o = some b1) :
    D.forceOK b o = true ∧ D.runJCPreF q b1 = true := by
  simp only [D.runJCPreF, hs, Bool.and_eq_true] at h
  exact h

/-- **The emitted run shadows the ideal one**: from agreeing states, the
    slots of `Z` with their flag off on the ideal side, if both runs succeed
    and every `dropForce` of the emitted run is on a set flag (the checker's,
    `D.checkCFG_prefix_flags`), they end agreeing but on `K'`, the slots of
    `Z'` with their flag off. -/
theorem Shadow.run {J : Bool} {K Z K' Z' : List D.Slot} {p q : List D.JOp}
    (hs : Shadow J K Z p q K' Z') :
    ∀ {a b a' b' : D.JState}, Ag J K a b → Off Z a → runJOps p a = some a' →
      runJOps q b = some b' → D.runJCPreF q b = true → Ag J K' a' b' ∧ Off Z' a' := by
  induction hs with
  | nil =>
    intro a b a' b' h hz ha hb _
    simp only [runJOps, Option.some.injEq] at ha hb; subst ha hb; exact ⟨h, hz⟩
  | both hrd _ ih =>
    intro a b a' b' h hz ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
    exact ih (both_step hrd h h1 h2) (zs_step hz h1) ha hb (runJCPreF_cons hf h2).2
  | left hq _ ih =>
    intro a b a' b' h hz ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    exact ih (quiet_step hq h1 h) (zs_step hz h1) ha hb hf
  | right hq _ ih =>
    intro a b a' b' h hz ha hb hf
    obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
    exact ih (quiet_step hq h2 h.symm).symm hz ha hb (runJCPreF_cons hf h2).2
  | force hx _ ih =>
    intro a b a' b' h hz ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
    obtain ⟨hok, hf'⟩ := runJCPreF_cons hf h2
    have hfb : b.fr.flg _ = true := hok
    exact ih (dropForce_step hx ((h.flg _ hx).trans hfb) h h1 h2) (zs_step hz h1) ha hb hf'
  | gone hx _ ih =>
    intro a b a' b' h hz ha hb hf
    obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
    rw [drop_off_id (hz _ hx) h1] at ha
    exact ih h hz ha hb hf
  | jswap ho _ ih =>
    intro a b a' b' h hz ha hb hf
    exact ih h hz (jswap_run ho ha) hb hf

/-! ## The check nurl-cert's chunks go through -/


theorem forceB_sound {K : List D.Slot} {o o' : D.JOp} (h : forceB K o o' = true) :
    ∃ x, o = .drop x ∧ o' = .dropForce x ∧ x ∉ K := by
  cases o <;> cases o' <;> simp only [forceB, Bool.false_eq_true] at h
  simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_eq_eq_not, Bool.not_true] at h
  obtain ⟨rfl, h2⟩ := h
  exact ⟨_, rfl, rfl, by simpa using h2⟩


theorem goneB_sound {Z : List D.Slot} {o : D.JOp} (h : goneB Z o = true) :
    ∃ x, o = .drop x ∧ x ∈ Z := by
  cases o <;> simp only [goneB, Bool.false_eq_true] at h
  exact ⟨_, rfl, by simpa using h⟩


theorem shadowB_sound {J : Bool} :
    ∀ {n : Nat} {K Z K' Z' : List D.Slot} {p q : List D.JOp},
      shadowB J n K Z p q = some (K', Z') → Shadow J K Z p q K' Z'
  | _, K, Z, K', Z', [], [], h => by
    cases n_ : (0 : Nat) <;> simp only [shadowB, Option.some.injEq, Prod.mk.injEq] at h <;>
      (obtain ⟨rfl, rfl⟩ := h; exact .nil)
  | 0, K, Z, K', Z', o :: p, q, h => by simp [shadowB] at h
  | 0, K, Z, K', Z', [], o :: q, h => by simp [shadowB] at h
  | n + 1, K, Z, K', Z', o :: p', o' :: q', h => by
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
          · rename_i hg
            obtain ⟨x, rfl, hx⟩ := goneB_sound hg
            exact .gone hx (shadowB_sound h)
          · split at h
            · rename_i hq; exact .left hq (shadowB_sound h)
            · split at h
              · split at h
                · rename_i hj; exact .jswap hj (shadowB_sound h)
                · cases h
              · cases h
  | n + 1, K, Z, K', Z', [], o' :: q', h => by
    simp only [shadowB] at h
    split at h
    · rename_i hq; exact .right hq (shadowB_sound h)
    · cases h
  | n + 1, K, Z, K', Z', o :: p', [], h => by
    simp only [shadowB] at h
    split at h
    · rename_i hg
      obtain ⟨x, rfl, hx⟩ := goneB_sound hg
      exact .gone hx (shadowB_sound h)
    · split at h
      · rename_i hq; exact .left hq (shadowB_sound h)
      · cases h

/-! ## Register aliases (AGORA-1196)

`shadowAl` (D/EmbDefs.lean) is `shadowB` with the aliases the emitted run's
copies make: `(r, y)` says the emitted state gives `r` the value and the flag
of `y` (`AlOK`). An operation keeps every alias whose slots it does not write
(`stepJC_wrs`), and a copy makes one (`alStep_ok`). With `y` agreeing, the
emitted `copy d r` then makes `d` what the ideal `copy d y` makes it
(`via_step`). `shadowAl_run` is `Shadow.run` for it. -/

/-- The aliases hold in `b`: each pair's slots have the same value and flag. -/
def AlOK (L : AL) (b : D.JState) : Prop :=
  ∀ r y, (r, y) ∈ L → b.fr.val r = b.fr.val y ∧ b.fr.flg r = b.fr.flg y

/-- **An operation changes no slot it does not write**, value or flag. -/
theorem stepJC_wrs {st st' : D.JState} {o : D.JOp} (h : D.stepJC st o = some st')
    {x : D.Slot} (hx : x ∉ o.wrs) : st'.fr.val x = st.fr.val x ∧ st'.fr.flg x = st.fr.flg x := by
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  cases o <;> simp only [D.JOp.wrs, List.mem_cons, List.not_mem_nil, or_false] at hx <;>
    simp only [D.stepJC] at h <;> (repeat' split at h) <;> (try cases h) <;>
    (try (simp only [Option.some.injEq] at h; subst h)) <;>
    simp [D.upd, hx]

theorem alKill_ok {L : AL} {o : D.JOp} {b b' : D.JState} (hL : AlOK L b)
    (h : D.stepJC b o = some b') : AlOK (alKill o L) b' := by
  intro r y hm
  simp only [alKill, List.mem_filter, Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hm
  obtain ⟨hm, hr, hy⟩ := hm
  obtain ⟨e1, f1⟩ := stepJC_wrs h (x := r) (by simpa using hr)
  obtain ⟨e2, f2⟩ := stepJC_wrs h (x := y) (by simpa using hy)
  obtain ⟨hv, hf⟩ := hL r y hm
  exact ⟨by rw [e1, e2, hv], by rw [f1, f2, hf]⟩

/-- **The aliases after an emitted operation** hold: those it leaves alone,
    and the one a copy makes. -/
theorem alStep_ok {L : AL} {o : D.JOp} {b b' : D.JState} (hL : AlOK L b)
    (h : D.stepJC b o = some b') : AlOK (alStep o L) b' := by
  cases o with
  | copy r y =>
    intro r' y' hm
    simp only [alStep, List.mem_cons, Prod.mk.injEq] at hm
    rcases hm with ⟨rfl, rfl⟩ | hm
    · obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := b
      simp only [D.stepJC, Option.some.injEq] at h; subst h
      simp only [D.upd]
      by_cases hyr : y' = r' <;> simp [hyr]
    · exact alKill_ok hL h r' y' hm
  | new _ | put _ | lent _ | clr _ | sink _ | off _ | drop _ | dropForce _ | read _ | jpush _ _
  | jforget _ | panicPt => exact alKill_ok hL h

/-- **A copy through a register**: the emitted `copy d r`, `r` holding what
    `y` holds there, makes `d` what the ideal `copy d y` makes it, where `y`
    agrees. -/
theorem via_step {J : Bool} {K : List D.Slot} {L : AL} {a a' b b' : D.JState} {d y r : D.Slot}
    (h : Ag J K a b) (hL : AlOK L b) (hm : (r, y) ∈ L) (hy : y ∉ K)
    (ha : D.stepJC a (.copy d y) = some a') (hb : D.stepJC b (.copy d r) = some b') :
    Ag J ((D.JOp.copy d y).after K) a' b' := by
  obtain ⟨hrv, hrf⟩ := hL r y hm
  obtain ⟨⟨va, fa, na⟩, la, lba, ja⟩ := a
  obtain ⟨⟨vb, fb, nb⟩, lb, lbb, jb⟩ := b
  obtain ⟨hl, hlb, hn, hv, hf, hj⟩ := h
  simp only at hl hlb hn hv hf hj hrv hrf
  subst hl hlb hn
  simp only [D.stepJC, Option.some.injEq] at ha hb; subst ha hb
  simp only [JOp.after, JOp.made]
  refine ⟨rfl, rfl, rfl, ?_, ?_, hj⟩
  · simp only; rw [hrv, ← hv y hy]; exact upd_ag hv
  · simp only; rw [hrf, ← hf y hy]; exact upd_ag hf

theorem viaB_sound {K : List D.Slot} {L : AL} {o o' : D.JOp} (h : viaB K L o o' = true) :
    ∃ d y r, o = .copy d y ∧ o' = .copy d r ∧ (r, y) ∈ L ∧ y ∉ K := by
  cases o <;> cases o' <;> simp only [viaB, Bool.false_eq_true] at h
  simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_eq_eq_not, Bool.not_true] at h
  obtain ⟨⟨rfl, h1⟩, h2⟩ := h
  exact ⟨_, _, _, rfl, rfl, by simpa using h1, by simpa using h2⟩

/-- **`shadowAl` decides a shadow**: from agreeing states, with the slots of
    `Z` off on the ideal side and the aliases `L` holding on the emitted side,
    two runs that succeed end agreeing but on `K'`, with the slots of `Z'`
    off. -/
theorem shadowAl_run {J : Bool} :
    ∀ {n : Nat} {K Z : List D.Slot} {L : AL} {p q : List D.JOp} {K' Z' : List D.Slot},
      shadowAl J n K Z L p q = some (K', Z') →
      ∀ {a b a' b' : D.JState}, Ag J K a b → Off Z a → AlOK L b → runJOps p a = some a' →
        runJOps q b = some b' → D.runJCPreF q b = true → Ag J K' a' b' ∧ Off Z' a'
  | 0, K, Z, L, [], [], K', Z', h, _, b, _, _, hab, hz, _, ha, hb, _ => by
    simp only [shadowAl, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    simp only [runJOps, Option.some.injEq] at ha hb; subst ha hb; exact ⟨hab, hz⟩
  | n + 1, K, Z, L, [], [], K', Z', h, _, b, _, _, hab, hz, _, ha, hb, _ => by
    simp only [shadowAl, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    simp only [runJOps, Option.some.injEq] at ha hb; subst ha hb; exact ⟨hab, hz⟩
  | 0, K, Z, L, _ :: _, _, K', Z', h, _, _, _, _, _, _, _, _, _, _ => by simp [shadowAl] at h
  | 0, K, Z, L, [], _ :: _, K', Z', h, _, _, _, _, _, _, _, _, _, _ => by simp [shadowAl] at h
  | n + 1, K, Z, L, o :: p', o' :: q', K', Z', h, a, b, a', b', hab, hz, hL, ha, hb, hf => by
    simp only [shadowAl] at h
    split at h
    · rename_i hc
      obtain ⟨rfl, hall⟩ := hc
      obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
      obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
      have hrd : ∀ s ∈ o.rd, s ∉ K := fun s hs hk => by
        have := List.all_eq_true.mp hall s hs
        simp [hk] at this
      exact shadowAl_run h (both_step hrd hab h1 h2) (zs_step hz h1) (alStep_ok hL h2) ha hb
        (runJCPreF_cons hf h2).2
    · split at h
      · rename_i hfb
        obtain ⟨x, rfl, rfl, hx⟩ := forceB_sound hfb
        obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
        obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
        obtain ⟨hok, hf'⟩ := runJCPreF_cons hf h2
        have hfb' : b.fr.flg x = true := hok
        have hL' : AlOK L b1 := by
          intro r y hm
          exact alKill_ok (o := .dropForce x) hL h2 r y
            (List.mem_filter.mpr ⟨hm, by simp [D.JOp.wrs]⟩)
        exact shadowAl_run h (dropForce_step hx ((hab.flg _ hx).trans hfb') hab h1 h2)
          (zs_step hz h1) hL' ha hb hf'
      · split at h
        · rename_i hv
          obtain ⟨d, y, r, rfl, rfl, hm, hy⟩ := viaB_sound hv
          obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
          obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
          exact shadowAl_run h (via_step hab hL hm hy h1 h2) (zs_step hz h1) (alStep_ok hL h2)
            ha hb (runJCPreF_cons hf h2).2
        · split at h
          · rename_i hg
            obtain ⟨x, rfl, hx⟩ := goneB_sound hg
            obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
            rw [drop_off_id (hz _ hx) h1] at ha
            exact shadowAl_run h hab hz hL ha hb hf
          · split at h
            · rename_i hq
              have hq : o.quiet J = true := by simp only [Bool.and_eq_true] at hq; exact hq.1
              obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
              exact shadowAl_run h (quiet_step hq h1 hab) (zs_step hz h1) hL ha hb hf
            · split at h
              · rename_i hq
                obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
                exact shadowAl_run h (quiet_step hq h2 hab.symm).symm hz (alStep_ok hL h2) ha hb
                  (runJCPreF_cons hf h2).2
              · split at h
                · split at h
                  · rename_i hj
                    exact shadowAl_run h hab hz hL (jswap_run hj ha) hb hf
                  · cases h
                · cases h
  | n + 1, K, Z, L, [], o' :: q', K', Z', h, a, b, a', b', hab, hz, hL, ha, hb, hf => by
    simp only [shadowAl] at h
    split at h
    · rename_i hq
      obtain ⟨b1, h2, hb⟩ := runJOps_cons_some.mp hb
      exact shadowAl_run h (quiet_step hq h2 hab.symm).symm hz (alStep_ok hL h2) ha hb
        (runJCPreF_cons hf h2).2
    · cases h
  | n + 1, K, Z, L, o :: p', [], K', Z', h, a, b, a', b', hab, hz, hL, ha, hb, hf => by
    simp only [shadowAl] at h
    split at h
    · rename_i hg
      obtain ⟨x, rfl, hx⟩ := goneB_sound hg
      obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
      rw [drop_off_id (hz _ hx) h1] at ha
      exact shadowAl_run h hab hz hL ha hb hf
    · split at h
      · rename_i hq
        obtain ⟨a1, h1, ha⟩ := runJOps_cons_some.mp ha
        exact shadowAl_run h (quiet_step hq h1 hab) (zs_step hz h1) hL ha hb hf
      · cases h

/-! ### From `D.Embed` -/

theorem wk_sound {cfg : D.CFG} :
    ∀ {n : Nat} {p : Nat × Nat} {os : List D.JOp} {q : Nat × Nat},
      wk cfg n p os q = true → Walk cfg p os q
  | 0, p, os, q, h => by
    simp only [wk, Bool.and_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    obtain ⟨rfl, rfl⟩ := h; exact .refl
  | n + 1, (i, k), os, q, h => by
    simp only [wk, Bool.or_eq_true, Bool.and_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    rcases h with ⟨rfl, rfl⟩ | h
    · exact .refl
    · cases hb : cfg[i]? with
      | none => rw [hb] at h; cases h
      | some b =>
        rw [hb] at h
        simp only at h
        split at h
        · cases os with
          | nil => cases h
          | cons o os' =>
            simp only [Bool.and_eq_true, beq_iff_eq] at h
            exact .op hb h.1 (wk_sound h.2)
        · simp only [Bool.and_eq_true, beq_iff_eq, List.any_eq_true] at h
          obtain ⟨hk, j, hj, hjs, hw⟩ := h
          obtain ⟨bj, hbj⟩ := Option.isSome_iff_exists.mp hjs
          exact .edge hb hk hj hbj (wk_sound hw)


theorem atEqB_sound {cfg : D.CFG} {A B : Nat × Nat} (h : atEqB cfg A B = true) :
    AtEq cfg A B := by
  unfold atEqB at h
  rcases Bool.or_eq_true _ _ ▸ h with h | h
  · exact .inl (beq_iff_eq.mp h)
  · right
    split at h
    · rename_i a b ha hb
      simp only [Bool.and_eq_true, List.isEmpty_iff, decide_eq_true_eq, beq_iff_eq] at h
      obtain ⟨⟨⟨⟨⟨h1, h2⟩, h0⟩, h3⟩, h4⟩, h5⟩ := h
      exact ⟨a, b, ha, hb, h1, h2, h0, h3, h4, h5⟩
    · cases h

theorem RetEq.symm {cfg : D.CFG} {A B : Nat × Nat} (h : RetEq cfg A B) : RetEq cfg B A := by
  obtain ⟨a, b, ha, hb, h1, h2, h0, h3, h4, h5⟩ := h
  exact ⟨b, a, hb, ha, h2, h1, h0.symm, h4, h3, h5.symm⟩

theorem RetEq.trans {cfg : D.CFG} {A B C : Nat × Nat} (h : RetEq cfg A B) (h' : RetEq cfg B C) :
    RetEq cfg A C := by
  obtain ⟨a, b, ha, hb, h1, -, h0, h3, -, h5⟩ := h
  obtain ⟨b', c, hb', hc, -, h2', h0', -, h4', h5'⟩ := h'
  rw [hb] at hb'; cases hb'
  exact ⟨a, c, ha, hc, h1, h2', h0.trans h0', h3, h4', h5.trans h5'⟩

theorem AtEq.refl (cfg : D.CFG) (A : Nat × Nat) : AtEq cfg A A := .inl rfl

theorem AtEq.symm {cfg : D.CFG} {A B : Nat × Nat} (h : AtEq cfg A B) : AtEq cfg B A :=
  h.elim (fun e => .inl e.symm) (fun r => .inr r.symm)

theorem AtEq.trans {cfg : D.CFG} {A B C : Nat × Nat} (h : AtEq cfg A B) (h' : AtEq cfg B C) :
    AtEq cfg A C := by
  rcases h with rfl | r
  · exact h'
  · rcases h' with rfl | r'
    · exact .inr r
    · exact .inr (r.trans r')

/-- **A walk from a position a body ends at alike** runs the same operations
    to a position the walk's end is alike to: the operations left are the
    same, and neither block has an edge out. -/
theorem Walk.retEq {cfg : D.CFG} {A B : Nat × Nat} {q : List D.JOp} (hw : Walk cfg A q B) :
    ∀ {A' : Nat × Nat}, RetEq cfg A A' → ∃ B', Walk cfg A' q B' ∧ RetEq cfg B B' := by
  induction hw with
  | refl => intro A' h; exact ⟨A', .refl, h⟩
  | @op i k b o os q hb hk _ ih =>
    intro A' h
    obtain ⟨a, b', ha, hb', h1, h2, h0, h3, h4, h5⟩ := h
    rw [hb] at ha; cases ha
    obtain ⟨i', k'⟩ := A'
    have hk' : b'.ops[k']? = some o := by
      have e1 : (b.ops.drop k)[0]? = some o := by rw [List.getElem?_drop]; simpa using hk
      rw [h5, List.getElem?_drop] at e1; simpa using e1
    have hlt : k < b.ops.length := (List.getElem?_eq_some_iff.mp hk).1
    have hlt' : k' < b'.ops.length := (List.getElem?_eq_some_iff.mp hk').1
    have hnext : RetEq cfg (i, k + 1) (i', k' + 1) := by
      refine ⟨b, b', hb, hb', h1, h2, h0, hlt, hlt', ?_⟩
      have := congrArg List.tail h5
      simpa [List.tail_drop] using this
    obtain ⟨B', hw', hr⟩ := ih hnext
    exact ⟨B', .op hb' hk' hw', hr⟩
  | @edge i k j b bj os q hb _ hj _ _ _ =>
    intro A' h
    obtain ⟨a, b', ha, -, h1, -⟩ := h
    rw [hb] at ha; cases ha
    rw [h1] at hj; cases hj

/-- `Walk.retEq` for `AtEq`. -/
theorem Walk.atEq {cfg : D.CFG} {A A' B : Nat × Nat} {q : List D.JOp} (hw : Walk cfg A q B)
    (h : AtEq cfg A A') : ∃ B', Walk cfg A' q B' ∧ AtEq cfg B B' := by
  rcases h with rfl | r
  · exact ⟨B, hw, .inl rfl⟩
  · obtain ⟨B', w, r'⟩ := hw.retEq r
    exact ⟨B', w, .inr r'⟩

/-- **The body read off a statement is that statement**, with nothing in
    flight. -/
theorem SK.ofStmt_sound {regs : Var → List Var} {fregs : Var → Option Var} :
    ∀ {t : Stmt} {k : SK}, SK.ofStmt regs fregs t = some k → k.stmt = t ∧ k.noMid := by
  intro t
  generalize hn : sizeOf t = n
  induction n using Nat.strongRecOn generalizing t with
  | ind n ih =>
    intro k h
    have ih' {u : Stmt} {ku : SK} (hlt : sizeOf u < sizeOf t)
        (hu : SK.ofStmt regs fregs u = some ku) : ku.stmt = u ∧ ku.noMid :=
      ih (sizeOf u) (hn ▸ hlt) rfl hu
    cases t with
    | skip => unfold SK.ofStmt at h; simp only [Option.some.injEq] at h; subst h; exact ⟨rfl, trivial⟩
    | seq a b =>
      unfold SK.ofStmt at h
      split at h
      · rename_i a' b' ha hb
        simp only [Option.some.injEq] at h; subst h
        obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) ha
        obtain ⟨h3, h4⟩ := ih' (by simp_wf; omega) hb
        exact ⟨by simp [SK.stmt, h1, h3], h2, h4⟩
      · cases h
    | letv x r s =>
      cases r
      case new t0 =>
        have hfall : (∀ kv p q' k' y el' p' s0,
            s ≠ .letv kv (.expr (.lit 0)) (.letv p (.pair q' k')
              (.letv y (.lockNew (.prod (.vec el') .int) p') s0))) →
            k.stmt = Stmt.letv x (Rhs.new t0) s ∧ k.noMid := by
          intro hne
          rw [SK.ofStmt] at h
          · obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
            obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
            exact ⟨by simp [SK.stmt, h1], h2⟩
          · intro kv p q' k' y el' p' s0 hc; exact hne kv p q' k' y el' p' s0 hc
        by_cases hpat : ∃ kv p q' k' y el' p' s0,
            s = .letv kv (.expr (.lit 0)) (.letv p (.pair q' k')
              (.letv y (.lockNew (.prod (.vec el') .int) p') s0))
        · obtain ⟨kv, p, q', k', y, el', p', s0, rfl⟩ := hpat
          rw [SK.ofStmt] at h
          split at h
          · rename_i hcond
            simp only [Bool.and_eq_true, beq_iff_eq] at hcond
            obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨hq, hk⟩, hp⟩, hel⟩, _⟩, _⟩, _⟩, _⟩, _⟩, _⟩ := hcond
            subst hq hk hp hel
            obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
            obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
            exact ⟨by simp [SK.stmt, h1], h2⟩
          · cases h
        · exact hfall (fun kv p q' k' y el' p' s0 hc => hpat ⟨kv, p, q', k', y, el', p', s0, hc⟩)
      all_goals
        unfold SK.ofStmt at h
        first
        | cases h
        | (obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
           obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
           exact ⟨by simp [SK.stmt, Lend.rhs, Make.rhs, h1], h2⟩)
    | letd x f r s =>
      cases r <;>
      · unfold SK.ofStmt at h
        first
        | cases h
        | (obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
           obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
           exact ⟨by simp [SK.stmt, Make.rhs, h1], h2⟩)
    | ite c a b =>
      unfold SK.ofStmt at h
      split at h
      · rename_i a' b' ha hb
        simp only [Option.some.injEq] at h; subst h
        obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) ha
        obtain ⟨h3, h4⟩ := ih' (by simp_wf; omega) hb
        exact ⟨by simp [SK.stmt, h1, h3], h2, h4⟩
      · cases h
    | «while» c s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | letcall x f args s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | callc x c j σ zs s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | block s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | exit n0 =>
      unfold SK.ofStmt at h; simp only [Option.some.injEq] at h; subst h; exact ⟨rfl, trivial⟩
    | assign x r =>
      cases r <;> (unfold SK.ofStmt at h; first | (injection h with h; subst h; exact ⟨rfl, trivial⟩) | cases h)
    | loop s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | push x y =>
      unfold SK.ofStmt at h; injection h with h; subst h; exact ⟨rfl, trivial⟩
    | free x =>
      unfold SK.ofStmt at h
      obtain ⟨r, -, rfl⟩ := Option.map_eq_some_iff.mp h; exact ⟨rfl, trivial⟩
    | edit b x e =>
      unfold SK.ofStmt at h; injection h with h; subst h; exact ⟨rfl, trivial⟩
    | panic =>
      unfold SK.ofStmt at h; injection h with h; subst h; exact ⟨rfl, trivial⟩
    | scope x s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | rbind p s =>
      unfold SK.ofStmt at h
      obtain ⟨s', hs, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨h1, h2⟩ := ih' (by simp_wf; omega) hs
      exact ⟨by simp [SK.stmt, h1], h2⟩
    | _ => unfold SK.ofStmt at h; cases h

/-! ### From `D.ShadowEmb` -/

/-! ## The shadow of a run -/


theorem SZ.le_refl (x : SZ) : SZ.le x x := ⟨fun _ h => h, fun _ h => h⟩


theorem SZ.leB_sound {x y : SZ} (h : SZ.leB x y = true) : SZ.le x y := by
  simp only [SZ.leB, Bool.and_eq_true, List.all_eq_true] at h
  exact ⟨fun s hs => by simpa using h.1 s hs, fun s hs => by simpa using h.2 s hs⟩


theorem Shadow.shRun {J : Bool} {K Z K' Z' : List D.Slot} {p q : List D.JOp}
    (h : Shadow J K Z p q K' Z') : ShRun J (K, Z) p q (K', Z') :=
  fun _ _ _ _ hab hz hp hq hf => h.run hab hz hp hq hf

theorem ShRun.nil (J : Bool) (A : SZ) : ShRun J A [] [] A := by
  intro a b a' b' h hz hp hq _
  simp only [runJOps, Option.some.injEq] at hp hq; subst hp hq; exact ⟨h, hz⟩

/-- A position may promise less at the start, and less at the end. -/
theorem ShRun.weaken {J : Bool} {A A0 B B1 : SZ} {p q : List D.JOp}
    (h : ShRun J A p q B) (h0 : SZ.le A0 A) (h1 : SZ.le B B1) : ShRun J A0 p q B1 :=
  fun _ _ _ _ hab hz hp hq hf =>
    have r := h _ _ _ _ (hab.mono h0.1) (fun x hx => hz x (h0.2 x hx)) hp hq hf
    ⟨r.1.mono h1.1, fun x hx => r.2 x (h1.2 x hx)⟩

theorem runJCPreF_append {q1 q2 : List D.JOp} :
    ∀ {b b1 : D.JState}, D.runJCPreF (q1 ++ q2) b = true → runJOps q1 b = some b1 →
      D.runJCPreF q1 b = true ∧ D.runJCPreF q2 b1 = true := by
  induction q1 with
  | nil =>
    intro b b1 h hq
    simp only [runJOps, Option.some.injEq] at hq; subst hq
    exact ⟨rfl, h⟩
  | cons o os ih =>
    intro b b1 h hq
    obtain ⟨s1, hs, hq⟩ := runJOps_cons_some.mp hq
    obtain ⟨hok, h'⟩ := runJCPreF_cons (q := os ++ q2) h hs
    obtain ⟨h1, h2⟩ := ih h' hq
    refine ⟨?_, h2⟩
    simp only [D.runJCPreF, hok, hs, Bool.true_and]
    exact h1

/-- **Shadows compose** along a sequence. -/
theorem ShRun.append {J : Bool} {A B C : SZ} {p1 p2 q1 q2 : List D.JOp}
    (h1 : ShRun J A p1 q1 B) (h2 : ShRun J B p2 q2 C) :
    ShRun J A (p1 ++ p2) (q1 ++ q2) C := by
  intro a b a' b' hab hz hp hq hf
  obtain ⟨a1, hp1, hp2⟩ := runJOps_append_some.mp hp
  obtain ⟨b1, hq1, hq2⟩ := runJOps_append_some.mp hq
  obtain ⟨hf1, hf2⟩ := runJCPreF_append hf hq1
  obtain ⟨hab1, hz1⟩ := h1 _ _ _ _ hab hz hp1 hq1 hf1
  exact h2 _ _ _ _ hab1 hz1 hp2 hq2 hf2

/-- A bit of `toMask l` is set exactly for a slot of `l`. -/
theorem testBit_toMask {l : List D.Slot} {x : D.Slot} : (toMask l).testBit x = true ↔ x ∈ l := by
  induction l with
  | nil => simp [toMask]
  | cons a l ih =>
    simp only [toMask, List.foldr_cons, Nat.testBit_or, Nat.testBit_two_pow, Bool.or_eq_true,
      decide_eq_true_eq, List.mem_cons] at ih ⊢
    rw [ih]; exact ⟨fun h => h.elim Or.inr (fun h => Or.inl h.symm), fun h => h.elim (fun h => Or.inr h.symm) Or.inl⟩

theorem testBit_toMask_contains {l : List D.Slot} {x : D.Slot} :
    (toMask l).testBit x = l.contains x :=
  Bool.eq_iff_iff.2 (by rw [testBit_toMask, List.contains_iff_mem])

/-- A slot of `ofMask m` is a bit of `m`. -/
theorem mem_ofMask {m x : Nat} : x ∈ ofMask m ↔ m.testBit x = true := by
  simp only [ofMask, List.mem_filter, List.mem_range, and_iff_right_iff_imp]
  intro h
  have h2 := Nat.ge_two_pow_of_testBit h
  have hm : m ≠ 0 := by have := Nat.two_pow_pos x; omega
  exact Nat.lt_succ_of_le ((Nat.le_log2 hm).2 h2)

theorem toMask_ofMask (m : Nat) : toMask (ofMask m) = m :=
  Nat.eq_of_testBit_eq fun x => Bool.eq_iff_iff.2 (by rw [testBit_toMask, mem_ofMask])

theorem SM.sz_toM (k : SM) : k.sz.toM = k := by
  simp only [SM.sz, SZ.toM, toMask_ofMask]

theorem SM.leB_sound {x y : SZ} (h : SM.leB x.toM y.toM = true) : SZ.le x y := by
  simp only [SM.leB, SZ.toM, Bool.and_eq_true, beq_iff_eq] at h
  refine ⟨fun s hs => ?_, fun s hs => ?_⟩
  · have := congrArg (Nat.testBit · s) h.1
    simp only [Nat.testBit_or, testBit_toMask.2 hs, Bool.true_or] at this
    exact testBit_toMask.1 this.symm
  · have := congrArg (Nat.testBit · s) h.2
    simp only [Nat.testBit_or, testBit_toMask.2 hs, Bool.true_or] at this
    exact testBit_toMask.1 this.symm

theorem toMask_filter_ne {K : List D.Slot} {d : D.Slot} :
    toMask (K.filter (· != d)) = mclr (toMask K) d :=
  Nat.eq_of_testBit_eq fun x => by
    apply Bool.eq_iff_iff.2
    rw [testBit_toMask, List.mem_filter, ← testBit_toMask (l := K)]
    simp only [mclr, Nat.testBit_xor, Nat.testBit_and, Nat.testBit_two_pow, bne_iff_ne, ne_eq]
    cases (toMask K).testBit x <;> by_cases hx : d = x <;> simp [hx, eq_comm]

theorem afterM_toMask {o : D.JOp} {K : List D.Slot} : o.afterM (toMask K) = toMask (o.after K) := by
  unfold D.JOp.afterM D.JOp.after
  cases o.made <;> simp only [toMask_filter_ne]

theorem taintM_toMask {o : D.JOp} {K : List D.Slot} : o.taintM (toMask K) = toMask (o.taint K) := by
  unfold D.JOp.taintM D.JOp.taint
  cases o.wr <;> rfl

theorem zsM_toMask {o : D.JOp} {Z : List D.Slot} : o.zsM (toMask Z) = toMask (o.zs Z) := by
  cases o <;> simp only [D.JOp.zsM, D.JOp.zs, toMask_filter_ne, testBit_toMask_contains] <;>
    first | rfl | (split <;> first | rfl | simp only [toMask_filter_ne])

theorem forceM_toMask {K : List D.Slot} {o o' : D.JOp} : forceM (toMask K) o o' = forceB K o o' := by
  cases o <;> cases o' <;> simp only [forceM, forceB, testBit_toMask_contains]

theorem goneM_toMask {Z : List D.Slot} {o : D.JOp} : goneM (toMask Z) o = goneB Z o := by
  cases o <;> simp only [goneM, goneB, testBit_toMask_contains]

/-- **`shadowM` is `shadowB` on masks.** -/
theorem shadowM_toMask {J : Bool} : ∀ (n : Nat) (K Z : List D.Slot) (p q : List D.JOp),
    shadowM J n (toMask K) (toMask Z) p q = (shadowB J n K Z p q).map SZ.toM
  | 0, _, _, [], [] => rfl
  | _ + 1, _, _, [], [] => rfl
  | 0, _, _, _ :: _, _ => rfl
  | 0, _, _, [], _ :: _ => rfl
  | n + 1, K, Z, o :: p', o' :: q' => by
    simp only [shadowB, shadowM, testBit_toMask_contains, forceM_toMask, goneM_toMask,
      afterM_toMask, zsM_toMask, taintM_toMask, shadowM_toMask n]
    split
    · rfl
    · split
      · rfl
      · split
        · rfl
        · split
          · rfl
          · split
            · rfl
            · split
              · split <;> rfl
              · rfl
  | n + 1, K, Z, [], o' :: q' => by
    simp only [shadowB, shadowM, taintM_toMask, shadowM_toMask n]
    split <;> rfl
  | n + 1, K, Z, o :: p', [] => by
    simp only [shadowB, shadowM, goneM_toMask, taintM_toMask, zsM_toMask, shadowM_toMask n]
    split
    · rfl
    · split <;> rfl

theorem viaM_toMask {K : List D.Slot} {L : AL} {o o' : D.JOp} :
    viaM (toMask K) L o o' = viaB K L o o' := by
  cases o <;> cases o' <;> simp only [viaM, viaB, testBit_toMask_contains]

/-- **`shadowAlM` is `shadowAl` on masks.** -/
theorem shadowAlM_toMask {J : Bool} : ∀ (n : Nat) (K Z : List D.Slot) (L : AL) (p q : List D.JOp),
    shadowAlM J n (toMask K) (toMask Z) L p q = (shadowAl J n K Z L p q).map SZ.toM
  | 0, _, _, _, [], [] => rfl
  | _ + 1, _, _, _, [], [] => rfl
  | 0, _, _, _, _ :: _, _ => rfl
  | 0, _, _, _, [], _ :: _ => rfl
  | n + 1, K, Z, L, o :: p', o' :: q' => by
    simp only [shadowAl, shadowAlM, testBit_toMask_contains, forceM_toMask, goneM_toMask,
      viaM_toMask, afterM_toMask, zsM_toMask, taintM_toMask, shadowAlM_toMask n]
    split
    · rfl
    · split
      · rfl
      · split
        · rfl
        · split
          · rfl
          · split
            · rfl
            · split
              · rfl
              · split
                · split <;> rfl
                · rfl
  | n + 1, K, Z, L, [], o' :: q' => by
    simp only [shadowAl, shadowAlM, taintM_toMask, shadowAlM_toMask n]
    split <;> rfl
  | n + 1, K, Z, L, o :: p', [] => by
    simp only [shadowAl, shadowAlM, goneM_toMask, taintM_toMask, zsM_toMask, shadowAlM_toMask n]
    split
    · rfl
    · split <;> rfl

theorem chunkB_sound {J : Bool} {cfg : D.CFG} {n : Nat} {A B : Nat × Nat} {KA KB : SZ}
    {p q : List D.JOp} (h : chunkB J cfg n A KA.toM p q B KB.toM = true) :
    Walk cfg A q B ∧ ShRun J KA p q KB := by
  simp only [chunkB, Bool.and_eq_true, Bool.or_eq_true] at h
  obtain ⟨hw, hs | hs⟩ := h
  · refine ⟨wk_sound hw, ?_⟩
    have e : shadowM J n KA.toM.1 KA.toM.2 p q = (shadowB J n KA.1 KA.2 p q).map SZ.toM :=
      shadowM_toMask n KA.1 KA.2 p q
    rw [e] at hs
    cases hK : shadowB J n KA.1 KA.2 p q with
    | none => rw [hK] at hs; cases hs
    | some K' =>
      obtain ⟨K1, Z1⟩ := K'
      rw [hK] at hs
      exact ShRun.weaken (shadowB_sound hK).shRun (SZ.le_refl _) (SM.leB_sound hs)
  · -- (…through register aliases, AGORA-1196)
    refine ⟨wk_sound hw, ?_⟩
    have e : shadowAlM J n KA.toM.1 KA.toM.2 [] p q =
        (shadowAl J n KA.1 KA.2 [] p q).map SZ.toM :=
      shadowAlM_toMask n KA.1 KA.2 [] p q
    rw [e] at hs
    cases hK : shadowAl J n KA.1 KA.2 [] p q with
    | none => rw [hK] at hs; cases hs
    | some K' =>
      obtain ⟨K1, Z1⟩ := K'
      rw [hK] at hs
      have hr : ShRun J KA p q (K1, Z1) := fun _ _ _ _ hab hz hp hq hf =>
        shadowAl_run hK hab hz (fun _ _ hm => absurd hm List.not_mem_nil) hp hq hf
      exact ShRun.weaken hr (SZ.le_refl _) (SM.leB_sound hs)

theorem push_toM {x : Var} {Γ : XS} : XTM.push x (Γ.map XT.toM) = (XS.push x Γ).map XT.toM := by
  cases Γ <;> rfl

theorem tgtM_toM {Γ : XS} {k : Nat} :
    tgtM (Γ.map XT.toM) k = (tgt Γ k).map (fun r => (r.1, r.2.toM)) := by
  simp only [tgtM, tgt, List.getElem?_map, Option.map_map]
  rfl

theorem exitOpsM_toM {own : Var → Bool} :
    ∀ {Γ : XS} {k : Nat}, exitOpsM own (Γ.map XT.toM) k = exitOps own Γ k
  | [], _ => rfl
  | _ :: _, 0 => rfl
  | _ :: _, _ + 1 => by simp only [List.map_cons, exitOpsM, exitOps, exitOpsM_toM]; rfl

/-- **The check is sound**: positions it accepts embed the body. -/
theorem embBX_sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {n : Nat} :
    ∀ {e : EAE} {Γ : XS} {s : SK} {A C : Nat × Nat} {KA KC : SZ},
      embBX J P cfg own rv n (Γ.map XT.toM) s e A KA.toM C KC.toM = true →
        EmbE J P cfg own rv Γ s A KA C KC := by
  intro e
  induction e with
  | skip =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case panic => exact .panic
    have h : (A == C && SM.leB KA.toM KC.toM) = true := h
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨rfl, hle⟩ := h
    exact .skip (SM.leB_sound hle)
  | seq B KB ea eb iha ihb =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i a b
    have h : (embBX J P cfg own rv n (Γ.map XT.toM) a ea A KA.toM B KB &&
        embBX J P cfg own rv n (Γ.map XT.toM) b eb B KB C KC.toM) = true := h
    rw [← SM.sz_toM KB] at h
    simp only [Bool.and_eq_true] at h
    exact .seq (iha h.1) (ihb h.2)
  | bind q B KB e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case letNew x t b =>
      have h : (chunkB J cfg n A KA.toM [.new x, .jpush x x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letNew hw hs (ih h.2)
    case letUndef x t b =>
      have h : (chunkB J cfg n A KA.toM [.jpush x x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letUndef hw hs (ih h.2)
    case letExpr x e0 b =>
      have h : (chunkB J cfg n A KA.toM [.put x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letExpr hw hs (ih h.2)
    case letLend x y b =>
      have h : (chunkB J cfg n A KA.toM [.put x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letLend hw hs (ih h.2)
    case letMake x mk b =>
      have h : (chunkB J cfg n A KA.toM [.put x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letMake hw hs (ih h.2)
    case letVar x y b =>
      have h : (chunkB J cfg n A KA.toM (varOps own x y) q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letVar hw hs (ih h.2)
    case letcall x f args rs k =>
      have h : (match P[f]? with
        | some fn => chunkB J cfg n A KA.toM (callOps rv fn (own x) x args rs) q B KB &&
            embBX J P cfg own rv n (Γ.map XT.toM) (.scope x (.seq .skip k)) e B KB C KC.toM
        | none => false) = true := h
      cases hf : P[f]? with
      | none => rw [hf] at h; cases h
      | some fn =>
        rw [hf, ← SM.sz_toM KB] at h
        simp only [Bool.and_eq_true] at h
        obtain ⟨hw, hs⟩ := chunkB_sound h.1
        exact .letcall hf hw hs (ih h.2)
    case callc x c j σ zs rs k =>
      have h : (match P[σ]? with
        | some sig => chunkB J cfg n A KA.toM (callcOps rv sig x zs rs) q B KB &&
            embBX J P cfg own rv n (Γ.map XT.toM) (.scope x (.seq .skip k)) e B KB C KC.toM
        | none => false) = true := h
      cases hσ : P[σ]? with
      | none => rw [hσ] at h; cases h
      | some sig =>
        rw [hσ, ← SM.sz_toM KB] at h
        simp only [Bool.and_eq_true] at h
        obtain ⟨hw, hs⟩ := chunkB_sound h.1
        exact .callc hσ hw hs (ih h.2)
    case letChanNew qv kv p x el b =>
      have h : (chunkB J cfg n A KA.toM [.put qv, .put kv, .put p, .new x, .jpush x x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM)
            (.scope qv (.scope kv (.scope p (.scope x b)))) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letChanNew hw hs (ih h.2)
    case letChanSend x a y b =>
      have h : (chunkB J cfg n A KA.toM [.put x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letChanSend hw hs (ih h.2)
    case letChanRecv x w a b =>
      have h : (chunkB J cfg n A KA.toM (if own x then [.new x, .jpush x x] else [.put x]) q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letChanRecv hw hs (ih h.2)
    case letChanClose x a b =>
      have h : (chunkB J cfg n A KA.toM [.put x] q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scope x b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letChanClose hw hs (ih h.2)
    case letdMake x f mk b =>
      have h : (chunkB J cfg n A KA.toM (if own x then [.new x, .jpush x x] else [.put x]) q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scopeD x f b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letdMake hw hs (ih h.2)
    case letdVar x f y b =>
      have h : (chunkB J cfg n A KA.toM (dvarOps own x y) q B KB &&
          embBX J P cfg own rv n (Γ.map XT.toM) (.scopeD x f b) e B KB C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.1
      exact .letdVar hw hs (ih h.2)
  | scope B KB q e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case rbind p b =>
      have h : (embBX J P cfg own rv n (Γ.map XT.toM) b e A KA.toM B KB &&
          chunkB J cfg n B KB (endOps own p) q C KC.toM) = true := h
      rw [← SM.sz_toM KB] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.2
      exact .rbind (ih h.1) hw hs
    case scopeD x f b =>
      have h : (if b.noNormal then embBX J P cfg own rv n (XTM.push x (Γ.map XT.toM)) b e A KA.toM B KB
        else embBX J P cfg own rv n (XTM.push x (Γ.map XT.toM)) b e A KA.toM B KB &&
          chunkB J cfg n B KB (endOps own x) q C KC.toM) = true := h
      rw [push_toM, ← SM.sz_toM KB] at h
      cases hn : b.noNormal
      · simp only [hn, Bool.false_eq_true, ite_false, Bool.and_eq_true] at h
        obtain ⟨hw, hs⟩ := chunkB_sound h.2
        exact .scopeD (ih h.1) hw hs
      · simp only [hn, ite_true] at h
        exact .scopeDX hn (ih h)
    rename_i x b
    have h : (if b.noNormal then embBX J P cfg own rv n (XTM.push x (Γ.map XT.toM)) b e A KA.toM B KB
      else embBX J P cfg own rv n (XTM.push x (Γ.map XT.toM)) b e A KA.toM B KB &&
        chunkB J cfg n B KB (endOps own x) q C KC.toM) = true := h
    rw [push_toM, ← SM.sz_toM KB] at h
    cases hn : b.noNormal
    · simp only [hn, Bool.false_eq_true, ite_false, Bool.and_eq_true] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h.2
      exact .scope (ih h.1) hw hs
    · simp only [hn, ite_true] at h
      exact .scopeX hn (ih h)
  | ite A1 A2 ea eb iha ihb =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i c a b
    have h : (wk cfg n A [] A1 && embBX J P cfg own rv n (Γ.map XT.toM) a ea A1 KA.toM C KC.toM &&
        wk cfg n A [] A2 && embBX J P cfg own rv n (Γ.map XT.toM) b eb A2 KA.toM C KC.toM) = true := h
    simp only [Bool.and_eq_true] at h
    exact .ite (wk_sound h.1.1.1) (iha h.1.1.2) (wk_sound h.1.2) (ihb h.2)
  | iteP e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i c a b
    cases b <;> try exact (Bool.false_ne_true h).elim
    exact .iteP (ih h)
  | iteL e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i c a b
    cases c <;> try exact (Bool.false_ne_true h).elim
    rename_i k
    have h : (if k = 0 then embBX J P cfg own rv n (Γ.map XT.toM) b e A KA.toM C KC.toM
      else embBX J P cfg own rv n (Γ.map XT.toM) a e A KA.toM C KC.toM) = true := h
    by_cases hk : k = 0
    · subst hk
      rw [ite_eq_left rfl] at h
      exact .iteL0 (ih h)
    · rw [ite_eq_right hk] at h
      exact .iteL hk (ih h)
  | «while» B H e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case «while» c b =>
      have h : (SM.leB KA.toM H && KC.toM == H && wk cfg n A [] B &&
          embBX J P cfg own rv n (Γ.map XT.toM) b e B H A H && wk cfg n A [] C) = true := h
      simp only [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨⟨⟨⟨hle, rfl⟩, h1⟩, h2⟩, h3⟩ := h
      exact .while (SM.leB_sound hle) (wk_sound h1) (ih h2) (wk_sound h3)
    case loop b =>
      have h : (SM.leB KA.toM H && wk cfg n A [] B &&
          embBX J P cfg own rv n (Γ.map XT.toM) b e B H A H) = true := h
      rw [← SM.sz_toM H] at h
      simp only [Bool.and_eq_true] at h
      exact .loop (SM.leB_sound h.1.1) (wk_sound h.1.2) (ih h.2)
  | block e ih =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    exact .block (ih (Γ := ⟨C, KC, []⟩ :: Γ) h)
  | exit q =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i k
    have h : (match tgtM (Γ.map XT.toM) k with
      | some (T, KT) => chunkB J cfg n A KA.toM (exitOpsM own (Γ.map XT.toM) k) q T KT
      | none => false) = true := h
    rw [tgtM_toM, exitOpsM_toM] at h
    cases ht : tgt Γ k with
    | none => rw [ht] at h; cases h
    | some T =>
      obtain ⟨T, KT⟩ := T
      rw [ht] at h
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .exit ht (.refl _ _) hw hs
  | exitAt q T' =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    rename_i k
    have h : (match tgtM (Γ.map XT.toM) k with
      | some (T, KT) => atEqB cfg T T' && chunkB J cfg n A KA.toM (exitOpsM own (Γ.map XT.toM) k) q T' KT
      | none => false) = true := h
    rw [tgtM_toM, exitOpsM_toM] at h
    cases ht : tgt Γ k with
    | none => rw [ht] at h; cases h
    | some T =>
      obtain ⟨T, KT⟩ := T
      rw [ht] at h
      have h' : (atEqB cfg T T' && chunkB J cfg n A KA.toM (exitOps own Γ k) q T' KT.toM) = true := h
      obtain ⟨h1, h2⟩ := Bool.and_eq_true_iff.mp h'
      obtain ⟨hw, hs⟩ := chunkB_sound h2
      exact .exit ht (atEqB_sound h1) hw hs
  | assign q =>
    intro Γ s A C KA KC h
    cases s <;> try exact (Bool.false_ne_true h).elim
    case assignExpr =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .assignExpr hw hs
    case assignVar =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .assignVar hw hs
    case push =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .push hw hs
    case free =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .free hw hs
    case edit =>
      obtain ⟨hw, hs⟩ := chunkB_sound h
      exact .edit hw hs


/-- **The check is sound**: positions it accepts embed the body. -/
theorem embBE_sound {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool}
    {rv : Var → Option Var} {n : Nat} {s : SK} {e : EAE} {A C : Nat × Nat} {KA KC : SZ}
    (h : embBE J P cfg own rv n s e A KA C KC = true) : EmbE J P cfg own rv [] s A KA C KC :=
  embBX_sound (Γ := []) h

end D.Tie
