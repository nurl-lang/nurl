module

public import F.Out

@[expose] public section

/-!
# F — what a generated model is written with (AGORA-1022, part 3)

`nurl-cert fmodel` writes, for a program, the certificate translator's
term in its values mode (`VP : F.VProg`, run by `F.run`; its erasure is
the translator's A2 term, `vp_erase`) and a readable model of each
function (`Model.<f>`, Lean `do` code over these helpers), and proves
that they agree (`model_main_eq`, `model_<f>_eq`). A model's numbers are the canonical numbers of their
types, as the store's are (`F.readInt`), and its operators are the table's
(`F.BinOp.run`, `F.UnOp.run`): `op2 .add i64 a b` is NURL's `+ a b` on two
`i64`s, a panic is `Except.error`.
-/

namespace F

open A2

/-- What a model computes in: a panic, and what it has printed so far
    (kept when it panics, as the binary's stdout is). -/
abbrev M := ExceptT Panic (StateM (List Nat))

/-- A model's result and its output. -/
def M.go (x : M Nat) : Except Panic Nat × List Nat :=
  let r := x.run.run []
  (r.1, r.2.reverse)

/-- A binary operator of the table on two canonical numbers of type `t`. -/
def op2 (op : BinOp) (t : ITy) (a b : Nat) : M Nat :=
  match op.run t (BitVec.ofNat t.w a) (BitVec.ofNat t.w b) with
  | .ok v => pure v
  | .error p => throw p

/-- A unary operator of the table on a canonical number of type `t`. -/
def op1 (op : UnOp) (t : ITy) (a : Nat) : M Nat :=
  pure (op.run t (BitVec.ofNat t.w a))

/-- `vec_at v i` on a `Vec` of numbers: its element, or the bounds panic. -/
def vget (v : Array Nat) (i : Nat) : M Nat :=
  if h : i < v.size then pure v[i] else throw .bounds

/-- `vec_pop v`'s element: the last, or the panic of an empty `Vec` (the
    model then drops it: `v := v.pop`). -/
def vlast (v : Array Nat) : M Nat :=
  match v.back? with
  | some x => pure x
  | none => throw .empty

/-- `nurl_print_int v` (`nl`: `nurl_println_int`) of a number of type `t`. -/
def printInt (t : ITy) (v : Nat) (nl : Bool) : M Unit :=
  modify fun o => emit o (showDec t v ++ (if nl then [10] else []))

/-- `nurl_print` of a text's bytes. -/
def printText (bs : List Nat) : M Unit := modify fun o => emit o bs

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
def callEntry (f : Nat) (t : ITy) : VStmt := .letcall 1 f [] (.assign 0 (.expr (.tvar t 1)))

end F
