module

public import A2.Semantics
public import F.Expr
public import F.Rhs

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
    | some a' => .ok ({ m1 with alloc := a' }.remove x)
    | none => .stuck
  | .panic m1 p => match dropAt m1 x with
    | some a' => .panic ({ m1 with alloc := a' }.remove x) p
    | none => .stuck
  | .exit m1 n => match dropAt m1 x with
    | some a' => .exit ({ m1 with alloc := a' }.remove x) n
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
    | some ⟨false, _⟩ => .ok (m1.remove p)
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
    | none, some (.ok v o m1) => closeScope x (run VP k (m1.set x ⟨o, some v⟩) b)
    | _, _ => .stuck
  | _ + 1, m, .assign x r =>
    match r.eval m with
    | some (.panic p) => .panic m p
    | some (.ok v o m1) =>
      if (m.st x).isSome then
        match dropAt m1 x with
        | some a' => .ok ({ m1 with alloc := a' }.set x ⟨o, some v⟩)
        | none => .stuck
      else .stuck
    | none => .stuck
  | _ + 1, m, .push x y =>
    match takeVal m y with
    | some (v, m1) =>
      match ownVec m1 x with
      | some (t, c, d, es) => .ok (m1.set x ⟨true, some (.node t c d (es ++ [v]))⟩)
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
      if (m.st x).isNone && (!fn.resOwn || fn.resTy.dhead.isNone) then
        match bindParams m fn.params args m.nv 0 with
        | some m' =>
          run VP k { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
                       with nv := m.nv + fn.nvars }
            (callStmtV fn args m.nv x b)
        | none => .stuck
      else .stuck
    | none => .stuck
  | k + 1, m, .scope x s => closeScope x (run VP k m s)
  | k + 1, m, .rbind p s => closeRbind p (run VP k m s)
  | k + 1, m, .frozen _ _ s => closeFrozen (run VP k m s)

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
theorem NRun.scopeP {P : Prog} {m m' : Mem} {s : Stmt} {x : Var} {sl : Slot} {a' : Nat → Bool}
    (h : NRun P m s (.panic m')) (hx : m'.st x = some sl) (hd : DropSlot m'.alloc sl a') :
    NRun P m (.scope x s) (.panic ({ m' with alloc := a' }.remove x)) := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step hs hb _ ih => exact .step (Step.scopeIn hs) hb (ih hr)
  | panic hs hb =>
    cases hr
    exact .panic (Step.scopeP hs hx hd) (fun k => hb k)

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

/-- The stores an agreeing run ends in have no block. -/
def Outcome.NoBlk : Outcome → Prop
  | .ok m' => F.NoBlk m'
  | .panic m' _ => F.NoBlk m'
  | .exit m' _ => F.NoBlk m'
  | _ => True

theorem NRun.noBlkP {P : Prog} {m m' : Mem} {s : Stmt} (h : NRun P m s (.panic m')) : NoBlk m' := by
  generalize hr : Res.panic m' = r at h
  induction h with
  | refl => cases hr
  | step _ _ _ ih => exact ih hr
  | panic _ hb => cases hr; exact hb

theorem Agrees.noBlk {P : Prog} {m : Mem} {s : Stmt} {o : Outcome} (h : Agrees P m s o) (hb : NoBlk m) :
    o.NoBlk := by
  cases o with
  | ok => exact NRun.noBlk h hb
  | panic => exact NRun.noBlkP h
  | exit => obtain ⟨_, _, _, h1, _, h2⟩ := h; exact NRun.noBlk h2 (NRun.noBlk h1 hb)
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
theorem Agrees.block {P : Prog} {m : Mem} {s : Stmt} {o : Outcome} (h : Agrees P m s o) (hb : NoBlk m) :
    Agrees P m (.block s) (closeBlock o) := by
  cases o with
  | ok m' => exact (NRun.block h).trans (.single Step.blockSkip (NRun.noBlk h hb))
  | panic => exact NRun.liftP (C := .block) Step.blockIn Step.blockP h
  | exit m' n =>
    obtain ⟨m1, s1, e, h1, hx, he⟩ := h
    have hb1 := h1.noBlk hb
    cases n with
    | zero => exact h1.block.trans (.step (Step.blockExit hx) hb1 he)
    | succ n => exact ⟨m1, .block s1, e, h1.block, .block hx, he⟩
  | fuel => trivial
  | stuck => trivial

/-- A scope of `x` around a run that agrees, agrees as `closeScope` says:
    the end of the scope, the unwinding through it, and an exit through it
    each drop the binding. -/
theorem Agrees.scope {P : Prog} {m : Mem} {s : Stmt} (x : Var) {o : Outcome} (h : Agrees P m s o)
    (hb : NoBlk m) : Agrees P m (.scope x s) (closeScope x o) := by
  cases o with
  | ok m1 =>
    simp only [closeScope]
    cases hd : dropAt m1 x with
    | none => trivial
    | some a' =>
      obtain ⟨sl, hsl, hd'⟩ := dropAt_sound hd
      have hb1 := NRun.noBlk h hb
      exact (NRun.scope x h).trans (.single (Step.scopeSkip hsl hd') (fun k => hb1 k))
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
      have hb1 := NRun.noBlk he (NRun.noBlk h2 hb)
      exact ⟨m2, .scope x s2, .scope x e, NRun.scope x h2, .scope hx,
        (NRun.scope x he).trans (.single (Step.scopeSkip hsl hd') (fun k => hb1 k))⟩
  | fuel => trivial
  | stuck => trivial

theorem NRun.liftE {P : Prog} {C : Stmt → Stmt}
    (hC : ∀ {m m' : Mem} {s s' : Stmt}, Step P m s (.ok m' s') → Step P m (C s) (.ok m' (C s')))
    {m m' : Mem} {s s' : Stmt} (h : NRun P m s (.ok m' s')) : NRun P m (C s) (.ok m' (C s')) :=
  NRun.liftOk hC h

/-- An `in` parameter's binding around a run that agrees, agrees as
    `closeRbind` says. -/
theorem Agrees.rbind {P : Prog} {m : Mem} {s : Stmt} (p : Var) {o : Outcome} (h : Agrees P m s o)
    (hb : NoBlk m) : Agrees P m (.rbind p s) (closeRbind p o) := by
  cases o with
  | ok m1 =>
    simp only [closeRbind]
    split
    · rename_i w hp
      have hb1 : NoBlk m1 := NRun.noBlk h hb
      exact (NRun.liftOk (C := .rbind p) Step.rbindIn h).trans (.single (Step.rbindSkip hp) (hb1.remove p))
    · trivial
  | panic m1 q =>
    simp only [closeRbind]
    split
    · rename_i w hp
      change NRun P m s (.panic m1) at h
      clear hb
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
    (hb : NoBlk m) : Agrees P m (.frozen z io s) (closeFrozen o) := by
  cases o with
  | ok m1 =>
    have hb1 : NoBlk m1 := NRun.noBlk h hb
    exact (NRun.liftOk (C := .frozen z io) Step.frozenIn h).trans (.single Step.frozenSkip hb1)
  | panic m1 q => exact NRun.liftP (C := .frozen z io) Step.frozenIn Step.frozenP h
  | exit => trivial
  | fuel => trivial
  | stuck => trivial

/-- The panic point a guard puts before a statement: a run that does not
    panic there runs the statement. -/
theorem guard_pre {P : Prog} {m : Mem} {s : Stmt} (c : Bool) (hb : NoBlk m) :
    NRun P m (guard c s) (.ok m s) := by
  unfold guard; split
  · exact .step (Step.seqL (Step.iteF (Eval.any (n := 0)))) hb (.single Step.seqSkip hb)
  · exact .refl

/-- ... and a run that panics there ends with the store it had. -/
theorem guard_panic {P : Prog} {m : Mem} {s : Stmt} {c : Bool} (he : c = true) (hb : NoBlk m) :
    NRun P m (guard c s) (.panic m) := by
  simp only [guard, he, ite_true]
  exact .step (Step.seqL (Step.iteT (Eval.any (n := 1)) (by decide))) hb (.panic (Step.seqP Step.panic) hb)

/-- An expression that panics holds a checked operator. -/
theorem checks_of_panic {m : Mem} {e : VExpr} {p : Panic} (h : e.eval m = some (.error p)) :
    e.checks = true := by
  cases hc : e.checks
  · exact absurd h (VExpr.eval_no_panic hc)
  · rfl

/-- **Agreement.** Every run the evaluator computes, from a store with no
    shared block, agrees with A2's steps of the erased statement: the same
    store when it ends normally, the same panic and store when it panics,
    the same exit when it leaves blocks. -/
theorem run_agree (VP : VProg) : ∀ (k : Nat) (m : Mem) (s : VStmt), NoBlk m →
    Agrees VP.erase m s.erase (run VP k m s)
  | 0, m, s, _ => trivial
  | k + 1, m, .skip, _ => .refl
  | k + 1, m, .panic, hb => .panic Step.panic hb
  | k + 1, m, .exit n, _ => ⟨m, .exit n, .skip, .refl, .exit, .refl⟩
  | k + 1, m, .out e nl, _ => by
    simp only [run, VStmt.erase]
    split
    · exact .refl
    · trivial
  | k + 1, m, .text _, _ => .refl
  | k + 1, m, .outs e nl s, hb => by
    simp only [run, VStmt.erase]
    split
    · exact run_agree VP k m s hb
    · trivial
  | k + 1, m, .texts _ s, hb => by
    simp only [run, VStmt.erase]
    exact run_agree VP k m s hb
  | k + 1, m, .outv y nl s, hb => by
    simp only [run, VStmt.erase]
    split
    · exact run_agree VP k m s hb
    · trivial
  | k + 1, m, .seq a b, hb => by
    have iha := run_agree VP k m a hb
    simp only [run, VStmt.erase]
    cases ha : run VP k m a with
    | ok m1 =>
      rw [ha] at iha
      have hb1 := NRun.noBlk iha hb
      exact Agrees.pre ((NRun.seq b.erase iha).trans (.single Step.seqSkip hb1)) (run_agree VP k m1 b hb1)
    | panic m1 p => rw [ha] at iha; exact iha.seq _ (by simp)
    | exit m1 n => rw [ha] at iha; exact iha.seq _ (by simp)
    | fuel => trivial
    | stuck => trivial
  | k + 1, m, .block s, hb => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hb).block hb
  | k + 1, m, .loop s, hb => by
    have ihs := run_agree VP k m s hb
    simp only [run, VStmt.erase]
    have hl : NRun VP.erase m (.loop s.erase) (.ok m (.seq s.erase (.loop s.erase))) := .single Step.loop hb
    cases hs : run VP k m s with
    | ok m1 =>
      rw [hs] at ihs
      have hb1 := NRun.noBlk ihs hb
      exact Agrees.pre (hl.trans ((NRun.seq _ ihs).trans (.single Step.seqSkip hb1)))
        (run_agree VP k m1 (.loop s) hb1)
    | panic m1 p => rw [hs] at ihs; exact Agrees.pre hl (ihs.seq _ (by simp))
    | exit m1 n => rw [hs] at ihs; exact Agrees.pre hl (ihs.seq _ (by simp))
    | fuel => trivial
    | stuck => trivial
  | k + 1, m, .letv x r b, hb => by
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
      · exact guard_panic hc hb
      · exact (guard_pre r.checks hb).trans (.panic (Step.letvP hE) hb)
    | ok v o m1 =>
      obtain ⟨hE, _, hbl⟩ := VRhs.eval_sound he
      have hb1 : NoBlk m1 := fun k => by rw [hbl]; exact hb k
      have hb0 : NoBlk (m1.set x ⟨o, some v⟩) := hb1.set _ _
      have hl : NRun VP.erase m (.letv x r.erase b.erase) (.ok (m1.set x ⟨o, some v⟩) (.scope x b.erase)) :=
        .single (Step.letv hx hE) hb0
      exact Agrees.pre ((guard_pre r.checks hb).trans hl) ((run_agree VP k _ b hb0).scope x hb0)
  | k + 1, m, .assign x r, hb => by
    simp only [run, VStmt.erase]
    cases he : r.eval m with
    | none => trivial
    | some rv =>
    cases rv with
    | panic p =>
      rcases VRhs.eval_panic he with hc | hE
      · exact guard_panic hc hb
      · exact (guard_pre r.checks hb).trans (.panic (Step.assignP hE) hb)
    | ok v o m1 =>
      obtain ⟨hE, _, hbl⟩ := VRhs.eval_sound he
      have hb1 : NoBlk m1 := fun k => by rw [hbl]; exact hb k
      by_cases hx : (m.st x).isSome = true
      · simp only [hx, ite_true]
        cases hd : dropAt m1 x with
        | none => trivial
        | some a' =>
          obtain ⟨sl, hsl, hd'⟩ := dropAt_sound hd
          have hs : Step VP.erase m (.assign x r.erase) (.ok ({ m1 with alloc := a' }.set x ⟨o, some v⟩) .skip) :=
            Step.assign hx hE hsl hd'
          exact (guard_pre r.checks hb).trans (.single hs (fun k => hb1 k))
      · simp [hx, Agrees]
  | k + 1, m, .push x y, hb => by
    simp only [run, VStmt.erase]
    split
    · rename_i v m1 ht
      obtain ⟨hT, _, hbl⟩ := takeVal_sound ht
      split
      · rename_i t c d es hv
        obtain ⟨hx, hc, hd⟩ := ownVec_sound hv
        exact NRun.single (Step.push hT hx hc hd) (fun k => by simp [Mem.set]; rw [hbl]; exact hb k)
      · trivial
    · trivial
  | k + 1, m, .ite c a b, hb => by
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
        exact Agrees.pre (.single (Step.iteF (VExpr.eval_sound hc)) hb) (run_agree VP k m b hb)
      · simp only [hn, ite_false]
        exact Agrees.pre (.single (Step.iteT (VExpr.eval_sound hc) hn) hb) (run_agree VP k m a hb)
  | k + 1, m, .while c b, hb => by
    simp only [run, VStmt.erase]
    have hw : NRun VP.erase m (.while c.erase b.erase)
        (.ok m (.ite c.erase (.seq b.erase (.while c.erase b.erase)) .skip)) := .single Step.while hb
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
    | zero => exact hw.trans (.single (Step.iteF (VExpr.eval_sound hc)) hb)
    | succ n =>
      have hT : NRun VP.erase m (.ite c.erase (.seq b.erase (.while c.erase b.erase)) .skip)
          (.ok m (.seq b.erase (.while c.erase b.erase))) :=
        .single (Step.iteT (VExpr.eval_sound hc) (Nat.succ_ne_zero n)) hb
      have ihb := run_agree VP k m b hb
      simp only
      cases hr : run VP k m b with
      | ok m1 =>
        rw [hr] at ihb
        have hb1 := NRun.noBlk ihb hb
        exact Agrees.pre (hw.trans (hT.trans ((NRun.seq _ ihb).trans (.single Step.seqSkip hb1))))
          (run_agree VP k m1 (.while c b) hb1)
      | panic m1 p => rw [hr] at ihb; exact Agrees.pre (hw.trans hT) (ihb.seq _ (by simp))
      | exit m1 n => rw [hr] at ihb; exact Agrees.pre (hw.trans hT) (ihb.seq _ (by simp))
      | fuel => trivial
      | stuck => trivial
  | k + 1, m, .scope x s, hb => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hb).scope x hb
  | k + 1, m, .rbind p s, hb => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hb).rbind p hb
  | k + 1, m, .frozen z io s, hb => by
    simp only [run, VStmt.erase]
    exact (run_agree VP k m s hb).frozen z io hb
  | k + 1, m, .letcall x f args b, hb => by
    simp only [run, VStmt.erase]
    split
    · rename_i fn hfn
      split
      · rename_i hc
        simp only [Bool.and_eq_true, Option.isNone_iff_eq_none, Bool.or_eq_true, Bool.not_eq_true',
          Option.isNone_iff_eq_none] at hc
        obtain ⟨hx, hr⟩ := hc
        split
        · rename_i m' hbp
          obtain ⟨hB, hbl⟩ := bindParams_sound hbp
          have hP : VP.erase[f]? = some fn.erase := by simp [VProg.erase, hfn]
          have hs := Step.letcall (s := b.erase) hP hx hB
          have hb2 : NoBlk { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
              with nv := m.nv + fn.nvars } := fun k => by simp [Mem.set]; rw [hbl]; exact hb k
          have ih := run_agree VP k _ (callStmtV fn args m.nv x b) hb2
          have hr' : fn.resOwn = false ∨ fn.resTy.dhead = none := by
            rcases hr with h | h
            · left; simpa using h
            · right; simpa using h
          rw [callStmtV_erase fn args m.nv x b hr'] at ih
          exact Agrees.pre (.single hs hb2) ih
        · trivial
      · trivial
    · trivial

/-- **The evaluator agrees with A2** (normal end): a run it computes is a run
    of `A2.Steps` of the erased statement, to the same store. -/
theorem run_ok_steps {VP : VProg} {k : Nat} {m m' : Mem} {s : VStmt} (hb : NoBlk m)
    (h : run VP k m s = .ok m') : Steps VP.erase m s.erase (.ok m' .skip) := by
  have := run_agree VP k m s hb
  rw [h] at this
  exact NRun.steps this

/-- **The evaluator agrees with A2** (panic): a panic it computes is a panic
    of `A2.Steps` of the erased statement, with the same store. -/
theorem run_panic_steps {VP : VProg} {k : Nat} {m m' : Mem} {s : VStmt} {p : Panic} (hb : NoBlk m)
    (h : run VP k m s = .panic m' p) : Steps VP.erase m s.erase (.panic m') := by
  have := run_agree VP k m s hb
  rw [h] at this
  exact NRun.steps this

end F
