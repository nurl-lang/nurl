module

public import A2.Semantics
public import F.Ops

@[expose] public section

/-!
# F — value expressions over the A2 store (AGORA-1022, part 1)

A2's integer expressions (`A2.Expr`) say which numbers a computation reads,
not what it computes: since AGORA-1030 a computation of the core IR is
`.add .any (.lt <its operands> (.lit 0))`, any number, its operands still
read (`packages/nurl-cert/src/tolean.nu`). The ownership proof needs no
more.

`VExpr` is the same expression with the computation named: each operator
of `F/Ops.lean` with its operands' type, each constant with its value. It
is a layer over A2, not a change of it: `VExpr.erase` maps it to the very
`A2.Expr` the translator emits, and `VExpr.eval_sound` shows that what the
evaluator computes is one of the numbers A2's `Eval` allows. So every
theorem of A2 (memory safety, no leak) holds of a run the value layer
describes, unchanged. (A2 itself changed once for F: AGORA-1117 gave a
fresh `Vec` its elements, `A2.NewEls`, and a static text its bytes; its
theorems were proved again over the new rules.)

A value is the canonical number of its type (below `2 ^ w`), so a store's
`.int n` is read as the type's bits of `n`; a number the type cannot hold is
not read (the evaluator answers `none`, never a guess).
-/

namespace F

open A2

/-- An integer expression with its computation named. -/
inductive VExpr where
  | tlit (t : ITy) (n : Nat)                   -- a constant of type `t` (`n` below `2 ^ t.w`)
  | tvar (t : ITy) (x : Var)                   -- a binding of type `t`
  | bin (op : BinOp) (t : ITy) (a b : VExpr)   -- `op` on two operands of type `t`
  | un (op : UnOp) (t : ITy) (a : VExpr)       -- `op` on an operand of type `t`
  | len (x : Var)                              -- `vec_len`: an `i64`
  | slen (x : Var)                             -- `slice_len`: an `i64`
  | isl (x : Var)                              -- an enum's tag test: a `b`
  -- A2's own expressions, under their own names (`A2.Expr`): each erases to
  -- itself and is evaluated by A2's rules, so a term the translator writes
  -- reads as the value layer's too (AGORA-1111)
  | lit (n : Nat)
  | var (x : Var)
  | add (a b : VExpr)
  | lt (a b : VExpr)
  | dec (a : VExpr)
  | any                                        -- a number not tracked: no value
  -- values the translator writes as `.any` (AGORA-1030): known here
  | k (t : ITy) (n : Nat)                      -- a constant of type `t`; erases to `.any`
  | vany (t : ITy) (x : Var)                   -- binding `x`'s number, of type `t`; erases to `.any`
deriving DecidableEq, Repr

/-- The expression's type. -/
def VExpr.ty : VExpr → ITy
  | .tlit t _ => t
  | .tvar t _ => t
  | .k t _ => t
  | .vany t _ => t
  | .bin op t _ _ => op.resTy t
  | .un op t _ => op.resTy t
  | .len _ => ITy.i64
  | .slen _ => ITy.i64
  | .isl _ => ITy.bool
  | _ => ITy.i64

/-- Does the expression hold a checked operator, a point where a run may
    panic? -/
def VExpr.checks : VExpr → Bool
  | .bin op _ a b => op.checked || a.checks || b.checks
  | .un _ _ a => a.checks
  | .add a b => a.checks || b.checks
  | .lt a b => a.checks || b.checks
  | .dec a => a.checks
  | _ => false

/-- **The erasure**: the A2 expression the ownership proof reads, the same
    shape the translator emits for the core IR (`tolean.nu`, AGORA-1030): a
    computation is any number, its operands read, `(.add .any (.lt (.add
    (.add (.lit 0) a) b) (.lit 0)))`; what A2 tracks (a binding read, a
    length, a tag) is kept as it is. -/
def VExpr.erase : VExpr → Expr
  | .tlit _ n => .lit n
  | .tvar _ x => .var x
  | .lit n => .lit n
  | .var x => .var x
  | .add a b => .add a.erase b.erase
  | .lt a b => .lt a.erase b.erase
  | .dec a => .dec a.erase
  | .any => .any
  | .k _ _ => .any
  | .vany _ _ => .any
  | .bin _ _ a b => .add .any (.lt (.add (.add (.lit 0) a.erase) b.erase) (.lit 0))
  | .un _ _ a => .add .any (.lt (.add (.lit 0) a.erase) (.lit 0))
  | .len x => .len x
  | .slen x => .slen x
  | .isl x => .isl x

/-- A binding's number, if it holds one its type can hold. -/
def readInt (m : Mem) (t : ITy) (x : Var) : Option Nat :=
  match m.st x with
  | some ⟨false, some (.int n)⟩ => if n < 2 ^ t.w then some n else none
  | _ => none

/-- The `Vec` whose handle is `c`, held at the top of an owned binding's
    slot below `n` (A2's `NodeAt`, searched from the top binding down): its
    element type, its buffer and its elements. -/
def nodeOf (m : Mem) (c : Nat) : Nat → Option (Ty × Nat × List Val)
  | 0 => none
  | i + 1 => match m.st i with
    | some ⟨true, some (.node t c' d es)⟩ => if c' = c then some (t, d, es) else nodeOf m c i
    | _ => nodeOf m c i

theorem nodeOf_sound {m : Mem} {c : Nat} :
    ∀ {n : Nat} {t : Ty} {d : Nat} {es : List Val},
      nodeOf m c n = some (t, d, es) → NodeAt m c (.node t c d es)
  | 0, _, _, _, h => by simp [nodeOf] at h
  | i + 1, t, d, es, h => by
    simp only [nodeOf] at h
    split at h
    · rename_i t' c' d' es' hi
      split at h
      · rename_i hc
        cases h; subst hc
        exact Or.inl ⟨i, _, hi, .refl _, t, d, es, rfl⟩
      · exact nodeOf_sound h
    · exact nodeOf_sound h

/-- A `Vec`'s length, read through its owner or a borrow of it (A2's
    `VecOf`, decided). A borrow's `Vec` is found by `nodeOf`: one held at
    the top of an owned binding's slot below `m.nv`, not one nested in
    another value or held in a shared block. -/
def vecLen (m : Mem) (x : Var) : Option Nat :=
  match m.st x with
  | some ⟨true, some (.node _ c d es)⟩ =>
    if m.alloc c = true ∧ m.alloc d = true then some es.length else none
  | some ⟨false, some (.href c)⟩ =>
    match nodeOf m c m.nv with
    | some (_, d, es) => if m.alloc c = true ∧ m.alloc d = true then some es.length else none
    | none => none
  | _ => none

def sliceLen (m : Mem) (x : Var) : Option Nat :=
  match m.st x with
  | some ⟨false, some (.view _ _ l)⟩ => some l
  | _ => none

def tagOf (m : Mem) (x : Var) : Option Nat :=
  match m.st x with
  | some ⟨_, some (.inl _)⟩ => some 1
  | some ⟨_, some (.inr _)⟩ => some 0
  | _ => none

/-- A binding's number, as A2 reads it (`Eval.var`: any size). -/
def readNat (m : Mem) (x : Var) : Option Nat :=
  match m.st x with
  | some ⟨false, some (.int n)⟩ => some n
  | _ => none

/-- Two operands, the first panic first, combined by `f` (A2's own
    arithmetic: no width). -/
def op2N (f : Nat → Nat → Nat) : Option (Except Panic Nat) → Option (Except Panic Nat) → Option (Except Panic Nat)
  | some (.error p), _ => some (.error p)
  | some (.ok _), some (.error p) => some (.error p)
  | some (.ok p), some (.ok q) => some (.ok (f p q))
  | _, _ => none

/-- **The evaluator**: the number an expression computes in a store, or
    the panic it raises; `none` where the store does not hold what the
    expression reads (a well-typed program's store always does: A2's
    progress), or holds a number its type cannot. Operands are evaluated
    left to right, and the first panic is the expression's. -/
def VExpr.eval (m : Mem) : VExpr → Option (Except Panic Nat)
  | .tlit t n => if n < 2 ^ t.w then some (.ok n) else none
  | .tvar t x => (readInt m t x).map .ok
  | .k t n => if n < 2 ^ t.w then some (.ok n) else none
  | .vany t x => (readInt m t x).map .ok
  | .lit n => some (.ok n)
  | .var x => (readNat m x).map .ok
  | .add a b => op2N (· + ·) (a.eval m) (b.eval m)
  | .lt a b => op2N (fun p q => if p < q then 1 else 0) (a.eval m) (b.eval m)
  | .dec a =>
    match a.eval m with
    | some (.error p) => some (.error p)
    | some (.ok p) => some (.ok (p - 1))
    | none => none
  | .any => none
  | .bin op t a b =>
    match a.eval m, b.eval m with
    | some (.error p), _ => some (.error p)
    | some (.ok _), some (.error p) => some (.error p)
    | some (.ok p), some (.ok q) => some (op.run t (BitVec.ofNat t.w p) (BitVec.ofNat t.w q))
    | _, _ => none
  | .un op t a =>
    match a.eval m with
    | some (.error p) => some (.error p)
    | some (.ok p) => some (.ok (op.run t (BitVec.ofNat t.w p)))
    | none => none
  | .len x => match vecLen m x with
    | some n => if n < 2 ^ 64 then some (.ok n) else none
    | none => none
  | .slen x => match sliceLen m x with
    | some n => if n < 2 ^ 64 then some (.ok n) else none
    | none => none
  | .isl x => (tagOf m x).map .ok

/-! ### Soundness: the evaluator's number is one A2 allows -/

theorem vecLen_sound {m : Mem} {x : Var} {n : Nat} (h : vecLen m x = some n) :
    ∃ t c d es, VecOf m x t c d es ∧ es.length = n := by
  unfold vecLen at h
  split at h
  · rename_i t c d es hx
    split at h
    · rename_i ha
      cases h
      exact ⟨t, c, d, es, ⟨ha.1, ha.2, Or.inl hx⟩, rfl⟩
    · cases h
  · rename_i c hx
    split at h
    · rename_i t d es hn
      split at h
      · rename_i ha
        cases h
        exact ⟨t, c, d, es, ⟨ha.1, ha.2, Or.inr ⟨hx, nodeOf_sound hn⟩⟩, rfl⟩
      · cases h
    · cases h
  · cases h

/-- A computation the erasure makes any number reads its operands `X`, and
    is any number. -/
theorem eval_comp {m : Mem} {X : Expr} {p : Nat} (hX : Eval m X p) (n : Nat) :
    Eval m (.add .any (.lt X (.lit 0))) n := by
  have := Eval.add (Eval.any (m := m) (n := n)) (Eval.lt hX (Eval.lit (n := 0)))
  simpa using this

/-- Every number the evaluator computes, A2's `Eval` allows for the erased
    expression. So a run that takes the evaluator's numbers is a run of A2. -/
theorem VExpr.eval_sound {m : Mem} :
    ∀ {e : VExpr} {n : Nat}, e.eval m = some (.ok n) → Eval m e.erase n
  | .tlit t c, n, h => by
    simp only [VExpr.eval] at h; split at h <;> cases h; exact .lit
  | .tvar t x, n, h => by
    simp only [VExpr.eval, Option.map_eq_some_iff] at h
    obtain ⟨k, hk, he⟩ := h; cases he
    unfold readInt at hk; split at hk
    · rename_i k' hx; split at hk <;> cases hk; exact .var hx
    · cases hk
  | .k t c, n, h => .any
  | .vany t x, n, h => .any
  | .lit c, n, h => by simp only [VExpr.eval, Option.some.injEq, Except.ok.injEq] at h; subst h; exact .lit
  | .var x, n, h => by
    simp only [VExpr.eval, Option.map_eq_some_iff] at h
    obtain ⟨k, hk, he⟩ := h; cases he
    unfold readNat at hk; split at hk
    · rename_i k' hx; cases hk; exact .var hx
    · cases hk
  | .add a b, n, h => by
    simp only [VExpr.eval] at h
    unfold op2N at h
    split at h <;> try cases h
    rename_i p q ha hb
    exact .add (VExpr.eval_sound ha) (VExpr.eval_sound hb)
  | .lt a b, n, h => by
    simp only [VExpr.eval] at h
    unfold op2N at h
    split at h <;> try cases h
    rename_i p q ha hb
    exact .lt (VExpr.eval_sound ha) (VExpr.eval_sound hb)
  | .dec a, n, h => by
    simp only [VExpr.eval] at h
    split at h <;> try cases h
    rename_i p ha
    exact .dec (VExpr.eval_sound ha)
  | .any, n, h => by simp [VExpr.eval] at h
  | .bin op t a b, n, h => by
    simp only [VExpr.eval] at h
    split at h <;> try cases h
    rename_i p q ha hb
    exact eval_comp (Eval.add (Eval.add Eval.lit (VExpr.eval_sound ha)) (VExpr.eval_sound hb)) n
  | .un op t a, n, h => by
    simp only [VExpr.eval] at h
    split at h <;> try cases h
    rename_i p ha
    exact eval_comp (Eval.add Eval.lit (VExpr.eval_sound ha)) _
  | .len x, n, h => by
    simp only [VExpr.eval] at h
    split at h
    · rename_i k hk; split at h <;> cases h
      obtain ⟨t, c, d, es, hv, hl⟩ := vecLen_sound hk
      rw [← hl]; exact .len hv
    · cases h
  | .slen x, n, h => by
    simp only [VExpr.eval] at h
    split at h
    · rename_i k hk; split at h <;> cases h
      unfold sliceLen at hk; split at hk
      · cases hk; rename_i hx; exact .slen hx
      · cases hk
    · cases h
  | .isl x, n, h => by
    simp only [VExpr.eval, Option.map_eq_some_iff] at h
    obtain ⟨k, hk, he⟩ := h; cases he
    unfold tagOf at hk; split at hk
    · cases hk; rename_i hx; exact .isl hx
    · cases hk; rename_i hx; exact .isr hx
    · cases hk

/-- An expression with no checked operator does not panic. -/
theorem VExpr.eval_no_panic {m : Mem} :
    ∀ {e : VExpr} {p : Panic}, e.checks = false → e.eval m ≠ some (.error p)
  | .tlit t c, p, _, h => by simp only [VExpr.eval] at h; split at h <;> cases h
  | .tvar t x, p, _, h => by simp [VExpr.eval] at h
  | .k t c, p, _, h => by simp only [VExpr.eval] at h; split at h <;> cases h
  | .vany t x, p, _, h => by simp [VExpr.eval] at h
  | .lit c, p, _, h => by simp [VExpr.eval] at h
  | .var x, p, _, h => by simp [VExpr.eval] at h
  | .any, p, _, h => by simp [VExpr.eval] at h
  | .add a b, p, hc, h => by
    simp only [VExpr.checks, Bool.or_eq_false_iff] at hc
    simp only [VExpr.eval] at h
    unfold op2N at h
    split at h
    · rename_i ha; exact VExpr.eval_no_panic hc.1 ha
    · rename_i hb; exact VExpr.eval_no_panic hc.2 hb
    · cases h
    · cases h
  | .lt a b, p, hc, h => by
    simp only [VExpr.checks, Bool.or_eq_false_iff] at hc
    simp only [VExpr.eval] at h
    unfold op2N at h
    split at h
    · rename_i ha; exact VExpr.eval_no_panic hc.1 ha
    · rename_i hb; exact VExpr.eval_no_panic hc.2 hb
    · cases h
    · cases h
  | .dec a, p, hc, h => by
    simp only [VExpr.checks] at hc
    simp only [VExpr.eval] at h
    split at h
    · rename_i ha; exact VExpr.eval_no_panic hc ha
    · cases h
    · cases h
  | .bin op t a b, p, hc, h => by
    simp only [VExpr.checks, Bool.or_eq_false_iff] at hc
    simp only [VExpr.eval] at h
    split at h
    · rename_i ha; exact VExpr.eval_no_panic hc.1.2 ha
    · rename_i hb; exact VExpr.eval_no_panic hc.2 hb
    · rename_i p' q' _ _
      obtain ⟨k, hk⟩ := BinOp.run_ok hc.1.1 t (BitVec.ofNat t.w p') (BitVec.ofNat t.w q')
      rw [hk] at h; cases h
    · cases h
  | .un op t a, p, hc, h => by
    simp only [VExpr.checks] at hc
    simp only [VExpr.eval] at h
    split at h
    · rename_i ha; exact VExpr.eval_no_panic hc ha
    · cases h
    · cases h
  | .len x, p, _, h => by
    simp only [VExpr.eval] at h; split at h
    · split at h <;> cases h
    · cases h
  | .slen x, p, _, h => by
    simp only [VExpr.eval] at h; split at h
    · split at h <;> cases h
    · cases h
  | .isl x, p, _, h => by simp [VExpr.eval] at h

/-- Renaming the variables an expression reads (a call places its callee's
    variables apart from its caller's, A2's `callRen`). -/
def VExpr.rename (ρ : Var → Var) : VExpr → VExpr
  | .tlit t n => .tlit t n
  | .tvar t x => .tvar t (ρ x)
  | .k t n => .k t n
  | .vany t x => .vany t (ρ x)
  | .lit n => .lit n
  | .var x => .var (ρ x)
  | .add a b => .add (a.rename ρ) (b.rename ρ)
  | .lt a b => .lt (a.rename ρ) (b.rename ρ)
  | .dec a => .dec (a.rename ρ)
  | .any => .any
  | .bin op t a b => .bin op t (a.rename ρ) (b.rename ρ)
  | .un op t a => .un op t (a.rename ρ)
  | .len x => .len (ρ x)
  | .slen x => .slen (ρ x)
  | .isl x => .isl (ρ x)

theorem VExpr.erase_rename (ρ : Var → Var) : ∀ e : VExpr, (e.rename ρ).erase = e.erase.rename ρ
  | .tlit _ _ => rfl
  | .tvar _ _ => rfl
  | .k _ _ => rfl
  | .vany _ _ => rfl
  | .lit _ => rfl
  | .var _ => rfl
  | .any => rfl
  | .add a b => by simp only [VExpr.rename, VExpr.erase, Expr.rename, VExpr.erase_rename ρ a, VExpr.erase_rename ρ b]
  | .lt a b => by simp only [VExpr.rename, VExpr.erase, Expr.rename, VExpr.erase_rename ρ a, VExpr.erase_rename ρ b]
  | .dec a => by simp only [VExpr.rename, VExpr.erase, Expr.rename, VExpr.erase_rename ρ a]
  | .bin _ _ a b => by
    simp only [VExpr.rename, VExpr.erase, Expr.rename, VExpr.erase_rename ρ a, VExpr.erase_rename ρ b]
  | .un _ _ a => by simp only [VExpr.rename, VExpr.erase, Expr.rename, VExpr.erase_rename ρ a]
  | .len _ => rfl
  | .slen _ => rfl
  | .isl _ => rfl

theorem VExpr.checks_rename (ρ : Var → Var) : ∀ e : VExpr, (e.rename ρ).checks = e.checks
  | .tlit _ _ => rfl
  | .tvar _ _ => rfl
  | .k _ _ => rfl
  | .vany _ _ => rfl
  | .lit _ => rfl
  | .var _ => rfl
  | .any => rfl
  | .add a b => by simp only [VExpr.rename, VExpr.checks, VExpr.checks_rename ρ a, VExpr.checks_rename ρ b]
  | .lt a b => by simp only [VExpr.rename, VExpr.checks, VExpr.checks_rename ρ a, VExpr.checks_rename ρ b]
  | .dec a => by simp only [VExpr.rename, VExpr.checks, VExpr.checks_rename ρ a]
  | .bin _ _ a b => by simp only [VExpr.rename, VExpr.checks, VExpr.checks_rename ρ a, VExpr.checks_rename ρ b]
  | .un _ _ a => by simp only [VExpr.rename, VExpr.checks, VExpr.checks_rename ρ a]
  | .len _ => rfl
  | .slen _ => rfl
  | .isl _ => rfl

end F
