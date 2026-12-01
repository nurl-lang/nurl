module

public import F.Eval

@[expose] public section

/-!
# F — what a generated model is written with (AGORA-1022, part 3)

`nurl-cert fmodel` writes, for a program, its deep term (`VP : F.VProg`,
run by `F.run`) and a readable model of each function (`Model.<f>`, Lean
`do` code over these helpers), and proves that they agree
(`model_<f>_eq`). A model's numbers are the canonical numbers of their
types, as the store's are (`F.readInt`), and its operators are the table's
(`F.BinOp.run`, `F.UnOp.run`): `op2 .add i64 a b` is NURL's `+ a b` on two
`i64`s, a panic is `Except.error`.
-/

namespace F

open A2

/-- A binary operator of the table on two canonical numbers of type `t`. -/
def op2 (op : BinOp) (t : ITy) (a b : Nat) : Except Panic Nat :=
  op.run t (BitVec.ofNat t.w a) (BitVec.ofNat t.w b)

/-- A unary operator of the table on a canonical number of type `t`. -/
def op1 (op : UnOp) (t : ITy) (a : Nat) : Except Panic Nat :=
  .ok (op.run t (BitVec.ofNat t.w a))

/-- `vec_at v i` on a `Vec` of numbers: its element, or the bounds panic. -/
def vget (v : Array Nat) (i : Nat) : Except Panic Nat :=
  if h : i < v.size then .ok v[i] else .error .bounds

/-- `vec_pop v`'s element: the last, or the panic of an empty `Vec` (the
    model then drops it: `v := v.pop`). -/
def vlast (v : Array Nat) : Except Panic Nat :=
  match v.back? with
  | some x => .ok x
  | none => .error .empty

/-- How a run ended, as a model's result: the number binding `x` holds at a
    normal end, or the panic; `none` out of fuel or stuck. -/
def Outcome.ret (o : Outcome) (t : ITy) (x : Var) : Option (Except Panic Nat) :=
  match o with
  | .ok m => (readInt m t x).map .ok
  | .panic _ p => some (.error p)
  | _ => none

/-- The store a call of a function of no parameters starts from: the
    caller's binding `0`, given the result. -/
def entryStore : Mem := (emptyMem 2).set 0 ⟨false, some (.int 0)⟩

/-- `: r ( f )` into the binding `0`. -/
def callEntry (f : Nat) (t : ITy) : VStmt := .letcall 1 f [] (.assign 0 (.expr (.var t 1)))

end F
