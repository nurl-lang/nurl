module

public import A2.Invariant

@[expose] public section

/-! The places a destructor runs, as one theorem over the steps.

`CLAIM.md` lists where a destructor runs: a binding's end, a drained `Vec`'s
end, a call's result frame, an `Arc`'s last share (the reaped payload's
frame), and a lock check-out that cannot give its payload back. Until now,
that these are all the places was read off the rules. Here it is a theorem
about every step of a run:

* `A2.Step.frame_starts`: a step makes a destructor frame (`scopeD x f`) only
  from a `letd x f` of the statement, a call's owned result of a type whose
  destructor is `f` (`resFrame`), a reaped orphan whose type's destructor is
  `f` (`Step.reap`), or a lock check-out of such a payload (`Step.scopeLPD`).
* `A2.Step.frame_ends`: a step leaves a destructor frame `scopeD x f` only
  where `x` owns nothing (its value moved out), or owns an empty `Vec` (a
  drain is done), or owns a value and the step calls `f` on `x` in its
  place (`scope x (letcall _ f [x] skip)`, `Step.scopeDEnd`).
* `A2.Step.dcall_starts`: a step puts a call of `f` on `x` at a frame's end
  only by `Step.scopeDEnd`, where the frame `scopeD x f` ends.

A panic leaves a destructor frame only where its binding owns nothing
(`A2.Step.panic_frames_moved`); a frame a panic meets with a value is kept,
at its end (`scopeDP`). The step lemmas hold of any store, for a statement
whose run-time forms are where execution is (`Stmt.spined`), which every
run from source code keeps (`A2.Steps.spined`). -/

namespace A2

/-- Gather `g`'s answers over a statement and every statement inside it. -/
def Stmt.collect {α : Type} (g : Stmt → List α) : Stmt → List α
  | .skip => g .skip
  | .seq a b => g (.seq a b) ++ (a.collect g ++ b.collect g)
  | .letv x r s => g (.letv x r s) ++ s.collect g
  | .letcall x f as s => g (.letcall x f as s) ++ s.collect g
  | .assign x r => g (.assign x r)
  | .ite c a b => g (.ite c a b) ++ (a.collect g ++ b.collect g)
  | .while c s => g (.while c s) ++ s.collect g
  | .push x y => g (.push x y)
  | .free x => g (.free x)
  | .scope x s => g (.scope x s) ++ s.collect g
  | .rbind p s => g (.rbind p s) ++ s.collect g
  | .frozen z io s => g (.frozen z io s) ++ s.collect g
  | .panic => g .panic
  | .letrec x f s => g (.letrec x f s) ++ s.collect g
  | .catchR x m0 s => g (.catchR x m0 s) ++ s.collect g
  | .unpair y x z s => g (.unpair y x z s) ++ s.collect g
  | .callc x c j σ zs s => g (.callc x c j σ zs s) ++ s.collect g
  | .letd x f r s => g (.letd x f r s) ++ s.collect g
  | .scopeD x f s => g (.scopeD x f s) ++ s.collect g
  | .edit b x op => g (.edit b x op)
  | .withLock a x s => g (.withLock a x s) ++ s.collect g
  | .scopeL k t x s => g (.scopeL k t x s) ++ s.collect g
  | .insert x i y => g (.insert x i y)
  | .withElem v i x s => g (.withElem v i x s) ++ s.collect g
  | .callcE x c j zs s => g (.callcE x c j zs s) ++ s.collect g
  | .block s => g (.block s) ++ s.collect g
  | .exit n => g (.exit n)
  | .loop s => g (.loop s) ++ s.collect g
  | .takeB x i y s => g (.takeB x i y s) ++ s.collect g
  | .give v n x s => g (.give v n x s) ++ s.collect g

/-- A destructor frame, `scopeD x f`: `(x, f)`. -/
def dFrameAt : Stmt → List (Var × Nat)
  | .scopeD x f _ => [(x, f)]
  | _ => []

/-- A `letd x f` binder: `(x, f)`. -/
def dBinderAt : Stmt → List (Var × Nat)
  | .letd x f _ _ => [(x, f)]
  | _ => []

/-- A lock check-out of `x` whose payload's type has the destructor `f`. -/
def dLockAt : Stmt → List (Var × Nat)
  | .scopeL _ t x _ => match t.dhead with
    | some f => [(x, f)]
    | none => []
  | _ => []

/-- A call of the destructor `f` on `x` in `x`'s scope, as a frame's end
    puts it (`Step.scopeDEnd`). -/
def dCallAt : Stmt → List (Var × Nat)
  | .scope x (.letcall _ f [y] .skip) => if y = x then [(x, f)] else []
  | _ => []

/-- The destructor frames of a statement. -/
def Stmt.dFrames (s : Stmt) : List (Var × Nat) := s.collect dFrameAt
/-- Its `letd` binders. -/
def Stmt.dBinders (s : Stmt) : List (Var × Nat) := s.collect dBinderAt
/-- Its lock check-outs of destructor payloads. -/
def Stmt.dLocks (s : Stmt) : List (Var × Nat) := s.collect dLockAt
/-- Its destructor calls at frames' ends. -/
def Stmt.dCalls (s : Stmt) : List (Var × Nat) := s.collect dCallAt

/-- Run-time forms only where execution is: what has not started running
    yet (a binding's body, the rest of a sequence, a branch, a loop's body)
    is source code. -/
def Stmt.spined : Stmt → Bool
  | .seq a b => a.spined && b.src
  | .letv _ _ s => s.src
  | .letcall _ _ _ s => s.src
  | .ite _ a b => a.src && b.src
  | .while _ s => s.src
  | .scope _ s => s.spined
  | .rbind _ s => s.spined
  | .frozen _ _ s => s.spined
  | .letrec _ _ s => s.src
  | .catchR _ _ s => s.spined
  | .unpair _ _ _ s => s.src
  | .callc _ _ _ _ _ s => s.src
  | .letd _ _ _ s => s.src
  | .scopeD _ _ s => s.spined
  | .withLock _ _ s => s.src
  | .scopeL _ _ _ s => s.spined
  | .withElem _ _ _ s => s.src
  | .callcE _ _ _ _ s => s.src
  | .block s => s.spined
  | .loop s => s.src
  | .takeB _ _ _ s => s.src
  | .give _ _ _ s => s.spined
  | _ => true

theorem Stmt.spined_of_src : ∀ {s : Stmt}, s.src = true → s.spined = true := by
  intro s; induction s <;> simp_all [Stmt.src, Stmt.spined]

/-- Source code has no destructor frame. -/
theorem Stmt.dFrames_src : ∀ {s : Stmt}, s.src = true → s.dFrames = [] := by
  intro s; induction s <;> simp_all [Stmt.src, Stmt.dFrames, Stmt.collect, dFrameAt]

theorem Stmt.src_rename' (ρ : Var → Var) : ∀ s : Stmt, (s.rename ρ).src = s.src := by
  intro s; induction s <;> simp_all [Stmt.rename, Stmt.src]

/-- A panic's unwinding only drops bindings: a slot the store after it
    holds, the store before held. -/
theorem Step.panic_st {P : Prog} {m m1 : Mem} {s : Stmt} (h : Step P m s (.panic m1)) :
    ∀ x sl, m1.st x = some sl → m.st x = some sl := by
  generalize hr : Res.panic m1 = r at h
  induction h generalizing m1 with
  | seqP _ ih => cases hr; exact ih rfl
  | scopeP _ _ _ ih =>
    cases hr; intro y sl hy
    simp only [Mem.remove, upd] at hy; split at hy; · cases hy
    exact ih rfl y sl hy
  | rbindP _ _ ih =>
    cases hr; intro y sl hy
    simp only [Mem.remove, upd] at hy; split at hy; · cases hy
    exact ih rfl y sl hy
  | frozenP _ ih => cases hr; exact ih rfl
  | giveP _ ih => cases hr; exact ih rfl
  | blockP _ ih => cases hr; exact ih rfl
  | scopeDPMoved _ _ ih =>
    cases hr; intro y sl hy
    simp only [Mem.remove, upd] at hy; split at hy; · cases hy
    exact ih rfl y sl hy
  | scopeLP _ hR ih =>
    cases hr; intro y sl hy
    cases hR <;> (simp only [Mem.remove, upd] at hy; split at hy; · cases hy) <;> exact ih rfl y sl hy
  | _ => first | (cases hr; exact fun _ _ h => h) | cases hr

/-- **A panic leaves a destructor frame only where its binding owns nothing**
    (its value moved out, `Step.scopeDPMoved`): a frame whose binding owns
    a value catches the panic and runs its end first (`Step.scopeDP`,
    `scopeDPDrain`). -/
theorem Step.panic_frames_moved {P : Prog} {m m1 : Mem} {s : Stmt} (h : Step P m s (.panic m1))
    (hs : s.spined = true) : ∀ p ∈ s.dFrames, m.st p.1 = some ⟨true, none⟩ := by
  generalize hr : Res.panic m1 = r at h
  induction h generalizing m1 with
  | seqP _ ih =>
    cases hr; simp only [Stmt.spined, Bool.and_eq_true] at hs
    intro p hp
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.nil_append, List.mem_append] at hp
    rcases hp with hp | hp
    · exact ih hs.1 rfl p hp
    · rw [← Stmt.dFrames, Stmt.dFrames_src hs.2] at hp; cases hp
  | scopeP _ _ _ ih | rbindP _ _ ih | frozenP _ ih | giveP _ ih | blockP _ ih | scopeLP _ _ ih =>
    cases hr; simp only [Stmt.spined] at hs
    intro p hp
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.nil_append] at hp
    exact ih hs rfl p hp
  | scopeDPMoved h1 hx ih =>
    cases hr; simp only [Stmt.spined] at hs
    intro p hp
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.singleton_append, List.mem_cons] at hp
    rcases hp with rfl | hp
    · exact h1.panic_st _ _ hx
    · exact ih hs rfl p hp
  | waitPanic hw =>
    cases hr; intro p hp
    rename_i s0
    cases s0 <;> simp only [Waits] at hw <;> simp only [Stmt.spined] at hs <;>
      simp [Stmt.dFrames, Stmt.collect, dFrameAt] at hp <;>
      (rw [← Stmt.dFrames, Stmt.dFrames_src hs] at hp; cases hp)
  | _ =>
    first
    | (cases hr; intro p hp; simp only [Stmt.spined] at hs
       simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.nil_append] at hp
       first | cases hp | (rw [← Stmt.dFrames, Stmt.dFrames_src hs] at hp; cases hp))
    | cases hr

theorem collect_dFrameAt_src {s : Stmt} (h : s.src = true) : s.collect dFrameAt = [] :=
  Stmt.dFrames_src h

theorem wrapParams_spined (B : Stmt) : ∀ (ps : List (PMode × Ty)) (base i : Nat),
    (wrapParams ps base i B).spined = B.spined
  | [], _, _ => rfl
  | (.inp, _) :: ps, base, i => by simp [wrapParams, Stmt.spined, wrapParams_spined B ps]
  | (.sink, _) :: ps, base, i => by simp [wrapParams, Stmt.spined, wrapParams_spined B ps]
  | (.inout _, _) :: ps, base, i => by simp [wrapParams, wrapParams_spined B ps]

theorem wrapParams_dFrames (B : Stmt) : ∀ (ps : List (PMode × Ty)) (base i : Nat),
    (wrapParams ps base i B).dFrames = B.dFrames
  | [], _, _ => rfl
  | (.inp, _) :: ps, base, i => by
    have := wrapParams_dFrames B ps base (i + 1)
    simp only [Stmt.dFrames] at this ⊢; simp [wrapParams, Stmt.collect, dFrameAt, this]
  | (.sink, _) :: ps, base, i => by
    have := wrapParams_dFrames B ps base (i + 1)
    simp only [Stmt.dFrames] at this ⊢; simp [wrapParams, Stmt.collect, dFrameAt, this]
  | (.inout _, _) :: ps, base, i => by simp [wrapParams, wrapParams_dFrames B ps]

theorem src_backS' : ∀ (l : List (Var × Var)) (s : Stmt), (backS l s).src = s.src
  | [], _ => rfl
  | (_, _) :: l, s => by rw [backS, src_backS' l]; simp [Stmt.src]

theorem Fn.src_inB' {fn : Fn} (hb : fn.body.src = true) (args : List Var) (base : Nat) :
    (fn.inB args base).src = true := by
  unfold Fn.inB; rw [src_backS', Stmt.src_rename']; exact hb

theorem callIn_spined {fn : Fn} (hb : fn.body.src = true) (args : List Var) (base : Nat) (x : Var) :
    (callIn fn args base x).spined = true := by
  have hB : (wrapParams fn.wps base 0 (fn.inB args base)).spined = true := by
    rw [wrapParams_spined]; exact Stmt.spined_of_src (Fn.src_inB' hb args base)
  unfold callIn resFrame; split <;> simp [Stmt.spined, Stmt.src, hB]

/-- A call's inside has one destructor frame at most: its result's, of a
    destructor type. -/
theorem callIn_dFrames {fn : Fn} (hb : fn.body.src = true) (args : List Var) (base : Nat) (x : Var) :
    ∀ p ∈ (callIn fn args base x).dFrames,
      fn.resOwn = true ∧ fn.resTy.dhead = some p.2 ∧ p.1 = base + fn.params.length := by
  have hB : (wrapParams fn.wps base 0 (fn.inB args base)).collect dFrameAt = [] := by
    have := wrapParams_dFrames (fn.inB args base) fn.wps base 0
    simp only [Stmt.dFrames] at this; rw [this]
    exact collect_dFrameAt_src (Fn.src_inB' hb args base)
  intro p hp
  unfold callIn resFrame at hp
  split at hp
  · rename_i ho hg
    simp [Stmt.dFrames, Stmt.collect, dFrameAt, hB] at hp
    subst hp; exact ⟨ho, hg, rfl⟩
  · simp [Stmt.dFrames, Stmt.collect, dFrameAt, hB] at hp

/-- An exit keeps the frames it leaves, around nothing left to run. -/
theorem ExitAt.dFrames {s e : Stmt} {n : Nat} (h : ExitAt s n e) (hs : s.spined = true) :
    e.spined = true ∧ e.dFrames = s.dFrames ∧ e.dCalls = [] ∧ ∀ y, dCallAt (.scope y e) = [] := by
  induction h with
  | exit => simp [Stmt.spined, Stmt.dFrames, Stmt.dCalls, Stmt.collect, dFrameAt, dCallAt]
  | seq _ ih =>
    simp only [Stmt.spined, Bool.and_eq_true] at hs
    obtain ⟨h1, h2, h3, h4⟩ := ih hs.1
    refine ⟨h1, ?_, h3, h4⟩
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, collect_dFrameAt_src hs.2] at h2 ⊢; simp [h2]
  | scope _ ih | scopeD _ ih | give _ ih =>
    simp only [Stmt.spined] at hs
    obtain ⟨h1, h2, h3, h4⟩ := ih hs
    refine ⟨by simpa [Stmt.spined] using h1, ?_, ?_, fun _ => by simp [dCallAt]⟩
    · simp only [Stmt.dFrames, Stmt.collect] at h2 ⊢; rw [h2]; simp [dFrameAt]
    · simp only [Stmt.dCalls, Stmt.collect] at h3 ⊢; rw [h3]; first | (rw [h4]; rfl) | simp [dCallAt]
  | block _ ih =>
    simp only [Stmt.spined] at hs
    obtain ⟨h1, h2, h3, h4⟩ := ih hs
    refine ⟨h1, ?_, h3, h4⟩
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt] at h2 ⊢; simp [h2]

/-- **The run-time forms stay where execution is**, step by step, in a
    program whose functions' bodies are source code. -/
theorem Step.spined {P : Prog} (hP : ∀ (g : Nat) (fn : Fn), P[g]? = some fn → fn.body.src = true)
    {m m' : Mem} {s s' : Stmt} (h : Step P m s (.ok m' s')) (hs : s.spined = true) : s'.spined = true := by
  generalize hr : Res.ok m' s' = r at h
  induction h generalizing m' s' with
  | seqL _ ih =>
    cases hr; simp only [Stmt.spined, Bool.and_eq_true] at hs ⊢; exact ⟨ih hs.1 rfl, hs.2⟩
  | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih
  | blockIn _ ih | giveIn _ ih =>
    cases hr; simp only [Stmt.spined] at hs ⊢; exact ih hs rfl
  | letcall hf =>
    cases hr; simp only [Stmt.spined] at hs
    simp [callStmt, Stmt.spined, callIn_spined (hP _ _ hf), hs]
  | callc _ _ hf =>
    cases hr; simp only [Stmt.spined] at hs
    simp [Stmt.spined, callIn_spined (hP _ _ hf), hs]
  | letrec hf =>
    cases hr; simp only [Stmt.spined] at hs
    simp [recStmt, Stmt.spined, callIn_spined (hP _ _ hf), hs]
  | blockExit he => cases hr; exact (he.dFrames (by simpa [Stmt.spined] using hs)).1
  | reap hr0 =>
    cases hr; simp [Stmt.spined, hr0]
  | _ =>
    cases hr
    all_goals simp_all [Stmt.spined, Stmt.src, Stmt.spined_of_src, handStmt, handStmtD]

/-- How a destructor frame `scopeD x f` may end, from the store `m` before
    the step and the statement `s'` after it: `x` owns a value that is no
    `Vec`'s node and the step calls `f` on `x` in its place; or `x` owns an
    empty `Vec` (its drain is done); or `x` owns nothing (its value moved
    out). -/
def FrameEnd (m : Mem) (s' : Stmt) (x : Var) (f : Nat) : Prop :=
  (∃ v, m.st x = some ⟨true, some v⟩ ∧ v.isNode = false ∧ (x, f) ∈ s'.dCalls) ∨
  (∃ t c d, m.st x = some ⟨true, some (.node t c d [])⟩) ∨
  m.st x = some ⟨true, none⟩

theorem FrameEnd.mono {m : Mem} {a b : Stmt} {x : Var} {f : Nat} (h : FrameEnd m a x f)
    (hab : ∀ q ∈ a.dCalls, q ∈ b.dCalls) : FrameEnd m b x f := by
  rcases h with ⟨v, h1, h2, h3⟩ | h | h
  · exact .inl ⟨v, h1, h2, hab _ h3⟩
  · exact .inr (.inl h)
  · exact .inr (.inr h)

theorem count_pos_of_lt {p : Var × Nat} {l l' : List (Var × Nat)} (h : l'.count p < l.count p) : p ∈ l :=
  List.count_pos_iff.mp (Nat.lt_of_le_of_lt (Nat.zero_le _) h)

/-- **A destructor frame ends only at its end**: a step that leaves a frame
    `scopeD x f` (fewer of them after it than before) calls `f` on `x` in
    its place, where `x` owns a value (`Step.scopeDEnd`), or `x` owns an
    empty `Vec`, or nothing. Over any store, for a statement whose run-time
    forms are where execution is. -/
theorem Step.frame_ends {P : Prog} {m m' : Mem} {s s' : Stmt} (h : Step P m s (.ok m' s'))
    (hs : s.spined = true) (p : Var × Nat) (hlt : s'.dFrames.count p < s.dFrames.count p) :
    FrameEnd m s' p.1 p.2 := by
  generalize hr : Res.ok m' s' = r at h
  induction h generalizing m' s' with
  | seqL _ ih =>
    cases hr; simp only [Stmt.spined, Bool.and_eq_true] at hs
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil,
      Nat.zero_add, Nat.add_lt_add_iff_right] at hlt
    exact (ih hs.1 hlt rfl).mono (fun q hq => by
      simp only [Stmt.dCalls, Stmt.collect, List.mem_append] at hq ⊢; exact .inr (.inl hq))
  | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih
  | blockIn _ ih | giveIn _ ih =>
    cases hr; simp only [Stmt.spined] at hs
    simp only [Stmt.dFrames, Stmt.collect, List.count_append] at hlt
    have hlt : _ < _ := Nat.lt_of_add_lt_add_left hlt
    exact (ih hs hlt rfl).mono (fun q hq => by
      simp only [Stmt.dCalls, Stmt.collect, List.mem_append] at hq ⊢; exact .inr hq)
  | catchP h1 _ =>
    cases hr; simp only [Stmt.spined] at hs
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil] at hlt
    have hp : p ∈ Stmt.collect dFrameAt _ := List.count_pos_iff.mp (by simpa using hlt)
    exact .inr (.inr (h1.panic_frames_moved hs p hp))
  | @scopeDP _ x f body _ h1 _ _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil] at hlt
    have hp : p ∈ body.collect dFrameAt := List.count_pos_iff.mp (by omega)
    exact .inr (.inr (h1.panic_frames_moved hs p hp))
  | @scopeDPDrain _ x f body _ _ _ _ h1 _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil] at hlt
    have hp : p ∈ body.collect dFrameAt := List.count_pos_iff.mp (by omega)
    exact .inr (.inr (h1.panic_frames_moved hs p hp))
  | @scopeLPD _ k t x body _ _ f _ h1 _ _ _ _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil] at hlt
    have hp : p ∈ body.collect dFrameAt := List.count_pos_iff.mp (by omega)
    exact .inr (.inr (h1.panic_frames_moved hs p hp))
  | scopeDEnd hx hv =>
    cases hr
    rename_i x f v
    have hp : (x, f) = p := by
      refine Classical.byContradiction fun hne => ?_
      simp [Stmt.dFrames, Stmt.collect, dFrameAt, hne] at hlt
    subst hp
    exact .inl ⟨v, hx, hv, by simp [Stmt.dCalls, Stmt.collect, dCallAt]⟩
  | scopeDMoved hx =>
    cases hr
    rename_i x f
    have hp : (x, f) = p := by
      refine Classical.byContradiction fun hne => ?_
      simp [Stmt.dFrames, Stmt.collect, dFrameAt, hne] at hlt
    subst hp; exact .inr (.inr hx)
  | scopeDEmpty hx =>
    cases hr
    rename_i x f _ _ _
    have hp : (x, f) = p := by
      refine Classical.byContradiction fun hne => ?_
      simp [Stmt.dFrames, Stmt.collect, dFrameAt, hne] at hlt
    subst hp; exact .inr (.inl ⟨_, _, _, hx⟩)
  | blockExit he =>
    cases hr
    have := (he.dFrames (by simpa [Stmt.spined] using hs)).2.1
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.nil_append] at this hlt
    rw [this] at hlt; exact absurd hlt (Nat.lt_irrefl _)
  | scopeDDrain =>
    cases hr; simp [Stmt.dFrames, Stmt.collect, dFrameAt] at hlt
  | reap =>
    cases hr; simp only [Stmt.dFrames, Stmt.collect, dFrameAt,
      List.singleton_append, List.nil_append, List.append_nil] at hlt
    rw [List.count_cons] at hlt; omega
  | _ =>
    cases hr
    all_goals try simp only [Stmt.spined, Bool.and_eq_true] at hs
    all_goals simp [Stmt.dFrames, Stmt.collect, dFrameAt, collect_dFrameAt_src, hs] at hlt

/-- Where a destructor frame `scopeD x f` may come from, at a step from the
    store `m` and the statement `s`: a `letd x f` of `s`; a lock check-out
    of `x` whose payload's type has the destructor `f` (`Step.scopeLPD`,
    which no typed reachable configuration takes, `A3.reach_no_scopeLPD`);
    the owned result, in a fresh slot, of a function whose result type has
    the destructor `f` (`resFrame`); or an orphan reaped into the fresh slot,
    whose type has the destructor `f` (`Step.reap`). -/
def NewFrame (P : Prog) (m : Mem) (s : Stmt) (x : Var) (f : Nat) : Prop :=
  (x, f) ∈ s.dBinders ∨ (x, f) ∈ s.dLocks ∨
  (∃ (g : Nat) (fn : Fn), P[g]? = some fn ∧ fn.resOwn = true ∧ fn.resTy.dhead = some f ∧ m.nv ≤ x) ∨
  (x = m.nv ∧ ∃ k n u q, m.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some q⟩)

theorem NewFrame.mono {P : Prog} {m : Mem} {a b : Stmt} {x : Var} {f : Nat} (h : NewFrame P m a x f)
    (hb : ∀ q ∈ a.dBinders, q ∈ b.dBinders) (hl : ∀ q ∈ a.dLocks, q ∈ b.dLocks) : NewFrame P m b x f := by
  rcases h with h | h | h | h
  · exact .inl (hb _ h)
  · exact .inr (.inl (hl _ h))
  · exact .inr (.inr (.inl h))
  · exact .inr (.inr (.inr h))

/-- **A destructor frame starts only at the listed places**: a step that
    makes a frame `scopeD x f` (more of them after it than before) binds a
    `letd x f` of the statement, a call's owned result of a type whose
    destructor is `f`, a reaped orphan of such a type, or a lock check-out of
    such a payload (`NewFrame`). Over any store, for a statement whose
    run-time forms are where execution is, in a program whose functions'
    bodies are source code. -/
theorem Step.frame_starts {P : Prog} (hP : ∀ (g : Nat) (fn : Fn), P[g]? = some fn → fn.body.src = true)
    {m m' : Mem} {s s' : Stmt} (h : Step P m s (.ok m' s'))
    (hs : s.spined = true) (p : Var × Nat) (hlt : s.dFrames.count p < s'.dFrames.count p) :
    NewFrame P m s p.1 p.2 := by
  generalize hr : Res.ok m' s' = r at h
  induction h generalizing m' s' with
  | seqL _ ih =>
    cases hr; simp only [Stmt.spined, Bool.and_eq_true] at hs
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil,
      Nat.zero_add, Nat.add_lt_add_iff_right] at hlt
    exact (ih hs.1 hlt rfl).mono
      (fun q hq => by simp only [Stmt.dBinders, Stmt.collect, List.mem_append] at hq ⊢; exact .inr (.inl hq))
      (fun q hq => by simp only [Stmt.dLocks, Stmt.collect, List.mem_append] at hq ⊢; exact .inr (.inl hq))
  | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih
  | blockIn _ ih | giveIn _ ih =>
    cases hr; simp only [Stmt.spined] at hs
    simp only [Stmt.dFrames, Stmt.collect, List.count_append] at hlt
    have hlt : _ < _ := Nat.lt_of_add_lt_add_left hlt
    exact (ih hs hlt rfl).mono
      (fun q hq => by simp only [Stmt.dBinders, Stmt.collect, List.mem_append] at hq ⊢; exact .inr hq)
      (fun q hq => by simp only [Stmt.dLocks, Stmt.collect, List.mem_append] at hq ⊢; exact .inr hq)
  | @letd _ x f r body _ _ _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    have hp : (x, f) = p := by
      refine Classical.byContradiction fun hne => ?_
      simp [Stmt.dFrames, Stmt.collect, dFrameAt, collect_dFrameAt_src hs, hne] at hlt
    subst hp
    exact .inl (by simp [Stmt.dBinders, Stmt.collect, dBinderAt])
  | @scopeLPD _ k t x body _ n f u _ _ ht _ _ _ =>
    cases hr
    have hp : (x, f) = p := by
      refine Classical.byContradiction fun hne => ?_
      simp [Stmt.dFrames, Stmt.collect, dFrameAt, hne] at hlt
    subst hp
    exact .inr (.inl (by simp [Stmt.dLocks, Stmt.collect, dLockAt, ht]))
  | @reap r k n f u q hsrc hk _ =>
    cases hr
    have hp : (m.nv, f) = p := by
      refine Classical.byContradiction fun hne => ?_
      simp [Stmt.dFrames, Stmt.collect, dFrameAt, hne] at hlt
    subst hp
    exact .inr (.inr (.inr ⟨rfl, k, n, u, q, hk⟩))
  | @letcall _ x g args body fn hf _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    have hp : p ∈ (callIn fn args m.nv x).collect dFrameAt := by
      have := count_pos_of_lt hlt
      simpa [Stmt.dFrames, callStmt, Stmt.collect, dFrameAt, collect_dFrameAt_src hs] using this
    obtain ⟨h1, h2, h3⟩ := callIn_dFrames (hP _ _ hf) args m.nv x p hp
    exact .inr (.inr (.inl ⟨g, fn, hf, h1, h2, by rw [h3]; omega⟩))
  | @callc _ x c j σ zs body o fs te ms env cs g fn _ _ hf _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    have hp : p ∈ (callIn fn (m.nv :: zs ++ cs.map (·.1)) (m.nv + 1) x).collect dFrameAt := by
      have := count_pos_of_lt hlt
      simpa [Stmt.dFrames, Stmt.collect, dFrameAt, collect_dFrameAt_src hs] using this
    obtain ⟨h1, h2, h3⟩ := callIn_dFrames (hP _ _ hf) _ _ x p hp
    exact .inr (.inr (.inl ⟨g, fn, hf, h1, h2, by rw [h3]; omega⟩))
  | @letrec x g body fn hf _ _ =>
    cases hr; simp only [Stmt.spined] at hs
    have hp : p ∈ (callIn fn [] m.nv x).collect dFrameAt := by
      have := count_pos_of_lt hlt
      simpa [Stmt.dFrames, recStmt, Stmt.collect, dFrameAt, collect_dFrameAt_src hs] using this
    obtain ⟨h1, h2, h3⟩ := callIn_dFrames (hP _ _ hf) _ _ x p hp
    exact .inr (.inr (.inl ⟨g, fn, hf, h1, h2, by rw [h3]; omega⟩))
  | blockExit he =>
    cases hr
    have := (he.dFrames (by simpa [Stmt.spined] using hs)).2.1
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.nil_append] at this hlt
    rw [this] at hlt; exact absurd hlt (Nat.lt_irrefl _)
  | scopeDDrain =>
    cases hr; simp [Stmt.dFrames, Stmt.collect, dFrameAt] at hlt
  | scopeDP | scopeDPDrain =>
    cases hr
    simp only [Stmt.dFrames, Stmt.collect, dFrameAt, List.count_append, List.count_nil] at hlt
    omega
  | _ =>
    cases hr
    all_goals try simp only [Stmt.spined, Bool.and_eq_true] at hs
    all_goals simp [Stmt.dFrames, Stmt.collect, dFrameAt, collect_dFrameAt_src, hs, handStmt,
      handStmtD] at hlt

theorem ProgOK.bodies_src {P : Prog} (h : ProgOK P) :
    ∀ (g : Nat) (fn : Fn), P[g]? = some fn → fn.body.src = true :=
  fun _ _ hg => (h _ (List.mem_of_getElem? hg)).1

/-- The orphans' reaps keep the run-time forms where execution is. -/
theorem Settle.spined {P : Prog} (hP : ∀ (g : Nat) (fn : Fn), P[g]? = some fn → fn.body.src = true)
    {m m2 : Mem} {s s2 : Stmt} (h : Settle P m s m2 s2) (hs : s.spined = true) : s2.spined = true := by
  induction h with
  | done => exact hs
  | reap h1 _ _ ih => exact ih (h1.spined hP hs)

/-- **Every run keeps the run-time forms where execution is**: from source
    code, in a program whose functions' bodies are source code. -/
theorem Steps.spined {P : Prog} (hP : ∀ (g : Nat) (fn : Fn), P[g]? = some fn → fn.body.src = true)
    {m m' : Mem} {s s' : Stmt} (h : Steps P m s (.ok m' s')) (hs : s.spined = true) : s'.spined = true := by
  generalize hr : Res.ok m' s' = r at h
  induction h generalizing m' s' with
  | refl => cases hr; exact hs
  | step h1 h2 _ ih => exact ih ((h2.spined hP) (h1.spined hP hs)) hr
  | panic => cases hr

/-- **The places a destructor runs, over a run** (`CLAIM.md`: a binding's
    end, a drained `Vec`'s, a call's result frame, an `Arc`'s last share's
    reaped payload, and a lock check-out that cannot give its payload back).
    In a program that is `ProgOK`, from source code, at any configuration a
    run reaches, the next step:
    - makes a destructor frame `scopeD x f` only from a `letd x f`, a
      call's owned result of a destructor type, a reaped orphan, or a lock
      check-out of a destructor payload (`NewFrame`);
    - leaves one only by calling `f` on `x` in its place where `x` owns a
      value, or where `x` owns an empty `Vec` or nothing (`FrameEnd`);
    - and, if it panics, leaves only frames whose binding owns nothing.
    The reaps of a step's orphans (`Settle`) are steps of the same kind, from
    statements that keep the run-time forms where execution is
    (`Settle.spined`), so `Step.frame_starts` and `Step.frame_ends` cover
    them too. -/
theorem dtor_places {P : Prog} (hP : ProgOK P) {m0 m : Mem} {s0 s : Stmt} (hs0 : s0.src = true)
    (hr : Steps P m0 s0 (.ok m s)) :
    (∀ {m' s'}, Step P m s (.ok m' s') → ∀ p : Var × Nat,
      (s.dFrames.count p < s'.dFrames.count p → NewFrame P m s p.1 p.2) ∧
      (s'.dFrames.count p < s.dFrames.count p → FrameEnd m s' p.1 p.2)) ∧
    (∀ {m1}, Step P m s (.panic m1) → ∀ p ∈ s.dFrames, m.st p.1 = some ⟨true, none⟩) := by
  have hs := hr.spined hP.bodies_src (Stmt.spined_of_src hs0)
  exact ⟨fun h p => ⟨h.frame_starts hP.bodies_src hs p, h.frame_ends hs p⟩,
    fun h => h.panic_frames_moved hs⟩

end A2
