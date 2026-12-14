module

public import A2.Semantics
public import F.Expr
public import F.Rhs
public import F.Static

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
describes as they stand: F restates none of them (A2 changed once for F,
its vector and text rules, AGORA-1117, and its proofs were redone with
the same headline statements). An exit agrees too
(`F.Agrees`, `F.ExitRun`): A2 reaches the exit and the frames it leaves
end in the same store.

The erasure is the translator's (`F/Expr.lean`); one thing it adds is a
checked operator's panic point. A2's `Expr` cannot panic, so a statement
whose expression holds a checked operator (§6.1: a division, a remainder, a
shift) is erased with the point where the run may panic before it,
`.seq (.ite .any .panic .skip) …`: the model has the unwinding the binary
takes there (`F.guard`). The values core IR (`--emit-core=values`,
AGORA-1021) names the operator, so the translator puts the point before a
`div`, `rem`, `shl` or `shr`; the plain core IR names none, and its term
has no such point.

The fragment, this cut: integer bindings, assignments, `if`, `while`,
sequences, `panic`, and blocks, loops and exits (the translator's `break`,
`continue` and early `^`: an exit drops the bindings of the scopes it
leaves, as A2's `ExitAt` frames do), over the stores of a single thread with no shared
block (`NoBlk`; every store this fragment makes is one). A binding's value
is a number, a struct or an enum built from numbers, or a `Vec` of those
(`F/Rhs.lean`: built, read by field or by index, matched by value, popped;
a match on the other variant, a read past the end and a pop of an empty
`Vec` panic as A2's do), and the end of its scope frees what it owns
(`F.dropAlloc`, A2's `DropSlot`), on the way out of a panic or an exit too.
A call of a function of the program (`F.VProg`: A2's functions with their
bodies' values) unfolds as A2's does, into its parameters' scopes, the lend
of the caller's bindings and the result's frame (`F.callStmtV`, which erases
to A2's `callStmt`, `F.callStmtV_erase`), for `in`, `sink` and `inout`
parameters and a result that is not a destructor value. Not yet: an
index read or a view of a `Vec` through a borrow (`href`; its length is
read, `F.vecLen`), closures and trait objects, destructors,
`recover`, and threads; the evaluator is stuck there, never guessing.
-/

namespace F

open A2

/-- A statement of the value layer: A2's, with its expressions' values. -/
inductive VStmt where
  | skip
  | seq (a b : VStmt)
  | letv (x : Var) (r : VRhs) (body : VStmt)    -- `: x r` scoped over `body`
  | assign (x : Var) (r : VRhs)                  -- `= x r`
  | ite (c : VExpr) (a b : VStmt)
  | while (c : VExpr) (body : VStmt)
  | panic
  | push (x y : Var)                             -- `vec_push x y`: `y`'s value moves in
  | block (s : VStmt)                            -- a block an `exit 0` in `s` leaves
  | loop (s : VStmt)                             -- `s` again and again, left by an exit
  | exit (n : Nat)                               -- leave `n + 1` blocks (`break`, `continue`,
                                                 -- an early `^`)
  | letcall (x : Var) (f : Nat) (args : List Var) (body : VStmt)
                                                 -- `: x ( f args… )` scoped over `body`
  -- run time, as A2's: a call unfolds into them (`F.callStmtV`)
  | scope (x : Var) (s : VStmt)                  -- `x` is bound
  | rbind (p : Var) (s : VStmt)                  -- `in` parameter `p` is bound
  | frozen (z io : List Var) (s : VStmt)         -- the caller's bindings `z` are lent out, `io` its inout arguments
  -- what the program prints (a call of the runtime's printers: an event,
  -- which touches no memory; `F.runO` records it, F/Out.lean)
  | out (e : VExpr) (nl : Bool)                  -- a number, in decimal (`nurl_print_int`, `…ln…`)
  | text (bs : List Nat)                         -- bytes (`nurl_print` of a literal)
  -- the same events written by the translator (AGORA-1111): the print, then
  -- `s`, the translation of the call's reads; they erase to `s`'s erasure
  | outs (e : VExpr) (nl : Bool) (s : VStmt)
  | texts (bs : List Nat) (s : VStmt)
  -- AGORA-1117: the bytes of the string `y` holds (`nurl_print y`, a
  -- newline after them for `…ln`), then `s`
  | outv (y : Var) (nl : Bool) (s : VStmt)
deriving DecidableEq, Repr

/-- The point where a checked operator may panic, before the statement that
    computes it: a run either panics there or goes on. -/
def guard (c : Bool) (s : Stmt) : Stmt :=
  if c then .seq (.ite .any .panic .skip) s else s

/-- **The erasure** of a statement: A2's statement, the ownership proof's. -/
def VStmt.erase : VStmt → Stmt
  | .skip => .skip
  | .seq a b => .seq a.erase b.erase
  | .letv x r b => guard r.checks (.letv x r.erase b.erase)
  | .assign x r => guard r.checks (.assign x r.erase)
  | .ite c a b => .ite c.erase a.erase b.erase
  | .while c b => .while c.erase b.erase
  | .panic => .panic
  | .push x y => .push x y
  | .block s => .block s.erase
  | .loop s => .loop s.erase
  | .exit n => .exit n
  | .letcall x f args b => .letcall x f args b.erase
  | .scope x s => .scope x s.erase
  | .rbind p s => .rbind p s.erase
  | .frozen z io s => .frozen z io s.erase
  | .out _ _ => .skip
  | .text _ => .skip
  | .outs _ _ s => s.erase
  | .texts _ s => s.erase
  | .outv _ _ s => s.erase

/-- Renaming a statement's variables, as A2's `Stmt.rename`. -/
def VStmt.rename (ρ : Var → Var) : VStmt → VStmt
  | .skip => .skip
  | .seq a b => .seq (a.rename ρ) (b.rename ρ)
  | .letv x r b => .letv (ρ x) (r.rename ρ) (b.rename ρ)
  | .assign x r => .assign (ρ x) (r.rename ρ)
  | .ite c a b => .ite (c.rename ρ) (a.rename ρ) (b.rename ρ)
  | .while c b => .while (c.rename ρ) (b.rename ρ)
  | .panic => .panic
  | .push x y => .push (ρ x) (ρ y)
  | .block s => .block (s.rename ρ)
  | .loop s => .loop (s.rename ρ)
  | .exit n => .exit n
  | .letcall x f args b => .letcall (ρ x) f (args.map ρ) (b.rename ρ)
  | .scope x s => .scope (ρ x) (s.rename ρ)
  | .rbind p s => .rbind (ρ p) (s.rename ρ)
  | .frozen z io s => .frozen (z.map ρ) (io.map ρ) (s.rename ρ)
  | .out e nl => .out (e.rename ρ) nl
  | .text bs => .text bs
  | .outs e nl s => .outs (e.rename ρ) nl (s.rename ρ)
  | .texts bs s => .texts bs (s.rename ρ)
  | .outv y nl s => .outv (ρ y) nl (s.rename ρ)

theorem guard_rename (ρ : Var → Var) (c : Bool) (s : Stmt) :
    (guard c s).rename ρ = guard c (s.rename ρ) := by
  unfold guard; split <;> simp [Stmt.rename, Expr.rename]

theorem VStmt.erase_rename (ρ : Var → Var) : ∀ s : VStmt, (s.rename ρ).erase = s.erase.rename ρ
  | .skip => rfl
  | .seq a b => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ a, VStmt.erase_rename ρ b]
  | .letv x r b => by
    simp [VStmt.rename, VStmt.erase, guard_rename, Stmt.rename, VRhs.erase_rename, VRhs.checks_rename,
      VStmt.erase_rename ρ b]
  | .assign x r => by
    simp [VStmt.rename, VStmt.erase, guard_rename, Stmt.rename, VRhs.erase_rename, VRhs.checks_rename]
  | .ite c a b => by
    simp [VStmt.rename, VStmt.erase, Stmt.rename, VExpr.erase_rename, VStmt.erase_rename ρ a,
      VStmt.erase_rename ρ b]
  | .while c b => by
    simp [VStmt.rename, VStmt.erase, Stmt.rename, VExpr.erase_rename, VStmt.erase_rename ρ b]
  | .panic => rfl
  | .push _ _ => rfl
  | .block s => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ s]
  | .loop s => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ s]
  | .exit _ => rfl
  | .letcall x f args b => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ b]
  | .scope x s => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ s]
  | .rbind p s => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ s]
  | .frozen z io s => by simp [VStmt.rename, VStmt.erase, Stmt.rename, VStmt.erase_rename ρ s]
  | .out _ _ => rfl
  | .text _ => rfl
  | .outs _ _ s => by simp [VStmt.rename, VStmt.erase, VStmt.erase_rename ρ s]
  | .texts _ s => by simp [VStmt.rename, VStmt.erase, VStmt.erase_rename ρ s]
  | .outv _ _ s => by simp [VStmt.rename, VStmt.erase, VStmt.erase_rename ρ s]

/-- A function of the value layer: A2's, with its body's values. -/
structure VFn where
  params   : List (PMode × Ty)
  resTy    : Ty
  resOwn   : Bool
  lends    : List (Nat × Kind)
  rholds   : List (Nat × Kind)
  outHolds : List (Nat × Nat × Kind)
  body     : VStmt
  nvars    : Nat

def VFn.erase (f : VFn) : Fn :=
  ⟨f.params, f.resTy, f.resOwn, f.lends, f.rholds, f.outHolds, f.body.erase, f.nvars, [], false⟩

abbrev VProg := List VFn

def VProg.erase (VP : VProg) : Prog := VP.map VFn.erase

/-- A2's `wrapParams`: the callee's body inside its parameters' scopes. -/
def wrapParamsV : List (PMode × Ty) → Nat → Nat → VStmt → VStmt
  | [], _, _, s => s
  | (.inp, _) :: ps, base, i, s => .rbind (base + i) (wrapParamsV ps base (i + 1) s)
  | (.sink, _) :: ps, base, i, s => .scope (base + i) (wrapParamsV ps base (i + 1) s)
  | (.inout _, _) :: ps, base, i, s => wrapParamsV ps base (i + 1) s

theorem wrapParamsV_erase : ∀ (ps : List (PMode × Ty)) (base i : Nat) (s : VStmt),
    (wrapParamsV ps base i s).erase = wrapParams ps base i s.erase
  | [], _, _, _ => rfl
  | (.inp, _) :: ps, base, i, s => by
    simp [wrapParamsV, wrapParams, VStmt.erase, wrapParamsV_erase ps base (i + 1) s]
  | (.sink, _) :: ps, base, i, s => by
    simp [wrapParamsV, wrapParams, VStmt.erase, wrapParamsV_erase ps base (i + 1) s]
  | (.inout _, _) :: ps, base, i, s => by
    simp [wrapParamsV, wrapParams, wrapParamsV_erase ps base (i + 1) s]

/-- A2's `callStmt`, for a callee whose result is not a destructor value
    (its result frame is a plain scope, `resFrame`): `x` bound for `k`, after
    the call's inside. -/
def callStmtV (fn : VFn) (args : List Var) (base : Nat) (x : Var) (k : VStmt) : VStmt :=
  let n := fn.params.length
  let r := base + n
  let ρ := callRen fn.params args base
  let z := (List.range base).filter (fun v => !(inoutArgs fn.params args).contains v)
  .scope x (.seq (.scope r (.seq (.frozen z (inoutArgs fn.params args) (wrapParamsV fn.params base 0 (fn.body.rename ρ)))
    (.assign x (.var r)))) k)

theorem callStmtV_erase (fn : VFn) (args : List Var) (base : Nat) (x : Var) (k : VStmt)
    (hr : fn.resOwn = false ∨ fn.resTy.dhead = none) :
    (callStmtV fn args base x k).erase = callStmt fn.erase args base x k.erase := by
  have hf : resFrame fn.erase (base + fn.params.length) =
      Stmt.scope (base + fn.params.length) := by
    funext s
    unfold resFrame
    rcases hr with h | h <;> simp [VFn.erase, h]
  simp only [callStmtV, callStmt, callIn, VStmt.erase, wrapParamsV_erase, VStmt.erase_rename]
  simp only [VFn.erase] at hf ⊢
  rw [hf]
  rfl

/-- What a run ends with. -/
inductive Outcome where
  | ok (m : Mem)
  | panic (m : Mem) (p : Panic)
  | exit (m : Mem) (n : Nat)   -- an exit leaving `n + 1` blocks, the scopes it left ended
  | fuel
  | stuck

/-- What dropping a binding's slot leaves allocated (`F.dropAlloc`), if
    the binding is there and holds a value of this cut. -/
def dropAt (m : Mem) (x : Var) : Option (Nat → Bool) :=
  match m.st x with
  | some sl => dropAlloc m.alloc sl
  | none => none

/-- The end of a scope of `x` around a run that ended with `o`: the binding
    goes, whichever way the run ended. -/
def closeScope (x : Var) : Outcome → Outcome
  | .ok m1 => match dropAt m1 x with
    | some a' => .ok (sweepS ({ m1 with alloc := a' }.remove x))
    | none => .stuck
  | .panic m1 p => match dropAt m1 x with
    | some a' => .panic ({ m1 with alloc := a' }.remove x) p
    | none => .stuck
  | .exit m1 n => match dropAt m1 x with
    | some a' => .exit (sweepS ({ m1 with alloc := a' }.remove x)) n
    | none => .stuck
  | o => o

/-- A block around a run that ended with `o`: an exit of it ends it; an
    exit of more blocks leaves one fewer. -/
def closeBlock : Outcome → Outcome
  | .exit m1 0 => .ok m1
  | .exit m1 (n + 1) => .exit m1 n
  | o => o

/-- The end of an `in` parameter's binding (A2's `rbindSkip`, `rbindP`): it
    owns nothing, and an exit does not cross a call. -/
def closeRbind (p : Var) : Outcome → Outcome
  | .ok m1 => match m1.st p with
    | some ⟨false, _⟩ => .ok (sweepS (m1.remove p))
    | _ => .stuck
  | .panic m1 q => match m1.st p with
    | some ⟨false, _⟩ => .panic (m1.remove p) q
    | _ => .stuck
  | .exit _ _ => .stuck
  | o => o

/-- The end of a lend of the caller's bindings: nothing changes. -/
def closeFrozen : Outcome → Outcome
  | .exit _ _ => .stuck
  | o => o

/-- Binding a call's parameters (A2's `BindParams`), computed. -/
def bindParams (m : Mem) : List (PMode × Ty) → List Var → Nat → Nat → Option Mem
  | [], [], _, _ => some m
  | (.inp, _) :: ps, a :: as, base, i =>
    match m.st a with
    | some sl => match lendSlot sl with
      | some v => bindParams (m.set (base + i) ⟨false, some v⟩) ps as base (i + 1)
      | none => none
    | none => none
  | (.sink, _) :: ps, a :: as, base, i =>
    match m.st a with
    | some ⟨true, some v⟩ =>
      bindParams ((m.set a ⟨true, none⟩).set (base + i) ⟨true, some v⟩) ps as base (i + 1)
    | _ => none
  | (.inout _, _) :: ps, _ :: as, base, i => bindParams m ps as base (i + 1)
  | _, _, _, _ => none

theorem bindParams_sound : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    bindParams m ps as base i = some m' → BindParams m ps as base i m' ∧ m'.blk = m.blk
  | m, m', [], [], base, i, h => by simp [bindParams] at h; subst h; exact ⟨.nil, rfl⟩
  | m, m', (.inp, _) :: ps, a :: as, base, i, h => by
    simp only [bindParams] at h
    split at h
    · rename_i sl ha
      split at h
      · rename_i v hv
        obtain ⟨hb, hbl⟩ := bindParams_sound h
        exact ⟨.inp ha hv hb, hbl⟩
      · cases h
    · cases h
  | m, m', (.sink, _) :: ps, a :: as, base, i, h => by
    simp only [bindParams] at h
    split at h
    · rename_i v ha
      obtain ⟨hb, hbl⟩ := bindParams_sound h
      exact ⟨.sink ha hb, hbl⟩
    · cases h
  | m, m', (.inout _, _) :: ps, a :: as, base, i, h => by
    simp only [bindParams] at h
    obtain ⟨hb, hbl⟩ := bindParams_sound h
    exact ⟨.inout hb, hbl⟩
  | m, m', [], _ :: _, _, _, h => by simp [bindParams] at h
  | m, m', _ :: _, [], _, _, h => by simp [bindParams] at h

/-- **The evaluator**. Every call spends one unit of fuel. -/
def run (VP : VProg) : Nat → Mem → VStmt → Outcome
  | 0, _, _ => .fuel
  | _ + 1, m, .skip => .ok m
  | _ + 1, m, .panic => .panic m .explicit
  | _ + 1, m, .exit n => .exit m n
  | _ + 1, m, .out e _ =>
    match e.eval m with
    | some (.ok _) => .ok m
    | _ => .stuck
  | _ + 1, m, .text _ => .ok m
  | k + 1, m, .outs e _ s =>
    match e.eval m with
    | some (.ok _) => run VP k m s
    | _ => .stuck
  | k + 1, m, .texts _ s => run VP k m s
  | k + 1, m, .outv y _ s =>
    match (TPart.str y).bytes m with
    | some _ => run VP k m s
    | none => .stuck
  | k + 1, m, .block s => closeBlock (run VP k m s)
  | k + 1, m, .loop s =>
    match run VP k m s with
    | .ok m1 => run VP k m1 (.loop s)
    | o => o
  | k + 1, m, .seq a b =>
    match run VP k m a with
    | .ok m1 => run VP k m1 b
    | o => o
  | k + 1, m, .letv x r b =>
    match m.st x, r.eval m with
    | none, some (.panic p) => .panic m p
    | none, some (.ok v o m1) =>
      if x < m1.nv then closeScope x (run VP k (sweepS (m1.set x ⟨o, some v⟩)) b) else .stuck
    | _, _ => .stuck
  | _ + 1, m, .assign x r =>
    match r.eval m with
    | some (.panic p) => .panic m p
    | some (.ok v o m1) =>
      if (m.st x).isSome then
        match dropAt m1 x with
        | some a' => .ok (sweepS ({ m1 with alloc := a' }.set x ⟨o, some v⟩))
        | none => .stuck
      else .stuck
    | none => .stuck
  | _ + 1, m, .push x y =>
    match takeVal m y with
    | some (v, m1) =>
      match ownVec m1 x with
      | some (t, c, d, es) => .ok (sweepS (m1.set x ⟨true, some (.node t c d (es ++ [v]))⟩))
      | none => .stuck
    | none => .stuck
  | k + 1, m, .ite c a b =>
    if c.checks then .stuck else
    match c.eval m with
    | some (.ok n) => if n = 0 then run VP k m b else run VP k m a
    | _ => .stuck
  | k + 1, m, .while c b =>
    if c.checks then .stuck else
    match c.eval m with
    | some (.ok 0) => .ok m
    | some (.ok _) =>
      match run VP k m b with
      | .ok m1 => run VP k m1 (.while c b)
      | o => o
    | _ => .stuck
  | k + 1, m, .letcall x f args b =>
    match VP[f]? with
    | some fn =>
      if (m.st x).isNone && (!fn.resOwn || fn.resTy.dhead.isNone) && decide (x < m.nv) &&
          decide (fn.params.length < fn.nvars) then
        match bindParams m fn.params args m.nv 0 with
        | some m' =>
          run VP k (sweepS { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
                       with nv := m.nv + fn.nvars })
            (callStmtV fn args m.nv x b)
        | none => .stuck
      else .stuck
    | none => .stuck
  | k + 1, m, .scope x s => closeScope x (run VP k m s)
  | k + 1, m, .rbind p s => closeRbind p (run VP k m s)
  | k + 1, m, .frozen _ _ s => closeFrozen (run VP k m s)

/-! ### Runs of A2 over the stores of this cut

The stores a run of this cut passes through hold no block but literals'
static texts (`F.SInv`), and each is swept: every block in it is reached
(`F.Good`). A2 sweeps after every step (`A2.Steps`); on these stores its
sweep is `F.sweepS` (`F.sweepS_eq_sweepD`), and a step that leaves a swept
store as it was needs none (`F.sweepS_idem`). -/

/-- A store of this cut that the sweep leaves as it is. -/
def Good (m : Mem) : Prop := SInv m ∧ sweepS m = m

theorem SInv.set {m : Mem} (h : SInv m) {x : Var} (hx : x < m.nv) (sl : Slot) : SInv (m.set x sl) := by
  refine { blk := h.blk, nid := h.nid, nv := fun z hz => ?_ }
  have hz' : m.nv ≤ z := hz
  have : z ≠ x := fun hc => by subst hc; exact absurd hx (Nat.not_lt.mpr hz')
  simp [Mem.set, upd, this, h.nv z hz']

theorem SInv.remove {m : Mem} (h : SInv m) (x : Var) : SInv (m.remove x) where
  blk := h.blk
  nid := h.nid
  nv z hz := by
    simp only [Mem.remove, upd]; split
    · rfl
    · exact h.nv z hz

theorem SInv.alloc {m : Mem} (h : SInv m) (a : Nat → Bool) : SInv { m with alloc := a } where
  blk := h.blk
  nid := h.nid
  nv := h.nv

/-- A binding below `nv` is one of this cut's stores' (`SInv.nv`). -/
theorem SInv.lt_of_some {m : Mem} (h : SInv m) {x : Var} {sl : Slot} (hx : m.st x = some sl) : x < m.nv :=
  Nat.lt_of_not_le fun hc => by rw [h.nv x hc] at hx; cases hx

theorem Good.swept {m : Mem} (h : SInv m) : Good (sweepS m) := ⟨h.sweepS, sweepS_idem h⟩

/-- Runs whose every store is one of this cut: each is a run of `A2.Steps`
    (`NRun.steps`), whose sweep after a step is `sweepS`, and whose
    marking finds no orphan. A panic ends in the store its step left; A2's
    sweep of it is `sweepS` of it. -/
inductive NRun (P : Prog) : Mem → Stmt → Res → Prop
  | refl {m : Mem} {s : Stmt} : NRun P m s (.ok m s)
  | step {m m' : Mem} {s s' : Stmt} {r : Res} :
      Step P m s (.ok m' s') → SInv m' → NRun P (sweepS m') s' r → NRun P m s r
  | panic {m m' : Mem} {s : Stmt} : Step P m s (.panic m') → SInv m' → NRun P m s (.panic m')

/-- A2's result of a run that ends as `r`: a panic's store swept. -/
def resSwept : Res → Res
  | .ok m s => .ok m s
  | .panic m => .panic (sweepS m)

theorem NRun.steps {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : NRun P m s r) : Steps P m s (resSwept r) := by
  induction h with
  | refl => exact .refl
  | step hs hb _ ih =>
    exact Steps.step hs (by rw [sweepS_eq_sweepD hb]; exact .done hb.sweepS.noOrphan) ih
  | panic hs hb =>
    have := Steps.panic hs
    rwa [sweepS_eq_sweep hb] at this

theorem NRun.trans {P : Prog} {m m1 : Mem} {s s1 : Stmt} {r : Res} (h1 : NRun P m s (.ok m1 s1))
    (h2 : NRun P m1 s1 r) : NRun P m s r := by
  generalize hr : Res.ok m1 s1 = r1 at h1
  induction h1 with
  | refl => cases hr; exact h2
  | step hs hb _ ih => exact .step hs hb (ih hr)
  | panic => cases hr

/-- A step whose store the sweep then makes the next. -/
theorem NRun.single {P : Prog} {m m' : Mem} {s s' : Stmt} (hs : Step P m s (.ok m' s'))
    (hb : SInv m') : NRun P m s (.ok (sweepS m') s') := .step hs hb .refl

/-- A step that leaves a swept store as it was. -/
theorem NRun.single0 {P : Prog} {m : Mem} {s s' : Stmt} (hs : Step P m s (.ok m s'))
    (hg : Good m) : NRun P m s (.ok m s') := by
  have := NRun.single hs hg.1
  rwa [hg.2] at this

theorem NRun.good {P : Prog} {m m' : Mem} {s s' : Stmt} (h : NRun P m s (.ok m' s')) (hb : Good m) :
    Good m' := by
  generalize hr : Res.ok m' s' = r at h
  induction h with
  | refl => cases hr; exact hb
  | step _ hb' _ ih => exact ih (Good.swept hb') hr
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
theorem NRun.scopeP {P : Prog} {m m' : Mem} {s : Stmt} {x : Var} {sl : Slot} {a' : Nat → Bool}
    (h : NRun P m s (.panic m')) (hx : m'.st x = some sl) (hd : DropSlot m'.alloc sl a') :
    NRun P m (.scope x s) (.panic ({ m' with alloc := a' }.remove x)) := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step hs hb _ ih => exact .step (Step.scopeIn hs) hb (ih hr)
  | panic hs hb =>
    cases hr
    exact .panic (Step.scopeP hs hx hd) ((hb.alloc a').remove x)

/-! ### Agreement: the evaluator's runs are A2's -/

theorem dropAt_sound {m : Mem} {x : Var} {a' : Nat → Bool} (h : dropAt m x = some a') :
    ∃ sl, m.st x = some sl ∧ DropSlot m.alloc sl a' := by
  unfold dropAt at h
  split at h
  · rename_i sl hx; exact ⟨sl, hx, dropAlloc_sound h⟩
  · cases h

/-- A run that takes an exit leaving `n + 1` blocks: it reaches a statement
    at whose head the exit is (`ExitAt`), and the frames of the scopes it
    leaves (`e`), run when the block it ends takes it, end in `m'`. -/
def ExitRun (P : Prog) (m : Mem) (s : Stmt) (m' : Mem) (n : Nat) : Prop :=
  ∃ m1 s1 e, NRun P m s (.ok m1 s1) ∧ ExitAt s1 n e ∧ NRun P m1 e (.ok m' .skip)

/-- **What agreeing with A2 means** for each way a run of the evaluator may
    end: A2 runs the statement to the same store, the same panic, or the
    same exit. Running out of fuel, or being stuck, claims nothing. -/
def Agrees (P : Prog) (m : Mem) (s : Stmt) : Outcome → Prop
  | .ok m' => NRun P m s (.ok m' .skip)
  | .panic m' _ => NRun P m s (.panic m')
  | .exit m' n => ExitRun P m s m' n
  | .fuel => True
  | .stuck => True

/-- The stores an agreeing run ends in are of this cut: swept, but a
    panic's, which A2 sweeps when the run ends (`NRun.steps`). -/
def Outcome.Inv : Outcome → Prop
  | .ok m' => Good m'
  | .panic m' _ => SInv m'
  | .exit m' _ => Good m'
  | _ => True

theorem NRun.sinvP {P : Prog} {m m' : Mem} {s : Stmt} (h : NRun P m s (.panic m')) : SInv m' := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step _ _ _ ih => exact ih hr
  | panic _ hb => cases hr; exact hb

theorem Agrees.inv {P : Prog} {m : Mem} {s : Stmt} {o : Outcome} (h : Agrees P m s o) (hg : Good m) :
    o.Inv := by
  cases o with
  | ok => exact NRun.good h hg
  | panic => exact NRun.sinvP h
  | exit => obtain ⟨_, _, _, h1, _, h2⟩ := h; exact NRun.good h2 (NRun.good h1 hg)
  | fuel => trivial
  | stuck => trivial

/-- A run that begins with steps agrees as its rest does. -/
theorem Agrees.pre {P : Prog} {m m1 : Mem} {s s1 : Stmt} {o : Outcome} (h1 : NRun P m s (.ok m1 s1))
    (h : Agrees P m1 s1 o) : Agrees P m s o := by
  cases o with
  | ok => exact h1.trans h
  | panic => exact h1.trans h
  | exit => obtain ⟨m2, s2, e, h2, hx, he⟩ := h; exact ⟨m2, s2, e, h1.trans h2, hx, he⟩
  | fuel => trivial
  | stuck => trivial

/-- A sequence whose first statement ends otherwise than normally ends so
    too. -/
theorem Agrees.seq {P : Prog} {m : Mem} {a : Stmt} (b : Stmt) {o : Outcome} (h : Agrees P m a o)
    (hok : ∀ m', o ≠ .ok m') : Agrees P m (.seq a b) o := by
  cases o with
  | ok m' => exact absurd rfl (hok m')
  | panic => exact NRun.seqP b h
  | exit => obtain ⟨m1, s1, e, h1, hx, he⟩ := h; exact ⟨m1, .seq s1 b, e, NRun.seq b h1, .seq hx, he⟩
  | fuel => trivial
  | stuck => trivial

theorem NRun.block {P : Prog} {m m' : Mem} {s s' : Stmt} (h : NRun P m s (.ok m' s')) :
    NRun P m (.block s) (.ok m' (.block s')) :=
  NRun.liftOk (C := .block) Step.blockIn h

/-- A block around a run that agrees, agrees as `closeBlock` says. -/
theorem Agrees.block {P : Prog} {m : Mem} {s : Stmt} {o : Outcome} (h : Agrees P m s o) (hg : Good m) :
    Agrees P m (.block s) (closeBlock o) := by
  cases o with
  | ok m' => exact (NRun.block h).trans (.single0 Step.blockSkip (NRun.good h hg))
  | panic => exact NRun.liftP (C := .block) Step.blockIn Step.blockP h
  | exit m' n =>
    obtain ⟨m1, s1, e, h1, hx, he⟩ := h
    have hg1 := h1.good hg
    cases n with
    | zero => exact h1.block.trans (.step (Step.blockExit hx) hg1.1 (by rw [hg1.2]; exact he))
    | succ n => exact ⟨m1, .block s1, e, h1.block, .block hx, he⟩
  | fuel => trivial
  | stuck => trivial

/-- A scope of `x` around a run that agrees, agrees as `closeScope` says:
    the end of the scope, the unwinding through it, and an exit through it
    each drop the binding. -/
theorem Agrees.scope {P : Prog} {m : Mem} {s : Stmt} (x : Var) {o : Outcome} (h : Agrees P m s o)
    (hg : Good m) : Agrees P m (.scope x s) (closeScope x o) := by
  cases o with
  | ok m1 =>
    simp only [closeScope]
    cases hd : dropAt m1 x with
    | none => trivial
    | some a' =>
      obtain ⟨sl, hsl, hd'⟩ := dropAt_sound hd
      have hb1 := (NRun.good h hg).1
      exact (NRun.scope x h).trans (.single (Step.scopeSkip hsl hd') ((hb1.alloc a').remove x))
  | panic m1 p =>
    simp only [closeScope]
    cases hd : dropAt m1 x with
    | none => trivial
    | some a' =>
      obtain ⟨sl, hsl, hd'⟩ := dropAt_sound hd
      exact NRun.scopeP h hsl hd'
  | exit m1 n =>
    simp only [closeScope]
    cases hd : dropAt m1 x with
    | none => trivial
    | some a' =>
      obtain ⟨sl, hsl, hd'⟩ := dropAt_sound hd
      obtain ⟨m2, s2, e, h2, hx, he⟩ := h
      have hb1 := (NRun.good he (NRun.good h2 hg)).1
      exact ⟨m2, .scope x s2, .scope x e, NRun.scope x h2, .scope hx,
        (NRun.scope x he).trans (.single (Step.scopeSkip hsl hd') ((hb1.alloc a').remove x))⟩
  | fuel => trivial
  | stuck => trivial

/-- An `in` parameter's binding around a run that agrees, agrees as
    `closeRbind` says. -/
theorem Agrees.rbind {P : Prog} {m : Mem} {s : Stmt} (p : Var) {o : Outcome} (h : Agrees P m s o)
    (hg : Good m) : Agrees P m (.rbind p s) (closeRbind p o) := by
  cases o with
  | ok m1 =>
    simp only [closeRbind]
    split
    · rename_i w hp
      have hb1 := (NRun.good h hg).1
      exact (NRun.liftOk (C := .rbind p) Step.rbindIn h).trans (.single (Step.rbindSkip hp) (hb1.remove p))
    · trivial
  | panic m1 q =>
    simp only [closeRbind]
    split
    · rename_i w hp
      change NRun P m s (.panic m1) at h
      clear hg
      generalize hr : Res.panic m1 = r at h
      induction h with
      | refl => cases hr
      | step hs hb _ ih => exact .step (Step.rbindIn hs) hb (ih hr)
      | panic hs hb => cases hr; exact .panic (Step.rbindP hs hp) (hb.remove p)
    · trivial
  | exit => trivial
  | fuel => trivial
  | stuck => trivial

/-- A lend of the caller's bindings around a run that agrees, agrees as
    `closeFrozen` says. -/
theorem Agrees.frozen {P : Prog} {m : Mem} {s : Stmt} (z io : List Var) {o : Outcome} (h : Agrees P m s o)
    (hg : Good m) : Agrees P m (.frozen z io s) (closeFrozen o) := by
  cases o with
  | ok m1 =>
    exact (NRun.liftOk (C := .frozen z io) Step.frozenIn h).trans (.single0 Step.frozenSkip (NRun.good h hg))
  | panic m1 q => exact NRun.liftP (C := .frozen z io) Step.frozenIn Step.frozenP h
  | exit => trivial
  | fuel => trivial
  | stuck => trivial

/-- The panic point a guard puts before a statement: a run that does not
    panic there runs the statement. -/
theorem guard_pre {P : Prog} {m : Mem} {s : Stmt} (c : Bool) (hg : Good m) :
    NRun P m (guard c s) (.ok m s) := by
  unfold guard; split
  · exact .step (Step.seqL (Step.iteF (Eval.any (n := 0)))) hg.1 (by rw [hg.2]; exact .single0 Step.seqSkip hg)
  · exact .refl

/-- ... and a run that panics there ends with the store it had. -/
theorem guard_panic {P : Prog} {m : Mem} {s : Stmt} {c : Bool} (he : c = true) (hg : Good m) :
    NRun P m (guard c s) (.panic m) := by
  simp only [guard, he, ite_true]
  exact .step (Step.seqL (Step.iteT (Eval.any (n := 1)) (by decide))) hg.1
    (by rw [hg.2]; exact .panic (Step.seqP Step.panic) hg.1)

/-- An expression that panics holds a checked operator. -/
theorem checks_of_panic {m : Mem} {e : VExpr} {p : Panic} (h : e.eval m = some (.error p)) :
    e.checks = true := by
  cases hc : e.checks
  · exact absurd h (VExpr.eval_no_panic hc)
  · rfl

/-! ### The stores a step of the evaluator makes are of this cut -/

theorem SInv.grow {m : Mem} (h : SInv m) (a : Nat → Bool) (j : Nat) :
    SInv { m with alloc := a, nid := m.nid + j } where
  blk := h.blk
  nid k hk := h.nid k (by simp at hk; omega)
  nv := h.nv

theorem SInv.slit {m : Mem} (h : SInv m) (bs : List Nat) : SInv (slitStore m bs) where
  blk k bl hk := by
    simp only [slitStore, upd] at hk
    split at hk
    · cases hk; exact ⟨rfl, _, _, bs, rfl⟩
    · exact h.blk _ _ hk
  nid k hk := by
    simp only [slitStore, upd] at hk ⊢
    rw [if_neg (by omega)]
    exact h.nid k (by omega)
  nv := h.nv

theorem takeVal_inv {m m1 : Mem} {y : Var} {v : Val} (h : SInv m) (ht : takeVal m y = some (v, m1)) :
    SInv m1 ∧ m1.nv = m.nv := by
  unfold takeVal at ht
  split at ht
  · rename_i v' hy; split at ht
    · cases ht; exact ⟨h.set (h.lt_of_some hy) _, rfl⟩
    · cases ht
  · split at ht
    · cases ht; exact ⟨h, rfl⟩
    · cases ht
  · cases ht

theorem flatAt_some {m : Mem} {y : Var} {o : Bool} {v : Val} (hf : flatAt m y = some (o, v)) :
    ∃ sl, m.st y = some sl := by
  unfold flatAt at hf
  split at hf
  · exact ⟨_, by assumption⟩
  · cases hf

/-- **A right-hand side's store is of this cut** when the store it read is. -/
theorem VRhs.eval_inv {m m1 : Mem} {r : VRhs} {v : Val} {o : Bool} (h : SInv m)
    (he : r.eval m = some (.ok v o m1)) : SInv m1 ∧ m1.nv = m.nv := by
  cases r with
  | expr e =>
    simp only [VRhs.eval] at he; split at he
    · cases he; exact ⟨h, rfl⟩
    · cases he
    · cases he
  | var y =>
    simp only [VRhs.eval] at he; split at he
    · rename_i v' hy; split at he
      · cases he; exact ⟨h.set (h.lt_of_some hy) _, rfl⟩
      · cases he
    · split at he
      · cases he; exact ⟨h, rfl⟩
      · cases he
    · cases he
  | pair y z =>
    simp only [VRhs.eval] at he; split at he
    · rename_i v1 m2 h1; split at he
      · rename_i w m3 h2; cases he
        obtain ⟨i1, n1⟩ := takeVal_inv h h1
        obtain ⟨i2, n2⟩ := takeVal_inv i1 h2
        exact ⟨i2, n2.trans n1⟩
      · cases he
    · cases he
  | fst y => simp only [VRhs.eval] at he; split at he <;> first | (cases he; exact ⟨h, rfl⟩) | cases he
  | snd y => simp only [VRhs.eval] at he; split at he <;> first | (cases he; exact ⟨h, rfl⟩) | cases he
  | inl y b =>
    simp only [VRhs.eval] at he; split at he
    · rename_i v1 m2 h1; cases he; exact takeVal_inv h h1
    · cases he
  | inr a y =>
    simp only [VRhs.eval] at he; split at he
    · rename_i v1 m2 h1; cases he; exact takeVal_inv h h1
    · cases he
  | takel y =>
    simp only [VRhs.eval] at he; split at he
    · rename_i v1 hf; cases he
      obtain ⟨sl, hy⟩ := flatAt_some hf
      exact ⟨h.set (h.lt_of_some hy) _, rfl⟩
    · cases he
    · cases he
  | taker y =>
    simp only [VRhs.eval] at he; split at he
    · rename_i v1 hf; cases he
      obtain ⟨sl, hy⟩ := flatAt_some hf
      exact ⟨h.set (h.lt_of_some hy) _, rfl⟩
    · cases he
    · cases he
  | getl y => simp only [VRhs.eval] at he; split at he <;> first | (cases he; exact ⟨h, rfl⟩) | cases he
  | getr y => simp only [VRhs.eval] at he; split at he <;> first | (cases he; exact ⟨h, rfl⟩) | cases he
  | new t => simp only [VRhs.eval] at he; cases he; exact ⟨h.grow _ 2, rfl⟩
  | «at» y i =>
    simp only [VRhs.eval] at he; split at he
    · cases he
    · split at he
      · split at he
        · split at he
          · cases he; exact ⟨h, rfl⟩
          · cases he
        · cases he
      · cases he
    · cases he
  | pop y =>
    simp only [VRhs.eval] at he; split at he
    · rename_i t c d es hv
      obtain ⟨hy, -, -⟩ := ownVec_sound hv
      split at he
      · split at he
        · cases he; exact ⟨h.set (h.lt_of_some hy) _, rfl⟩
        · cases he
      · cases he
    · cases he
  | text ps =>
    simp only [VRhs.eval] at he; split at he
    · cases he; exact ⟨h.grow _ 2, rfl⟩
    · cases he
  | view y => simp only [VRhs.eval] at he; split at he <;> first | (cases he; exact ⟨h, rfl⟩) | cases he
  | slit bs =>
    simp only [VRhs.eval] at he; split at he
    · cases he; exact ⟨h.slit bs, rfl⟩
    · cases he

/-- What binding a call's parameters changes: no block, no fresh address
    or variable, and no binding outside the parameters' that was not there. -/
theorem bindParams_shape : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    bindParams m ps as base i = some m' →
    m'.blk = m.blk ∧ m'.nid = m.nid ∧ m'.nv = m.nv ∧
      ∀ z, m.st z = none → (z < base + i ∨ base + i + ps.length ≤ z) → m'.st z = none
  | m, m', [], [], base, i, h => by
    simp [bindParams] at h; subst h; exact ⟨rfl, rfl, rfl, fun _ hz _ => hz⟩
  | m, m', (.inp, _) :: ps, a :: as, base, i, h => by
    simp only [bindParams] at h
    split at h
    · split at h
      · obtain ⟨hb, hn, hv, hs⟩ := bindParams_shape h
        refine ⟨hb, hn, hv, fun z hz hr => hs z ?_ ?_⟩
        · have hne : z ≠ base + i := by rcases hr with hr | hr <;> (try simp only [List.length_cons] at hr) <;> (try dsimp only [Var] at *) <;> omega
          simp only [Mem.set, upd]; rw [if_neg hne]; exact hz
        · rcases hr with hr | hr
          · exact .inl (by dsimp only [Var] at *; omega)
          · exact .inr (by (try simp only [List.length_cons] at hr); dsimp only [Var] at *; omega)
      · cases h
    · cases h
  | m, m', (.sink, _) :: ps, a :: as, base, i, h => by
    simp only [bindParams] at h
    split at h
    · rename_i v ha
      obtain ⟨hb, hn, hv, hs⟩ := bindParams_shape h
      refine ⟨hb, hn, hv, fun z hz hr => hs z ?_ ?_⟩
      · have hza : z ≠ a := fun hc => by subst hc; rw [ha] at hz; cases hz
        have hne : z ≠ base + i := by rcases hr with hr | hr <;> (try simp only [List.length_cons] at hr) <;> (try dsimp only [Var] at *) <;> omega
        simp only [Mem.set, upd]; rw [if_neg hne, if_neg hza]; exact hz
      · rcases hr with hr | hr
        · exact .inl (by dsimp only [Var] at *; omega)
        · exact .inr (by (try simp only [List.length_cons] at hr); dsimp only [Var] at *; omega)
    · cases h
  | m, m', (.inout _, _) :: ps, a :: as, base, i, h => by
    simp only [bindParams] at h
    obtain ⟨hb, hn, hv, hs⟩ := bindParams_shape h
    refine ⟨hb, hn, hv, fun z hz hr => hs z hz ?_⟩
    rcases hr with hr | hr
    · exact .inl (by dsimp only [Var] at *; omega)
    · exact .inr (by (try simp only [List.length_cons] at hr); dsimp only [Var] at *; omega)
  | m, m', [], _ :: _, _, _, h => by simp [bindParams] at h
  | m, m', _ :: _, [], _, _, h => by simp [bindParams] at h

/-- The store a call starts its body in is of this cut. -/
theorem SInv.call {m m' : Mem} (h : SInv m) {fn : VFn} {args : List Var} {x : Var}
    (hb : bindParams m fn.params args m.nv 0 = some m') (hx : x < m.nv) (hn : fn.params.length < fn.nvars) :
    SInv { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
             with nv := m.nv + fn.nvars } := by
  obtain ⟨hbl, hnid, -, hs⟩ := bindParams_shape hb
  refine ⟨fun k bl hk => h.blk k bl (by simpa [Mem.set, hbl] using hk),
    fun k hk => by simp only [Mem.set] at hk ⊢; rw [hbl]; exact h.nid k (by rw [← hnid]; exact hk), ?_⟩
  intro z hz
  have hz' : m.nv + fn.nvars ≤ z := hz
  simp only [Mem.set, upd]
  have hzx : z ≠ x := fun hc => by subst hc; exact absurd hx (Nat.not_lt.mpr (by omega))
  rw [if_neg (by omega), if_neg hzx]
  exact hs z (h.nv z (by omega)) (.inr (by omega))

/-- **Agreement.** Every run the evaluator computes, from a swept store of
    this cut, agrees with A2's steps of the erased statement: the same
    store when it ends normally, the same panic and store when it panics,
    the same exit when it leaves blocks. -/
theorem run_agree (VP : VProg) : ∀ (k : Nat) (m : Mem) (s : VStmt), Good m →
    Agrees VP.erase m s.erase (run VP k m s)
  | 0, m, s, _ => trivial
  | k + 1, m, .skip, _ => .refl
  | k + 1, m, .panic, hg => .panic Step.panic hg.1
  | k + 1, m, .exit n, _ => ⟨m, .exit n, .skip, .refl, .exit, .refl⟩
  | k + 1, m, .out e nl, _ => by
    simp only [run, VStmt.erase]
    split
    · exact .refl
    · trivial
  | k + 1, m, .text _, _ => .refl
  | k + 1, m, .outs e nl s, hg => by
    simp only [run, VStmt.erase]
    split
    · exact run_agree VP k m s hg
    · trivial
  | k + 1, m, .texts _ s, hg => by
    simp only [run, VStmt.erase]
    exact run_agree VP k m s hg
  | k + 1, m, .outv y nl s, hg => by
    simp only [run, VStmt.erase]
    split
    · exact run_agree VP k m s hg
    · trivial
  | k + 1, m, .seq a b, hg => by
    have iha := run_agree VP k m a hg
    simp only [run, VStmt.erase]
    cases ha : run VP k m a with
    | ok m1 =>
      rw [ha] at iha
      have hg1 := NRun.good iha hg
      exact Agrees.pre ((NRun.seq b.erase iha).trans (.single0 Step.seqSkip hg1)) (run_agree VP k m1 b hg1)
    | panic m1 p => rw [ha] at iha; exact iha.seq _ (by simp)
    | exit m1 n => rw [ha] at iha; exact iha.seq _ (by simp)
    | fuel => trivial
    | stuck => trivial
  | k + 1, m, .block s, hg => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hg).block hg
  | k + 1, m, .loop s, hg => by
    have ihs := run_agree VP k m s hg
    simp only [run, VStmt.erase]
    have hl : NRun VP.erase m (.loop s.erase) (.ok m (.seq s.erase (.loop s.erase))) := .single0 Step.loop hg
    cases hs : run VP k m s with
    | ok m1 =>
      rw [hs] at ihs
      have hg1 := NRun.good ihs hg
      exact Agrees.pre (hl.trans ((NRun.seq _ ihs).trans (.single0 Step.seqSkip hg1)))
        (run_agree VP k m1 (.loop s) hg1)
    | panic m1 p => rw [hs] at ihs; exact Agrees.pre hl (ihs.seq _ (by simp))
    | exit m1 n => rw [hs] at ihs; exact Agrees.pre hl (ihs.seq _ (by simp))
    | fuel => trivial
    | stuck => trivial
  | k + 1, m, .letv x r b, hg => by
    simp only [run, VStmt.erase]
    cases hx : m.st x with
    | some _ => trivial
    | none =>
    cases he : r.eval m with
    | none => trivial
    | some rv =>
    cases rv with
    | panic p =>
      rcases VRhs.eval_panic he with hc | hE
      · exact guard_panic hc hg
      · exact (guard_pre r.checks hg).trans (.panic (Step.letvP hE) hg.1)
    | ok v o m1 =>
      simp only
      split
      · rename_i hlt
        obtain ⟨hE, _⟩ := VRhs.eval_sound he
        obtain ⟨hi1, -⟩ := VRhs.eval_inv hg.1 he
        have hi0 : SInv (m1.set x ⟨o, some v⟩) := hi1.set hlt _
        have hl : NRun VP.erase m (.letv x r.erase b.erase)
            (.ok (sweepS (m1.set x ⟨o, some v⟩)) (.scope x b.erase)) := .single (Step.letv hx hE) hi0
        exact Agrees.pre ((guard_pre r.checks hg).trans hl)
          ((run_agree VP k _ b (Good.swept hi0)).scope x (Good.swept hi0))
      · trivial
  | k + 1, m, .assign x r, hg => by
    simp only [run, VStmt.erase]
    cases he : r.eval m with
    | none => trivial
    | some rv =>
    cases rv with
    | panic p =>
      rcases VRhs.eval_panic he with hc | hE
      · exact guard_panic hc hg
      · exact (guard_pre r.checks hg).trans (.panic (Step.assignP hE) hg.1)
    | ok v o m1 =>
      obtain ⟨hE, _⟩ := VRhs.eval_sound he
      obtain ⟨hi1, hnv⟩ := VRhs.eval_inv hg.1 he
      by_cases hx : (m.st x).isSome = true
      · simp only [hx, ite_true]
        cases hd : dropAt m1 x with
        | none => trivial
        | some a' =>
          obtain ⟨sl, hsl, hd'⟩ := dropAt_sound hd
          have hs : Step VP.erase m (.assign x r.erase) (.ok ({ m1 with alloc := a' }.set x ⟨o, some v⟩) .skip) :=
            Step.assign hx hE hsl hd'
          have hlt : x < m.nv := by
            obtain ⟨sl', hsl'⟩ := Option.isSome_iff_exists.mp hx
            exact hg.1.lt_of_some hsl'
          exact (guard_pre r.checks hg).trans (.single hs ((hi1.alloc a').set (show x < m1.nv by rw [hnv]; exact hlt) _))
      · simp [hx, Agrees]
  | k + 1, m, .push x y, hg => by
    simp only [run, VStmt.erase]
    split
    · rename_i v m1 ht
      obtain ⟨hT, _, _⟩ := takeVal_sound ht
      obtain ⟨hi1, -⟩ := takeVal_inv hg.1 ht
      split
      · rename_i t c d es hv
        obtain ⟨hx, hc, hd⟩ := ownVec_sound hv
        exact NRun.single (Step.push hT hx hc hd) (hi1.set (hi1.lt_of_some hx) _)
      · trivial
    · trivial
  | k + 1, m, .ite c a b, hg => by
    simp only [run, VStmt.erase]
    by_cases hck : c.checks = true
    · simp [hck, Agrees]
    simp only [hck]
    cases hc : c.eval m with
    | none => trivial
    | some r =>
    cases r with
    | error _ => trivial
    | ok n =>
      by_cases hn : n = 0
      · subst hn
        simp only [ite_true]
        exact Agrees.pre (.single0 (Step.iteF (VExpr.eval_sound hc)) hg) (run_agree VP k m b hg)
      · simp only [hn, ite_false]
        exact Agrees.pre (.single0 (Step.iteT (VExpr.eval_sound hc) hn) hg) (run_agree VP k m a hg)
  | k + 1, m, .while c b, hg => by
    simp only [run, VStmt.erase]
    have hw : NRun VP.erase m (.while c.erase b.erase)
        (.ok m (.ite c.erase (.seq b.erase (.while c.erase b.erase)) .skip)) := .single0 Step.while hg
    by_cases hck : c.checks = true
    · simp [hck, Agrees]
    simp only [hck]
    cases hc : c.eval m with
    | none => trivial
    | some r =>
    cases r with
    | error _ => trivial
    | ok n =>
    cases n with
    | zero => exact hw.trans (.single0 (Step.iteF (VExpr.eval_sound hc)) hg)
    | succ n =>
      have hT : NRun VP.erase m (.ite c.erase (.seq b.erase (.while c.erase b.erase)) .skip)
          (.ok m (.seq b.erase (.while c.erase b.erase))) :=
        .single0 (Step.iteT (VExpr.eval_sound hc) (Nat.succ_ne_zero n)) hg
      have ihb := run_agree VP k m b hg
      simp only
      cases hr : run VP k m b with
      | ok m1 =>
        rw [hr] at ihb
        have hg1 := NRun.good ihb hg
        exact Agrees.pre (hw.trans (hT.trans ((NRun.seq _ ihb).trans (.single0 Step.seqSkip hg1))))
          (run_agree VP k m1 (.while c b) hg1)
      | panic m1 p => rw [hr] at ihb; exact Agrees.pre (hw.trans hT) (ihb.seq _ (by simp))
      | exit m1 n => rw [hr] at ihb; exact Agrees.pre (hw.trans hT) (ihb.seq _ (by simp))
      | fuel => trivial
      | stuck => trivial
  | k + 1, m, .scope x s, hg => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hg).scope x hg
  | k + 1, m, .rbind p s, hg => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hg).rbind p hg
  | k + 1, m, .frozen z io s, hg => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hg).frozen z io hg
  | k + 1, m, .letcall x f args b, hg => by
    simp only [run, VStmt.erase]
    split
    · rename_i fn hfn
      split
      · rename_i hc
        simp only [Bool.and_eq_true, Option.isNone_iff_eq_none, Bool.or_eq_true, Bool.not_eq_true',
          Option.isNone_iff_eq_none, decide_eq_true_eq] at hc
        obtain ⟨⟨⟨hx, hr⟩, hlt⟩, hnv⟩ := hc
        split
        · rename_i m' hbp
          obtain ⟨hB, -⟩ := bindParams_sound hbp
          have hP : VP.erase[f]? = some fn.erase := by simp [VProg.erase, hfn]
          have hs := Step.letcall (s := b.erase) hP hx hB
          have hi2 := SInv.call hg.1 hbp hlt hnv
          have ih := run_agree VP k _ (callStmtV fn args m.nv x b) (Good.swept hi2)
          have hr' : fn.resOwn = false ∨ fn.resTy.dhead = none := by
            rcases hr with h | h
            · left; simpa using h
            · right; simpa using h
          rw [callStmtV_erase fn args m.nv x b hr'] at ih
          exact Agrees.pre (.single hs hi2) ih
        · trivial
      · trivial
    · trivial

/-- **The evaluator agrees with A2** (normal end): a run it computes is a run
    of `A2.Steps` of the erased statement, to the same store. -/
theorem run_ok_steps {VP : VProg} {k : Nat} {m m' : Mem} {s : VStmt} (hg : Good m)
    (h : run VP k m s = .ok m') : Steps VP.erase m s.erase (.ok m' .skip) := by
  have := run_agree VP k m s hg
  rw [h] at this
  exact NRun.steps this

/-- **The evaluator agrees with A2** (panic): a panic it computes is a panic
    of `A2.Steps` of the erased statement, with the store A2's last sweep
    leaves of the one the unwinding ends in. -/
theorem run_panic_steps {VP : VProg} {k : Nat} {m m' : Mem} {s : VStmt} {p : Panic} (hg : Good m)
    (h : run VP k m s = .panic m' p) : Steps VP.erase m s.erase (.panic (sweepS m')) := by
  have := run_agree VP k m s hg
  rw [h] at this
  exact NRun.steps this

/-- A store with no block, and no binding at or above `nv`, is a swept one of
    this cut (the empty store a run starts from). -/
theorem Good.of_noBlk {m : Mem} (hb : ∀ k, m.blk k = none) (hv : ∀ x, m.nv ≤ x → m.st x = none) : Good m := by
  have hs : SInv m := { blk := fun k bl hk => (by rw [hb k] at hk; cases hk), nid := fun k _ => hb k, nv := hv }
  refine ⟨hs, ?_⟩
  unfold F.sweepS
  have : anyBlk m = false := by
    unfold anyBlk; rw [List.any_eq_false]; intro k _; simp [hb k]
  simp [this]

theorem Good.empty (nv : Nat) : Good (emptyMem nv) :=
  Good.of_noBlk (fun _ => rfl) (fun _ _ => rfl)

end F
