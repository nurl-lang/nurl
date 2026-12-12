module

public import D.CallRes
public import D.ExitFree
public import D.HandOver
public import D.EmbDefs

@[expose] public section

/-!
# One step of a body with calls (AGORA-1100, step 2c-iii)

`SK` is a body with branches, loops and calls, `SC` with three more shapes:
`letcall x f args rs k`, a call whose `sink` arguments the extractor hands
over through the registers `rs`; `mid x fn M c k`, that call in flight: its
inside `c`, started at the store `M`, runs as `scope x (seq c k)`; and
`dtor M c k`, a destructor frame `c` that a reap at the store `M` put in
front of the source code `k`, running as `seq c k`. AGORA-1127 adds the
statement forms nurl-cert's `tolean.nu` builds a function body from: a
`block`, which an `exit n` leaves (an early return, a `break`, a
`continue`); the result's assignment, `assignExpr x e` into a borrowing
slot or `assignVar x y` from a variable; and a `loop` with no condition,
left only by an exit (`break` leaves the loop's block, `continue` the
round's), which is what `while T` is, and the control flow of a for loop.
These are forms, not every emitted body: a `void` function may also fall
off its block's end with its result's assignment as the last statement,
which a `block` covers, but a for loop binds its element through a view
(`.view`, `.sat`) or `withElem`, which `SK` does not have yet.

`LowK P own rv s o` is one way through it as journal operations, in an ideal
lowering's order, with each binding's own bit the compiler's drop flag `own`
gives it. The graph nurl-cert emits differs in order and in which operations
it has; relating the two is step 2c-iv (AGORA-1130). An owning slot registers in the panic journal as it
comes into scope (`jpush x x`) and is forgotten before its drop
(`jforget x`); a borrowing slot is never registered, as the compiler
registers drop-flagged slots only. A call loads each `sink` argument into
its register ahead of the call (`loadsR`), sinks them at the call
(`sinksR`), then runs its panic point, the result's operations on the
binding or through the register `rv x` (`resOpsO`) and its registration if
the callee hands back an owned value (`resJ`), then the rest and the drop
of `x`. `SK.Calls` asks that `own` agree with the body (a new value owns, an
expression's does not, a variable's is its source's, a call's result is the
callee's) and that a call's registers are distinct. The index `o` says how
the way ends: `none` normally, `some n` by an exit that leaves `n` blocks
around `s` besides the innermost, after the ends of the scopes inside `s`
that it leaves. A block ends normally when its body does, or when its body
exits it (`LowK.blockX0`). A `loop` never ends normally: each way through
it is rounds that end normally and a last one that exits
(`LowK.loopRound`, `LowK.loopX`). An assignment into an owning slot drops what the
slot held and moves the owner in; into a borrowing one it changes no slot's
block or flag.

`stepK_low` is the step of the caller's simulation. Off a call, a step runs
a prefix of a way through the body, as `stepC_low` does, with the registers
untouched (`tie_lift`). At a call it runs the hand-overs and leaves the frame
related to the call's start (`letcall_frameR`, `midCall_start`). While the
call runs, it runs nothing, and `MidCall` carries the caller's slots
(`midCall_stepK`), unless the call unwinds, which leaves the whole body
`DeadX`. At the call's end it runs the panic point and the result's operations
(`midCall_end_res`, `resOpsO_run`); the loads run ahead of the sinks
(`sinkOpsR_split`). `RelK` carries `OwnAgree`: each slot in scope has the own
bit `own` gives it, set at its binding, kept by a call (`KO`), so the scope's
end takes the path `own` names. The panic point is safe by the journal itself:
`RelK` carries `JReg`: a caller slot is registered exactly when its own
bit is set (`OwnBit`), so every slot that owns a value is, and the drain
releases every live block
(`tie_panicPt`), and a binding's `jpush` never finds its slot registered
already (`tie_jpush`).

An exit cannot reach into a call in flight or a destructor frame: `SK.WF`
asks their inside to be `exitFree` (D/ExitFree.lean), which every step
keeps (`Step.exitFree`). An exit that leaves a block ends the block's way
with the ends of the scopes it leaves (`SK.exitAt`).

At the call's end `x` owns a value exactly when the callee's result is
owned: `RelK` tracks `x` through the call (`XInv`, D/CallRes.lean;
AGORA-1124's `call_res_owns`).

A reap (A2's `Step.reap`, which runs an orphan's destructor) may step any
source code. Off a call it puts a destructor frame in flight (`reap_low`):
the caller's frame runs nothing, each caller slot is covered on the frame
(`DtRun`), and the frame closes when it returns (`close_ko`); one that
unwinds leaves the body `DeadX`. A call's inside and a destructor frame
close at the step they return, so no reap can come between their end and
the caller's next operation. The step takes no premise about orphans.

`stepsK0_low` chains the step over a run without the sweep (`Steps0`), and
`stepsK_low` over a run with it (`A2.Steps`), whose settling reaps each
orphan as a step of its own (`settleK`). Both cover a run that ends
normally, at `skip`; a run that panics is not one of them.
-/

namespace D.Tie

open A2 A3


/-- The element an edit takes in owns nothing. -/
def _root_.A2.Edit.Lends (own : Var → Bool) : Edit → Prop
  | .push y => own y = false
  | .trunc _ => True
  | .set _ y => own y = false

/-- A call or a destructor is in flight only where execution is, and a
    destructor in flight is not source code. No exit reaches into either
    (`exitFree`). -/
def SK.WF : SK → Prop
  | .seq a b => a.WF ∧ b.noMid
  | .scope _ s => s.WF
  | .rbind _ s => s.WF
  | .block s => s.WF
  | .mid _ _ _ c k => exitFree c = true ∧ k.noMid
  | .dtor _ c k => c.src = false ∧ exitFree c = true ∧ k.noMid
  | .skip => True
  | .letNew _ _ s => s.noMid
  | .letExpr _ _ s => s.noMid
  | .letLend _ _ s => s.noMid
  | .letMake _ _ s => s.noMid
  | .letVar _ _ s => s.noMid
  | .ite _ a b => a.noMid ∧ b.noMid
  | .while _ s => s.noMid
  | .letcall _ _ _ _ k => k.noMid
  | .exit _ => True
  | .assignExpr _ _ => True
  | .assignVar _ _ => True
  | .loop s => s.noMid
  | .push _ _ => True
  | .free _ _ => True
  | .edit _ _ _ => True
  | .panic => True

theorem SK.WF.of_noMid {s : SK} (h : s.noMid) : s.WF := by
  induction s with
  | seq _ _ iha _ => exact ⟨iha h.1, h.2⟩
  | scope _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | mid => exact h.elim
  | dtor => exact h.elim
  | _ => exact h

/-- Each call names a function of `P` and a register per argument, among `R`,
    the registers distinct; each `sink` argument and each `inout` argument in
    `S` is drop-flagged (`own`); and each binding's own bit is the one `own`
    gives it. -/
def SK.Calls (P : Prog) (S R : List Var) (own : Var → Bool) : SK → Prop
  | .skip => True
  | .seq a b => a.Calls P S R own ∧ b.Calls P S R own
  | .letNew x _ s => own x = true ∧ s.Calls P S R own
  | .letExpr x _ s => own x = false ∧ s.Calls P S R own
  | .letLend x _ s => own x = false ∧ s.Calls P S R own
  | .letMake x mk s => own x = false ∧ (∀ y ∈ mk.args, own y = false) ∧ s.Calls P S R own
  | .letVar x y s => own x = own y ∧ s.Calls P S R own
  | .scope _ s => s.Calls P S R own
  | .rbind _ s => s.Calls P S R own
  | .ite _ a b => a.Calls P S R own ∧ b.Calls P S R own
  | .while _ s => s.Calls P S R own
  | .letcall x f args rs k =>
      (∃ fn, P[f]? = some fn ∧ own x = fn.resOwn ∧
        (∀ a ∈ sinkArgs fn.params args, own a = true) ∧
        (∀ a ∈ inoutArgsK fn.params args, a ∈ S → own a = true)) ∧
      rs.length = args.length ∧ rs.Nodup ∧ (∀ r ∈ rs, r ∈ R) ∧ k.Calls P S R own
  | .mid x fn _ _ k => own x = fn.resOwn ∧ k.Calls P S R own
  | .dtor _ _ k => k.Calls P S R own
  | .block s => s.Calls P S R own
  | .exit _ => True
  | .assignExpr x _ => own x = false
  | .assignVar x y => x ≠ y ∧ own x = own y
  | .loop s => s.Calls P S R own
  -- the element owns no heap addresses: either borrowed or heapless owned
  | .push _ y => own y = false
  -- the slot freed owns its `Vec`; its block goes through a register
  | .free x r => own x = true ∧ r ∈ R
  | .edit _ _ e => e.Lends own
  | .panic => True

theorem SK.callsB_sound {P : Prog} {S R : List Var} {own : Var → Bool} :
    ∀ {s : SK}, s.callsB P S R own = true → s.Calls P S R own := by
  intro s
  induction s with
  | skip => intro _; trivial
  | seq a b iha ihb =>
    intro h; simp only [SK.callsB, Bool.and_eq_true] at h; exact ⟨iha h.1, ihb h.2⟩
  | letNew x _ s ih =>
    intro h; simp only [SK.callsB, Bool.and_eq_true] at h; exact ⟨h.1, ih h.2⟩
  | letExpr x _ s ih =>
    intro h; simp only [SK.callsB, Bool.and_eq_true, Bool.not_eq_true'] at h; exact ⟨h.1, ih h.2⟩
  | letLend x _ s ih =>
    intro h; simp only [SK.callsB, Bool.and_eq_true, Bool.not_eq_true'] at h; exact ⟨h.1, ih h.2⟩
  | letMake x mk s ih =>
    intro h
    simp only [SK.callsB, Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letVar x y s ih =>
    intro h; simp only [SK.callsB, Bool.and_eq_true, beq_iff_eq] at h; exact ⟨h.1, ih h.2⟩
  | scope _ s ih => exact ih
  | rbind _ s ih => exact ih
  | ite _ a b iha ihb =>
    intro h; simp only [SK.callsB, Bool.and_eq_true] at h; exact ⟨iha h.1, ihb h.2⟩
  | «while» _ s ih => exact ih
  | letcall x f args rs k ih =>
    intro h
    simp only [SK.callsB, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq, List.all_eq_true,
      List.contains_iff_mem] at h
    obtain ⟨⟨⟨⟨hf, hl⟩, hn⟩, hr⟩, hk⟩ := h
    refine ⟨?_, hl, hn, hr, ih hk⟩
    cases hP : P[f]? with
    | none => rw [hP] at hf; cases hf
    | some fn =>
      rw [hP] at hf
      simp only [Bool.and_eq_true, beq_iff_eq, List.all_eq_true, Bool.or_eq_true,
        Bool.not_eq_true'] at hf
      refine ⟨fn, rfl, hf.1.1, hf.1.2, fun a ha haS => ?_⟩
      rcases hf.2 a ha with hno | ho
      · have hc := List.contains_iff_mem.mpr haS; rw [hno] at hc; cases hc
      · exact ho
  | mid x fn _ _ k ih =>
    intro h; simp only [SK.callsB, Bool.and_eq_true, beq_iff_eq] at h; exact ⟨h.1, ih h.2⟩
  | dtor _ _ k ih => exact ih
  | block s ih => exact ih
  | exit _ => intro _; trivial
  | assignExpr x _ => intro h; simpa [SK.callsB, SK.Calls] using h
  | assignVar x y =>
    intro h; simp only [SK.callsB, Bool.and_eq_true, bne_iff_ne, beq_iff_eq] at h; exact h
  | loop s ih => exact ih
  | push _ y => intro h; simpa [SK.callsB, SK.Calls] using h
  | free x r => intro h; simpa [SK.callsB, SK.Calls] using h
  | edit _ _ e => intro h; cases e <;> simp_all [SK.callsB, SK.Calls, _root_.A2.Edit.Lends]
  | panic => intro _; trivial

/-- A new value owns; a call's registers are among `R`; a call names a
    function of the program. -/
example : (SK.letNew 0 (.vec .int) .skip).callsB [] [] [] (fun _ => true) = true := by decide
example : (SK.letNew 0 (.vec .int) .skip).callsB [] [] [] (fun _ => false) = false := by decide
example : (SK.letcall 0 0 [1] [5] .skip).callsB [] [] [5] (fun _ => false) = false := by decide

/-- The call in flight: its result binding, callee, start store and inside. -/
def SK.call? : SK → Option (Var × Fn × Mem × Stmt)
  | .seq a _ => a.call?
  | .scope _ s => s.call?
  | .rbind _ s => s.call?
  | .block s => s.call?
  | .mid x fn M c _ => some (x, fn, M, c)
  | _ => none

/-- The destructor in flight: the store it was reaped at and its frame. -/
def SK.dt? : SK → Option (Mem × Stmt)
  | .seq a _ => a.dt?
  | .scope _ s => s.dt?
  | .rbind _ s => s.dt?
  | .block s => s.dt?
  | .dtor M c _ => some (M, c)
  | _ => none

theorem SK.call?_of_noMid {s : SK} (h : s.noMid) : s.call? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | mid => exact h.elim
  | _ => rfl

theorem SK.dt?_of_noMid {s : SK} (h : s.noMid) : s.dt? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | dtor => exact h.elim
  | _ => rfl

/-- Source code has nothing in flight. -/
theorem SK.noMid_of_src : ∀ {s : SK}, s.WF → s.stmt.src = true → s.noMid := by
  intro s
  induction s with
  | seq a b iha _ =>
    intro h hs
    have hs : (a.stmt.src && b.stmt.src) = true := hs
    exact ⟨iha h.1 (Bool.and_eq_true_iff.mp hs).1, h.2⟩
  | scope => intro _ hs; exact (Bool.false_ne_true hs).elim
  | rbind => intro _ hs; exact (Bool.false_ne_true hs).elim
  | mid => intro _ hs; exact (Bool.false_ne_true hs).elim
  | dtor _ c k _ =>
    intro h hs
    have hs : (c.src && k.stmt.src) = true := hs
    rw [h.1] at hs; cases hs
  | block _ ih => intro h hs; exact ih h hs
  | _ => intro h _; exact h

theorem SK.stmt_skip {s : SK} (h : s.stmt = .skip) : s = .skip := by
  cases s <;> first | rfl | cases h


/-- `p` is the journal operations of one way through `s`, in the ideal
    lowering's order (not yet the emitted graph's, AGORA-1130), with each binding's own bit the one `own` gives it (the
    compiler's drop flag). A way ends normally (`o = none`), or by an exit
    that leaves `n` blocks around `s` besides the innermost (`o = some n`),
    after the ends of the scopes inside `s` it leaves, innermost first; the rest of each sequence
    it is in does not run. An owning slot is registered in the panic journal
    as it comes into scope (`jpush x x`, its own flag) and forgotten as its
    scope ends (`jforget x`); a borrowing slot is neither. A call loads each
    `sink` argument into its register (`loadsR`), sinks them at the call
    (`sinksR`), then runs its panic point and its result's operations, on the
    binding or through the register `rv x` (`resOpsO`). An assignment to an
    owning slot drops what it holds, then moves the owner in; one to a
    borrowing slot changes no slot's block or flag. -/
inductive LowK (P : Prog) (own : Var → Bool) (rv : Var → Option Var) :
    SK → Option Nat → List D.JOp → Prop
  | skip : LowK P own rv .skip none []
  | seq {a b : SK} {o : Option Nat} {p q : List D.JOp} :
      LowK P own rv a none p → LowK P own rv b o q → LowK P own rv (.seq a b) o (p ++ q)
  /-- an exit in the first part: the second does not run -/
  | seqX {a b : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv a (some n) p → LowK P own rv (.seq a b) (some n) p
  | letNew {x : Var} {t : Ty} {s : SK} {o : Option Nat} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letNew x t s) o (.new x :: .jpush x x :: q)
  | letExpr {x : Var} {e : Expr} {s : SK} {o : Option Nat} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letExpr x e s) o (.put x :: q)
  /-- a view: a borrowing slot, as an expression's -/
  | letLend {x : Var} {l : Lend} {s : SK} {o : Option Nat} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letLend x l s) o (.put x :: q)
  /-- a heapless compound value binding: no drop flag (`put x`) -/
  | letMake {x : Var} {mk : Make} {s : SK} {o : Option Nat} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letMake x mk s) o (.put x :: q)
  /-- a `let` that moves an owner in -/
  | letVar {x y : Var} {s : SK} {o : Option Nat} {q : List D.JOp} : own x = true →
      LowK P own rv (.scope x s) o q →
      LowK P own rv (.letVar x y s) o (.copy x y :: .off y :: .jpush x x :: q)
  /-- a `let` that copies a borrow -/
  | letVarB {x y : Var} {s : SK} {o : Option Nat} {q : List D.JOp} : own x = false →
      LowK P own rv (.scope x s) o q → LowK P own rv (.letVar x y s) o (.copy x y :: .off y :: q)
  /-- the end of an owning slot's scope, normally or on the way out of an exit -/
  | scope {x : Var} {s : SK} {o : Option Nat} {p : List D.JOp} : own x = true →
      LowK P own rv s o p → LowK P own rv (.scope x s) o (p ++ [.jforget x, .drop x, .off x])
  /-- the end of a borrowing slot's scope -/
  | scopeB {x : Var} {s : SK} {o : Option Nat} {p : List D.JOp} : own x = false →
      LowK P own rv s o p → LowK P own rv (.scope x s) o (p ++ [.drop x, .off x])
  /-- the end of an `in` parameter's scope, a borrowing slot's; no exit
      leaves it (A2 has none through it) -/
  | rbind {x : Var} {s : SK} {p : List D.JOp} : own x = false →
      LowK P own rv s none p → LowK P own rv (.rbind x s) none (p ++ [.drop x, .off x])
  /-- a branch's first arm, on a condition that may be true: on a literal,
      one not 0 (`Step.iteT` evaluates it) -/
  | iteT {c : Expr} {a b : SK} {o : Option Nat} {p : List D.JOp} : c.mayT = true →
      LowK P own rv a o p → LowK P own rv (.ite c a b) o p
  /-- …and its second, on one that may be false: on a literal, 0 -/
  | iteF {c : Expr} {a b : SK} {o : Option Nat} {p : List D.JOp} : c.mayF = true →
      LowK P own rv b o p → LowK P own rv (.ite c a b) o p
  | whileExit {c : Expr} {s : SK} : LowK P own rv (.while c s) none []
  | whileRound {c : Expr} {s : SK} {o : Option Nat} {p q : List D.JOp} :
      LowK P own rv s none p → LowK P own rv (.while c s) o q → LowK P own rv (.while c s) o (p ++ q)
  /-- an exit in a round -/
  | whileX {c : Expr} {s : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv s (some n) p → LowK P own rv (.while c s) (some n) p
  /-- a round of a loop with no condition, then the loop again: such a loop
      ends only by an exit in a round -/
  | loopRound {s : SK} {o : Option Nat} {p q : List D.JOp} :
      LowK P own rv s none p → LowK P own rv (.loop s) o q → LowK P own rv (.loop s) o (p ++ q)
  | loopX {s : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv s (some n) p → LowK P own rv (.loop s) (some n) p
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {o : Option Nat}
      {q : List D.JOp} :
      P[f]? = some fn → LowK P own rv (.scope x (.seq .skip k)) o q →
      LowK P own rv (.letcall x f args rs k) o
        (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
          .panicPt :: (resOpsO rv fn.resOwn x ++ (resJ fn.resOwn x ++ q))))
  | mid {x : Var} {fn : Fn} {M : Mem} {c : Stmt} {k : SK} {o : Option Nat} {q : List D.JOp} :
      LowK P own rv (.scope x (.seq .skip k)) o q →
      LowK P own rv (.mid x fn M c k) o (.panicPt :: (resOpsO rv fn.resOwn x ++ (resJ fn.resOwn x ++ q)))
  | dtor {M : Mem} {c : Stmt} {k : SK} {o : Option Nat} {q : List D.JOp} :
      LowK P own rv k o q → LowK P own rv (.dtor M c k) o q
  /-- a block ends where its body does ... -/
  | block {s : SK} {p : List D.JOp} : LowK P own rv s none p → LowK P own rv (.block s) none p
  /-- ... or where an exit of it is taken ... -/
  | blockX0 {s : SK} {p : List D.JOp} : LowK P own rv s (some 0) p → LowK P own rv (.block s) none p
  /-- ... and an exit of a block around it leaves it too -/
  | blockX {s : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv s (some (n + 1)) p → LowK P own rv (.block s) (some n) p
  | exit {n : Nat} : LowK P own rv (.exit n) (some n) []
  /-- an expression's value into a borrowing slot -/
  | assignExpr {x : Var} {e : Expr} : LowK P own rv (.assignExpr x e) none []
  /-- an owner moved into an owning slot: what it held is dropped first -/
  | assignVar {x y : Var} : own x = true →
      LowK P own rv (.assignVar x y) none [.drop x, .off x, .copy x y, .off y]
  /-- a borrow copied into a borrowing slot -/
  | assignVarB {x y : Var} : own x = false → LowK P own rv (.assignVar x y) none []
  /-- a push of an element that owns nothing: the `Vec`'s block stays its
      owner's, only what it holds grows -/
  | push {x y : Var} : LowK P own rv (.push x y) none []
  /-- a free of an owning slot's `Vec`: its block is handed over through
      the register `r` and freed, and the slot owns nothing after it, as
      after a move out -/
  | free {x r : Var} : own x = true → LowK P own rv (.free x r) none (freeOps x r)
  | edit {b : Bool} {x : Var} {e : Edit} : LowK P own rv (.edit b x e) none []

/-- The slot `y` is an owning slot: its own bit is set, whether or not it
    holds a value now (an owner moved out keeps it). -/
def OwnBit (m : Mem) (y : Var) : Prop := ∃ v, m.st y = some ⟨true, v⟩

/-- `OwnBit` as a check. -/
def ownBitB (m : Mem) (y : Var) : Bool :=
  match m.st y with
  | some ⟨true, _⟩ => true
  | _ => false

theorem ownBitB_iff {m : Mem} {y : Var} : ownBitB m y = true ↔ OwnBit m y := by
  unfold ownBitB OwnBit
  split
  · rename_i v h; exact ⟨fun _ => ⟨v, h⟩, fun _ => rfl⟩
  · rename_i h
    exact ⟨fun e => (by cases e), fun ⟨v, hv⟩ => absurd hv (h v)⟩

/-- **The panic journal and drop flags against the store**: a slot of `S` is
    registered in the journal exactly when it is in scope and drop-flagged
    (`own y = true`), and its D drop flag is up exactly when it owns a value
    and is drop-flagged (`Owns m y ∧ own y = true`). -/
def JReg (own : Var → Bool) (S : List Var) (m : Mem) (st : D.JState) : Prop :=
  ∀ y ∈ S, (((m.st y).isSome ∧ own y = true) ↔ (y, y) ∈ st.jr) ∧
    (st.fr.flg y = true ↔ (Owns m y ∧ own y = true))

/-- `JReg` but for `x`, a call's result binding while the call runs. -/
def JRegX (own : Var → Bool) (S : List Var) (x : Var) (m : Mem) (st : D.JState) : Prop :=
  ∀ y ∈ S, y ≠ x → (((m.st y).isSome ∧ own y = true) ↔ (y, y) ∈ st.jr) ∧
    (st.fr.flg y = true ↔ (Owns m y ∧ own y = true))

/-- Each slot of `S` in scope agrees with `own`: a drop-flagged slot owns
    (`sl.own = true`), and a non-drop-flagged owning slot holds a heapless
    value (`v.ids = []`, AGORA-1194). -/
def OwnAgree (own : Var → Bool) (S : List Var) (m : Mem) : Prop :=
  ∀ y ∈ S, ∀ sl, m.st y = some sl →
    (own y = true → sl.own = true) ∧
    (own y = false → sl.own = true → ∀ v, sl.val = some v → v.ids = [])

/-- A kept slot keeps its `OwnAgree` property. -/
theorem OwnAgree.koa_at {own : Var → Bool} {S : List Var} {M m : Mem} (ho : OwnAgree own S M)
    {y : Var} (hy : y ∈ S) (hk : KOA (own y) (M.st y) (m.st y)) {sl : A2.Slot}
    (hsl : m.st y = some sl) :
    (own y = true → sl.own = true) ∧
    (own y = false → sl.own = true → ∀ v, sl.val = some v → v.ids = []) := by
  rcases hk with h | ⟨T, T', h1, h2, hne⟩
  · exact ho y hy sl (by rw [← h]; exact hsl)
  · rw [hsl] at h2; cases h2
    refine ⟨fun _ => rfl, fun hof _ _ _ => ?_⟩
    have h0 := (ho y hy _ h1).2 hof rfl T rfl
    rw [hof] at hne
    exact absurd h0 (by simpa using hne)

/-- Kept slots keep `OwnAgree`. -/
theorem OwnAgree.ko {own : Var → Bool} {S : List Var} {M m : Mem} (ho : OwnAgree own S M)
    (hko : ∀ y ∈ S, KOA false (M.st y) (m.st y)) : OwnAgree own S m :=
  fun y hy _ hsl => ho.koa_at hy (hko y hy).to_any hsl

/-- Setting a slot keeps `OwnAgree` when the new slot satisfies it. -/
theorem OwnAgree.set {own : Var → Bool} {S : List Var} {m : Mem} (ho : OwnAgree own S m)
    {x : Var} {sl : A2.Slot}
    (hx : (own x = true → sl.own = true) ∧
      (own x = false → sl.own = true → ∀ v, sl.val = some v → v.ids = [])) :
    OwnAgree own S (m.set x sl) := by
  intro y hy sl' h
  by_cases hyx : y = x
  · subst hyx; simp [Mem.set] at h; subst h; exact hx
  · exact ho y hy sl' (by simpa [Mem.set, upd_ne _ _ hyx] using h)

theorem OwnAgree.remove {own : Var → Bool} {S : List Var} {m : Mem} (ho : OwnAgree own S m)
    {x : Var} {a : Nat → Bool} : OwnAgree own S ({ m with alloc := a }.remove x) := by
  intro y hy sl' h
  by_cases hyx : y = x
  · subst hyx; simp [Mem.remove] at h
  · exact ho y hy sl' (by simpa [Mem.remove, upd_ne _ _ hyx] using h)

theorem ownBit_of_owns {m : Mem} {y : Var} (h : Owns m y) : OwnBit m y := by
  obtain ⟨v, hv⟩ := h; exact ⟨_, hv⟩

theorem isSome_iff_of_koa {any : Bool} {M m : Mem} {y : Var} (hk : KOA any (M.st y) (m.st y)) :
    (M.st y).isSome ↔ (m.st y).isSome := by
  rcases hk with hk | ⟨T, T', h1, h2, _⟩
  · rw [hk]
  · simp [h1, h2]

theorem ownBit_iff_of_koa {any : Bool} {M m : Mem} {y : Var} (hk : KOA any (M.st y) (m.st y)) :
    OwnBit M y ↔ OwnBit m y := by
  rcases hk with hk | ⟨T, T', h1, h2, _⟩
  · rw [OwnBit, OwnBit, hk]
  · exact ⟨fun _ => ⟨_, h2⟩, fun _ => ⟨_, h1⟩⟩

/-- A registration names a slot of `S`, itself as its flag. -/
theorem jr_mem {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {p : D.Slot × D.Slot} (hp : p ∈ st.jr) :
    p.1 ∈ S ∧ (p.1, p.1) ∈ st.jr := by
  obtain ⟨a, b⟩ := p
  obtain ⟨h1, h2⟩ := hr.jrIn _ hp
  simp only at h1 h2
  subst h1
  exact ⟨h2, hp⟩

/-- A slot out of scope is not registered. -/
theorem JReg.fresh {own : Var → Bool} {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st) {x : Var}
    (hx : m.st x = none) : x ∉ st.jr.map Prod.fst := by
  intro h
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp h
  obtain ⟨hS, hm⟩ := jr_mem hr hp
  have hs := ((hj _ hS).1.mpr hm).1
  rw [hx] at hs; simp at hs

/-- Every flagged slot but `x`, which owns nothing, is registered:
    `tie_panicPt`'s premise. -/
theorem JRegX.comp {own : Var → Bool} {S R : List Var} {x : Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JRegX own S x m st)
    (hnx : ¬ Owns m x) : ∀ y ∈ S, st.fr.flg y = true → (y, y) ∈ st.jr := by
  intro y hy hf
  have hyR : y ∉ R := fun h => hr.disj y h hy
  have ho : Owns m y := by
    have h := hr.rel.ownIff y hy
    cases hm : m.st y with
    | none => rw [hm] at h; simp [scrub] at h; rw [h] at hf; cases hf
    | some sl =>
      obtain ⟨o, vo⟩ := sl
      cases o <;> cases vo <;> rw [hm] at h
      · simp [scrub] at h; rw [h] at hf; cases hf
      · simp [scrub] at h; rw [h] at hf; cases hf
      · simp [scrub] at h; rw [h] at hf; cases hf
      · exact ⟨_, hm⟩
  have hyx : y ≠ x := fun e => hnx (e ▸ ho)
  have ⟨_, hoy⟩ := (hj y hy hyx).2.mp hf
  obtain ⟨v, hv⟩ := ho
  exact (hj y hy hyx).1.mp ⟨by simp [hv], hoy⟩

theorem JReg.x {own : Var → Bool} {S : List Var} {x : Var} {m : Mem} {st : D.JState}
    (hj : JReg own S m st) : JRegX own S x m st := fun y hy _ => hj y hy

/-- A binding of `x`, fresh, keeps `JReg`: registered if `own x = true`, not if
    `own x = false`. -/
theorem JRegX.bind {own : Var → Bool} {S : List Var} {m m' : Mem} {st st' : D.JState} {x : Var}
    (hj : JRegX own S x m st) (hfresh : x ∉ st.jr.map Prod.fst)
    (hdom : ∀ z ∈ S, z ≠ x → ((m'.st z).isSome ↔ (m.st z).isSome))
    (hjr : (st'.jr = (x, x) :: st.jr ∧ (m'.st x).isSome ∧ own x = true) ∨
           (st'.jr = st.jr ∧ own x = false))
    (hflg : ∀ y ∈ S, st'.fr.flg y = true ↔ (Owns m' y ∧ own y = true)) :
    JReg own S m' st' := by
  intro y hy
  refine ⟨?_, hflg y hy⟩
  by_cases hyx : y = x
  · subst hyx
    rcases hjr with ⟨h, hs, ho⟩ | ⟨h, ho⟩ <;> rw [h]
    · exact ⟨fun _ => List.mem_cons_self, fun _ => ⟨hs, ho⟩⟩
    · exact ⟨fun h' => (by rw [ho] at h'; cases h'.2),
        fun hm => absurd (List.mem_map_of_mem (f := Prod.fst) hm) hfresh⟩
  · rw [hdom y hy hyx, (hj y hy hyx).1]
    rcases hjr with ⟨h, -⟩ | ⟨h, -⟩ <;> rw [h]
    simp [hyx]

/-- The end of `x`'s scope, with `x`'s registration gone, keeps `JReg`. -/
theorem JReg.unbind {own : Var → Bool} {S : List Var} {m m' : Mem} {st st' : D.JState} {x : Var}
    (hj : JReg own S m st) (hx : m'.st x = none) (hkeep : ∀ z, z ≠ x → m'.st z = m.st z)
    (hjr : ∀ y, y ≠ x → ((y, y) ∈ st'.jr ↔ (y, y) ∈ st.jr)) (hxj : (x, x) ∉ st'.jr)
    (hflg : ∀ y ∈ S, st'.fr.flg y = true ↔ (Owns m' y ∧ own y = true)) :
    JReg own S m' st' := by
  intro y hy
  refine ⟨?_, hflg y hy⟩
  by_cases hyx : y = x
  · subst hyx
    exact ⟨fun ⟨hs, _⟩ => by rw [hx] at hs; simp at hs, fun h => absurd h hxj⟩
  · rw [hjr y hyx, ← (hj y hy).1, hkeep y hyx]

/-- At the call's end the result binding is an owning slot exactly when
    the callee's result is owned. -/
theorem XInv.end_bit {M : Mem} {x : Var} {fn : Fn} {m : Mem} (h : XInv M x fn m .skip) :
    OwnBit m x ↔ fn.resOwn = true := by
  rcases h with h | ⟨M2, v, hM2, hco, -⟩ | h
  · exact absurd rfl h.ne_skip
  · have hk : KOA true (M2.st x) (m.st x) := hco
    rcases hk with h | ⟨T, T', h1, h2, _⟩
    · rw [hM2] at h
      constructor
      · rintro ⟨w, hw⟩; rw [h] at hw; simp only [Option.some.injEq, A2.Slot.mk.injEq] at hw; exact hw.1
      · intro ho; exact ⟨some v, by rw [h, ho]⟩
    · rw [hM2] at h1
      simp only [Option.some.injEq, A2.Slot.mk.injEq] at h1
      exact ⟨fun _ => h1.1, fun _ => ⟨_, h2⟩⟩
  · simp [Pend] at h

/-- At the call's end, the result binding is in scope (`isSome`). -/
theorem XInv.end_isSome {M : Mem} {x : Var} {fn : Fn} {m : Mem} (h : XInv M x fn m .skip) :
    (m.st x).isSome = true := by
  rcases h with h | ⟨M2, v, hM2, hco, -⟩ | h
  · exact absurd rfl h.ne_skip
  · have hk : KOA true (M2.st x) (m.st x) := hco
    rcases hk with h | ⟨T, T', _, h2, _⟩
    · rw [h, hM2]; rfl
    · rw [h2]; rfl
  · simp [Pend] at h

/-- No journal operation. -/
def jfree : D.JOp → Bool
  | .jpush _ _ => false
  | .jforget _ => false
  | _ => true

theorem stepJC_jr_free {st st' : D.JState} {o : D.JOp} (ho : jfree o = true)
    (h : D.stepJC st o = some st') : st'.jr = st.jr := by
  cases o <;> simp only [jfree] at ho <;> (try cases ho) <;> simp only [D.stepJC] at h <;>
    (repeat' split at h) <;> (first | (cases h; rfl) | cases h)

/-- A run with no journal operation keeps the registrations. -/
theorem runJOps_jr : ∀ {os : List D.JOp} {st st' : D.JState}, (∀ o ∈ os, jfree o = true) →
    runJOps os st = some st' → st'.jr = st.jr
  | [], _, _, _, h => by cases h; rfl
  | o :: os, st, st', ho, h => by
    simp only [runJOps] at h
    cases hs : D.stepJC st o with
    | none => rw [hs] at h; cases h
    | some s1 =>
      rw [hs] at h
      change runJOps os s1 = some st' at h
      rw [runJOps_jr (fun o' h' => ho o' (List.mem_cons_of_mem _ h')) h,
        stepJC_jr_free (ho o List.mem_cons_self) hs]

theorem sinkOpsR_jfree : ∀ {ps : List (PMode × Ty)} {as rs : List Var} {o : D.JOp},
    o ∈ sinkOpsR ps as rs → jfree o = true := by
  intro ps
  induction ps with
  | nil => intro as rs o h; cases as <;> cases rs <;> simp [sinkOpsR] at h
  | cons p ps ih =>
    intro as rs o h
    obtain ⟨md, t⟩ := p
    cases as with
    | nil => simp [sinkOpsR] at h
    | cons a as =>
      cases rs with
      | nil => simp [sinkOpsR] at h
      | cons r rs =>
        cases md with
        | sink =>
          simp only [sinkOpsR, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at h
          rcases h with ((rfl | rfl | rfl | rfl | rfl) | h)
          all_goals first | rfl | exact ih h
        | _ => exact ih h

/-- Binding the parameters keeps every caller slot's own bit. -/
theorem bindParams_ownBit : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → (OwnBit m' y ↔ OwnBit m y) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ => Iff.rfl
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]
    simp [OwnBit, Mem.set, upd_ne _ _ hne]
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]
    by_cases hya : y = a
    · subst hya
      exact ⟨fun _ => ⟨_, ha⟩, fun _ => ⟨none, by simp [Mem.set, upd_ne _ _ hne]⟩⟩
    · simp [OwnBit, Mem.set, upd_ne _ _ hne, upd_ne _ _ hya]
  | inout _ ih => exact fun hy => ih hy

/-- Binding the parameters keeps each older slot's presence in scope (`isSome`). -/
theorem bindParams_isSome : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → ((m'.st y).isSome ↔ (m.st y).isSome) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ => Iff.rfl
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]; simp [Mem.set, upd_ne _ _ hne]
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]
    by_cases hya : y = a
    · subst hya; simp [Mem.set, upd_ne _ _ hne, ha]
    · simp [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya]
  | inout _ ih => exact fun hy => ih hy

/-- Binding the parameters keeps each older slot in scope, with its own bit and
    any remaining value. -/
theorem bindParams_own : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → ∀ {sl : A2.Slot}, m'.st y = some sl →
      ∃ sl0, m.st y = some sl0 ∧ sl0.own = sl.own ∧ (∀ v, sl.val = some v → sl0.val = some v) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ _ h => ⟨_, h, rfl, fun _ hv => hv⟩
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy sl' h
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    obtain ⟨sl0, h0, ho, hv⟩ := ih hy h
    exact ⟨sl0, by simpa [Mem.set, upd_ne _ _ hne] using h0, ho, hv⟩
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy sl' h
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    obtain ⟨sl0, h0, ho, hv⟩ := ih hy h
    by_cases hya : y = a
    · subst hya
      simp [Mem.set, upd_ne _ _ hne] at h0
      subst h0
      exact ⟨_, ha, ho, fun w hw => by cases hv w hw⟩
    · exact ⟨sl0, by simpa [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya] using h0, ho, hv⟩
  | inout _ ih => exact fun hy => ih hy

theorem callStart_st {m m1 : Mem} {fn : Fn} {x y : Var} (hyx : y ≠ x) (hy : y < m.nv) :
    (callStart m m1 fn x).st y = m1.st y := by
  have hyr : y ≠ m.nv + fn.params.length := fun e =>
    Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hy (e ▸ Nat.le_add_right _ _))
  simp [callStart, Mem.set, upd_ne _ _ hyr, upd_ne _ _ hyx]

theorem run1_new_flg {st st' : D.JState} {x z : Var} (h : runJOps [.new x] st = some st') :
    st'.fr.flg z = if z = x then true else st.fr.flg z := by
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h; simp [D.upd]

theorem run1_put_flg {st st' : D.JState} {x z : Var} (h : runJOps [.put x] st = some st') :
    st'.fr.flg z = if z = x then false else st.fr.flg z := by
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h; simp [D.upd]

theorem run2_drop_off_flg {st st' : D.JState} {x z : Var}
    (h : runJOps [.drop x, .off x] st = some st') :
    st'.fr.flg z = if z = x then false else st.fr.flg z := by
  simp only [runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, he⟩ := h; cases he
  have f1 : s1.fr.flg z = st.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
    simp only [D.stepJC] at h1
    cases hf : flg x with
    | false => simp [hf] at h1; subst h1; rfl
    | true =>
      cases hv : val x with
      | none => simp [hf, hv] at h1
      | some b => simp [hf, hv] at h1; obtain ⟨-, rfl⟩ := h1; rfl
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s1
  simp only [D.stepJC, Option.some.injEq] at h2; subst h2
  simp only [D.upd]; split <;> simp_all

theorem run2_copy_off_flg {st st' : D.JState} {x y z : Var} (hne : x ≠ y)
    (h : runJOps [.copy x y, .off y] st = some st') :
    st'.fr.flg z = if z = x then st.fr.flg y else if z = y then false else st.fr.flg z := by
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h
  by_cases hzx : z = x
  · subst hzx; simp [D.upd, hne]
  · by_cases hzy : z = y
    · subst hzy; simp [D.upd, hzx]
    · simp [D.upd, hzx, hzy]

/-- A free's operations (`freeOps x r`) clear the slot's flag and the
    register's, and keep every other slot's. -/
theorem run_freeOps_flg {st st' : D.JState} {x r z : Var}
    (h : runJOps (freeOps x r) st = some st') :
    st'.fr.flg z = if z = x ∨ z = r then false else st.fr.flg z := by
  simp only [freeOps, runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, s3, h3, s4, h4, s5, h5, he⟩ := h
  cases he
  have e1 : s1.fr = st.fr := by
    simp only [D.stepJC] at h1
    split at h1
    · split at h1
      · cases h1; rfl
      · cases h1
    · cases h1; rfl
  have e4 : s4.fr = s3.fr := by
    simp only [D.stepJC] at h4
    split at h4
    · split at h4
      · cases h4; rfl
      · cases h4
    · cases h4
  simp only [D.stepJC, Option.some.injEq] at h2 h3 h5
  subst h2 h3 h5
  simp only [e4, e1, D.upd]
  by_cases hzr : z = r
  · simp [hzr]
  · by_cases hzx : z = x <;> simp [hzr, hzx]

theorem run_jpush_flg {st st' : D.JState} {x f : Var} (h : runJOps [.jpush x f] st = some st') :
    st'.fr.flg = st.fr.flg := by
  obtain ⟨fr, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC] at h
  split at h
  · simp at h
  · simp only [Option.bind_some, Option.some.injEq] at h; subst h; rfl

theorem run_jforget_flg {st st' : D.JState} {x : Var} (h : runJOps [.jforget x] st = some st') :
    st'.fr.flg = st.fr.flg := by
  obtain ⟨fr, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h; rfl

theorem resOpsO_flg {S R : List Var} {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R)
    (hdisj : ∀ r ∈ R, r ∉ S) {resOwn : Bool} {x : Var} {st st' : D.JState}
    (h : runJOps (resOpsO rv resOwn x) st = some st') {z : Var} (hz : z ∈ S) :
    st'.fr.flg z = if resOwn && z == x then true else st.fr.flg z := by
  unfold resOpsO at h
  cases hrvx : rv x with
  | none =>
    simp only [hrvx, resOps] at h
    cases resOwn with
    | false => simp [runJOps] at h; subst h; simp
    | true => rw [run1_new_flg h]; by_cases hzx : z = x <;> simp [hzx]
  | some v =>
    simp only [hrvx, resOpsV] at h
    cases resOwn with
    | false => simp [runJOps] at h; subst h; simp
    | true =>
      have hzv : z ≠ v := fun e => hdisj v (hrv x v hrvx) (e ▸ hz)
      obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
      simp only [ite_true, runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
      subst h
      by_cases hzx : z = x
      · subst hzx; simp [D.upd, hzv]
      · simp [D.upd, hzv, hzx]

theorem reg_sink_flg_self {st st' : D.JState} {a r : Var}
    (h : runJOps [.read a, .copy r a, .off a, .sink r, .off r] st = some st') :
    st'.fr.flg a = false := by
  simp only [runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, s3, h3, s4, h4, s5, h5, he⟩ := h; cases he
  have h3a : s3.fr.flg a = false := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s2
    simp only [D.stepJC, Option.some.injEq] at h3; subst h3; simp [D.upd]
  have h4a : s4.fr.flg a = false := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s3
    simp only [D.stepJC] at h4
    cases hv : val r with
    | none => simp [hv] at h4
    | some b => simp [hv] at h4; obtain ⟨-, rfl⟩ := h4; exact h3a
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s4
  simp only [D.stepJC, Option.some.injEq] at h5; subst h5
  by_cases har : a = r
  · simp [D.upd, har]
  · simp only [D.upd, har, ite_false]; exact h4a

theorem sinkOpsR_flg {R : List Var} :
    ∀ {ps : List (PMode × Ty)} {as rs : List Var} {st st' : D.JState},
      rs.length = as.length → (∀ r ∈ rs, r ∈ R) →
      runJOps (sinkOpsR ps as rs) st = some st' →
      ∀ {y : Var}, y ∉ R →
        st'.fr.flg y = if y ∈ sinkArgs ps as then false else st.fr.flg y := by
  intro ps
  induction ps with
  | nil =>
    intro as rs st st' _ _ h y _
    cases as <;> cases rs <;> simp [sinkOpsR, sinkArgs, runJOps] at h ⊢ <;> subst h <;> rfl
  | cons p ps ih =>
    intro as rs st st' hlen hrR h y hyR
    cases as with
    | nil =>
      cases rs with
      | nil => simp [sinkOpsR, sinkArgs, runJOps] at h ⊢; subst h; rfl
      | cons _ _ => cases hlen
    | cons a as =>
      cases rs with
      | nil => cases hlen
      | cons r rs =>
        obtain ⟨pm, t⟩ := p
        cases pm with
        | sink =>
          simp only [sinkOpsR] at h
          rw [runJOps_append] at h
          cases h1 : runJOps [.read a, .copy r a, .off a, .sink r, .off r] st with
          | none => rw [h1] at h; cases h
          | some s1 =>
            rw [h1, Option.bind_some] at h
            have h2 := ih (Nat.succ.inj hlen) (fun r' hr' => hrR r' (List.mem_cons_of_mem _ hr')) h hyR
            rw [h2]
            by_cases hys : y ∈ sinkArgs ps as
            · simp [sinkArgs, hys]
            · by_cases hya : y = a
              · subst hya; simp [sinkArgs, reg_sink_flg_self h1]
              · have hyr : y ≠ r := fun e => hyR (e ▸ hrR r List.mem_cons_self)
                simp only [sinkArgs, List.mem_cons, hya, hys, or_self, ite_false]
                exact reg_sink_flg hya hyr h1
        | inp | inout _ =>
          simp only [sinkArgs]
          exact ih (Nat.succ.inj hlen) (fun r' hr' => hrR r' (List.mem_cons_of_mem _ hr')) h hyR

theorem bindParams_sink_not_owns :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' → ∀ {y : Var}, y < base → y ∈ sinkArgs ps as → ¬ Owns m' y := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro y _ h; simp [sinkArgs] at h
  | inp _ _ _ ih => intro y hy h; exact ih hy (by simpa [sinkArgs] using h)
  | @sink m m' t ps a as base i v _ hb' ih =>
    intro y hy h
    simp only [sinkArgs, List.mem_cons] at h
    rcases h with rfl | h
    · intro ho
      obtain ⟨w, hw⟩ := bindParams_owns hb' hy ho
      have hne : y ≠ base + i := fun e =>
        Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hy))
      simp [Mem.set, upd_ne _ _ hne] at hw
    · exact ih hy h
  | inout _ ih => intro y hy h; exact ih hy (by simpa [sinkArgs] using h)

theorem inoutArgs_sub_inoutArgsK {ps : List (PMode × Ty)} {as : List Var}
    (hlen : as.length = ps.length) {v : Var} (hv : v ∈ inoutArgs ps as) :
    v ∈ inoutArgsK ps as := by
  obtain ⟨i, b, t, hp, rfl⟩ := inoutArgs_mem_iff hv
  clear hv
  induction ps generalizing as i with
  | nil => simp at hp
  | cons p ps ih =>
    cases as with
    | nil => cases hlen
    | cons a as =>
      cases i with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at hp
        subst hp; simp [inoutArgsK]
      | succ i' =>
        simp only [List.getElem?_cons_succ] at hp
        have hsub := ih (as := as) (i := i') (Nat.succ.inj hlen) hp
        simp only [List.getD_eq_getElem?_getD] at hsub
        obtain ⟨pm, _⟩ := p
        cases pm <;> simp [inoutArgsK, hsub]

/-- Setting a slot of `S` whose D flag is down to a heapless owned value keeps
    `FrameRel` with no D operation. -/
theorem frameRel_set_heapless {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) {x : Var} (hx : x ∈ S)
    (hfx : fr.flg x = false) {v : Val} (hids : v.ids = []) :
    FrameRel S (m.set x ⟨true, some v⟩) fr live ownMap :=
  { nodup := hr.nodup
    liveMade := hr.liveMade
    valMade := hr.valMade
    outside := hr.outside
    addrLive := hr.addrLive
    addrDisj := hr.addrDisj
    ownIff := fun y hy => by
      by_cases hyx : y = x
      · subst hyx; refine ownIff_split (fun w hw => ?_) (fun hn => absurd ⟨v, by simp [Mem.set]⟩ hn)
        simp [Mem.set] at hw; subst hw; exact .inl ⟨hids, hfx⟩
      · simpa [Mem.set, upd_ne _ _ hyx] using hr.ownIff y hy
    held := fun b hb => by
      obtain ⟨y, hy, w, hmy, hvy, hfy, hids'⟩ := hr.held b hb
      have hyx : y ≠ x := fun e => by subst e; rw [hfx] at hfy; cases hfy
      exact ⟨y, hy, w, by simpa [Mem.set, upd_ne _ _ hyx] using hmy, hvy, hfy, hids'⟩
    uniqOwner := hr.uniqOwner }

theorem frameRelR_set_heapless {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) {x : Var} (hx : x ∈ S)
    (hfx : st.fr.flg x = false) {v : Val} (hids : v.ids = []) :
    FrameRelR S R (m.set x ⟨true, some v⟩) st ownMap :=
  ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
    frameRel_set_heapless hr.rel hx (by have hxR : x ∉ R := fun h => hr.disj x h hx; simpa [scrub, hxR] using hfx) hids⟩

theorem frameRelR_clear_heapless {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) {x : Var} (hx : x ∈ S)
    (hfx : st.fr.flg x = false) :
    FrameRelR S R (m.set x ⟨true, none⟩) st ownMap :=
  ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
    frameRel_clear_heapless hr.rel (by have hxR : x ∉ R := fun h => hr.disj x h hx; simpa [scrub, hxR] using hfx)⟩

/-- A destructor reaped at `M` runs as `c`: each caller slot of `S` is
    covered on it (`CovA false`), and older than the store. -/
def DtRun (S : List Var) (M m : Mem) (c : Stmt) : Prop :=
  ∀ y ∈ S, CovA false M y m c ∧ y ∉ c.nmx ∧ y < m.nv

/-- **The caller's relation to its frame**: off a call, `FrameRelR` and
    `JReg` at the store; while a call runs, both at the call's start, with
    the result binding not registered yet, and `MidCall` at the store, the
    result binding owning nothing at the start, and tracked through the
    call (`XInv`); while a destructor a reap put in front runs, both at the
    store it was reaped at, and `DtRun` at the store. -/
def RelK (own : Var → Bool) (S R : List Var) (s : SK) (m : Mem) (st : D.JState) (ownMap : Nat → List Nat) : Prop :=
  match s.call? with
  | some (x, fn, M, c) =>
      FrameRelR S R M st ownMap ∧ JRegX own S x M st ∧ x ∉ st.jr.map Prod.fst ∧
        MidCall own S x M m c ∧ ¬ Owns M x ∧ x ∈ S ∧ InCall c ∧
        M.st x = some ⟨fn.resOwn, none⟩ ∧ XInv M x fn m c ∧ OwnAgree own S M
  | none =>
    match s.dt? with
    | none => FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m
    | some (M, c) => FrameRelR S R M st ownMap ∧ JReg own S M st ∧ DtRun S M m c ∧ InCall c ∧
        OwnAgree own S M

theorem RelK.of_noMid {S R : List Var} {s : SK} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hs : s.noMid) :
    RelK own S R s m st ownMap ↔ FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := by
  simp only [RelK, SK.call?_of_noMid hs, SK.dt?_of_noMid hs]

/-- **A frame in flight closes**: if every caller slot is kept (`KO`) from
    the store `M` the frame is related at to `m`, it is related at `m`. -/
theorem close_ko {own : Var → Bool} {S R : List Var} {M m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) (hj : JReg own S M st)
    (hko : ∀ y ∈ S, KO (M.st y) (m.st y)) (hh : HeapOK m) :
    ∃ ownMap', FrameRelR S R m st ownMap' ∧ JReg own S m st := by
  obtain ⟨ow', hr'⟩ := frameRelR_reown hr (fun y hy => owns_iff_of_ko (hko y hy))
    (fun y hy hfy v hv =>
      have hyR : y ∉ R := fun h => hr.disj y h hy
      heapless_of_koa hr.rel hy (by simpa [scrub, hyR] using hfy) (hko y hy) hv) hh
  refine ⟨ow', hr', fun y hy => ⟨?_, ?_⟩⟩
  · rw [← (isSome_iff_of_koa (hko y hy))]; exact (hj y hy).1
  · rw [← (owns_iff_of_ko (hko y hy))]; exact (hj y hy).2

/-- `tie_lift` for one operation on variables of the frame. -/
theorem lift1 {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {o : D.Op} (ho : ∀ y ∈ o.slots, y ∈ S)
    {fr' : D.Fr} {live' : List Nat} (hst : D.stepC (scrub R st.fr) st.live o = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps [o.toJOp] st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨st', h1, -, h2⟩ := tie_lift hr (os := [o])
    (fun o' ho' y hy hyR => by
      simp only [List.mem_singleton] at ho'; subst ho'; exact hr.disj y hyR (ho y hy))
    (by rw [runOpsC_one]; exact hst) hrel
  exact ⟨st', h1, h2⟩

/-- `tie_lift` for two operations on variables of the frame. -/
theorem lift2 {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {o1 o2 : D.Op} (ho : ∀ o ∈ [o1, o2], ∀ y ∈ o.slots, y ∈ S)
    {fr' : D.Fr} {live' : List Nat}
    (hst : runOpsC [o1, o2] (scrub R st.fr) st.live = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps [o1.toJOp, o2.toJOp] st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨st', h1, -, h2⟩ := tie_lift hr (os := [o1, o2])
    (fun o' ho' y hy hyR => hr.disj y hyR (ho o' ho' y hy)) hst hrel
  exact ⟨st', h1, h2⟩

theorem some_of_set {m : Mem} {x z : Var} {sl : A2.Slot} (h : m.st z ≠ none) :
    (m.set x sl).st z ≠ none := by
  by_cases hzx : z = x
  · subst hzx; simp [Mem.set]
  · simpa [Mem.set, upd_ne _ _ hzx] using h

theorem set_some {m : Mem} {x : Var} {sl : A2.Slot} : (m.set x sl).st x ≠ none := by
  simp [Mem.set]

theorem ownBit_set_ne {m : Mem} {x z : Var} {sl : A2.Slot} (hzx : z ≠ x) :
    OwnBit (m.set x sl) z ↔ OwnBit m z := by
  simp [OwnBit, Mem.set, upd_ne _ _ hzx]

theorem ownBit_set {m : Mem} {x : Var} {v : Option Val} : OwnBit (m.set x ⟨true, v⟩) x :=
  ⟨v, by simp [Mem.set]⟩

theorem not_ownBit_set {m : Mem} {x : Var} {v : Option Val} :
    ¬ OwnBit (m.set x ⟨false, v⟩) x := fun ⟨w, hw⟩ => by simp [Mem.set] at hw

/-- **A reap off a call**: a destructor frame goes in front of source code
    `s`. The caller's frame runs nothing; it stays related at the store the
    reap left, each caller slot covered on the frame (`cov_reap`). -/
theorem reap_low {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var} {s : SK}
    {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hwf : s.WF) (hsrc : s.stmt.src = true) (hcl : s.Calls P S R own)
    (hS : ∀ x ∈ s.ovars P, x ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hr : FrameRelR S R m st ownMap)
    (hj : JReg own S m st) (ho : OwnAgree own S m) {p : Val} {f : Nat} {bl : Nat → Option Blk} :
    ∃ s2 : SK, s2.stmt = .seq (.scopeD m.nv f .skip) s.stmt ∧ s2.WF ∧ s2.Calls P S R own ∧
      (∀ x ∈ s2.ovars P, x ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧
        RelK own S R s2 { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := bl } st' ownMap' := by
  have hn := SK.noMid_of_src hwf hsrc
  refine ⟨.dtor m (.scopeD m.nv f .skip) s, rfl, ⟨rfl, rfl, hn⟩, hcl, hS, [], st, ownMap,
    fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_⟩
  simp only [RelK, SK.call?, SK.dt?]
  refine ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy), ?_⟩,
    .scopeD _ _ _, ho⟩
  show y < m.nv + 1
  exact Nat.lt_succ_of_lt (hlt y hy)

theorem reap_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var} {s : SK}
    {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hwf : s.WF) (hsrc : s.stmt.src = true) (hcl : s.Calls P S R own)
    (hS : ∀ x ∈ s.ovars P, x ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R s m st ownMap)
    {p : Val} {f : Nat} {bl : Nat → Option Blk} :
    ∃ s2 : SK, s2.stmt = .seq (.scopeD m.nv f .skip) s.stmt ∧ s2.WF ∧ s2.Calls P S R own ∧
      (∀ x ∈ s2.ovars P, x ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧
        RelK own S R s2 { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := bl } st' ownMap' :=
  have h := (RelK.of_noMid (SK.noMid_of_src hwf hsrc)).mp hr
  reap_low hwf hsrc hcl hS hlt h.1 h.2.1 h.2.2

/-- A step of a body behind a destructor frame in flight is a step of the
    frame. -/
theorem dtor_step {P : Prog} {m m' : Mem} {c k t : Stmt} (h : Step P m (.seq c k) (.ok m' t))
    (hc : InCall c) : ∃ c', t = .seq c' k ∧ Step P m c (.ok m' c') := by
  cases h with
  | seqL h1 => exact ⟨_, rfl, h1⟩
  | seqSkip => cases hc
  | reap hs _ _ => simp [Stmt.src, hc.src] at hs

/-! ## Blocks, exits and assignments (AGORA-1127)

A block runs its body in place (`blockIn`), ends with it, or is left by an
exit of it (`blockExit`). What an exit leaves behind is the ends of the
scopes it leaves, around `skip`: a body with nothing in flight, each of
whose ways is the rest of a way through the block's body that takes the
exit (`SK.exitAt`). No exit reaches into a call or a destructor in flight
(`SK.WF` asks their insides `exitFree`), so the frame stays as it was. An
exit itself has no step of its own: its block takes it.

An assignment drops what its slot held and puts the new value there
(`Step.assign`). A borrowing slot owns nothing before or after it, so the
frame and the journal stay (`relK_set_unowned`). An owning slot is
dropped, then the owner moves in (`tie_dropSlot`, `tie_letv_move`); its
own bit stays set, so its registration stays. -/

/-- **An exit of a body**: what an exit that leaves `n` blocks around `s`
    leaves behind is a body too, the ends of the scopes it leaves around
    `skip`, with nothing in flight; each way through it is the rest of a way
    through `s` that takes the exit. Nothing is in flight in `s`. -/
theorem SK.exitAt {P : Prog} {own : Var → Bool} {rv : Var → Option Var} {S R : List Var} :
    ∀ (s : SK) {n : Nat} {e : Stmt}, s.WF → ExitAt s.stmt n e →
      ∃ e' : SK, e'.stmt = e ∧ e'.noMid ∧ e'.Calls P S R own ∧ (∀ x ∈ e'.ovars P, x ∈ s.ovars P) ∧
        s.call? = none ∧ s.dt? = none ∧
        ∀ o p, LowK P own rv e' o p → o = none ∧ LowK P own rv s (some n) p := by
  intro s
  induction s with
  | exit =>
    intro n e _ h
    cases h
    exact ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, rfl, rfl,
      fun o p hl => by cases hl; exact ⟨rfl, .exit⟩⟩
  | seq a b iha _ =>
    intro n e hwf h
    cases h with
    | seq ha =>
      obtain ⟨e', h1, h2, h3, h4, h5, h6, h7⟩ := iha hwf.1 ha
      exact ⟨e', h1, h2, h3, fun x hx => List.mem_append_left _ (h4 x hx), h5, h6,
        fun o p hl => ⟨(h7 o p hl).1, .seqX (h7 o p hl).2⟩⟩
  | scope x s ih =>
    intro n e hwf h
    cases h with
    | scope hs =>
      obtain ⟨e', h1, h2, h3, h4, h5, h6, h7⟩ := ih hwf hs
      refine ⟨.scope x e', by rw [← h1]; rfl, h2, h3, fun y hy => ?_, h5, h6, fun o p hl => ?_⟩
      · rcases List.mem_cons.mp hy with rfl | hy
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ (h4 y hy)
      · cases hl with
        | scope ho hp => obtain ⟨rfl, hp'⟩ := h7 _ _ hp; exact ⟨rfl, .scope ho hp'⟩
        | scopeB ho hp => obtain ⟨rfl, hp'⟩ := h7 _ _ hp; exact ⟨rfl, .scopeB ho hp'⟩
  | block s ih =>
    intro n e hwf h
    cases h with
    | block hs =>
      obtain ⟨e', h1, h2, h3, h4, h5, h6, h7⟩ := ih hwf hs
      exact ⟨e', h1, h2, h3, h4, h5, h6, fun o p hl => ⟨(h7 o p hl).1, .blockX (h7 o p hl).2⟩⟩
  | mid =>
    intro n e hwf h
    cases h with
    | scope h =>
      cases h with
      | seq h =>
        have h1 := hwf.1
        rw [exitFree_not_exitAt h] at h1; cases h1
  | dtor =>
    intro n e hwf h
    cases h with
    | seq h =>
      have h1 := hwf.2.1
      rw [exitFree_not_exitAt h] at h1; cases h1
  | _ => intro _ _ _ h; cases h

/-- Slots that keep their presence in scope and ownership flags keep `JReg`. -/
theorem JReg.of_dom {own : Var → Bool} {S : List Var} {m m' : Mem} {st st' : D.JState}
    (hj : JReg own S m st)
    (hdom : ∀ z ∈ S, (m'.st z).isSome ↔ (m.st z).isSome) (hjr : st'.jr = st.jr)
    (hflg : ∀ z ∈ S, st'.fr.flg z = true ↔ (Owns m' z ∧ own z = true)) :
    JReg own S m' st' := by
  intro z hz
  refine ⟨?_, hflg z hz⟩
  rw [hdom z hz, hjr]
  exact (hj z hz).1

/-- **A borrowing slot given another value**: the frame, the journal and
    the own bits stay. -/
theorem relK_set_unowned {own : Var → Bool} {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {x : Var} (hx : x ∈ S) {sl : A2.Slot} (hsl : m.st x = some sl)
    (hox : own x = false) (hnx : ¬ Owns m x) (w : Val) :
    FrameRelR S R (m.set x ⟨false, some w⟩) st ownMap ∧
      JReg own S (m.set x ⟨false, some w⟩) st ∧
      OwnAgree own S (m.set x ⟨false, some w⟩) := by
  refine ⟨frameRelR_set hr (.inr ⟨hnx, fun v h => by simp at h⟩),
    hj.of_dom (fun z _ => ?_) rfl (fun z hz => ?_),
    ho.set ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩⟩
  · by_cases hzx : z = x
    · subst hzx; simp [Mem.set, hsl]
    · simp [Mem.set, upd_ne _ _ hzx]
  · by_cases hzx : z = x
    · subst hzx; rw [(hj z hz).2]; simp [hox]
    · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

theorem Mem.remove_set_set {m : Mem} {x y : Var} {a : Nat → Bool} {T V : A2.Slot} :
    ((({ m with alloc := a } : Mem).remove x).set y T).set x V =
      ({ (m.set y T) with alloc := a } : Mem).set x V := by
  simp only [Mem.set, Mem.remove]
  congr 1
  funext z
  simp only [A2.upd]
  by_cases hzx : z = x
  · simp [hzx]
  · by_cases hzy : z = y <;> simp [hzx, hzy]

/-- Dropping a slot with `own x = false` frees no heap addresses (`a' = m.alloc`). -/
theorem dropSlot_alloc_of_heapless {own : Var → Bool} {S : List Var} {m : Mem}
    (ho : OwnAgree own S m) {x : Var} (hx : x ∈ S) (hox : own x = false)
    {sl : A2.Slot} (hsl : m.st x = some sl) {a' : Nat → Bool} (hd : DropSlot m.alloc sl a') :
    a' = m.alloc := by
  cases hd with
  | owned hf =>
    have hids := (ho x hx _ hsl).2 hox rfl _ rfl
    rw [(frees_eq_clearIds.1 hf).1, hids]; rfl
  | moved => rfl
  | borrowed => rfl

/-- The step of an assignment from an expression into a borrowing slot: it
    runs no operation, and the slot owns nothing before or after. -/
theorem assignExpr_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {e : Expr} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.assignExpr x e).stmt (.ok m' s')) (hwf : (SK.assignExpr x e).WF)
    (hcl : (SK.assignExpr x e).Calls P S R own) (hS : ∀ z ∈ (SK.assignExpr x e).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (.assignExpr x e) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.assignExpr x e) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | assign _ hev hsl hd =>
    cases hev
    rename_i n _
    have hox : own x = false := hcl
    have ha := dropSlot_alloc_of_heapless ho hx hox hsl hd
    have hfx : st.fr.flg x = false := by
      cases hf : st.fr.flg x
      · rfl
      · have := ((hj x hx).2.mp hf).2; rw [hox] at this; cases this
    have hnx : ¬ Owns (m.set x ⟨true, none⟩) x := fun ⟨v, hv⟩ => by simp [Mem.set] at hv
    cases hd with
    | owned _ =>
      have hr0 := frameRelR_clear_heapless hr hx hfx
      have hr1 := frameRelR_set hr0 (x := x) (sl := ⟨false, some (.int n)⟩) (.inr ⟨hnx, fun _ h => by simp at h⟩)
      rw [ha]
      have hmEq : ({ m with alloc := m.alloc } : Mem).set x ⟨false, some (.int n)⟩ =
          (m.set x ⟨true, none⟩).set x ⟨false, some (.int n)⟩ := by
        simp [Mem.set]; funext z; by_cases hzx : z = x <;> simp [A2.upd, hzx]
      rw [← hmEq] at hr1
      refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignExpr, rfl, hr1,
        hj.of_dom (fun z _ => by by_cases hzx : z = x <;> simp [Mem.set, upd_ne, hzx, hsl]) rfl
          (fun z hz => by
            by_cases hzx : z = x
            · subst hzx; rw [(hj z hz).2]; simp [hox]
            · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]),
        by
          intro z hz sl' h'
          by_cases hzx : z = x
          · subst hzx; simp [Mem.set] at h'; subst h'
            exact ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩
          · exact ho z hz sl' (by simpa [Mem.set, upd_ne _ _ hzx] using h')⟩
    | moved =>
      have hnx0 : ¬ Owns m x := fun ⟨v, hv⟩ => by rw [hsl] at hv; cases hv
      obtain ⟨hr', hj', ho'⟩ := relK_set_unowned hr hj ho hx hsl hox hnx0 _
      exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignExpr, rfl, hr', hj', ho'⟩
    | borrowed =>
      have hnx0 : ¬ Owns m x := fun ⟨v, hv⟩ => by rw [hsl] at hv; cases hv
      obtain ⟨hr', hj', ho'⟩ := relK_set_unowned hr hj ho hx hsl hox hnx0 _
      exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignExpr, rfl, hr', hj', ho'⟩

/-- **An owning slot given a new value in place** (a push/edit into its `Vec`,
    whose value carries heap addresses `v.ids ≠ []`): every slot owns exactly
    when it did, so the frame relates to the same D state (`frameRelR_reown`),
    and the journal and `OwnAgree` stay. -/
theorem relK_reval {own : Var → Bool} {S R : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {x : Var} {v v' : Val}
    (hx : m.st x = some ⟨true, some v⟩) (hv_ne : v.ids ≠ [])
    (hx' : m'.st x = some ⟨true, some v'⟩)
    (hz : ∀ z, z ≠ x → m'.st z = m.st z) (hh : HeapOK m') :
    ∃ ownMap', FrameRelR S R m' st ownMap' ∧ JReg own S m' st ∧ OwnAgree own S m' := by
  have hown : ∀ z ∈ S, Owns m z ↔ Owns m' z := by
    intro z _
    by_cases hzx : z = x
    · subst hzx; exact ⟨fun _ => ⟨v', hx'⟩, fun _ => ⟨v, hx⟩⟩
    · simp only [Owns, hz z hzx]
  have hhl : ∀ z ∈ S, st.fr.flg z = false → ∀ w, m'.st z = some ⟨true, some w⟩ → w.ids = [] := by
    intro z hzS hfz w hw
    by_cases hzx : z = x
    · subst hzx
      rcases (ownIff_of (hr.rel.ownIff z hzS)).1 v hx with ⟨h0, _⟩ | ⟨_, _, _, ht, _⟩
      · exact absurd h0 hv_ne
      · simp [scrub, hfz] at ht
    · rw [hz z hzx] at hw
      rcases (ownIff_of (hr.rel.ownIff z hzS)).1 w hw with ⟨h0, _⟩ | ⟨_, _, _, ht, _⟩
      · exact h0
      · simp [scrub, hfz] at ht
  obtain ⟨ow', hr'⟩ := frameRelR_reown hr hown hhl hh
  refine ⟨ow', hr', hj.of_dom (fun z _ => ?_) rfl (fun z hzS => ?_), fun z hz' sl h => ?_⟩
  · by_cases hzx : z = x
    · subst hzx; simp [hx, hx']
    · simp [hz z hzx]
  · rw [(hj z hzS).2, hown z hzS]
  · by_cases hzx : z = x
    · subst hzx; rw [hx'] at h; cases h
      refine ⟨fun _ => rfl, fun hof _ _ _ => ?_⟩
      exact absurd ((ho z hz' _ hx).2 hof rfl v rfl) hv_ne
    · rw [hz z hzx] at h; exact ho z hz' sl h

/-- Taking a heapless value from `y` (`own y = false`) leaves the D state,
    `FrameRelR`, `JReg`, and `OwnAgree` intact. -/
theorem takeVal_relK {own : Var → Bool} {S R : List Var} {m m1 : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {y : Var} (hy : y ∈ S) (hoy : own y = false) {w : Val}
    (ht : TakeVal m y w m1) :
    FrameRelR S R m1 st ownMap ∧ JReg own S m1 st ∧ OwnAgree own S m1 := by
  cases ht with
  | own hsl =>
    have hfy : st.fr.flg y = false := by
      cases hf : st.fr.flg y
      · rfl
      · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
    refine ⟨frameRelR_clear_heapless hr hy hfy,
      hj.of_dom (fun z _ => by by_cases hzy : z = y <;> simp [Mem.set, upd_ne, hzy, hsl]) rfl
        (fun z hz => by
          by_cases hzy : z = y
          · subst hzy; rw [(hj z hz).2]; simp [hoy]
          · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzy]),
      ho.set ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩⟩
  | bor _ _ => exact ⟨hr, hj, ho⟩

/-- The step of a push of an element that owns no heap addresses: it runs no
    operation; the `Vec`'s slot keeps its block, which now holds one more
    element, perhaps in a new buffer (`pushRealloc`). -/
theorem push_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x y : Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.push x y).stmt (.ok m' s')) (hwf : (SK.push x y).WF)
    (hcl : (SK.push x y).Calls P S R own) (hS : ∀ z ∈ (SK.push x y).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hh : HeapOK m') (hr : RelK own S R (.push x y) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.push x y) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hy : y ∈ S := hS y (by simp [SK.ovars])
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hoy : own y = false := hcl
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | push ht hx _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy ht
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx (by simp [Val.ids])
      (by simp [Mem.set]; exact rfl) (fun z hz => by simp [Mem.set, upd_ne _ _ hz]) hh
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .push, rfl, hr', hj', ho'⟩
  | pushRealloc ht hx _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy ht
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx (by simp [Val.ids])
      (by simp [Mem.set]; exact rfl) (fun z hz => by simp [Mem.set, upd_ne _ _ hz]) hh
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .push, rfl, hr', hj', ho'⟩

/-- A store whose heap keeps every address a live block owns relates to the
    same frame. -/
theorem frameRelR_alloc {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) {a : Nat → Bool}
    (ha : ∀ b ∈ st.live, ∀ i ∈ ownMap b, a i = true) :
    FrameRelR S R { m with alloc := a } st ownMap :=
  ⟨h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup,
    { h.rel with addrLive := fun b hb i hi => ⟨ha b hb i hi, (h.rel.addrLive b hb i hi).2⟩ }⟩

/-- The step of a free of an owning slot's `Vec` (`Step.free`): what the slot
    held is handed over through the register `r` and freed
    (`read x; copy r x; off x; sink r; off r`, `tie_reg_sink`), as a `sink`
    argument is; the slot keeps its own bit, so its registration stays. -/
theorem free_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x r : Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.free x r).stmt (.ok m' s')) (hwf : (SK.free x r).WF)
    (hcl : (SK.free x r).Calls P S R own) (hS : ∀ z ∈ (SK.free x r).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (.free x r) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.free x r) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have ⟨hox, hrR⟩ : own x = true ∧ r ∈ R := hcl
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | free hxv hf =>
    have hfx0 : st.fr.flg x = true := (hj x hx).2.mpr ⟨⟨_, hxv⟩, hox⟩
    obtain ⟨st1, b, hbL, -, hids, hrunJ1, hlive1, hr1⟩ := tie_reg_sink hr hx hrR hxv hfx0
    obtain ⟨haEq, _, _⟩ := frees_eq_clearIds.1 hf
    have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree]) hrunJ1
    refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim,
      freeOps x r, st1, _, fun _ p2 h2 => by cases h2; exact .free hox, hrunJ1,
      frameRelR_alloc hr1 (fun c hc i hi => ?_), ?_, ?_⟩
    · rw [hlive1, hr.rel.nodup.mem_erase_iff] at hc
      have hni : i ∉ _ := fun hm => hr.rel.addrDisj c hc.2 b hbL hc.1 i hi (hids ▸ hm)
      simp [haEq, clearIds_apply, (hr.rel.addrLive c hc.2 i hi).1, hni]
    · refine hj.of_dom (fun z _ => ?_) hjr1 (fun z hz => ?_)
      · by_cases hzx : z = x
        · subst hzx; simp [Mem.set, hxv]
        · simp [Mem.set, upd_ne _ _ hzx]
      · have hzr : z ≠ r := fun e => hr.disj r hrR (e ▸ hz)
        rw [run_freeOps_flg hrunJ1]
        by_cases hzx : z = x
        · subst hzx; simp [Owns, Mem.set]
        · simp only [hzx, hzr, or_self, ite_false]; rw [(hj z hz).2]
          simp [Owns, Mem.set, upd_ne _ _ hzx]
    · exact OwnAgree.set (m := ({ m with alloc := _ } : Mem)) ho
        ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩

/-- The step of a change of a `Vec`'s elements through a borrow: it runs no
    operation. The owner's slot keeps its block, which now holds the new
    elements. -/
theorem edit_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {b : Bool} {x : Var} {e : Edit} {m m' : Mem} {s' : Stmt} {st : D.JState}
    {ownMap : Nat → List Nat}
    (h : Step P m (SK.edit b x e).stmt (.ok m' s')) (hwf : (SK.edit b x e).WF)
    (hcl : (SK.edit b x e).Calls P S R own) (hS : ∀ z ∈ (SK.edit b x e).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hh : HeapOK m') (hr : RelK own S R (.edit b x e) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.edit b x e) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have fin : ∀ {m1 M : Mem} {o : Var} {T T' : Val},
      FrameRelR S R m1 st ownMap → JReg own S m1 st → OwnAgree own S m1 →
      (∀ z, M.st z = m1.st z) → m1.st o = some ⟨true, some T⟩ → T.ids ≠ [] →
      HeapOK (M.set o ⟨true, some T'⟩) →
      DeadX .skip ∨ ∃ s2 : SK, s2.stmt = .skip ∧ s2.WF ∧ s2.Calls P S R own ∧
        (∀ z ∈ s2.ovars P, z ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
          LowK P own rv (.edit b x e) o (ops ++ p2)) ∧ runJOps ops st = some st' ∧
          RelK own S R s2 (M.set o ⟨true, some T'⟩) st' ownMap' := by
    intro m1 M o T T' hr1 hj1 ho1 hM hx hne hh'
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx hne (by simp [Mem.set]; exact rfl)
      (fun z hz => by simp [Mem.set, upd_ne _ _ hz, hM]) hh'
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .edit, rfl, hr', hj', ho'⟩
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | editPush ht hn _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    exact fin hr1 hj1 ho1 (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editPushRealloc ht hn _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    exact fin hr1 hj1 ho1 (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editTrunc _ hn _ _ => exact fin hr hj ho (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editSet _ _ ht hn _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    exact fin hr1 hj1 ho1 (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editSetOOB _ ht hn _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    have hne := NodeOf.ids_ne_nil hn
    obtain ⟨-, -, hx, -⟩ := hn
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx hne (by exact hx) (fun _ _ => by rfl) hh
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .edit, rfl, hr', hj', ho'⟩

/-- The step of a panic: none ends normally; only a reap goes in front of it. -/
theorem panic_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m SK.panic.stmt (.ok m' s')) (hwf : SK.panic.WF)
    (hcl : SK.panic.Calls P S R own) (hS : ∀ z ∈ SK.panic.ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R .panic m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv .panic o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)

/-- The step of an assignment from a variable: into an owning drop-flagged slot
    it drops what the slot held and moves the owner in (`drop x; off x; copy x
    y; off y`); into a non-drop-flagged slot (borrowed or heapless owner) it
    runs nothing. -/
theorem assignVar_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x y : Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.assignVar x y).stmt (.ok m' s')) (hwf : (SK.assignVar x y).WF)
    (hcl : (SK.assignVar x y).Calls P S R own) (hS : ∀ z ∈ (SK.assignVar x y).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (.assignVar x y) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.assignVar x y) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hy : y ∈ S := hS y (List.mem_cons_of_mem _ List.mem_cons_self)
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hcl0 := hcl
  obtain ⟨hne, hoxy⟩ := hcl
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl0 hS hlt hr hj ho)
  | @assign _ _ _ v _ sl a' _ hev hsl hd =>
    cases hev with
    | moveOwn hyv =>
      have hsl' : m.st x = some sl := by simpa [Mem.set, upd_ne _ _ hne] using hsl
      cases hox : own x with
      | true =>
        have hoy : own y = true := hoxy.symm.trans hox
        obtain ⟨fr1, live1, hrun1, hrel1, -⟩ := tie_dropSlot hr.rel hx hsl' hd
        obtain ⟨st1, hrunJ1, hr1⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
          (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun1 hrel1
        have hm0x : ((({ m with alloc := a' } : Mem).remove x)).st x = none := by
          simp [Mem.remove, A2.upd]
        have hm0y : ((({ m with alloc := a' } : Mem).remove x)).st y = some ⟨true, some v⟩ := by
          simpa [Mem.remove, upd_ne _ _ (Ne.symm hne)] using hyv
        obtain ⟨fr2, live2, hrun2, -, hrel2⟩ := tie_letv_move hr1.rel hx hy hne hm0x hm0y
        obtain ⟨st2, hrunJ2, hr2⟩ := lift2 hr1 (o1 := .copy x y) (o2 := .off y)
          (by
            intro o ho z hz
            simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
            rcases ho with rfl | rfl <;> simp [D.Op.slots] at hz <;> rcases hz with rfl | rfl <;>
              assumption)
          hrun2 hrel2
        rw [Mem.remove_set_set] at hr2
        have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrunJ1
        have hjr2 : st2.jr = st1.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrunJ2
        have hfy0 : st.fr.flg y = true := (hj y hy).2.mpr ⟨⟨v, hyv⟩, hoy⟩
        refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim,
          [.drop x, .off x, .copy x y, .off y], st2, _,
          fun _ p2 h2 => by cases h2; exact .assignVar hox, ?_, hr2, ?_, ?_⟩
        · show runJOps ([D.Op.toJOp (.drop x), D.Op.toJOp (.off x)] ++
            [D.Op.toJOp (.copy x y), D.Op.toJOp (.off y)]) st = some st2
          rw [runJOps_append, hrunJ1]; exact hrunJ2
        · refine hj.of_dom (fun z _ => ?_) (hjr2.trans hjr1) (fun z hz => ?_)
          · by_cases hzx : z = x
            · subst hzx; simp [Mem.set, hsl']
            · by_cases hzy : z = y
              · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
              · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · simp only [run2_copy_off_flg hne hrunJ2, run2_drop_off_flg hrunJ1]
            by_cases hzx : z = x
            · subst hzx; simp [Ne.symm hne, hfy0, hox, Owns, Mem.set]
            · by_cases hzy : z = y
              · subst hzy; simp [hzx, Owns, Mem.set]
              · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]
                simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · exact OwnAgree.set (m := ({ (m.set y ⟨true, none⟩) with alloc := a' } : Mem))
            (OwnAgree.set (m := m) ho ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩)
            ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩
      | false =>
        have hoy : own y = false := hoxy.symm.trans hox
        have ha := dropSlot_alloc_of_heapless ho hx hox hsl' hd
        have hv0 : v.ids = [] := (ho y hy _ hyv).2 hoy rfl v rfl
        have hfx : st.fr.flg x = false := by
          cases hf : st.fr.flg x
          · rfl
          · have := ((hj x hx).2.mp hf).2; rw [hox] at this; cases this
        have hfy : st.fr.flg y = false := by
          cases hf : st.fr.flg y
          · rfl
          · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
        have hr1 := frameRelR_clear_heapless hr hy hfy
        have hr2 := frameRelR_set_heapless hr1 hx hfx hv0
        have hmEq : ({ (m.set y ⟨true, none⟩) with alloc := a' } : Mem).set x ⟨true, some v⟩ =
            (m.set y ⟨true, none⟩).set x ⟨true, some v⟩ := by
          cases m; simp only [Mem.set]; congr 1
        rw [← hmEq] at hr2
        refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
          fun _ p2 h2 => by cases h2; exact .assignVarB hox, rfl, hr2, ?_, ?_⟩
        · refine hj.of_dom (fun z _ => ?_) rfl (fun z hz => ?_)
          · by_cases hzx : z = x
            · subst hzx; simp [Mem.set, hsl']
            · by_cases hzy : z = y
              · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
              · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · by_cases hzx : z = x
            · subst hzx; rw [(hj z hz).2]; simp [hox]
            · by_cases hzy : z = y
              · subst hzy; rw [(hj z hz).2]; simp [hoy]
              · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · exact OwnAgree.set (m := ({ (m.set y ⟨true, none⟩) with alloc := a' } : Mem))
            (OwnAgree.set (m := m) ho ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩)
            ⟨fun _ => rfl, fun _ _ w hw => by cases hw; exact hv0⟩
    | copy hyv =>
      have hoy : own y = false := by
        cases h : own y
        · rfl
        · have := (ho y hy _ hyv).1 h; simp at this
      have hox : own x = false := hoxy.trans hoy
      have ha := dropSlot_alloc_of_heapless ho hx hox hsl hd
      have hfx : st.fr.flg x = false := by
        cases hf : st.fr.flg x
        · rfl
        · have := ((hj x hx).2.mp hf).2; rw [hox] at this; cases this
      have hnx : ¬ Owns (m.set x ⟨true, none⟩) x := fun ⟨w, hw⟩ => by simp [Mem.set] at hw
      have hr0 := frameRelR_clear_heapless hr hx hfx
      have hr1 := frameRelR_set hr0 (x := x) (sl := ⟨false, some v⟩) (.inr ⟨hnx, fun _ h => by simp at h⟩)
      have hmEq : ({ m with alloc := a' } : Mem).set x ⟨false, some v⟩ =
          (m.set x ⟨true, none⟩).set x ⟨false, some v⟩ := by
        rw [ha]; simp [Mem.set]; funext z; by_cases hzx : z = x <;> simp [A2.upd, hzx]
      rw [← hmEq] at hr1
      refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignVarB hox, rfl, hr1,
        hj.of_dom (fun z _ => by by_cases hzx : z = x <;> simp [Mem.set, upd_ne, hzx, hsl]) rfl
          (fun z hz => by
            by_cases hzx : z = x
            · subst hzx; rw [(hj z hz).2]; simp [hox]
            · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]),
        by
          intro z hz sl' h'
          by_cases hzx : z = x
          · subst hzx; simp [Mem.set] at h'; subst h'
            exact ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩
          · exact ho z hz sl' (by simpa [Mem.set, upd_ne _ _ hzx] using h')⟩

/-- The step of a binding to a new value: `new x; jpush x x`. -/
theorem letNew_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {t : Ty} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letNew x t body).stmt (.ok m' s')) (hwf : (SK.letNew x t body).WF)
    (hcl : (SK.letNew x t body).Calls P S R own) (hS : ∀ z ∈ (SK.letNew x t body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.letNew x t body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letNew x t body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | letv hnone hev =>
    cases hev with
    | new hes =>
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_new hr.rel hx hnone t hes
    obtain ⟨st1, hrun1, hr1⟩ := lift1 hr (o := .new x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
    have hfr := JReg.fresh hr hj hnone
    obtain ⟨st2, hrun2, -, hjr2, hr2⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfr)
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2,
      fun y hy => hS y hy, [.new x, .jpush x x], st2, _,
      fun _ p2 h2 => .letNew h2,
      by show runJOps ([D.Op.toJOp (.new x)] ++ [.jpush x x]) st = some st2
         rw [runJOps_append, hrun1]; exact hrun2,
      by rw [RelK.of_noMid (s := .scope x body) hwf]
         refine ⟨hr2, hj.x.bind hfr (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
           (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hcl.1⟩) (fun z hz => ?_),
           ho.set ⟨fun _ => rfl, fun hof => by rw [hcl.1] at hof; cases hof⟩⟩
         rw [run_jpush_flg hrun2, run1_new_flg hrun1]
         by_cases hzx : z = x
         · subst hzx; simp [hcl.1, Owns, Mem.set]
         · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]⟩

/-- The step of a binding to an expression's value: `put x`. -/
theorem letExpr_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {e : Expr} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letExpr x e body).stmt (.ok m' s')) (hwf : (SK.letExpr x e body).WF)
    (hcl : (SK.letExpr x e body).Calls P S R own) (hS : ∀ z ∈ (SK.letExpr x e body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.letExpr x e body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letExpr x e body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | letv hnone hev =>
    cases hev
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr.rel hx hnone _
    obtain ⟨st', hrun, hr2⟩ := lift1 hr (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2,
      fun y hy => hS y hy, [.put x], st', _,
      fun _ p2 h2 => .letExpr h2, hrun,
      by rw [RelK.of_noMid (s := .scope x body) hwf]
         refine ⟨hr2, hj.x.bind (JReg.fresh hr hj hnone)
           (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hcl.1⟩) (fun z hz => ?_),
           ho.set ⟨fun ht => (by rw [hcl.1] at ht; cases ht), fun _ hf => by cases hf⟩⟩
         rw [run1_put_flg hrun]
         by_cases hzx : z = x
         · subst hzx; simp [hcl.1]
         · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]⟩

/-- A lent binding's right-hand side evaluates without changing the store, to
    a value that owns nothing. -/
theorem Lend.eval {m m1 : Mem} {l : Lend} {v : Val} {o : Bool}
    (h : EvalR m l.rhs (.ok v o m1)) : o = false ∧ m1 = m := by
  cases l <;> cases h <;> exact ⟨rfl, rfl⟩

/-- The step of a lent binding (a view, a field read, a borrow): `put x`, as
    an expression's. Each evaluates without changing the store, to a value
    that owns nothing. -/
theorem letLend_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {l : Lend} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letLend x l body).stmt (.ok m' s')) (hwf : (SK.letLend x l body).WF)
    (hcl : (SK.letLend x l body).Calls P S R own) (hS : ∀ z ∈ (SK.letLend x l body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.letLend x l body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letLend x l body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | letv hnone hev =>
    obtain ⟨rfl, rfl⟩ := Lend.eval hev
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr.rel hx hnone _
    obtain ⟨st', hrun, hr2⟩ := lift1 hr (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2,
      fun y hy => hS y hy, [.put x], st', _,
      fun _ p2 h2 => .letLend h2, hrun,
      by rw [RelK.of_noMid (s := .scope x body) hwf]
         refine ⟨hr2, hj.x.bind (JReg.fresh hr hj hnone)
           (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hcl.1⟩) (fun z hz => ?_),
           ho.set ⟨fun ht => (by rw [hcl.1] at ht; cases ht), fun _ hf => by cases hf⟩⟩
         rw [run1_put_flg hrun]
         by_cases hzx : z = x
         · subst hzx; simp [hcl.1]
         · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]⟩

/-- Every valid borrowed value carries no heap addresses (`Val.ids = []`). -/
theorem _root_.A2.ValOK.ids_nil {m : Mem} {t : Ty} {v : Val} {P H : List Dep}
    (h : ValOK m t v P H) : v.ids = [] := by
  induction h <;> simp_all [Val.ids]

theorem bor_ids_nil {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry}
    (hE : Γ y = some E) (hl : E.live = true) {v : Val} (hv : m.st y = some ⟨false, some v⟩) :
    v.ids = [] := by
  obtain ⟨sl, hsl, -, hok⟩ := hi.slot y E hE
  rw [hv] at hsl; cases hsl
  obtain ⟨v', hv', hok'⟩ := hok.2.2 rfl hl
  simp only at hv'; cases hv'
  exact hok'.ids_nil

theorem pushArg_live_back {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty}
    {D : List Dep} (hp : PushArg Γ F y Ey t D Γ1) {z : Var} {Ez : Entry}
    (hEz : Γ1 z = some Ez) (hlz : Ez.live = true) : ∃ E0, Γ z = some E0 ∧ E0.live = true := by
  cases hp with
  | int => exact ⟨Ez, hEz, hlz⟩
  | slice _ => exact ⟨Ez, hEz, hlz⟩
  | move _ _ _ _ _ _ =>
    by_cases hzy : z = y
    · subst hzy; simp [A2.setE, A2.upd] at hEz; subst hEz; simp at hlz
    · simp only [A2.setE, A2.upd, hzy, ite_false, A2.kill, Option.map_eq_some_iff] at hEz
      obtain ⟨E0, h0, heq⟩ := hEz
      refine ⟨E0, h0, ?_⟩
      simp only [A2.killE] at heq
      split at heq <;> (subst heq; simp_all)

/-- Every operand of a typed `Make` RHS that holds a borrowed value carries no
    heap addresses (`v.ids = []`). -/
theorem make_args_live {m : Mem} {Γ Γ1 : Ctx} {F : List Var} {mk : Make} {E : Entry}
    (hi : MInv m Γ) (hrt : RhsT Γ F mk.rhs E Γ1) :
    ∀ y ∈ mk.args, ∀ v, m.st y = some ⟨false, some v⟩ → v.ids = [] := by
  cases mk with
  | pair y z =>
    cases hrt with
    | pair hEy hly hp1 hEz hlz _ _ =>
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · exact bor_ids_nil hi hEy hly hv
      · obtain ⟨Ez0, hEz0, hlz0⟩ := pushArg_live_back hp1 hEz hlz
        exact bor_ids_nil hi hEz0 hlz0 hv
  | pack fs te ms y cs =>
    cases hrt with
    | pack hEy hly _ _ _ _ =>
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      subst ha; exact bor_ids_nil hi hEy hly hv
  | inl y b =>
    cases hrt with
    | inl hEy hly _ _ =>
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      subst ha; exact bor_ids_nil hi hEy hly hv
  | inr a y =>
    cases hrt with
    | inr hEy hly _ _ =>
      intro u hu v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at hu
      subst hu; exact bor_ids_nil hi hEy hly hv

/-- Every operand of a typed `letv x mk.rhs b` that holds a borrowed value
    carries no heap addresses (`ValOK.ids_nil`). -/
theorem letMake_args_bor_ids_nil {P : Prog} {m : Mem} {x : Var} {mk : Make} {b : Stmt}
    (ht : TypedAt P m (.letv x mk.rhs b)) :
    ∀ y ∈ mk.args, ∀ v, m.st y = some ⟨false, some v⟩ → v.ids = [] := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.letv x mk.rhs b = s0 at ht
  induction ht with
  | letv _ _ _ hrt _ _ _ => cases hs; exact make_args_live hi hrt
  | @letk _ Γ _ F _ y z _ Ey Ez _ zs sw _ _ _ hy hys hz hzl _ _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases sw <;> simp [Make.rhs, Rhs.kpair] at hs
    all_goals
      obtain ⟨_, ⟨rfl, rfl⟩, _⟩ := hs
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
  | @letks _ Γ _ F _ y z _ Ey Ez _ sw _ _ _ hy hys hz hzl _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases sw <;> simp [Make.rhs, Rhs.kpair] at hs
    all_goals
      obtain ⟨_, ⟨rfl, rfl⟩, _⟩ := hs
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
  | @letki _ Γ _ F _ y _ Ey a bk _ _ _ hy hys _ _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases bk <;> simp [Make.rhs, Rhs.kinj] at hs
    all_goals
      obtain ⟨_, ⟨rfl, rfl⟩, _⟩ := hs
      intro u hu v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at hu
      subst hu
      exact bor_ids_nil hi hEy' hly hv
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases mk <;> simp [Make.rhs] at hs

/-- Taking a heapless value from `y` (`own y = false`) yields `v.ids = []` and
    keeps `FrameRelR`, `JReg`, `OwnAgree`, `m.st x = none`, and borrowed slots. -/
theorem takeVal_heapless {own : Var → Bool} {S R : List Var} {m m1 : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {y : Var} (hy : y ∈ S) (hoy : own y = false) {w : Val}
    (hbor : ∀ v', m.st y = some ⟨false, some v'⟩ → v'.ids = []) (ht : TakeVal m y w m1) :
    w.ids = [] ∧ FrameRelR S R m1 st ownMap ∧ JReg own S m1 st ∧ OwnAgree own S m1 ∧
      (∀ z, m.st z = none → m1.st z = none) ∧
      (∀ z v', m1.st z = some ⟨false, some v'⟩ → m.st z = some ⟨false, some v'⟩) := by
  obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy ht
  cases ht with
  | own hsl =>
    refine ⟨(ho y hy _ hsl).2 hoy rfl w rfl, hr1, hj1, ho1, fun z hz => ?_, fun z v' hz => ?_⟩
    · have hzy : z ≠ y := fun e => by subst e; rw [hsl] at hz; cases hz
      simp [Mem.set, upd_ne _ _ hzy, hz]
    · by_cases hzy : z = y
      · subst hzy; simp [Mem.set] at hz
      · simpa [Mem.set, upd_ne _ _ hzy] using hz
  | bor hsl _ =>
    exact ⟨hbor w hsl, hr1, hj1, ho1, fun _ h => h, fun _ _ h => h⟩

/-- The step of a heapless compound value binding (`.pair`, `.pack`, `.inl`,
    `.inr` with `own = false` on result and operands): `put x` (AGORA-1194). -/
theorem letMake_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {mk : Make} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letMake x mk body).stmt (.ok m' s')) (hwf : (SK.letMake x mk body).WF)
    (hcl : (SK.letMake x mk body).Calls P S R own) (hS : ∀ z ∈ (SK.letMake x mk body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (ht : TypedAt P m (SK.letMake x mk body).stmt)
    (hr : RelK own S R (SK.letMake x mk body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letMake x mk body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_append_right _ h)))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | letv hnone hev =>
    rename_i m2 v o
    have hbor := letMake_args_bor_ids_nil ht
    have hstep : o = true ∧ v.ids = [] ∧ FrameRelR S R m2 st ownMap ∧ JReg own S m2 st ∧
        OwnAgree own S m2 ∧ m2.st x = none := by
      cases mk with
      | pair y z =>
        cases hev with
        | pair ht1 ht2 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hz : z ∈ S := hS z (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.1 y (by simp [Make.args])
          have hoz : own z = false := hcl.2.1 z (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, hb1⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          obtain ⟨hv2, hr2, hj2, ho2, hn2, _⟩ :=
            takeVal_heapless hr1 hj1 ho1 hz hoz
              (fun v' h' => hbor z (by simp [Make.args]) v' (hb1 z v' h')) ht2
          exact ⟨rfl, by simp [Val.ids, hv1, hv2], hr2, hj2, ho2, hn2 x (hn1 x hnone)⟩
      | pack fs te ms y cs =>
        cases hev with
        | pack ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.1 y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone⟩
      | inl y b =>
        cases hev with
        | inl ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.1 y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone⟩
      | inr a y =>
        cases hev with
        | inr ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.1 y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone⟩
    obtain ⟨rfl, hids, hr2, hj2, ho2, hnone2⟩ := hstep
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_heapless hr2.rel hx hnone2 hids
    obtain ⟨st', hrun, hr3⟩ := lift1 hr2 (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2, hSc, [.put x], st', ownMap,
      fun _ p2 h2 => .letMake h2, hrun, ?_⟩
    rw [RelK.of_noMid (s := .scope x body) hwf]
    refine ⟨hr3, hj2.x.bind (JReg.fresh hr2 hj2 hnone2)
      (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hcl.1⟩) (fun z hz => ?_),
      ho2.set ⟨fun _ => rfl, fun _ _ w hw => by cases hw; exact hids⟩⟩
    rw [run1_put_flg hrun]
    by_cases hzx : z = x
    · subst hzx; simp [hcl.1]
    · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

/-- The step of a binding to a variable: a drop-flagged owner moves in and is
    registered, or a borrow / heapless owner moves/copies without registration. -/
theorem letVar_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x y : Var} {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letVar x y body).stmt (.ok m' s')) (hwf : (SK.letVar x y body).WF)
    (hcl : (SK.letVar x y body).Calls P S R own) (hS : ∀ z ∈ (SK.letVar x y body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.letVar x y body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letVar x y body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hy : y ∈ S := hS y (List.mem_cons_of_mem _ List.mem_cons_self)
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_cons_of_mem _ h)))
  have hops : ∀ o ∈ [D.Op.copy x y, .off y], ∀ z ∈ o.slots, z ∈ S := by
    intro o ho z hz
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
    rcases ho with rfl | rfl <;> simp [D.Op.slots] at hz <;> rcases hz with rfl | rfl <;> assumption
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | letv hnone hev =>
    have hfr := JReg.fresh hr hj hnone
    cases hev with
    | moveOwn hyv =>
      have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
      obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_move hr.rel hx hy hne hnone hyv
      obtain ⟨st1, hrun1, hr1⟩ := lift2 hr hops hrun hr'
      have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
      cases hox : own x with
      | true =>
        have hoy : own y = true := hcl.1.symm.trans hox
        have hfy0 : st.fr.flg y = true := (hj y hy).2.mpr ⟨⟨_, hyv⟩, hoy⟩
        obtain ⟨st2, hrun2, -, hjr2, hr2⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfr)
        refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2, hSc,
          [.copy x y, .off y, .jpush x x], st2, ownMap, fun _ p2 h2 => .letVar hox h2, ?_, ?_⟩
        · show runJOps ([D.Op.toJOp (.copy x y), D.Op.toJOp (.off y)] ++ [.jpush x x]) st = some st2
          rw [runJOps_append, hrun1]; exact hrun2
        · rw [RelK.of_noMid (s := .scope x body) hwf]
          refine ⟨hr2, hj.x.bind hfr (fun z _ hzx => ?_) (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hox⟩)
            (fun z hz => ?_),
            (ho.set ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩).set
              ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩⟩
          · by_cases hzy : z = y
            · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
            · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · rw [run_jpush_flg hrun2, run2_copy_off_flg hne hrun1]
            by_cases hzx : z = x
            · subst hzx; simp [hfy0, hox, Owns, Mem.set]
            · by_cases hzy : z = y
              · subst hzy; simp [hzx, Owns, Mem.set]
              · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]
                simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
      | false =>
        have hoy : own y = false := hcl.1.symm.trans hox
        have hv0 : _ := (ho y hy _ hyv).2 hoy rfl _ rfl
        have hfy0 : st.fr.flg y = false := by
          cases hf : st.fr.flg y
          · rfl
          · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
        refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2, hSc,
          [.copy x y, .off y], st1, ownMap, fun _ p2 h2 => .letVarB hox h2, hrun1, ?_⟩
        rw [RelK.of_noMid (s := .scope x body) hwf]
        refine ⟨hr1, hj.x.bind hfr (fun z _ hzx => ?_) (.inr ⟨hjr1, hox⟩) (fun z hz => ?_),
          (ho.set ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩).set
            ⟨fun _ => rfl, fun _ _ w hw => by cases hw; exact hv0⟩⟩
        · by_cases hzy : z = y
          · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
          · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · rw [run2_copy_off_flg hne hrun1]
          by_cases hzx : z = x
          · subst hzx; simp [hfy0, hox]
          · by_cases hzy : z = y
            · subst hzy; simp [hzx, hoy]
            · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]
              simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
    | copy hyv =>
      have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
      obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_copy hr.rel hx hy hne hnone hyv
      obtain ⟨st1, hrun1, hr1⟩ := lift2 hr hops hrun hr'
      have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
      have hoy : own y = false := by
        cases h : own y
        · rfl
        · have := (ho y hy _ hyv).1 h; simp at this
      have hox : own x = false := hcl.1.trans hoy
      have hfy0 : st.fr.flg y = false := by
        cases hf : st.fr.flg y
        · rfl
        · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
      refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2, hSc,
        [.copy x y, .off y], st1, ownMap, fun _ p2 h2 => .letVarB hox h2, hrun1, ?_⟩
      rw [RelK.of_noMid (s := .scope x body) hwf]
      refine ⟨hr1, hj.x.bind hfr (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
        (.inr ⟨hjr1, hox⟩) (fun z hz => ?_),
        ho.set ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩⟩
      rw [run2_copy_off_flg hne hrun1]
      by_cases hzx : z = x
      · subst hzx; simp [hfy0, hox]
      · by_cases hzy : z = y
        · subst hzy; simp [hzx, hoy]
        · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

/-- A branch that A2 takes into its first arm is on a condition that may be
    true: a literal it evaluates is that literal. -/
theorem _root_.A2.Expr.mayT_of_eval {m : Mem} {c : Expr} {n : Nat} (h : Eval m c n) (hn : n ≠ 0) :
    c.mayT = true := by
  cases c with
  | lit k => cases h; simpa [Expr.mayT] using hn
  | _ => rfl

/-- …and into its second, on one that may be false. -/
theorem _root_.A2.Expr.mayF_of_eval {m : Mem} {c : Expr} (h : Eval m c 0) : c.mayF = true := by
  cases c with
  | lit k => cases h; rfl
  | _ => rfl

/-- The step of a branch: it runs no operation. -/
theorem ite_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {c : Expr} {a b : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.ite c a b).stmt (.ok m' s')) (hwf : (SK.ite c a b).WF)
    (hcl : (SK.ite c a b).Calls P S R own) (hS : ∀ z ∈ (SK.ite c a b).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.ite c a b) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.ite c a b) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hSa : ∀ x ∈ a.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_left _ hx)
  have hSb : ∀ x ∈ b.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_right _ hx)
  cases h with
  | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | iteT he hn =>
    refine .inr ⟨a, rfl, SK.WF.of_noMid hwf.1, hcl.1, hSa, [], st, ownMap,
      fun _ p2 h2 => .iteT (Expr.mayT_of_eval he hn) h2, rfl, ?_⟩
    exact (RelK.of_noMid hwf.1).mpr ((RelK.of_noMid (s := .ite c a b) hwf).mp hr)
  | iteF he =>
    refine .inr ⟨b, rfl, SK.WF.of_noMid hwf.2, hcl.2, hSb, [], st, ownMap,
      fun _ p2 h2 => .iteF (Expr.mayF_of_eval he) h2, rfl, ?_⟩
    exact (RelK.of_noMid hwf.2).mpr ((RelK.of_noMid (s := .ite c a b) hwf).mp hr)

/-- The step of a loop with a condition: it unfolds one round and runs no
    operation. -/
theorem while_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {c : Expr} {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.while c body).stmt (.ok m' s')) (hwf : (SK.while c body).WF)
    (hcl : (SK.while c body).Calls P S R own) (hS : ∀ z ∈ (SK.while c body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.while c body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.while c body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  cases h with
  | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | «while» =>
    refine .inr ⟨.ite c (.seq body (.while c body)) .skip, rfl, ⟨⟨hwf, hwf⟩, trivial⟩, ⟨⟨hcl, hcl⟩, trivial⟩,
      ?_, [], st, ownMap, ?_, rfl, ?_⟩
    · intro x hx
      rcases List.mem_append.mp hx with hx | hx
      · exact (List.mem_append.mp hx).elim (hS x) (hS x)
      · exact (List.not_mem_nil hx).elim
    · intro _ p2 h2
      cases h2 with
      | iteT _ h2 =>
        cases h2 with
        | seq hp hq => rw [List.nil_append]; exact .whileRound hp hq
        | seqX hp => exact .whileX hp
      | iteF _ h2 => cases h2; exact .whileExit
    · exact (RelK.of_noMid (s := .ite c (.seq body (.while c body)) .skip) ⟨⟨hwf, hwf⟩, trivial⟩).mpr
        ((RelK.of_noMid (s := .while c body) hwf).mp hr)

/-- The step of a loop with no condition: it unfolds one round and runs no
    operation. -/
theorem loop_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.loop body).stmt (.ok m' s')) (hwf : (SK.loop body).WF)
    (hcl : (SK.loop body).Calls P S R own) (hS : ∀ z ∈ (SK.loop body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK own S R (SK.loop body) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.loop body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  cases h with
  | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | loop =>
    refine .inr ⟨.seq body (.loop body), rfl, ⟨SK.WF.of_noMid hwf, hwf⟩, ⟨hcl, hcl⟩,
      fun z hz => hS z ((List.mem_append.mp hz).elim id id), [], st, ownMap, ?_, rfl, ?_⟩
    · intro _ p2 h2
      cases h2 with
      | seq hp hq => rw [List.nil_append]; exact .loopRound hp hq
      | seqX hp => exact .loopX hp
    · exact (RelK.of_noMid (s := .seq body (.loop body)) ⟨hwf, hwf⟩).mpr
        ((RelK.of_noMid (s := .loop body) hwf).mp hr)

/-- The step of a call: the hand-overs, into a frame related to the call's
    start. -/
theorem letcall_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {f : Nat} {args rs : List Var} {k : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (hP : ProgOK P) (h : Step P m (SK.letcall x f args rs k).stmt (.ok m' s'))
    (hwf : (SK.letcall x f args rs k).WF) (hcl : (SK.letcall x f args rs k).Calls P S R own)
    (hS : ∀ z ∈ (SK.letcall x f args rs k).ovars P, z ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    (ht : TypedAt P m (SK.letcall x f args rs k).stmt)
    (hr : RelK own S R (SK.letcall x f args rs k) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letcall x f args rs k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  have hcl0 := hcl
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨⟨fn0, hf0, hown0, hsinkOwn, hioOwn⟩, hlen, hnd, hrR, hclk⟩ := hcl
  have hargs : ∀ a ∈ sinkArgs fn0.params args, a ∈ S := fun a ha =>
    hS a (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp only [hf0]; exact ha)))
  have hal := letcall_args_lt ht
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl0 hS hlt hr hj ho)
  | letcall hf hxn hb =>
    rename_i m1 fn
    obtain rfl := Option.some.inj (hf.symm.trans hf0)
    have hflg : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → st.fr.flg p.2 = true := by
      intro p hp hps
      have hmS := mem_sinkArgs hp hps
      have hpS := hargs p.2 hmS
      have hownP := bindParams_sink_owns hb p hp hps (hlt p.2 hpS)
      exact (hj p.2 hpS).2.mpr ⟨hownP, hsinkOwn p.2 hmS⟩
    obtain ⟨st', hrun0, hr'⟩ := letcall_frameR hxn hb hlen hrR hargs hlt hr hflg
    have hrun := sinkOpsR_split hnd (fun r hrs ha => hr.disj r (hrR r hrs) (hargs r ha)) hrun0
    have hjr : st'.jr = st.jr := runJOps_jr (fun _ ho => sinkOpsR_jfree ho) hrun0
    have hnx := callStart_x_not_owns (m := m) (m1 := m1) (fn := fn) (hlt x hx)
    have hjM : JRegX own S x (callStart m m1 fn x) st' := fun y hy hyx => by
      have hyR : y ∉ R := fun h => hr.disj y h hy
      refine ⟨?_, ?_⟩
      · rw [hjr, callStart_st hyx (hlt y hy), bindParams_isSome hb (hlt y hy)]
        exact (hj y hy).1
      · rw [sinkOpsR_flg hlen hrR hrun0 hyR]
        by_cases hys : y ∈ sinkArgs fn.params args
        · simp only [hys, ite_true, Bool.false_eq_true, false_iff, not_and]
          intro hownM _
          have hown1 : Owns m1 y := by
            obtain ⟨w, hw⟩ := hownM; rw [callStart_st hyx (hlt y hy)] at hw; exact ⟨w, hw⟩
          exact bindParams_sink_not_owns hb (hlt y hy) hys hown1
        · simp only [hys, ite_false]
          rw [(hj y hy).2]
          have hst_eq : (callStart m m1 fn x).st y = m.st y := by
            rw [callStart_st hyx (hlt y hy)]
            exact bindParams_keep hb (hlt y hy) (fun p hp hps he => hys (he ▸ mem_sinkArgs hp hps))
          simp [Owns, hst_eq]
    have hioS : ∀ y ∈ S, y ∈ inoutArgs fn.params args → own y = true := fun y hy hv =>
      hioOwn y (inoutArgs_sub_inoutArgsK (BindParams.len hb).symm hv) hy
    refine .inr ⟨.mid x fn (callStart m m1 fn x) (callIn fn args m.nv x) k, rfl, ⟨exitFree_callIn _ _ _ _, hwf⟩, ⟨hown0, hclk⟩,
      fun y hy => (List.mem_cons.mp hy).elim (fun e => e ▸ hx)
        (fun h => hS y (List.mem_cons_of_mem _ (List.mem_append_right _ h))),
      loadsR fn.params args rs ++ sinksR fn.params args rs, st', ownMap, ?_, hrun, ?_⟩
    · intro _ p2 h2
      cases h2 with
      | mid hq => rw [List.append_assoc]; exact .letcall hf hq
    · have hxr : x ≠ m.nv + fn.params.length := fun e =>
        Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (hlt x hx) (e ▸ Nat.le_add_right _ _))
      have hio : x ∉ inoutArgs fn.params args := fun hm =>
        hnx (letcall_inout_start ht hf hxn hb hal x hm)
      refine ⟨hr', hjM, by rw [hjr]; exact hj.fresh hr hxn, midCall_start hP ht hf hxn hb hlt hioS,
        hnx, hx, InCall.callIn _ _ _ _, by simp [callStart, Mem.set, upd_ne _ _ hxr],
        XInv.start (body_src hP hf) (hlt x hx) hio, fun y hy sl hsl => ?_⟩
      by_cases hyx : y = x
      · subst hyx
        simp [callStart, Mem.set, upd_ne _ _ hxr] at hsl
        subst hsl
        exact ⟨fun ht => by rw [← hown0]; exact ht, fun _ _ _ hv => by cases hv⟩
      · rw [callStart_st hyx (hlt y hy)] at hsl
        obtain ⟨sl0, h0, hso, hval⟩ := bindParams_own hb (hlt y hy) hsl
        obtain ⟨h1, h2⟩ := ho y hy sl0 h0
        exact ⟨fun ht => hso ▸ h1 ht, fun hf hown v hv => h2 hf (hso.symm ▸ hown) v (hval v hv)⟩

/-- The step of a call in flight: it runs on, returns (its panic point and
    the result's operations), or unwinds. -/
theorem mid_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {fn : Fn} {M : Mem} {c : Stmt} {k : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (hP : ProgOK P) (hrv : ∀ x v, rv x = some v → v ∈ R)
    (h : Step P m (SK.mid x fn M c k).stmt (.ok m' s')) (hwf : (SK.mid x fn M c k).WF)
    (hcl : (SK.mid x fn M c k).Calls P S R own) (hS : ∀ z ∈ (SK.mid x fn M c k).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hcd : MemCodes P m) (ht : TypedAt P m (SK.mid x fn M c k).stmt)
    (hck : CatchOK m (SK.mid x fn M c k).stmt) (hnv : m.nv ≤ m'.nv) (hh : HeapOK m')
    (hr : RelK own S R (SK.mid x fn M c k) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.mid x fn M c k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  obtain ⟨hrM, hjM, hxj, hmc, hnx, hxS, hfc, hMx, hxi, hoM⟩ := hr
  obtain ⟨c', hs', hc', hmc'⟩ := midCall_stepK hP .hole hfc hcd ht hck h hnv hmc
  simp only [ECtx.plug] at hs'
  subst hs'
  obtain ⟨c'', he, hstc⟩ := callStmt_step h hfc.src
  simp only [Stmt.scope.injEq, Stmt.seq.injEq] at he
  obtain ⟨-, rfl, -⟩ := he
  have hxi' := XInv.step hP hMx hstc hcd ht.scope.seq hck (hlt x hxS) hxi
  rcases hc' with hc' | rfl | hu
  · exact .inr ⟨.mid x fn M c' k, rfl, ⟨Step.exitFree hstc rfl hwf.1, hwf.2⟩, hcl, hS, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | mid hq => exact .mid hq, rfl,
      hrM, hjM, hxj, hmc', hnx, hxS, hc', hMx, hxi', hoM⟩
  · obtain ⟨-, hpp, -⟩ := tie_panicPt hrM (hjM.comp hrM hnx)
    have hownF : ∀ y ∈ S, y ≠ x → Owns M y → st.fr.flg y = false → own y = false := by
      intro y hy hyx hownM hfy
      cases hoy : own y
      · rfl
      · have := (hjM y hy hyx).2.mpr ⟨hownM, hoy⟩; rw [hfy] at this; cases this
    obtain ⟨st1, hrun1, -, hjr1, ow2, hr1⟩ :=
      midCall_end_res hrM hxS hnx hmc' hownF hh hxi'.end_owns
    obtain ⟨st2, hrun2, hjr2', -, hr2⟩ := resOpsO_run (rv := rv)
      (fun v hv => ⟨hrv x v hv, fun e => hrM.disj v (hrv x v hv) (e ▸ hxS)⟩) hrun1 hr1
    have hjr2 : st2.jr = st.jr := hjr2'.trans hjr1
    have hfx0 : st.fr.flg x = false := by
      have hxR : x ∉ R := fun h => hrM.disj x h hxS
      have h0 := (ownIff_of (hrM.rel.ownIff x hxS)).2 hnx
      simpa [scrub, hxR] using h0
    obtain ⟨st3, hrun3, hjr3, hflg3, hr3⟩ : ∃ st3, runJOps (resJ fn.resOwn x) st2 = some st3 ∧
        ((st3.jr = (x, x) :: st.jr ∧ (m'.st x).isSome ∧ own x = true) ∨
         (st3.jr = st.jr ∧ own x = false)) ∧
        (st3.fr.flg = st2.fr.flg) ∧
        FrameRelR S R m' st3 ow2 := by
      cases hro : fn.resOwn
      · refine ⟨st2, by simp [resJ, runJOps], .inr ⟨hjr2, hcl.1.trans hro⟩, rfl, hr2⟩
      · obtain ⟨st3, hrun3, -, hj3, hr3⟩ := tie_jpush hr2 hxS (by rw [hjr2]; exact hxj)
        exact ⟨st3, hrun3, .inl ⟨by rw [hj3, hjr2], hxi'.end_isSome, hcl.1.trans hro⟩,
          run_jpush_flg hrun3, hr3⟩
    refine .inr ⟨.scope x (.seq .skip k), rfl, ⟨trivial, hwf.2⟩, ⟨trivial, hcl.2⟩,
      fun y hy => hS y hy, .panicPt :: (resOpsO rv fn.resOwn x ++ resJ fn.resOwn x), st3, ow2,
      fun _ p2 h2 => by simp only [List.cons_append, List.append_assoc]; exact .mid h2, ?_, ?_⟩
    · show runJOps ([.panicPt] ++ (resOpsO rv fn.resOwn x ++ resJ fn.resOwn x)) st = some st3
      rw [runJOps_append, hpp]
      show runJOps (resOpsO rv fn.resOwn x ++ resJ fn.resOwn x) st = some st3
      rw [runJOps_append, hrun2]; exact hrun3
    · rw [RelK.of_noMid (s := .scope x (.seq .skip k)) ⟨trivial, hwf.2⟩]
      refine ⟨hr3, hjM.bind hxj (fun z hz hzx => (isSome_iff_of_koa (hmc' z hz hzx).1).symm) hjr3
        (fun z hz => ?_), fun y hy sl hsl => ?_⟩
      · rw [hflg3, resOpsO_flg hrv (fun r hrR hS => hrM.disj r hrR hS) hrun2 hz]
        by_cases hzx : z = x
        · subst hzx
          cases hro : fn.resOwn
          · simp [hfx0, hcl.1.trans hro]
          · simp [hcl.1.trans hro, hxi'.end_owns.mpr hro]
        · have hne : (z == x) = false := beq_eq_false_iff_ne.mpr hzx
          simp only [hne, Bool.and_false, Bool.false_eq_true, ↓reduceIte]
          rw [(hjM z hz hzx).2, owns_iff_of_koa (hmc' z hz hzx).1]
      · by_cases hyx : y = x
        · subst hyx
          have hb := XInv.end_bit hxi'
          refine ⟨fun ht => ?_, fun hf hown => ?_⟩
          · obtain ⟨w, hw⟩ := hb.mpr (hcl.1.symm.trans ht)
            rw [hsl] at hw; cases hw; rfl
          · have h1 : OwnBit m' y := ⟨sl.val, by cases sl; simp at hown; subst hown; exact hsl⟩
            have h2 := hb.mp h1
            rw [← hcl.1, hf] at h2; cases h2
        · exact hoM.koa_at hy (hmc' y hy hyx).1 hsl
  · exact .inl (DeadX.ctx hu.deadX .hole)

/-- The step of a destructor frame: it runs on, returns, or unwinds. -/
theorem dtor_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {M : Mem} {c : Stmt} {k : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (hP : ProgOK P) (h : Step P m (SK.dtor M c k).stmt (.ok m' s')) (hwf : (SK.dtor M c k).WF)
    (hcl : (SK.dtor M c k).Calls P S R own) (hS : ∀ z ∈ (SK.dtor M c k).ovars P, z ∈ S)
    (hcd : MemCodes P m) (ht : TypedAt P m (SK.dtor M c k).stmt)
    (hck : CatchOK m (SK.dtor M c k).stmt) (hnv : m.nv ≤ m'.nv) (hh : HeapOK m')
    (hr : RelK own S R (SK.dtor M c k) m st ownMap) :
    DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.dtor M c k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  simp only [RelK, SK.call?, SK.dt?] at hr
  obtain ⟨hrM, hjM, hdt, hfc, hoM⟩ := hr
  have h : Step P m (.seq c k.stmt) (.ok m' s') := h
  have ht : TypedAt P m (.seq c k.stmt) := ht
  have hck : CatchOK m (.seq c k.stmt) := hck
  obtain ⟨c', rfl, hstc⟩ := dtor_step h hfc
  have hdt' : DtRun S M m' c' := fun y hy => by
    obtain ⟨hco, hyn, hly⟩ := hdt y hy
    obtain ⟨hc', hy'⟩ := Step.covA (any := false) hP hstc hcd ht.seq hck hyn hly hco
    exact ⟨hc', hy', Nat.lt_of_lt_of_le hly hnv⟩
  rcases hfc.step hstc with hc' | rfl | hu
  · refine .inr ⟨.dtor M c' k, rfl, ⟨hc'.src, Step.exitFree hstc rfl hwf.2.1, hwf.2.2⟩, hcl, hS, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact .dtor hq, rfl, ?_⟩
    simp only [RelK, SK.call?, SK.dt?]
    exact ⟨hrM, hjM, hdt', hc', hoM⟩
  · obtain ⟨ow', hr', hj'⟩ := close_ko hrM hjM (fun y hy => (hdt' y hy).1) hh
    refine .inr ⟨.seq .skip k, rfl, ⟨trivial, hwf.2.2⟩, ⟨trivial, hcl⟩, fun y hy => hS y hy,
      [], st, ow', fun _ p2 h2 => ?_, rfl, (RelK.of_noMid (s := .seq .skip k) ⟨trivial, hwf.2.2⟩).mpr ⟨hr', hj', hoM.ko (fun y hy => (hdt' y hy).1)⟩⟩
    cases h2 with
    | seq h1 hq => cases h1; exact .dtor hq
    | seqX h1 => cases h1
  · exact .inl (.seqL _ hu.deadX)

/-- A scope's end: `jforget x; drop x; off x` for a drop-flagged slot (`own x =
    true`), `drop x; off x` for a non-drop-flagged slot (`own x = false`,
    borrowed or heapless owner). -/
theorem scopeEnd_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {sl : A2.Slot} {a' : Nat → Bool} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hst : m.st x = some sl) (hd : DropSlot m.alloc sl a') (hx : x ∈ S)
    (hr : RelK own S R (.scope x .skip) m st ownMap) :
    DeadX .skip ∨ ∃ s2 : SK, s2.stmt = .skip ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.scope x .skip) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 ({ m with alloc := a' }.remove x) st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases hox : own x with
  | true =>
    obtain ⟨st1, hrun1, -, hjr1, hr1⟩ := tie_jforget hr x
    obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr1.rel hx hst hd
    obtain ⟨st', hrun2, hr2⟩ := lift2 hr1 (o1 := .drop x) (o2 := .off x)
      (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
    have hjr2 : st'.jr = st1.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
    refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [.jforget x, .drop x, .off x],
      st', _, fun _ p2 h2 => by cases h2; exact .scope hox .skip,
      by show runJOps ([.jforget x] ++ [D.Op.toJOp (.drop x), D.Op.toJOp (.off x)]) st = some st'
         rw [runJOps_append, hrun1]; exact hrun2,
      ⟨hr2, hj.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
        (fun y hyx => by rw [hjr2, hjr1]; simp [hyx])
        (by rw [hjr2, hjr1]; simp)
        (fun z hz => by
          rw [run2_drop_off_flg hrun2, run_jforget_flg hrun1]
          by_cases hzx : z = x
          · subst hzx; simp [Owns, Mem.remove]
          · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx]),
        ho.remove⟩⟩
  | false =>
    obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr.rel hx hst hd
    obtain ⟨st', hrun2, hr2⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
      (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
    have hjr2 : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
    refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [.drop x, .off x],
      st', _, fun _ p2 h2 => by cases h2; exact .scopeB hox .skip, hrun2,
      ⟨hr2, hj.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
        (fun y _ => by rw [hjr2])
        (by rw [hjr2]; exact fun h => by have := ((hj x hx).1.mpr h).2; rw [hox] at this; cases this)
        (fun z hz => by
          rw [run2_drop_off_flg hrun2]
          by_cases hzx : z = x
          · subst hzx; simp [Owns, Mem.remove]
          · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx]),
        ho.remove⟩⟩

/-- The end of an `in` parameter's scope (`rbindSkip`): a borrowing slot's
    scope end, its slot removed with no block dropped. -/
theorem rbindEnd_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {w : Option Val} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hst : m.st x = some ⟨false, w⟩) (hx : x ∈ S)
    (hr : RelK own S R (.rbind x .skip) m st ownMap) :
    DeadX .skip ∨ ∃ s2 : SK, s2.stmt = .skip ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.rbind x .skip) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 (m.remove x) st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hox : own x = false := by
    cases h : own x
    · rfl
    · have := (ho x hx _ hst).1 h; simp at this
  obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr.rel hx hst (DropSlot.borrowed (a := m.alloc))
  obtain ⟨st', hrun2, hr2⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
    (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
  have hjr2 : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
  refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [.drop x, .off x],
    st', _, fun _ p2 h2 => by cases h2; exact .rbind hox .skip, hrun2,
    ⟨hr2, hj.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
      (fun y _ => by rw [hjr2])
      (by rw [hjr2]; exact fun h => by have := ((hj x hx).1.mpr h).2; rw [hox] at this; cases this)
      (fun z hz => by
        rw [run2_drop_off_flg hrun2]
        by_cases hzx : z = x
        · subst hzx; simp [Owns, Mem.remove]
        · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx]),
      ho.remove⟩⟩

/-- A block left by an exit of it: what the exit leaves runs next, the ends
    of the scopes it leaves (`SK.exitAt`), with no operation of its own. -/
theorem blockExit_lowK {P : Prog} {S R : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {body : SK} {e : Stmt} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hwf : body.WF) (hS : ∀ z ∈ body.ovars P, z ∈ S) (hx : ExitAt body.stmt 0 e)
    (hr : RelK own S R (.block body) m st ownMap) :
    DeadX e ∨ ∃ s2 : SK, s2.stmt = e ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.block body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK own S R s2 m st' ownMap' := by
  obtain ⟨e', rfl, hn, hc', hv, hq, hd, hlx⟩ :=
    SK.exitAt (P := P) (own := own) (rv := rv) (S := S) (R := R) body hwf hx
  refine .inr ⟨e', rfl, SK.WF.of_noMid hn, hc', fun z hz => hS z (hv z hz), [], st, ownMap,
    fun o p2 h2 => ?_, rfl, ?_⟩
  · obtain ⟨rfl, hp⟩ := hlx o p2 h2
    exact .blockX0 hp
  · simp only [RelK, SK.call?, SK.dt?, hq, hd] at hr
    exact (RelK.of_noMid hn).mpr hr

/-- **One step of a body with calls, with registers.** -/
theorem stepK_low {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) :
    ∀ (s : SK) {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat},
      Step P m s.stmt (.ok m' s') → s.WF → s.Calls P S R own → (∀ x ∈ s.ovars P, x ∈ S) →
      (∀ y ∈ S, y < m.nv) → MemCodes P m →
      TypedAt P m s.stmt → CatchOK m s.stmt → m.nv ≤ m'.nv → HeapOK m' →
      RelK own S R s m st ownMap →
      DeadX s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P S R own ∧ (∀ x ∈ s2.ovars P, x ∈ S) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK own S R s2 m' st' ownMap' := by
  intro s
  induction s with
  | skip =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    cases h with
    | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | seq a b iha _ =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    have hSa : ∀ x ∈ a.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_left _ hx)
    have hSb : ∀ x ∈ b.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_right _ hx)
    have h : Step P m (.seq a.stmt b.stmt) (.ok m' s') := h
    generalize hA : a.stmt = A at h
    cases h with
    | reap hs _ _ =>
      subst hA
      exact .inr (reap_lowK (s := .seq a b) hwf hs hcl hS hlt hr)
    | seqSkip =>
      obtain rfl := SK.stmt_skip hA
      refine .inr ⟨b, rfl, SK.WF.of_noMid hwf.2, hcl.2, hSb, [], st, ownMap,
        fun _ p2 h2 => .seq .skip h2, rfl, ?_⟩
      exact (RelK.of_noMid hwf.2).mpr ((RelK.of_noMid (s := .seq .skip b) ⟨trivial, hwf.2⟩).mp hr)
    | seqL ha' =>
      subst hA
      rcases iha ha' hwf.1 hcl.1 hSa hlt hcd ht.seq hck hnv hh hr with
        hd | ⟨a2, rfl, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl (.seqL _ hd)
      refine .inr ⟨.seq a2 b, rfl, ⟨hwf2, hwf.2⟩, ⟨hcl2, hcl.2⟩, ?_, ops, st', ow', ?_, hrun, hr'⟩
      · intro x hx
        exact (List.mem_append.mp hx).elim (hS2 x) (hSb x)
      · intro _ p2 h2
        cases h2 with
        | seq hpa hpb => rw [← List.append_assoc]; exact .seq (hlow _ _ hpa) hpb
        | seqX hpa => exact .seqX (hlow _ _ hpa)
  | letNew =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact letNew_lowK h hwf hcl hS hlt hr
  | letExpr =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact letExpr_lowK h hwf hcl hS hlt hr
  | letLend =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact letLend_lowK h hwf hcl hS hlt hr
  | letMake =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact letMake_lowK h hwf hcl hS hlt ht hr
  | letVar =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact letVar_lowK h hwf hcl hS hlt hr
  | scope x body ih =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    have hx : x ∈ S := hS x List.mem_cons_self
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := fun z hz => hS z (List.mem_cons_of_mem _ hz)
    have h : Step P m (.scope x body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ => simp [Stmt.src] at hs
    | scopeSkip hst hd =>
      obtain rfl := SK.stmt_skip hB
      exact scopeEnd_lowK hst hd hx hr
    | scopeIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd ht.scope hck hnv hh hr with
        hd | ⟨b2, rfl, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl (.scope _ hd)
      refine .inr ⟨.scope x b2, rfl, hwf2, hcl2, ?_, ops, st', ow', ?_, hrun, hr'⟩
      · intro z hz
        exact (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (hS2 z)
      · intro _ p2 h2
        cases h2 with
        | scope ho' hb2 => rw [← List.append_assoc]; exact .scope ho' (hlow _ _ hb2)
        | scopeB ho' hb2 => rw [← List.append_assoc]; exact .scopeB ho' (hlow _ _ hb2)
  | rbind x body ih =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    have hx : x ∈ S := hS x List.mem_cons_self
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := fun z hz => hS z (List.mem_cons_of_mem _ hz)
    have h : Step P m (.rbind x body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ => simp [Stmt.src] at hs
    | rbindSkip hst =>
      obtain rfl := SK.stmt_skip hB
      exact rbindEnd_lowK hst hx hr
    | rbindIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd ht.rbind hck hnv hh hr with
        hd | ⟨b2, rfl, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl (.rbind _ hd)
      refine .inr ⟨.rbind x b2, rfl, hwf2, hcl2, ?_, ops, st', ow', ?_, hrun, hr'⟩
      · intro z hz
        exact (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (hS2 z)
      · intro _ p2 h2
        cases h2 with
        | rbind ho' hb2 => rw [← List.append_assoc]; exact .rbind ho' (hlow _ _ hb2)
  | ite =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact ite_lowK h hwf hcl hS hlt hr
  | «while» =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact while_lowK h hwf hcl hS hlt hr
  | letcall =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact letcall_lowK hP h hwf hcl hS hlt ht hr
  | mid =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact mid_lowK hP hrv h hwf hcl hS hlt hcd ht hck hnv hh hr
  | dtor =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact dtor_lowK hP h hwf hcl hS hcd ht hck hnv hh hr
  | block body ih =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := hS
    have h : Step P m (.block body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ =>
      subst hB
      exact .inr (reap_lowK (s := .block body) hwf hs hcl hS hlt hr)
    | blockIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd ht.block hck hnv hh hr with
        hd | ⟨b2, rfl, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl (.block hd)
      refine .inr ⟨.block b2, rfl, hwf2, hcl2, hS2, ops, st', ow', ?_, hrun, hr'⟩
      intro _ p2 h2
      cases h2 with
      | block hp => exact .block (hlow _ _ hp)
      | blockX0 hp => exact .blockX0 (hlow _ _ hp)
      | blockX hp => exact .blockX (hlow _ _ hp)
    | blockSkip =>
      obtain rfl := SK.stmt_skip hB
      exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .block .skip, rfl, hr⟩
    | blockExit hx =>
      subst hB
      exact blockExit_lowK hwf hS hx hr
  | exit =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    cases h with
    | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | assignExpr =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact assignExpr_lowK h hwf hcl hS hlt hr
  | assignVar =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact assignVar_lowK h hwf hcl hS hlt hr
  | loop =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact loop_lowK h hwf hcl hS hlt hr
  | push =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact push_lowK h hwf hcl hS hlt hh hr
  | free =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact free_lowK h hwf hcl hS hlt hr
  | edit =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact edit_lowK h hwf hcl hS hlt hh hr
  | panic =>
    intro m m' s' st ownMap h hwf hcl hS hlt hcd ht hck hnv hh hr
    exact panic_lowK h hwf hcl hS hlt hr

/-- **A whole run of a body with calls** (`Steps0`). -/
theorem stepsK0_low {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m' s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps0 P m t (.ok m' .skip) →
      ∀ (s : SK), s.stmt = t → I m s → s.WF → s.Calls P S R own → (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK own S R s m st ownMap →
      ∃ p st' ownMap', LowK P own rv s none p ∧ runJOps p st = some st' ∧
        FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R0 at h
  induction h with
  | refl =>
    intro s hs _ _ _ _ st ownMap hr
    cases hR
    obtain rfl := SK.stmt_skip hs
    exact ⟨[], st, ownMap, .skip, rfl, hr.1, hr.2.1⟩
  | @step m1 m2 t1 t2 _ hst hrest ih =>
    intro s hs hIs hwf hcl hS st ownMap hr
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr with
      hd | ⟨s2, rfl, hwf2, hcl2, hS2, ops, st1, ow1, hlow, hrun, hr1⟩
    · subst hR
      exact absurd rfl (DeadX.steps0 hrest hd).ne_skip
    obtain ⟨p2, st', ow', hp2, hrun2, hr'⟩ :=
      ih hR s2 rfl (hpres _ _ _ _ hIs hst) hwf2 hcl2 hS2 hr1
    refine ⟨ops ++ p2, st', ow', hlow _ _ hp2, ?_, hr'⟩
    rw [runJOps_append, hrun]
    exact hrun2
  | panic => cases hR

/-! ## With the sweep -/

theorem XP.st {M : Mem} {x : Var} {m : Mem} {c : Stmt} (h : XP M x m c) :
    ∀ {m' : Mem}, m'.st x = m.st x → XP M x m' c := by
  induction h with
  | assign r h => intro m' he; exact .assign r (he.trans h)
  | seq hn hc hg => intro m' he; exact .seq hn (cov_st he hc) hg
  | scope hr _ ih => intro m' he; exact .scope hr (ih he)
  | scopeD hr _ ih => intro m' he; exact .scopeD hr (ih he)

theorem XInv.st {M : Mem} {x : Var} {fn : Fn} {m m' : Mem} {c : Stmt} (h : XInv M x fn m c)
    (he : m'.st x = m.st x) : XInv M x fn m' c := by
  rcases h with h | ⟨M2, v, h1, h2, h3⟩ | h
  · exact .inl (h.st he)
  · exact .inr (.inl ⟨M2, v, h1, cov_st he h2, h3⟩)
  · exact .inr (.inr h)

/-- **The sweep keeps the caller's relation.** -/
theorem RelK.sweepD {S R : List Var} {s : SK} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : RelK own S R s m st ownMap) (hh : HeapOK m) :
    RelK own S R s m.sweepD st ownMap := by
  cases hq : s.call? with
  | none =>
    cases hd : s.dt? with
    | none =>
      simp only [RelK, hq, hd] at h ⊢
      exact ⟨frameRelR_sweepD h.1 hh, h.2⟩
    | some q =>
      obtain ⟨M, c⟩ := q
      simp only [RelK, hq, hd] at h ⊢
      obtain ⟨hrM, hjM, hdt, hfc, hoM⟩ := h
      exact ⟨hrM, hjM, fun y hy => ⟨covA_st (by rw [Mem.sweepD_st]) (hdt y hy).1, (hdt y hy).2.1,
        by simpa using (hdt y hy).2.2⟩, hfc, hoM⟩
  | some q =>
    obtain ⟨x, fn, M, c⟩ := q
    simp only [RelK, hq] at h ⊢
    obtain ⟨hrM, hjM, hxj, hmc, hnx, hxS, hfc, hMx, hxi, hoM⟩ := h
    exact ⟨hrM, hjM, hxj, midCall_sweepD hmc, hnx, hxS, hfc, hMx, hxi.st (by simp), hoM⟩

/-- A dead statement stays dead over the settling. -/
theorem Dead.settle {P : Prog} {m m2 : Mem} {s s2 : Stmt} (h : Settle P m s m2 s2)
    (hd : Dead s) : Dead s2 := by
  induction h with
  | done _ => exact hd
  | reap hst _ _ ih => exact ih (hd.step hst)

/-- A dead statement stays dead over a run with the sweep. -/
theorem Dead.steps {P : Prog} {m m' : Mem} {c t : Stmt} (h : Steps P m c (.ok m' t))
    (hc : Dead c) : Dead t := by
  generalize hR : (Res.ok m' t) = R0 at h
  induction h with
  | refl => cases hR; exact hc
  | step hst hset _ ih => exact ih (Dead.settle hset (hc.step hst)) hR
  | panic => cases hR

/-- **The settling after a step**. -/
theorem settleK {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2) :
    ∀ {m m2 : Mem} {t t2 : Stmt}, Settle P m t m2 t2 →
      ∀ (s : SK), s.stmt = t → I m s → s.WF → s.Calls P S R own → (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK own S R s m st ownMap →
      DeadX t2 ∨ ∃ s2 : SK, s2.stmt = t2 ∧ I m2 s2 ∧ s2.WF ∧ s2.Calls P S R own ∧
        (∀ x ∈ s2.ovars P, x ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK own S R s2 m2 st' ownMap' := by
  intro m m2 t t2 h
  induction h with
  | done _ =>
    intro s hs hIs hwf hcl hS st ownMap hr
    subst hs
    exact .inr ⟨s, rfl, hIs, hwf, hcl, hS, [], st, ownMap, fun _ _ h => h, rfl, hr⟩
  | reap hst _ hset ih =>
    intro s hs hIs hwf hcl hS st ownMap hr
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr with
      hd | ⟨s1, rfl, hwf1, hcl1, hS1, ops, st1, ow1, hlow, hrun, hr1⟩
    · exact .inl (DeadX.settle hset hd)
    rcases ih s1 rfl (hpres _ _ _ _ hIs hst) hwf1 hcl1 hS1 (hr1.sweepD hh) with
      hd | ⟨s2, rfl, hI2, hwf2, hcl2, hS2, ops2, st2, ow2, hlow2, hrun2, hr2⟩
    · exact .inl hd
    refine .inr ⟨s2, rfl, hI2, hwf2, hcl2, hS2, ops ++ ops2, st2, ow2,
      fun _ p2 h2 => by rw [List.append_assoc]; exact hlow _ _ (hlow2 _ _ h2), ?_, hr2⟩
    rw [runJOps_append, hrun]
    exact hrun2

/-- **A whole run with the sweep** (`A2.Steps`) of a body with calls. -/
theorem stepsK_low {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps P m t (.ok m' .skip) →
      ∀ (s : SK), s.stmt = t → I m s → s.WF → s.Calls P S R own → (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK own S R s m st ownMap →
      ∃ p st' ownMap', LowK P own rv s none p ∧ runJOps p st = some st' ∧
        FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R0 at h
  induction h with
  | refl =>
    intro s hs _ _ _ _ st ownMap hr
    cases hR
    obtain rfl := SK.stmt_skip hs
    exact ⟨[], st, ownMap, .skip, rfl, hr.1, hr.2.1⟩
  | @step m1 m2 m3 t1 t2 t3 _ hst hset hrest ih =>
    intro s hs hIs hwf hcl hS st ownMap hr
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr with
      hd | ⟨s1, rfl, hwf1, hcl1, hS1, ops, st1, ow1, hlow, hrun, hr1⟩
    · subst hR
      exact absurd rfl (DeadX.steps hrest (DeadX.settle hset hd)).ne_skip
    rcases settleK hP hrv I hI hstep hpres hset s1 rfl (hpres _ _ _ _ hIs hst) hwf1 hcl1 hS1
        (hr1.sweepD hh) with
      hd | ⟨s2, rfl, hI2, hwf2, hcl2, hS2, ops2, st2, ow2, hlow2, hrun2, hr2⟩
    · subst hR
      exact absurd rfl (DeadX.steps hrest hd).ne_skip
    obtain ⟨p3, st', ow', hp3, hrun3, hr'⟩ := ih hR s2 rfl hI2 hwf2 hcl2 hS2 hr2
    refine ⟨ops ++ (ops2 ++ p3), st', ow', hlow _ _ (hlow2 _ _ hp3), ?_, hr'⟩
    rw [runJOps_append, hrun]
    show runJOps (ops2 ++ p3) st1 = some st'
    rw [runJOps_append, hrun2]
    exact hrun3
  | panic => cases hR

end D.Tie
