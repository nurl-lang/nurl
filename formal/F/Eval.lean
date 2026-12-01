module

public import A2.Semantics
public import F.Expr

@[expose] public section

/-!
# F — a total evaluator for the calculus, and its agreement with A2's steps
(AGORA-1022, part 1)

`F.run` evaluates a statement of the value layer with fuel: it gives the
store the statement ends in, or the panic it ends with (its reason and the
store the unwinding left), or `fuel` when the fuel ran out, or `stuck` when
the store does not hold what the statement reads. It is a Lean function: it
runs (`#eval`, and `decide` in the kernel), and the functional model's
differential harness (part 5) will run it beside the binary.

**Agreement** (`F.run_ok_steps`, `F.run_panic_steps`): a run the evaluator
computes is a run of A2's step relation, `A2.Steps`, of the erased statement,
from the same store to the same store; a panic it computes is a panic of
A2's, with the same store. So A2's theorems, `A2.memory_safe`,
`A2.no_leak_end` and `A2.no_leak_panic`, hold of every run the evaluator
describes as they stand: nothing of A2 was changed.

The erasure is the translator's (`F/Expr.lean`); one thing it adds is a
checked operator's panic point. A2's `Expr` cannot panic, so a statement
whose expression holds a checked operator (§6.1: a division, a remainder, a
shift) is erased with the point where the run may panic before it,
`.seq (.ite .any .panic .skip) …`: the model has the unwinding the binary
takes there (`F.guard`). AGORA-1021's value-carrying IR is to name that
point; today's core IR says only that a function may panic somewhere.

The fragment, this cut: integer bindings, assignments, `if`, `while`,
sequences and `panic`, over the stores of a single thread with no shared
block (`NoBlk`; every store this fragment makes is one). Calls, `Vec`s,
structs and enums are the next cuts; the expressions already read `Vec` and
slice lengths and enum tags.
-/

namespace F

open A2

/-- A statement of the value layer: A2's, with its expressions' values. -/
inductive VStmt where
  | skip
  | seq (a b : VStmt)
  | letv (x : Var) (e : VExpr) (body : VStmt)   -- `: x e` scoped over `body`
  | assign (x : Var) (e : VExpr)                 -- `= x e`
  | ite (c : VExpr) (a b : VStmt)
  | while (c : VExpr) (body : VStmt)
  | panic
deriving DecidableEq, Repr

/-- The point where a checked operator may panic, before the statement that
    computes it: a run either panics there or goes on. -/
def guard (e : VExpr) (s : Stmt) : Stmt :=
  if e.checks then .seq (.ite .any .panic .skip) s else s

/-- **The erasure** of a statement: A2's statement, the ownership proof's. -/
def VStmt.erase : VStmt → Stmt
  | .skip => .skip
  | .seq a b => .seq a.erase b.erase
  | .letv x e b => guard e (.letv x (.expr e.erase) b.erase)
  | .assign x e => guard e (.assign x (.expr e.erase))
  | .ite c a b => .ite c.erase a.erase b.erase
  | .while c b => .while c.erase b.erase
  | .panic => .panic

/-- What a run ends with. -/
inductive Outcome where
  | ok (m : Mem)
  | panic (m : Mem) (p : Panic)
  | fuel
  | stuck

/-- A slot the end of a scope or an assignment may drop with nothing to
    free: a borrowed or moved one, or an owned number. -/
def dropOK : Option Slot → Bool
  | some ⟨false, _⟩ => true
  | some ⟨true, none⟩ => true
  | some ⟨true, some (.int _)⟩ => true
  | _ => false

/-- **The evaluator**. Every call spends one unit of fuel. -/
def run : Nat → Mem → VStmt → Outcome
  | 0, _, _ => .fuel
  | _ + 1, m, .skip => .ok m
  | _ + 1, m, .panic => .panic m .explicit
  | k + 1, m, .seq a b =>
    match run k m a with
    | .ok m1 => run k m1 b
    | o => o
  | k + 1, m, .letv x e b =>
    match m.st x, e.eval m with
    | none, some (.error p) => .panic m p
    | none, some (.ok n) =>
      match run k (m.set x ⟨false, some (.int n)⟩) b with
      | .ok m1 => if dropOK (m1.st x) then .ok (m1.remove x) else .stuck
      | .panic m1 p => if dropOK (m1.st x) then .panic (m1.remove x) p else .stuck
      | o => o
    | _, _ => .stuck
  | _ + 1, m, .assign x e =>
    match e.eval m with
    | some (.error p) => .panic m p
    | some (.ok n) => if dropOK (m.st x) then .ok (m.set x ⟨false, some (.int n)⟩) else .stuck
    | none => .stuck
  | k + 1, m, .ite c a b =>
    if c.checks then .stuck else
    match c.eval m with
    | some (.ok n) => if n = 0 then run k m b else run k m a
    | _ => .stuck
  | k + 1, m, .while c b =>
    if c.checks then .stuck else
    match c.eval m with
    | some (.ok 0) => .ok m
    | some (.ok _) =>
      match run k m b with
      | .ok m1 => run k m1 (.while c b)
      | o => o
    | _ => .stuck

/-! ### Runs of A2 over stores with no shared block -/

/-- No shared block: an `Arc`'s, a lock's, a static text's. -/
def NoBlk (m : Mem) : Prop := ∀ k, m.blk k = none

theorem NoBlk.set {m : Mem} (h : NoBlk m) (x : Var) (s : Slot) : NoBlk (m.set x s) := h
theorem NoBlk.remove {m : Mem} (h : NoBlk m) (x : Var) : NoBlk (m.remove x) := h

/-- With no block, the sweeps free nothing and remove nothing. -/
theorem NoBlk.sweep {m : Mem} (h : NoBlk m) : m.sweep = m := by
  have ha : sweepAlloc m.vals m.blk m.alloc = m.alloc := by
    funext i
    have : ¬ Unreached m.vals m.blk i := fun ⟨k, bl, hk, _⟩ => by rw [h k] at hk; cases hk
    simp [sweepAlloc, this]
  have hb : sweepBlk m.vals m.blk = m.blk := by
    funext k; simp [sweepBlk, h k]
  simp only [Mem.sweep, ha, hb]

theorem NoBlk.sweepD {m : Mem} (h : NoBlk m) : m.sweepD = m := by
  have ha : sweepAllocD m.vals m.blk m.alloc = m.alloc := by
    funext i
    have : ¬ UnreachedD m.vals m.blk i := fun ⟨k, bl, hk, _⟩ => by rw [h k] at hk; cases hk
    simp [sweepAllocD, this]
  have hb : sweepBlkD m.vals m.blk = m.blk := by
    funext k; simp [sweepBlkD, h k]
  simp only [Mem.sweepD, ha, hb]

theorem NoBlk.noOrphan {m : Mem} (h : NoBlk m) : ¬ Orphan m := fun ⟨k, _, _, _, _, hk⟩ => by
  rw [h k] at hk; cases hk

/-- Runs whose every store has no block: each is a run of `A2.Steps`
    (`NRun.steps`), whose sweeps and reaps do nothing on such a store. -/
inductive NRun (P : Prog) : Mem → Stmt → Res → Prop
  | refl {m : Mem} {s : Stmt} : NRun P m s (.ok m s)
  | step {m m' : Mem} {s s' : Stmt} {r : Res} :
      Step P m s (.ok m' s') → NoBlk m' → NRun P m' s' r → NRun P m s r
  | panic {m m' : Mem} {s : Stmt} : Step P m s (.panic m') → NoBlk m' → NRun P m s (.panic m')

theorem NRun.steps {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : NRun P m s r) : Steps P m s r := by
  induction h with
  | refl => exact .refl
  | step hs hb _ ih => exact Steps.step hs (by rw [hb.sweepD]; exact .done hb.noOrphan) ih
  | panic hs hb =>
    have := Steps.panic hs
    rwa [hb.sweep] at this

theorem NRun.trans {P : Prog} {m m1 : Mem} {s s1 : Stmt} {r : Res} (h1 : NRun P m s (.ok m1 s1))
    (h2 : NRun P m1 s1 r) : NRun P m s r := by
  generalize hr : Res.ok m1 s1 = r1 at h1
  induction h1 with
  | refl => cases hr; exact h2
  | step hs hb _ ih => exact .step hs hb (ih hr)
  | panic => cases hr

theorem NRun.single {P : Prog} {m m' : Mem} {s s' : Stmt} (hs : Step P m s (.ok m' s'))
    (hb : NoBlk m') : NRun P m s (.ok m' s') := .step hs hb .refl

theorem NRun.noBlk {P : Prog} {m m' : Mem} {s s' : Stmt} (h : NRun P m s (.ok m' s')) (hb : NoBlk m) :
    NoBlk m' := by
  generalize hr : Res.ok m' s' = r at h
  induction h with
  | refl => cases hr; exact hb
  | step _ hb' _ ih => exact ih hb' hr
  | panic => cases hr

/-- An ok run inside a context whose steps are the statement's own. -/
theorem NRun.liftOk {P : Prog} {C : Stmt → Stmt}
    (hC : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (C s) (.ok m' (C s')))
    {m m' : Mem} {s s' : Stmt} (h : NRun P m s (.ok m' s')) : NRun P m (C s) (.ok m' (C s')) := by
  generalize hr : Res.ok m' s' = r at h
  induction h with
  | refl => cases hr; exact .refl
  | step hs hb _ ih => exact .step (hC hs) hb (ih hr)
  | panic => cases hr

/-- A panicking run inside such a context, whose panic the context passes on
    with the store it is given (`seq`). -/
theorem NRun.liftP {P : Prog} {C : Stmt → Stmt}
    (hC : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (C s) (.ok m' (C s')))
    (hCp : ∀ {m m' : Mem} {s : Stmt}, Step P m s (.panic m') → Step P m (C s) (.panic m'))
    {m m' : Mem} {s : Stmt} (h : NRun P m s (.panic m')) : NRun P m (C s) (.panic m') := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step hs hb _ ih => exact .step (hC hs) hb (ih hr)
  | panic hs hb => cases hr; exact .panic (hCp hs) hb

theorem NRun.seq {P : Prog} {m m' : Mem} {a a' : Stmt} (b : Stmt) (h : NRun P m a (.ok m' a')) :
    NRun P m (.seq a b) (.ok m' (.seq a' b)) :=
  NRun.liftOk (C := fun s => .seq s b) Step.seqL h

theorem NRun.seqP {P : Prog} {m m' : Mem} {a : Stmt} (b : Stmt) (h : NRun P m a (.panic m')) :
    NRun P m (.seq a b) (.panic m') :=
  NRun.liftP (C := fun s => .seq s b) Step.seqL Step.seqP h

theorem NRun.scope {P : Prog} {m m' : Mem} {s s' : Stmt} (x : Var) (h : NRun P m s (.ok m' s')) :
    NRun P m (.scope x s) (.ok m' (.scope x s')) :=
  NRun.liftOk (C := fun s => .scope x s) Step.scopeIn h

/-- A panic inside a scope: the unwinding drops the scope's binding
    (`Step.scopeP`). -/
theorem NRun.scopeP {P : Prog} {m m' : Mem} {s : Stmt} {x : Var} {sl : Slot}
    (h : NRun P m s (.panic m')) (hx : m'.st x = some sl) (hd : DropSlot m'.alloc sl m'.alloc) :
    NRun P m (.scope x s) (.panic (m'.remove x)) := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step hs hb _ ih => exact .step (Step.scopeIn hs) hb (ih hr)
  | panic hs hb =>
    cases hr
    exact .panic (Step.scopeP (a' := m'.alloc) hs hx hd) (hb.remove x)

/-! ### Agreement: the evaluator's runs are A2's -/

theorem dropOK_drop {a : Nat → Bool} {sl : Slot} (h : dropOK (some sl) = true) : DropSlot a sl a := by
  rcases sl with ⟨o, v⟩
  cases o with
  | false => exact .borrowed
  | true =>
    cases v with
    | none => exact .moved
    | some v => cases v <;> simp [dropOK] at h; exact .owned .int

theorem dropOK_some {o : Option Slot} (h : dropOK o = true) : ∃ sl, o = some sl ∧ dropOK (some sl) = true := by
  cases o with
  | none => simp [dropOK] at h
  | some sl => exact ⟨sl, rfl, h⟩

/-- The panic point a guard puts before a statement: a run that does not
    panic there runs the statement. -/
theorem guard_ok {P : Prog} {m : Mem} {s : Stmt} {r : Res} (e : VExpr) (hb : NoBlk m)
    (h : NRun P m s r) : NRun P m (guard e s) r := by
  unfold guard; split
  · exact .step (Step.seqL (Step.iteF (Eval.any (n := 0)))) hb (.step Step.seqSkip hb h)
  · exact h

/-- ... and a run that panics there ends with the store it had. -/
theorem guard_panic {P : Prog} {m : Mem} {s : Stmt} {e : VExpr} (he : e.checks = true) (hb : NoBlk m) :
    NRun P m (guard e s) (.panic m) := by
  simp only [guard, he, ite_true]
  exact .step (Step.seqL (Step.iteT (Eval.any (n := 1)) (by decide))) hb (.panic (Step.seqP Step.panic) hb)

/-- An expression that panics holds a checked operator. -/
theorem checks_of_panic {m : Mem} {e : VExpr} {p : Panic} (h : e.eval m = some (.error p)) :
    e.checks = true := by
  cases hc : e.checks
  · exact absurd h (VExpr.eval_no_panic hc)
  · rfl

/-- **Agreement.** A run the evaluator computes, from a store with no shared
    block, is a run of A2's steps of the erased statement: to the same store
    when it ends normally, to a panic with the same store when it panics. -/
theorem run_agree (P : Prog) : ∀ (k : Nat) (m : Mem) (s : VStmt), NoBlk m →
    (∀ m', run k m s = .ok m' → NRun P m s.erase (.ok m' .skip)) ∧
    (∀ m' p, run k m s = .panic m' p → NRun P m s.erase (.panic m'))
  | 0, m, s, _ => ⟨fun _ h => by simp [run] at h, fun _ _ h => by simp [run] at h⟩
  | k + 1, m, .skip, _ =>
    ⟨fun _ h => by simp only [run, Outcome.ok.injEq] at h; subst h; exact .refl,
     fun _ _ h => by simp [run] at h⟩
  | k + 1, m, .panic, hb =>
    ⟨fun _ h => by simp [run] at h,
     fun _ _ h => by simp only [run, Outcome.panic.injEq] at h; obtain ⟨rfl, -⟩ := h; exact .panic Step.panic hb⟩
  | k + 1, m, .seq a b, hb => by
    have iha := run_agree P k m a hb
    constructor
    · intro m' h
      simp only [run] at h
      cases ha : run k m a with
      | ok m1 =>
        rw [ha] at h
        have r1 := iha.1 m1 ha
        have hb1 := r1.noBlk hb
        exact (r1.seq b.erase).trans (.step Step.seqSkip hb1 ((run_agree P k m1 b hb1).1 m' h))
      | panic => rw [ha] at h; cases h
      | fuel => rw [ha] at h; cases h
      | stuck => rw [ha] at h; cases h
    · intro m' p h
      simp only [run] at h
      cases ha : run k m a with
      | ok m1 =>
        rw [ha] at h
        have r1 := iha.1 m1 ha
        have hb1 := r1.noBlk hb
        exact (r1.seq b.erase).trans (.step Step.seqSkip hb1 ((run_agree P k m1 b hb1).2 m' p h))
      | panic m1 p1 =>
        rw [ha] at h
        simp only [Outcome.panic.injEq] at h
        obtain ⟨h1, -⟩ := h
        rw [← h1]
        exact NRun.seqP b.erase (iha.2 m1 p1 ha)
      | fuel => rw [ha] at h; cases h
      | stuck => rw [ha] at h; cases h
  | k + 1, m, .letv x e b, hb => by
    cases hx : m.st x with
    | some sl0 => exact ⟨fun _ h => by simp [run, hx] at h, fun _ _ h => by simp [run, hx] at h⟩
    | none =>
    cases he : e.eval m with
    | none => exact ⟨fun _ h => by simp [run, hx, he] at h, fun _ _ h => by simp [run, hx, he] at h⟩
    | some r =>
    cases r with
    | error p' =>
      refine ⟨fun _ h => by simp [run, hx, he] at h, fun m' p h => ?_⟩
      simp only [run, hx, he, Outcome.panic.injEq] at h
      obtain ⟨rfl, -⟩ := h
      exact guard_panic (checks_of_panic he) hb
    | ok n =>
      have hb0 : NoBlk (m.set x ⟨false, some (.int n)⟩) := hb.set _ _
      have ihb := run_agree P k _ b hb0
      have hl : Step P m (.letv x (.expr e.erase) b.erase)
          (.ok (m.set x ⟨false, some (.int n)⟩) (.scope x b.erase)) :=
        Step.letv hx (EvalR.expr (VExpr.eval_sound he))
      constructor
      · intro m' h
        simp only [run, hx, he] at h
        cases hr : run k (m.set x ⟨false, some (.int n)⟩) b with
        | ok m1 =>
          rw [hr] at h
          by_cases hd : dropOK (m1.st x) = true
          · simp only [hd, ite_true, Outcome.ok.injEq] at h
            subst h
            obtain ⟨sl, hsl, hd'⟩ := dropOK_some hd
            have r1 := ihb.1 m1 hr
            have hb1 := r1.noBlk hb0
            refine guard_ok e hb (.step hl hb0 ((r1.scope x).trans ?_))
            exact .single (Step.scopeSkip (a' := m1.alloc) hsl (dropOK_drop hd')) (hb1.remove x)
          · simp [hd] at h
        | panic m1 p1 => rw [hr] at h; simp only at h; split at h <;> cases h
        | fuel => rw [hr] at h; cases h
        | stuck => rw [hr] at h; cases h
      · intro m' p h
        simp only [run, hx, he] at h
        cases hr : run k (m.set x ⟨false, some (.int n)⟩) b with
        | ok m1 => rw [hr] at h; simp only at h; split at h <;> cases h
        | panic m1 p1 =>
          rw [hr] at h
          by_cases hd : dropOK (m1.st x) = true
          · simp only [hd, ite_true, Outcome.panic.injEq] at h
            obtain ⟨rfl, -⟩ := h
            obtain ⟨sl, hsl, hd'⟩ := dropOK_some hd
            exact guard_ok e hb (.step hl hb0 (NRun.scopeP (ihb.2 m1 p1 hr) hsl (dropOK_drop hd')))
          · simp [hd] at h
        | fuel => rw [hr] at h; cases h
        | stuck => rw [hr] at h; cases h
  | k + 1, m, .assign x e, hb => by
    cases he : e.eval m with
    | none => exact ⟨fun _ h => by simp [run, he] at h, fun _ _ h => by simp [run, he] at h⟩
    | some r =>
    cases r with
    | error p' =>
      refine ⟨fun _ h => by simp [run, he] at h, fun m' p h => ?_⟩
      simp only [run, he, Outcome.panic.injEq] at h
      obtain ⟨rfl, -⟩ := h
      exact guard_panic (checks_of_panic he) hb
    | ok n =>
      refine ⟨fun m' h => ?_, fun _ _ h => by simp only [run, he] at h; split at h <;> cases h⟩
      simp only [run, he] at h
      by_cases hd : dropOK (m.st x) = true
      · simp only [hd, ite_true, Outcome.ok.injEq] at h
        subst h
        obtain ⟨sl, hsl, hd'⟩ := dropOK_some hd
        have hs : Step P m (.assign x (.expr e.erase))
            (.ok ({ m with alloc := m.alloc }.set x ⟨false, some (.int n)⟩) .skip) :=
          Step.assign (by rw [hsl]; rfl) (EvalR.expr (VExpr.eval_sound he)) hsl (dropOK_drop hd')
        exact guard_ok e hb (.single hs (hb.set _ _))
      · simp [hd] at h
  | k + 1, m, .ite c a b, hb => by
    by_cases hck : c.checks = true
    · exact ⟨fun _ h => by simp [run, hck] at h, fun _ _ h => by simp [run, hck] at h⟩
    cases hc : c.eval m with
    | none => exact ⟨fun _ h => by simp [run, hck, hc] at h, fun _ _ h => by simp [run, hck, hc] at h⟩
    | some r =>
    cases r with
    | error _ => exact ⟨fun _ h => by simp [run, hck, hc] at h, fun _ _ h => by simp [run, hck, hc] at h⟩
    | ok n =>
      by_cases hn : n = 0
      · subst hn
        have ih := run_agree P k m b hb
        exact ⟨fun m' h => by
                simp [run, hck, hc] at h
                exact .step (Step.iteF (VExpr.eval_sound hc)) hb (ih.1 m' (by simpa using h)),
               fun m' p h => by
                simp [run, hck, hc] at h
                exact .step (Step.iteF (VExpr.eval_sound hc)) hb (ih.2 m' p (by simpa using h))⟩
      · have ih := run_agree P k m a hb
        exact ⟨fun m' h => by
                simp [run, hck, hc, hn] at h
                exact .step (Step.iteT (VExpr.eval_sound hc) hn) hb (ih.1 m' (by simpa using h)),
               fun m' p h => by
                simp [run, hck, hc, hn] at h
                exact .step (Step.iteT (VExpr.eval_sound hc) hn) hb (ih.2 m' p (by simpa using h))⟩
  | k + 1, m, .while c b, hb => by
    have hw : Step P m (.while c.erase b.erase)
        (.ok m (.ite c.erase (.seq b.erase (.while c.erase b.erase)) .skip)) := Step.while
    by_cases hck : c.checks = true
    · exact ⟨fun _ h => by simp [run, hck] at h, fun _ _ h => by simp [run, hck] at h⟩
    cases hc : c.eval m with
    | none => exact ⟨fun _ h => by simp [run, hck, hc] at h, fun _ _ h => by simp [run, hck, hc] at h⟩
    | some r =>
    cases r with
    | error _ => exact ⟨fun _ h => by simp [run, hck, hc] at h, fun _ _ h => by simp [run, hck, hc] at h⟩
    | ok n =>
    cases n with
    | zero =>
      refine ⟨fun m' h => ?_, fun _ _ h => by simp [run, hck, hc] at h⟩
      simp [run, hck, hc] at h
      subst h
      exact .step hw hb (.single (Step.iteF (VExpr.eval_sound hc)) hb)
    | succ n =>
      have ihb := run_agree P k m b hb
      have hT := Step.iteT (P := P) (a := .seq b.erase (.while c.erase b.erase)) (b := .skip)
        (VExpr.eval_sound hc) (Nat.succ_ne_zero n)
      constructor
      · intro m' h
        simp only [run, hck, hc] at h
        cases hr : run k m b with
        | ok m1 =>
          rw [hr] at h
          have r1 := ihb.1 m1 hr
          have hb1 := r1.noBlk hb
          have := (run_agree P k m1 (.while c b) hb1).1 m' h
          exact .step hw hb (.step hT hb ((r1.seq _).trans (.step Step.seqSkip hb1 this)))
        | panic => rw [hr] at h; cases h
        | fuel => rw [hr] at h; cases h
        | stuck => rw [hr] at h; cases h
      · intro m' p h
        simp only [run, hck, hc] at h
        cases hr : run k m b with
        | ok m1 =>
          rw [hr] at h
          have r1 := ihb.1 m1 hr
          have hb1 := r1.noBlk hb
          have := (run_agree P k m1 (.while c b) hb1).2 m' p h
          exact .step hw hb (.step hT hb ((r1.seq _).trans (.step Step.seqSkip hb1 this)))
        | panic m1 p1 =>
          rw [hr] at h
          simp at h
          obtain ⟨rfl, rfl⟩ := h
          exact .step hw hb (.step hT hb (NRun.seqP _ (ihb.2 _ _ hr)))
        | fuel => rw [hr] at h; cases h
        | stuck => rw [hr] at h; cases h

/-- **The evaluator agrees with A2** (normal end): a run it computes is a run
    of `A2.Steps` of the erased statement, to the same store. -/
theorem run_ok_steps {P : Prog} {k : Nat} {m m' : Mem} {s : VStmt} (hb : NoBlk m)
    (h : run k m s = .ok m') : Steps P m s.erase (.ok m' .skip) :=
  ((run_agree P k m s hb).1 m' h).steps

/-- **The evaluator agrees with A2** (panic): a panic it computes is a panic
    of `A2.Steps` of the erased statement, with the same store. -/
theorem run_panic_steps {P : Prog} {k : Nat} {m m' : Mem} {s : VStmt} {p : Panic} (hb : NoBlk m)
    (h : run k m s = .panic m' p) : Steps P m s.erase (.panic m') :=
  ((run_agree P k m s hb).2 m' p h).steps

end F
