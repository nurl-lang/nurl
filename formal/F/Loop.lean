module

public import F.Model

@[expose] public section

/-!
# F — a model's loop, and why it is the program's (AGORA-1022)

The translator writes a loop as `.loop s` inside a block: each round runs
`s`, which ends normally to go on (`continue`, the end of the body), exits
the block it is in (`exit 0`: the test failed, or `break`), exits further
(`exit (n + 1)`: a `return` from inside the loop, its result written), or
panics. A model writes the same loop as `F.loopM`: its body, a function of
the round's state, says `.yield`, `.done` or `.ret`, and `loopM` goes round
at most `n` times.

`F.loop_agree` is the one theorem a loop's equation needs: if every round
of the body agrees with the model's body (`F.IterRel`, from any store the
invariant `R` relates to a model state), the loop agrees with `loopM`
(`F.LoopRel`), for every run that ends within `n` rounds. A run out of
fuel, or stuck, is no claim: the equations are about the runs that end.
-/

namespace F

open A2

/-- `pure` in `Id` is the value (the model's runs are `Id`'s: `M.go`). -/
theorem pure_id {α : Type} (a : α) : (pure a : Id α) = a := rfl

/-- `<$>` in `Id` is the function's value. -/
theorem map_id {α β : Type} (f : α → β) (x : α) : (f <$> (x : Id α) : Id β) = f x := rfl

/-- A model's step after another, run: the first one's run, then the
    second's from its output, or its panic (`simp` writes a model's `do`
    code in this form, so a loop's run stands on its own in it). -/
theorem M.run_bind {α β : Type} (x : M α) (f : α → M β) (o : List Nat) :
    (x >>= f).run.run o =
      match x.run.run o with
      | (.ok a, o') => (f a).run.run o'
      | (.error p, o') => (.error p, o') := by
  simp only [bind, ExceptT.bind, ExceptT.mk, ExceptT.run, ExceptT.bindCont, StateT.bind, StateT.run]
  rcases x o with ⟨r, o'⟩
  cases r <;> rfl

theorem M.run_pure {α : Type} (a : α) (o : List Nat) :
    (pure a : M α).run.run o = (.ok a, o) := rfl

/-- A print, run: the output changed, nothing else. -/
theorem M.run_modify (f : List Nat → List Nat) (o : List Nat) :
    (modify f : M PUnit).run.run o = (.ok ⟨⟩, f o) := rfl

/-- A panic, run. -/
theorem M.run_throw {α : Type} (p : Panic) (o : List Nat) :
    (throw p : M α).run.run o = (.error p, o) := rfl

/-! A canonical number's bound, as `simp` writes it once the power is a
numeral (`BitVec.isLt` says `2 ^ w`, which no longer matches then). -/
theorem toNat_lt_1 (x : BitVec 1) : x.toNat < 2 := x.isLt
theorem toNat_lt_8 (x : BitVec 8) : x.toNat < 256 := x.isLt
theorem toNat_lt_16 (x : BitVec 16) : x.toNat < 65536 := x.isLt
theorem toNat_lt_32 (x : BitVec 32) : x.toNat < 4294967296 := x.isLt
theorem toNat_lt_64 (x : BitVec 64) : x.toNat < 18446744073709551616 := x.isLt

/-- An address below another is not it (a frame's step: what a round
    allocates is past every address the loop began with). -/
theorem eq_false_of_lt {a c : Nat} (h : a < c) : (a = c) = False := eq_false (Nat.ne_of_lt h)
theorem eq_false_of_gt {a c : Nat} (h : a < c) : (c = a) = False := eq_false (Nat.ne_of_gt h)

/-- What one round of a model's loop ends in. -/
inductive Step (σ ρ : Type) where
  | yield (s : σ)   -- the round ended and the loop goes on
  | done (s : σ)    -- the loop is left: its test failed, or `break`
  | ret (v : ρ)     -- the function returns from inside the loop (its result type `ρ`)

/-- The state a loop left with (`d` for a `return`, which a model has
    already taken before it reads the state). -/
def Step.st {σ ρ : Type} (d : σ) : Step σ ρ → σ
  | .yield s => s
  | .done s => s
  | .ret _ => d

/-- A model's loop: `body`, round after round, at most `n` rounds (a run
    that ends within its fuel has fewer: `F.loop_agree`). -/
def loopM {σ ρ : Type} (body : σ → M (Step σ ρ)) : Nat → σ → M (Step σ ρ)
  | 0, s => pure (.done s)
  | n + 1, s => do
    match ← body s with
    | .yield s' => loopM body n s'
    | r => pure r

theorem loopM_succ {σ ρ : Type} (body : σ → M (Step σ ρ)) (n : Nat) (s : σ) (o : List Nat) :
    (loopM body (n + 1) s).run.run o =
      match (body s).run.run o with
      | (.ok (.yield s'), o') => (loopM body n s').run.run o'
      | (.ok r, o') => (.ok r, o')
      | (.error p, o') => (.error p, o') := by
  simp only [loopM, bind, ExceptT.bind, ExceptT.mk, ExceptT.run, ExceptT.bindCont,
    StateT.bind, StateT.run, pure, ExceptT.pure]
  rcases body s o with ⟨r, o'⟩
  rcases r with p | r
  · simp; rfl
  · cases r <;> simp <;> rfl

/-- A loop's round (AGORA-1296): its body runs on the round's own fuel, the
    next round on one less. -/
theorem runO_loop (VP : VProg) (k : Nat) (m : Mem) (o : List Nat) (s : VStmt) :
    runO VP (k + 1) m o (.loop s) =
      (let r := runO VP (k + 1) m o s
       match r.1 with
       | .ok m1 => runO VP k m1 r.2 (.loop s)
       | x => (x, r.2)) := rfl

/-! ### More fuel changes nothing in a run that ends -/

theorem closeScope_ne_fuel {x : Var} {o : Outcome} (h : closeScope x o ≠ .fuel) : o ≠ .fuel := by
  intro hf; subst hf; exact h rfl
theorem closeBlock_ne_fuel {o : Outcome} (h : closeBlock o ≠ .fuel) : o ≠ .fuel := by
  intro hf; subst hf; exact h rfl
theorem closeRbind_ne_fuel {p : Var} {o : Outcome} (h : closeRbind p o ≠ .fuel) : o ≠ .fuel := by
  intro hf; subst hf; exact h rfl
theorem closeFrozen_ne_fuel {o : Outcome} (h : closeFrozen o ≠ .fuel) : o ≠ .fuel := by
  intro hf; subst hf; exact h rfl

/-- A run followed by more, as `seq` and a loop's next round go on: when
    the whole is not out of fuel, neither is its first run. -/
theorem then_ne_fuel {r : Outcome × List Nat} {g : Mem → List Nat → Outcome × List Nat}
    (h : (match r.1 with
          | .ok m1 => g m1 r.2
          | x => (x, r.2)).1 ≠ .fuel) : r.1 ≠ .fuel := by
  intro hf; rw [hf] at h; exact h rfl

/-- **More fuel changes nothing in a step that ends** (AGORA-1296): a step
    by `recB` is the step by `recA` when `recB` agrees with `recA` on every
    run of `recA`'s that ends. -/
theorem stepO_mono (VP : VProg) (recA recB : Mem → List Nat → VStmt → Outcome × List Nat)
    (hrec : ∀ m o s, (recA m o s).1 ≠ .fuel → recB m o s = recA m o s) :
    ∀ (m : Mem) (o : List Nat) (s : VStmt),
    (stepO VP recA m o s).1 ≠ .fuel → stepO VP recB m o s = stepO VP recA m o s := by
  intro m o s h
  cases s with
  | skip | panic | exit | out | text | assign | push => simp [stepO, step]
  | outs e nl s =>
    simp only [stepO] at h ⊢
    split
    · rename_i heq; rw [heq] at h; simp only at h; exact stepO_mono VP recA recB hrec _ _ _ h
    · rfl
  | texts bs s => simp only [stepO] at h ⊢; exact stepO_mono VP recA recB hrec _ _ _ h
  | outv y nl s =>
    simp only [stepO] at h ⊢
    split
    · rename_i heq; rw [heq] at h; simp only at h; exact stepO_mono VP recA recB hrec _ _ _ h
    · rfl
  | block s =>
    simp only [stepO] at h ⊢
    rw [stepO_mono VP recA recB hrec _ _ _ (closeBlock_ne_fuel h)]
  | scope x s =>
    simp only [stepO] at h ⊢
    rw [stepO_mono VP recA recB hrec _ _ _ (closeScope_ne_fuel h)]
  | rbind p s =>
    simp only [stepO] at h ⊢
    rw [stepO_mono VP recA recB hrec _ _ _ (closeRbind_ne_fuel h)]
  | frozen z io s =>
    simp only [stepO] at h ⊢
    rw [stepO_mono VP recA recB hrec _ _ _ (closeFrozen_ne_fuel h)]
  | seq a b =>
    simp only [stepO] at h ⊢
    rw [stepO_mono VP recA recB hrec _ _ _ (then_ne_fuel (g := fun m1 o1 => stepO VP recA m1 o1 b) h)]
    rcases hr : stepO VP recA m o a with ⟨oc, o1⟩
    rw [hr] at h
    cases oc <;> simp only at h ⊢
    exact stepO_mono VP recA recB hrec _ _ _ h
  | loop b =>
    simp only [stepO] at h ⊢
    rw [stepO_mono VP recA recB hrec _ _ _ (then_ne_fuel (g := fun m1 o1 => recA m1 o1 (.loop b)) h)]
    rcases hr : stepO VP recA m o b with ⟨oc, o1⟩
    rw [hr] at h
    cases oc <;> simp only at h ⊢
    exact hrec _ _ _ h
  | letv x r b =>
    simp only [stepO] at h ⊢
    split
    · rfl
    · rename_i heq1 heq2
      rw [heq1, heq2] at h; simp only at h
      split
      · rename_i hlt
        simp only [hlt, ite_true] at h
        rw [stepO_mono VP recA recB hrec _ _ _ (closeScope_ne_fuel h)]
      · rfl
    · rfl
  | ite c a b =>
    simp only [stepO] at h ⊢
    by_cases hc : c.checks = true
    · simp [hc]
    · simp only [hc, Bool.false_eq_true, ite_false] at h ⊢
      split
      · rename_i n heq
        rw [heq] at h; simp only at h
        by_cases hn : n = 0
        · simp only [hn, ite_true] at h ⊢; exact stepO_mono VP recA recB hrec _ _ _ h
        · simp only [hn, ite_false] at h ⊢; exact stepO_mono VP recA recB hrec _ _ _ h
      · rfl
  | «while» c b =>
    simp only [stepO] at h ⊢
    by_cases hc : c.checks = true
    · simp [hc]
    · simp only [hc, Bool.false_eq_true, ite_false] at h ⊢
      split
      · rfl
      · rename_i heq
        rw [heq] at h; simp only at h
        rw [stepO_mono VP recA recB hrec _ _ _ (then_ne_fuel (g := fun m1 o1 => recA m1 o1 (.while c b)) h)]
        rcases hr : stepO VP recA m o b with ⟨oc, o1⟩
        rw [hr] at h
        cases oc <;> simp only at h ⊢
        exact hrec _ _ _ h
      · rfl
  | letcall x f args b =>
    simp only [stepO] at h ⊢
    split
    · rename_i fn hfn
      rw [hfn] at h; simp only at h
      split
      · rename_i hc
        simp only [hc, ite_true] at h
        split
        · rename_i m' hm
          rw [hm] at h; simp only at h
          exact hrec _ _ _ h
        · rfl
      · rfl
    · rfl

/-- **Fuel is monotone**: a run that ends within `k` ends the same with
    any more. -/
theorem runO_mono (VP : VProg) : ∀ (k j : Nat) (m : Mem) (o : List Nat) (s : VStmt),
    k ≤ j → (runO VP k m o s).1 ≠ .fuel → runO VP j m o s = runO VP k m o s
  | 0, _, _, _, _, _, h => absurd (by simp [runO]) h
  | k + 1, j, m, o, s, hkj, h => by
    obtain ⟨j, rfl⟩ : ∃ j', j = j' + 1 := ⟨j - 1, by omega⟩
    exact stepO_mono VP (runO VP k) (runO VP j)
      (fun m o s h' => runO_mono VP k j m o s (by omega) h') m o s h

/-- One round of the body `s` from a store, against one round of the
    model's body: the same output, and a normal end, a `break`, a `return`
    or a panic on both sides, with the invariant `R` between the stores
    and states after (`Ret n m v`: a return `n + 1` blocks out, the result
    `v` in the store `m`; a panic's store is one `R` relates to some state,
    so the scopes around the loop unwind from it as they would from any
    round's). A run out of fuel or stuck claims nothing. -/
def IterRel {σ ρ : Type} (R : Mem → σ → Prop) (Ret : Nat → Mem → ρ → Prop) :
    Outcome × List Nat → Except Panic (Step σ ρ) × List Nat → Prop
  | (.ok m', o), (r, o') => o' = o ∧ match r with
    | .ok (.yield x) => R m' x
    | _ => False
  | (.exit m' 0, o), (r, o') => o' = o ∧ match r with
    | .ok (.done x) => R m' x
    | _ => False
  | (.exit m' (n + 1), o), (r, o') => o' = o ∧ match r with
    | .ok (.ret v) => Ret n m' v
    | _ => False
  | (.panic m' p, o), (r, o') => o' = o ∧ r = .error p ∧ ∃ x, R m' x
  | (.fuel, _), _ => True
  | (.stuck, _), _ => True

/-- The whole loop against `loopM`: it is left by a `break`, a `return` or
    a panic, on both sides alike. -/
def LoopRel {σ ρ : Type} (R : Mem → σ → Prop) (Ret : Nat → Mem → ρ → Prop) :
    Outcome × List Nat → Except Panic (Step σ ρ) × List Nat → Prop
  | (.exit m' 0, o), (r, o') => o' = o ∧ match r with
    | .ok (.done x) => R m' x
    | _ => False
  | (.exit m' (n + 1), o), (r, o') => o' = o ∧ match r with
    | .ok (.ret v) => Ret n m' v
    | _ => False
  | (.panic m' p, o), (r, o') => o' = o ∧ r = .error p ∧ ∃ x, R m' x
  | (.ok _, _), _ => False
  | (.fuel, _), _ => True
  | (.stuck, _), _ => True

/-- A round's agreement proved for enough fuel (`k + D`) holds for every
    fuel: with less, the run either runs out (no claim) or ends as it
    would with more (`runO_mono`). -/
theorem iter_of_large {σ ρ : Type} (VP : VProg) (s : VStmt) (body : σ → M (Step σ ρ))
    (R : Mem → σ → Prop) (Ret : Nat → Mem → ρ → Prop) (D : Nat)
    (h : ∀ k m o x, R m x → IterRel R Ret (runO VP (k + D) m o s) ((body x).run.run o)) :
    ∀ k m o x, R m x → IterRel R Ret (runO VP k m o s) ((body x).run.run o) := by
  intro k m o x hR
  by_cases hf : (runO VP k m o s).1 = .fuel
  · rcases hr : runO VP k m o s with ⟨oc, o1⟩
    rw [hr] at hf; simp only at hf; subst hf; simp [IterRel]
  · rw [← runO_mono VP k (k + D) m o s (by omega) hf]
    exact h k m o x hR

/-- A loop never ends normally: it is left by an exit, a panic, or not at
    all. -/
theorem runO_loop_ne_ok (VP : VProg) (s : VStmt) :
    ∀ k m o m', (runO VP k m o (.loop s)).1 ≠ .ok m' := by
  intro k
  induction k with
  | zero => intro m o m'; simp [runO]
  | succ k ih =>
    intro m o m'
    rw [runO_loop]
    rcases runO VP (k + 1) m o s with ⟨oc, o1⟩
    cases oc <;> simp [ih]

/-- **A loop is its model's**: if every round of `s` agrees with `body`
    from any store and state `R` relates, the loop `.loop s` agrees with
    `loopM body n` from any such pair, for a run within `n` rounds' fuel. -/
theorem loop_agree {σ ρ : Type} (VP : VProg) (s : VStmt) (body : σ → M (Step σ ρ))
    (R : Mem → σ → Prop) (Ret : Nat → Mem → ρ → Prop)
    (hb : ∀ k m o x, R m x → IterRel R Ret (runO VP k m o s) ((body x).run.run o)) :
    ∀ k n m o x, k ≤ n → R m x →
      LoopRel R Ret (runO VP k m o (.loop s)) ((loopM body n x).run.run o) := by
  intro k
  induction k with
  | zero => intro n m o x _ _; simp [runO, LoopRel]
  | succ k ih =>
    intro n m o x hk hR
    obtain ⟨n, rfl⟩ : ∃ n', n = n' + 1 := ⟨n - 1, by omega⟩
    have h := hb (k + 1) m o x hR
    rw [loopM_succ, runO_loop]
    rcases hr : runO VP (k + 1) m o s with ⟨oc, o1⟩
    rw [hr] at h
    rcases hbx : (body x).run.run o with ⟨br, o2⟩
    rw [hbx] at h
    cases oc with
    | ok m1 =>
      obtain ⟨ho, h⟩ := h
      subst ho
      rcases br with p | (x1 | x1 | v) <;> simp only at h
      exact ih n m1 o2 x1 (by omega) h
    | exit m1 e =>
      cases e with
      | zero =>
        obtain ⟨ho, h⟩ := h
        subst ho
        rcases br with p | (x1 | x1 | v) <;> simp_all [LoopRel]
      | succ e =>
        obtain ⟨ho, h⟩ := h
        subst ho
        rcases br with p | (x1 | x1 | v) <;> simp_all [LoopRel]
    | panic m1 p =>
      obtain ⟨ho, hp, x1, hR1⟩ := h
      subst ho hp
      exact ⟨rfl, rfl, x1, hR1⟩
    | fuel => simp [LoopRel]
    | stuck => simp [LoopRel]

/-- `LoopRel` of the loop's run, whatever it ended in: a normal end is
    impossible (`runO_loop_ne_ok`), so the relation holds outright. -/
theorem loop_agree' {σ ρ : Type} (VP : VProg) (s : VStmt) (body : σ → M (Step σ ρ))
    (R : Mem → σ → Prop) (Ret : Nat → Mem → ρ → Prop)
    (hb : ∀ k m o x, R m x → IterRel R Ret (runO VP k m o s) ((body x).run.run o))
    (k n : Nat) (m : Mem) (o : List Nat) (x : σ) (hk : k ≤ n) (hR : R m x) :
    LoopRel R Ret (runO VP k m o (.loop s)) ((loopM body n x).run.run o) :=
  loop_agree VP s body R Ret hb k n m o x hk hR

end F
