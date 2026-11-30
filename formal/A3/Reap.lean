module

public import A3.Make
public import A3.LockGive

@[expose] public section

/-! A3 — Agora #755 item 1: on A3's threads, the thread whose step drops an
orphan's last share runs its destructor.

`TStep.thread` ends a thread's step with the configuration's marking sweep
(`Cfg.sweepD`, from every thread's slots and the module globals) and the
same thread's reaps (`CSettle`), as A2's `Steps` ends a step with
`Mem.sweepD` and `Settle`.  This file draws the two facts that make that
honest on every run the claim covers:

- **no thread is held up by it** (`reach_thread_total`): in every
  configuration a typed start reaches, every A2 step of a thread to an
  `.ok` result, at no spawn redex, is the start of a configuration step: the
  reaps after it can be taken and end (`CSettle.total`).  (As before the
  reaps, a top-level step to `.panic` is no configuration step.  A spawn
  redex always has `TStep.spawn` or `spawnFail`: `CInv.spawn_progress`,
  AGORA-1071, and `reach_progress` for every thread);
- **the destructor runs on the thread that drops the last share**
  (`TStep.last_drop_reaps`, and its instances at the witnesses of a
  share of a destructor value: `arcDtor_reaps`, `arcVecDtor_reaps`,
  `lockDtor_reaps`, `lockVecDtor_reaps`, in `A3/ReapWitness.lean`): when thread `i`'s step leaves such a block that no
  thread's slot, no global and no payload refers to, the marking sweep marks
  it, and in the result of that configuration step (whose reaps are all
  thread `i`'s, before any other thread runs) a fresh slot of thread `i`
  owns its payload and the block is emptied or gone: a reap of thread `i`
  bound it there, in a destructor frame (`Step.reap`). -/

namespace A3
open A2

/-- The downward frame lemma, proved (`A3.Restrict`). -/
theorem restrictLemma (P : Prog) : RestrictLemma P :=
  fun h => fun hav hb hp hf => Step.restrict h hav hb hp hf

/-- **Every `.ok` A2 step of a thread, at no spawn redex, is the start of one
    of the configuration's**, in every configuration a typed start reaches:
    the eager reaping of `TStep.thread` holds up no such step.  (A top-level
    step to `.panic` is no configuration step, as before the reaps; a spawn
    redex has `TStep.spawn` or `spawnFail`, `CInv.spawn_progress` below.) -/
theorem reach_thread_total {P : Prog} {spawn : Nat → Bool} {G : Globs} {s : Stmt} {Δ : Ctx} {nv : Nat}
    (hP : ProgOK P) (hPc : ProgCodes P) (hSp : SpawnOK P spawn) (hG : GlobsOK P G)
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P)
    (hv : ∀ v ∈ s.vars, v < nv) {C : Cfg} (hr : Reach P spawn (Cfg.start G s nv) C)
    {i : Nat} {t : Thread} {m' : Mem} {s' : Stmt} (hi : C.ths[i]? = some t) (hsp : ¬ SpawnRedex spawn t.s)
    (hst : Step P (C.view t) t.s (.ok m' s')) : ∃ C', TStep P spawn C C' :=
  TStep.thread_total hP hPc (restrictLemma P) (reach_inv hP hPc hSp hG ht hs hsc hv hr).1 hi hsp hst

/-- **A global `Locked D` is never reaped**: the marking sweep roots the
    module globals, so a block a global's share names is kept as it was, at
    every thread's step (#755's review: `A2.Mem.sweepD` roots the slots only;
    A3's must root the globals too). -/
theorem glob_not_marked {C : Cfg} {g : Nat} {k : Nat} {bl : Blk} (hg : C.gl g = some (.lk k))
    (hk : C.blk k = some bl) : C.sweepD.blk k = some bl :=
  Cfg.sweepD_glob hg hk (.inl (.inl ⟨none, Sub.refl _⟩))

/-! ### Progress over the configuration's own steps (AGORA-1071)

`MemorySafe` says no thread is stuck in A2's sense: its statement is `skip`,
it waits, or A2 has a step for it.  At a spawn redex A2's step is the
ordinary call, which the configuration never takes: it takes `TStep.spawn`
or `TStep.spawnFail`.  So "not stuck" there said nothing of the step the
configuration has.  Here it does: a spawn redex always has its move of the
arguments (`CInv.spawn_progress`), and every thread of a reachable
configuration is finished, waits, ends in a panic nothing catches, or takes
a step of the configuration (`reach_progress`). -/

/-- Binding parameters that are all `sink` moves the arguments, one after the
    other: the spawn's `MoveArgs`. -/
theorem BindParams.moveArgs {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') (hs : ∀ pt ∈ ps, pt.1 = .sink) (hlt : ∀ a ∈ as, a < base)
    {st : Var → Option Slot} (hst : ∀ y, y < base → st y = m.st y) : ∃ vs st', MoveArgs st as vs st' := by
  induction h generalizing st with
  | nil => exact ⟨[], st, .nil⟩
  | inp _ _ _ _ => have h1 := hs _ (List.Mem.head _); cases h1
  | @sink m m' t ps a as base i v ha _ ih =>
    have hal : a < base := hlt a (List.Mem.head _)
    obtain ⟨vs, st', hm⟩ := ih (fun pt hpt => hs pt (List.Mem.tail _ hpt)) (fun b hb => hlt b (List.Mem.tail _ hb))
      (st := upd st a (some ⟨true, none⟩)) (fun y hy => by
        show upd st a _ y = upd (upd m.st a _) (base + i) _ y
        rw [upd_ne _ _ (by omega : y ≠ base + i)]
        by_cases hya : y = a
        · subst hya; simp
        · rw [upd_ne _ _ hya, upd_ne _ _ hya]; exact hst y hy)
    exact ⟨v :: vs, st', .cons (by rw [hst a hal]; exact ha) hm⟩
  | inout _ _ => have h1 := hs _ (List.Mem.head _); cases h1

/-- **Spawn progress**: at a spawn redex of a thread, the callee is there,
    its result variable is fresh and its arguments move: what `TStep.spawn`
    and `TStep.spawnFail` ask, but for the crossing check, which decides
    between the two.  (From A2's own progress at the redex: its call step
    binds the parameters, all `sink` for a spawned function, `SpawnOK`.) -/
theorem CInv.spawn_progress {P : Prog} {spawn : Nat → Bool} (hP : ProgOK P) (hSp : SpawnOK P spawn)
    {C : Cfg} (h : CInv P C) (hno : ¬ C.Orphan) {i : Nat} {t : Thread} {K : Stmt → Stmt} {x f : Nat}
    {args : List Var} {k : Stmt} (hi : C.ths[i]? = some t) (hR : Redex t.s K (.letcall x f args k))
    (hf : spawn f = true) :
    ∃ fn vs st', P[f]? = some fn ∧ t.st x = none ∧ MoveArgs t.st args vs st' := by
  obtain ⟨ps, hc, _⟩ := h
  obtain ⟨a, ha⟩ := part_of hc.len hi
  obtain ⟨hto, _⟩ := hc.ok i t a hi ha
  obtain ⟨Γ, F, Δ, ht, hinv, hcd, _, _, _⟩ := hto
  obtain ⟨ξ', Γ', F', Δ', ht', hi'⟩ := Redex.typed hR _ _ _ _ ht hinv
  rcases progress (srcCase hP) (fun hx hc hi => callProgress hx hc hi)
      (fun hx _ hc htc hj hσ hhd hcT hnz hcd hi => cloProgress hP hx hc htc hj hσ hhd hcT hnz hcd hi)
      (fun hx hc htc hcan hj hσ hsp hcT hcd hi => handProgress hx hc htc hcan hj hσ hsp hcT hcd hi)
      ht' hcd hi' with h1 | h1 | ⟨n, e, he⟩ | ⟨r, hr⟩
  · cases h1
  · exact (h1 : False).elim
  · cases he
  · cases hr with
    | letcall hPf hx hbp =>
      obtain ⟨fn', hPf', _, hpar⟩ := hSp f hf
      rw [hPf] at hPf'; cases hPf'
      obtain ⟨vs, st', hmv⟩ := BindParams.moveArgs hbp (fun pt hpt => (hpar pt hpt).1)
        (fun b hb => hi'.nvS b (by simp [Stmt.vars, hb])) (st := t.st) (fun _ _ => rfl)
      exact ⟨_, vs, st', hPf, hx, hmv⟩
    -- a call waits for nothing, and no orphan is left to reap between steps
    | waitPanic hw => exact (hw : False).elim
    | reap _ hk _ => exact (hno ⟨_, _, _, _, _, hk⟩).elim

/-- What thread `t` (the `i`-th) takes next as a step of the configuration:
    A2's step with the reaps that end it (`TStep.thread`), or, at a spawn
    redex, the spawn's move of its arguments (`TStep.spawn`, or
    `TStep.spawnFail` when the crossing check refuses them). -/
def ThreadSteps (P : Prog) (spawn : Nat → Bool) (C : Cfg) (i : Nat) (t : Thread) : Prop :=
  (¬ SpawnRedex spawn t.s ∧
    ∃ m' s' C', Step P (C.view t) t.s (.ok m' s') ∧ CSettle P i (C.put i m' s').sweepD C') ∨
  (∃ K x f args k fn vs st', Redex t.s K (.letcall x f args k) ∧ spawn f = true ∧ P[f]? = some fn ∧
    t.st x = none ∧ MoveArgs t.st args vs st')

/-- ... which is a step of the configuration. -/
theorem ThreadSteps.tstep {P : Prog} {spawn : Nat → Bool} {C : Cfg} {i : Nat} {t : Thread}
    (hi : C.ths[i]? = some t) (h : ThreadSteps P spawn C i t) : ∃ C', TStep P spawn C C' := by
  rcases h with ⟨hsp, m', s', C', hst, hse⟩ | ⟨K, x, f, args, k, fn, vs, st', hR, hf, hPf, hx, hmv⟩
  · exact ⟨C', .thread hi hsp hst hse⟩
  · by_cases hck : SendCheck C.blk vs st'
    · exact ⟨_, .spawn hi hR hf hPf hx hmv hck⟩
    · exact ⟨_, .spawnFail hi hR hf hPf hx hmv hck⟩

/-- **Progress over the configuration's steps**: a thread of a configuration
    that holds the invariant is finished, or waits (for a lock, a channel),
    or its next step is a panic no frame of its own catches (the runtime
    ends the process there: no configuration step), or it takes a step of
    the configuration. -/
theorem CInv.progress {P : Prog} {spawn : Nat → Bool} (hP : ProgOK P) (hPc : ProgCodes P)
    (hSp : SpawnOK P spawn) {C : Cfg} (h : CInv P C) (hno : ¬ C.Orphan) {i : Nat} {t : Thread}
    (hi : C.ths[i]? = some t) :
    t.s = .skip ∨ Blocked (C.view t) t.s ∨ (∃ m', Step P (C.view t) t.s (.panic m')) ∨
      ThreadSteps P spawn C i t := by
  by_cases hsp : SpawnRedex spawn t.s
  · obtain ⟨K, x, f, args, k, hR, hf⟩ := hsp
    obtain ⟨fn, vs, st', hPf, hx, hmv⟩ := CInv.spawn_progress hP hSp h hno hi hR hf
    exact .inr (.inr (.inr (.inr ⟨K, x, f, args, k, fn, vs, st', hR, hf, hPf, hx, hmv⟩)))
  · have hns := CInv.memSafe_of hP (fun h => fun hd hf => Step.lift h hd hf) h i t hi
    by_cases hsk : t.s = .skip
    · exact .inl hsk
    by_cases hbl : Blocked (C.view t) t.s
    · exact .inr (.inl hbl)
    have hex : ∃ r, Step P (C.view t) t.s r := Classical.byContradiction fun hno =>
      hns ⟨hsk, hbl, fun r hr => hno ⟨r, hr⟩⟩
    obtain ⟨r, hr⟩ := hex
    cases r with
    | panic m' => exact .inr (.inr (.inl ⟨m', hr⟩))
    | ok m' s' =>
      obtain ⟨ps, hc, _⟩ := h
      obtain ⟨ps', hc'⟩ := hc.putD hP hPc (restrictLemma P) hi hr
      have hlen : i < C.ths.length := (List.getElem?_eq_some_iff.mp hi).1
      have hi' : ((C.put i m' s').sweepD).ths[i]? = some ⟨m'.st, m'.nv, s'⟩ := by
        simp [Cfg.sweepD, Cfg.put, hlen]
      obtain ⟨C', hse⟩ := CSettle.total hP hPc (restrictLemma P) hc' hi'
      exact .inr (.inr (.inr (.inl ⟨hsp, m', s', C', hr, hse⟩)))

/-- ... in every configuration a typed start reaches: **no thread is stuck
    in the configuration's own steps** (AGORA-1071). -/
theorem reach_progress {P : Prog} {spawn : Nat → Bool} {G : Globs} {s : Stmt} {Δ : Ctx} {nv : Nat}
    (hP : ProgOK P) (hPc : ProgCodes P) (hSp : SpawnOK P spawn) (hG : GlobsOK P G)
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P)
    (hv : ∀ v ∈ s.vars, v < nv) {C : Cfg} (hr : Reach P spawn (Cfg.start G s nv) C)
    {i : Nat} {t : Thread} (hi : C.ths[i]? = some t) :
    t.s = .skip ∨ Blocked (C.view t) t.s ∨ (∃ m', Step P (C.view t) t.s (.panic m')) ∨
      ThreadSteps P spawn C i t :=
  CInv.progress hP hPc hSp (reach_inv hP hPc hSp hG ht hs hsc hv hr).1 (Reach.noOrphan hr hG.noOrphan) hi

/-- **Nothing leaks at any point of a threaded run** (AGORA-1071): in every
    configuration a typed start reaches, every live address is owned by a
    binding of some thread whose scope that thread is still inside, or by a
    live block's payload, and every block is reached from a thread's slot or
    a module global (`CInv.owned`).  `NoLeak` says what is left once every
    thread has finished; this holds at every point, a thread that ended in
    an uncaught panic and the time after a recovered one included. -/
theorem reach_owned {P : Prog} {spawn : Nat → Bool} {G : Globs} {s : Stmt} {Δ : Ctx} {nv : Nat}
    (hP : ProgOK P) (hPc : ProgCodes P) (hSp : SpawnOK P spawn) (hG : GlobsOK P G)
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P)
    (hv : ∀ v ∈ s.vars, v < nv) {C : Cfg} (hr : Reach P spawn (Cfg.start G s nv) C) :
    (∀ i, C.alloc i = true →
      (∃ (j : Nat) (t : Thread) (x : Var) (T : Val),
          C.ths[j]? = some t ∧ t.st x = some ⟨true, some T⟩ ∧ i ∈ T.ids ∧ x ∈ t.s.spine) ∨
      ∃ k bl, C.blk k = some bl ∧ i ∈ bl.tree.ids) ∧
    ∀ k bl, C.blk k = some bl → Reached C.roots C.blk k :=
  CInv.owned (reach_inv hP hPc hSp hG ht hs hsc hv hr).1

end A3
