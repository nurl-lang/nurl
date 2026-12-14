module

public import A2.Codes
public import A2.SrcKeep
public import A2.EnvHand
public import A2.CallKept

@[expose] public section

/-! A2 — soundness: a well-typed program never reaches a configuration that
is about to touch memory it may not.  Every step checks allocation and
bounds, so a stuck configuration is exactly a memory error (use after free,
a dangling borrow or view, a double free); a failed bounds check or an
explicit `panic` unwinds, dropping what every scope it leaves owns, and a
`recover` frame catches it.  A call through a closure or a trait object runs
the code the package names, which is code of the package's signature: every
package is made from a closure literal or a `dyn` the program checked
(`ProgCodes`, `Stmt.codesOK`).

And nothing leaks: when the program ends, normally or by a panic no frame
caught, every allocation has been freed. -/

namespace A2

/-- Preservation, with the call and `recover` cases discharged. -/
theorem preservation {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) {m m' : Mem} {s' : Stmt} (hcd : MemCodes P m) (hi : Inv m Γ F s)
    (hst : Step P m s (.ok m' s')) (hz : HZ m Γ s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ Keep Γ Γ' s s' ∧ HZ m' Γ' s' := by
  obtain ⟨Z, hz⟩ := hz
  obtain ⟨Γ', ht', hi', _, hk, _, Z', hz', _⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) (keptCase hP) ht hcd hi hst Z hz
  exact ⟨Γ', ht', hi', hk, Z', hz'⟩

/-- `preservation`, with what the step keeps of the context: off the
    running scopes, every binding (`Keep`); at a call's start, its result
    binding typed by the callee's result type (`CallTy`, AGORA-1274). -/
theorem preservationC {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) {m m' : Mem} {s' : Stmt} (hcd : MemCodes P m) (hi : Inv m Γ F s)
    (hst : Step P m s (.ok m' s')) (hz : HZ m Γ s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ Keep Γ Γ' s s' ∧ HZ m' Γ' s' ∧ CallTy P Γ' s s' := by
  obtain ⟨Z, hz⟩ := hz
  obtain ⟨Γ', ht', hi', _, hk, _, Z', hz', _, hct⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) (keptCase hP) ht hcd hi hst Z hz
  exact ⟨Γ', ht', hi', hk, ⟨Z', hz'⟩, hct⟩

/-- Progress, with the call cases discharged. -/
theorem progress' {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P .none Γ F s Δ) {m : Mem} (hcd : MemCodes P m) (hi : Inv m Γ F s) :
    s = .skip ∨ Blocked m s ∨ ∃ r, Step P m s r := by
  rcases progress (srcCase hP) (fun hx hc hi => callProgress hx hc hi)
    (fun hx _ hc htc hj hσ hhd hcT hnz hcd hi => cloProgress hP hx hc htc hj hσ hhd hcT hnz hcd hi)
    (fun hx hc htc hcan hj hσ hsp hcT hcd hi => handProgress hx hc htc hcan hj hσ hsp hcT hcd hi) ht hcd hi
    with h | h | ⟨_, _, he⟩ | h
  · exact Or.inl h
  · exact Or.inr (Or.inl h)
  -- Agora #871: no exit leaves a program's top level
  · exact (exitAt_none (srcCase hP) ht he hi).elim
  · exact Or.inr (Or.inr h)

/-- Every binding is bound by a run-time scope the statement is inside of:
    the program's own top level binds nothing else. -/
def Closed (Γ : Ctx) (s : Stmt) : Prop := ∀ v, (Γ v).isSome → v ∈ s.spine

theorem Closed.step {Γ Γ' : Ctx} {s s' : Stmt} (hc : Closed Γ s) (hk : Keep Γ Γ' s s') : Closed Γ' s' := by
  intro v hv
  by_cases hns : v ∈ s'.spine
  · exact hns
  · obtain ⟨E', hE'⟩ := Option.isSome_iff_exists.mp hv
    obtain ⟨hns0, E, hE⟩ := hk.2.1 v E' hE' hns
    exact absurd (hc v (by rw [hE]; rfl)) hns0

/-- Agora #610: the reaps that end a step keep the typing and the
    invariant: each is a step (`preservation`'s `Step.reap` case,
    `pres_reap`), ended by the marking sweep (`Inv.sweepD`). -/
theorem settle_ok {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m) (hsc : s.codesOK P)
    (hi : Inv m Γ F s) (hc : Closed Γ s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt} (hs : Settle P m s m' s') :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ Closed Γ' s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' := by
  induction hs generalizing Γ with
  | done _ => exact ⟨Γ, ht, hi, hc, hcd, hsc, hz⟩
  | reap hst _ _ ih =>
    obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    exact ih ht' hcd'.sweepD hsc' hi'.sweepD (hc.step hk) hz'.sweepD

/-- Every configuration a well-typed one reaches is well-typed (A3.1: each
    step's sweep keeps the invariant, `Inv.sweep`; Agora #610: the marking
    sweep, `Inv.sweepD`, and the reaps after it, `settle_ok`). -/
theorem reach_ok {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m) (hsc : s.codesOK P)
    (hi : Inv m Γ F s) (hc : Closed Γ s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt} (hs : Steps P m s (.ok m' s')) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ Closed Γ' s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact ⟨Γ, ht, hi, hc, hcd, hsc, hz⟩
  | step hst hse _ ih =>
    obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    obtain ⟨Γ'', ht'', hi'', hc'', hcd'', hsc'', hz''⟩ :=
      settle_ok hP hPc ht' hcd'.sweepD hsc' hi'.sweepD (hc.step hk) hz'.sweepD hse
    exact ih ht'' hcd'' hsc'' hi'' hc'' hz'' hr
  | panic _ => cases hr

/-- ... and so is every one a thread's own steps reach, with no sweep (A3:
    the configuration sweeps). -/
theorem reach_ok0 {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m) (hsc : s.codesOK P)
    (hi : Inv m Γ F s) (hc : Closed Γ s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt} (hs : Steps0 P m s (.ok m' s')) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ Inv m' Γ' F s' ∧ Closed Γ' s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact ⟨Γ, ht, hi, hc, hcd, hsc, hz⟩
  | step hst _ ih =>
    obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    exact ih ht' hcd' hsc' hi' (hc.step hk) hz' hr
  | panic _ => cases hr

/-- The reaps that end a step end at a store the marking sweep left. -/
theorem Settle.swept {P : Prog} {m m' : Mem} {s s' : Stmt} (hs : Settle P m s m' s') :
    m' = m ∨ ∃ m1 : Mem, m' = m1.sweepD := by
  induction hs with
  | done _ => exact Or.inl rfl
  | @reap _ m1 _ _ _ _ _ _ _ ih =>
    rcases ih with h | h
    · exact Or.inr ⟨m1, h⟩
    · exact Or.inr h

/-- A run that ends normally ends at its start or at a store the marking
    sweep left (Agora #610), with no orphan left (`Settle`). -/
theorem Steps.ok_swept {P : Prog} {m m' : Mem} {s s' : Stmt} (hs : Steps P m s (.ok m' s')) :
    m' = m ∨ (∃ m1 : Mem, m' = m1.sweepD) ∧ ¬ Orphan m' := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs with
  | refl => cases hr; exact Or.inl rfl
  | @step _ m1 m2 _ _ _ _ _ hse hrest ih =>
    rcases ih hr with h | h
    · subst h
      refine Or.inr ⟨?_, hse.noOrphan⟩
      rcases hse.swept with h | h
      · exact ⟨m1, h⟩
      · exact h
    · exact Or.inr h
  | panic _ => cases hr

/-- A panic no frame catches leaves an empty store with nothing allocated
    that nobody owns, and (A3.1) no block: the sweep at its end reaches
    none. -/
theorem reach_panic {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m) (hsc : s.codesOK P)
    (hi : Inv m Γ F s) (hc : Closed Γ s) (hz : HZ m Γ s) {m' : Mem}
    (hs : Steps P m s (.panic m')) : (∀ v, m'.st v = none) ∧ Covers m' ∧ ∀ k, m'.blk k = none := by
  generalize hr : Res.panic m' = r at hs
  induction hs generalizing Γ with
  | refl => cases hr
  | step hst hse _ ih =>
    obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    obtain ⟨Γ'', ht'', hi'', hc'', hcd'', hsc'', hz''⟩ :=
      settle_ok hP hPc ht' hcd'.sweepD hsc' hi'.sweepD (hc.step hk) hz'.sweepD hse
    exact ih ht'' hcd'' hsc'' hi'' hc'' hz'' hr
  | @panic m0 m1 s0 hst =>
    cases hr
    obtain ⟨hout, hin, _, hcov, _⟩ := panic_unwind hst hi.heap hi.cover hi.spineNd
    have hnone : ∀ v, m1.st v = none := by
      intro v
      by_cases hv : v ∈ s0.spine
      · exact hin v hv
      · rw [hout v hv]
        cases h : m0.st v with
        | none => rfl
        | some _ =>
          have := hi.dom v; rw [h] at this
          exact absurd (hc v (by rw [this]; rfl)) hv
    exact ⟨hnone, hcov.sweep, Mem.sweep_empty fun x o v h => by rw [hnone x] at h; cases h⟩

/-- Type soundness: from a well-typed configuration, every reachable
    configuration is finished or can step. -/
theorem soundness {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var} {s : Stmt}
    {Δ : Ctx} (ht : StmtT P .none Γ F s Δ) {m : Mem} (hcd : MemCodes P m) (hsc : s.codesOK P)
    (hi : Inv m Γ F s) (hc : Closed Γ s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps P m s (.ok m' s')) : ¬ Stuck P m' s' := by
  obtain ⟨Γ', ht', hi', _, hcd', _, _⟩ := reach_ok hP hPc ht hcd hsc hi hc hz hs
  rintro ⟨hne, hnb, hno⟩
  rcases progress' hP ht' hcd' hi' with h | h | ⟨r, hr'⟩
  · exact hne h
  · exact hnb h
  · exact hno r hr'

theorem inv_empty {s : Stmt} {nv : Nat} (hs : s.src = true) (hv : ∀ v ∈ s.vars, v < nv) :
    Inv (emptyMem nv) (fun _ => none) [] s where
  dom _ := rfl
  slot _ _ h := by cases h
  heap := ⟨fun _ _ h => (by cases h), fun _ _ _ _ _ h => (by cases h), fun _ _ h => (by cases h),
    fun _ _ h => (by cases h), fun _ _ h => (by cases h)⟩
  nvSt _ h := by cases h
  noInout _ _ _ h := by cases h
  noRegion _ _ h := by cases h
  noDyn _ _ h := by cases h
  wf := ⟨fun _ _ h => (by cases h), fun _ _ h => (by cases h), fun _ _ h => (by cases h),
    fun _ _ h => (by cases h)⟩
  noSelf _ _ h := by cases h
  rootbLive _ _ h := by cases h
  rootbLt _ _ h := by cases h
  names _ _ h := by cases h
  fresh _ _ h := by cases h
  held _ _ _ _ h := by cases h
  pkgs _ _ _ h := by cases h
  noPkg _ _ _ _ h := by cases h
  armed _ _ _ h := by cases h
  shares _ _ _ _ h := by cases h
  blocks _ _ h := by cases h
  selfOwn _ _ _ h := by cases h
  pkgFree _ _ _ _ h := by cases h
  nvS := hv
  nvF _ h := by cases h
  anch _ _ h := by cases h
  spineNd := by rw [src_spine hs]; exact List.nodup_nil
  spineDom v h := by rw [src_spine hs] at h; cases h
  catchOK := catchOK_src hs
  cover _ h := by cases h
  pinOut _ _ h := by cases h
  pinIn := PinOK.of_spine_nil (src_spine hs)
  dtorOut _ _ h := by cases h
  dtorIn := DtorPinOK.of_spine_nil (src_spine hs)

theorem closed_empty (s : Stmt) : Closed (fun _ => none) s := fun _ h => by cases h

theorem codes_empty (P : Prog) (nv : Nat) : MemCodes P (emptyMem nv) :=
  ⟨fun _ _ _ _ _ _ _ _ h => (by cases h), fun _ _ _ _ _ _ _ h => (by cases h),
    fun _ _ h => (by cases h)⟩

/-- The memory model of stage A2 is sound: a well-typed program, run from
    the empty store, never gets stuck — it finishes, panics, or runs on. -/
theorem memory_safe {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {s : Stmt} {Δ : Ctx}
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P) {nv : Nat}
    (hv : ∀ v ∈ s.vars, v < nv)
    {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem nv) s (.ok m' s')) : ¬ Stuck P m' s' :=
  soundness hP hPc ht (codes_empty P nv) hsc (inv_empty hs hv) (closed_empty s) (HZ.empty hs) hr

/-- Agora #610: **no store a run from the empty store reaches has an orphan
    awaiting its destructor**: the marking sweep that ends a step marks the
    top orphans, and the same thread reaps each before anything else runs
    (`Settle`).  So the destructor frames' theorems that ask for no orphan
    (`A2.Dtor.scopeD_end_runs_dtor`, …) are asked nothing more on such a
    run, and a finished run has no orphan left (`no_leak_end`). -/
theorem no_orphan {P : Prog} {s : Stmt} {nv : Nat} {r : Res} (hr : Steps P (emptyMem nv) s r) :
    ¬ Orphan r.mem :=
  hr.noOrphan fun ⟨_, _, _, _, _, h⟩ => by cases h

/-- Nothing leaks: when a well-typed program finishes, every allocation it
    made has been freed, and (AGORA-1071) no counted block is left: an `Arc`,
    a lock, an atomic, a channel or a library handle's block takes a key, not
    an address (`EvalR.arcNew`, `lockNew`), so "nothing allocated" alone says
    nothing of a block whose payload owns no address (an `Atomic`, an `Arc`
    of a number, an empty channel). -/
theorem no_leak_end {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {s : Stmt} {Δ : Ctx}
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P) {nv : Nat}
    (hv : ∀ v ∈ s.vars, v < nv)
    {m' : Mem} (hr : Steps P (emptyMem nv) s (.ok m' .skip)) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨Γ', _, hi', hc', _, _, _⟩ :=
    reach_ok hP hPc ht (codes_empty P nv) hsc (inv_empty hs hv) (closed_empty s) (HZ.empty hs) hr
  -- no binding is left, so no slot: the last sweep left no block
  have hnone : ∀ v, m'.st v = none := by
    intro v
    cases h : m'.st v with
    | none => rfl
    | some _ =>
      have hd := hi'.dom v; rw [h] at hd
      exact absurd (hc' v hd) (by simp [Stmt.spine])
  -- Agora #610: the last marking sweep left no `dead` block, so no block
  have hblk : ∀ k, m'.blk k = none := by
    intro k
    rcases Steps.ok_swept hr with rfl | ⟨⟨m1, rfl⟩, hnd⟩
    · rfl
    · exact Mem.sweepD_empty (fun x o v h => by
        rw [show m1.st x = m1.sweepD.st x from rfl, hnone x] at h; cases h) hnd k
  refine ⟨fun i => ?_, hblk⟩
  cases ha : m'.alloc i with
  | false => rfl
  | true =>
    rcases hi'.cover i ha with ⟨o, T, hT, _⟩ | ⟨k, bl, hk, hik⟩
    · unfold OwnedAt at hT; rw [hnone o] at hT; cases hT
    · rw [hblk k] at hk; cases hk

/-- ... and when a panic no `recover` frame catches ends it, the unwinding
    has freed every allocation too, and no counted block is left. -/
theorem no_leak_panic {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {s : Stmt} {Δ : Ctx}
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P) {nv : Nat}
    (hv : ∀ v ∈ s.vars, v < nv)
    {m' : Mem} (hr : Steps P (emptyMem nv) s (.panic m')) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  obtain ⟨hnone, hcov, hblk⟩ :=
    reach_panic hP hPc ht (codes_empty P nv) hsc (inv_empty hs hv) (closed_empty s) (HZ.empty hs) hr
  refine ⟨fun i => ?_, hblk⟩
  cases ha : m'.alloc i with
  | false => rfl
  | true =>
    rcases hcov i ha with ⟨o, T, hT, _⟩ | ⟨k, bl, hk, hik⟩
    · unfold OwnedAt at hT
      rw [hnone o] at hT; cases hT
    · rw [hblk k] at hk; cases hk

/-- **Nothing leaks at any point of a run** (AGORA-1071): in every store a
    run from the empty store reaches, every live address is owned by a
    binding whose scope the program is still inside, or by a live block's
    payload.

    This is the leak theorem a *recovered* panic needs.  When a `recover`
    frame catches a panic (`Step.catchP`), the unwinding has ended the
    scopes the extent had opened, and the program runs on with them gone
    from its statement: so of what the extent allocated nothing is live but
    what it handed to a binding outside it, or to a block.  (`no_leak_end`
    is this at the end of a run, where no scope is left.  `no_leak_panic`
    is about a panic nothing catches, where the model unwinds to the top;
    the runtime ends the process there instead, `docs/MEMORY.md` §7.2.) -/
theorem no_leak_at {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {s : Stmt} {Δ : Ctx}
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P) {nv : Nat}
    (hv : ∀ v ∈ s.vars, v < nv) {m' : Mem} {s' : Stmt} (hr : Steps P (emptyMem nv) s (.ok m' s')) :
    ∀ i, m'.alloc i = true → (∃ x t, OwnedAt m' x t ∧ i ∈ t.ids ∧ x ∈ s'.spine) ∨ PayAddr m' i := by
  obtain ⟨Γ', _, hi', hc', _, _, _⟩ :=
    reach_ok hP hPc ht (codes_empty P nv) hsc (inv_empty hs hv) (closed_empty s) (HZ.empty hs) hr
  intro i ha
  rcases hi'.cover i ha with ⟨x, t, hT, hit⟩ | hp
  · refine .inl ⟨x, t, hT, hit, hc' x ?_⟩
    have hd := hi'.dom x
    unfold OwnedAt at hT
    rw [hT] at hd
    exact hd
  · exact .inr hp

end A2
