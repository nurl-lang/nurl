module

@[expose] public section

/-!
# F — the operator table (AGORA-1022, the functional model's operators)

What each integer operator of NURL computes, as `docs/spec.md` §6.1 defines
it, written once as a Lean function over `BitVec`. The functional model is
held to this table: an operator of the value-carrying core IR (AGORA-1021)
names a row of it, and the evaluator (`F/Expr.lean`) runs the row.

The rules, from §6.1:

* `+`, `-`, `*` wrap at the operand width;
* `/` and `%` by zero panic (`division by zero`, `remainder by zero`);
  signed `MIN / -1` and `MIN % -1` panic (`division overflow`,
  `remainder overflow`); signed division truncates toward zero and the
  remainder takes the dividend's sign (LLVM's `sdiv` / `srem`);
* `<<` is `shl`; `>>` is `ashr` for a signed operand and `lshr` for an
  unsigned one; a count that is negative or not below the width panics
  (`shift amount out of range`), it is never masked;
* `&`, `|`, `^^` are bitwise on integers;
* a comparison yields a `b`, a one-bit value: signed or unsigned by the
  operands' type.

Floats are not here: the certificate's `F` claims are `not-claimed` for them
(Lean's `Float` does not reduce in the kernel).
-/

namespace F

deriving instance DecidableEq for Except

/-- Why a run panics: the reasons a checked operator or the program itself
    gives (the runtime's messages). -/
inductive Panic where
  | divZero      -- `division by zero`
  | remZero      -- `remainder by zero`
  | divOverflow  -- `division overflow`: signed `MIN / -1`
  | remOverflow  -- `remainder overflow`: signed `MIN % -1`
  | shiftRange   -- `shift amount out of range`
  | explicit     -- `( panic … )`
  | variant      -- a match by value on the variant the value is not (A2's `takelP`, `takerP`)
  | bounds       -- `index out of bounds`: an element read past a `Vec`'s end (A2's `atOOB`)
  | empty        -- `vec_pop` of an empty `Vec` (A2's `popEmpty`)
deriving DecidableEq, Repr

/-- An integer type: its width in bits and whether it is signed (`i64` is
    `⟨64, true⟩`, `u8` is `⟨8, false⟩`, `b` is `⟨1, false⟩`). -/
structure ITy where
  w : Nat
  signed : Bool
deriving DecidableEq, Repr

namespace ITy
def i64 : ITy := ⟨64, true⟩
def u64 : ITy := ⟨64, false⟩
def i32 : ITy := ⟨32, true⟩
def u8 : ITy := ⟨8, false⟩
/-- `b`: a comparison's result, `0` or `1`. -/
def bool : ITy := ⟨1, false⟩
end ITy

/-- The binary integer operators of §6.1. -/
inductive BinOp where
  | add | sub | mul | div | rem
  | shl | shr
  | band | bor | bxor
  | eq | ne | lt | le | gt | ge
deriving DecidableEq, Repr

/-- The unary operators and conversions. -/
inductive UnOp where
  | neg            -- `- 0 a`: wraps
  | bnot           -- bitwise complement
  | conv (to : ITy) -- a cast: to a wider type it extends by the source's sign, to a
                    -- narrower one it truncates
deriving DecidableEq, Repr

/-- A comparison: its result is a `b`. -/
def BinOp.isCmp : BinOp → Bool
  | .eq | .ne | .lt | .le | .gt | .ge => true
  | _ => false

/-- A checked operator: it may panic (§6.1), so the run has a panic point
    where it is. -/
def BinOp.checked : BinOp → Bool
  | .div | .rem | .shl | .shr => true
  | _ => false

/-- The type of an operator's result, from its operands' type. -/
def BinOp.resTy (op : BinOp) (t : ITy) : ITy := if op.isCmp then ITy.bool else t

def UnOp.resTy : UnOp → ITy → ITy
  | .conv to, _ => to
  | _, t => t

/-- A `b` from a truth value. -/
def ofBool (b : Bool) : Nat := if b then 1 else 0

/-- **The table**: what `op` computes from two operands of type `t`, as the
    canonical number of its result type (below `2 ^ (op.resTy t).w`), or the
    panic it raises. -/
def BinOp.run (op : BinOp) (t : ITy) (a b : BitVec t.w) : Except Panic Nat :=
  match op with
  | .add => .ok (a + b).toNat
  | .sub => .ok (a - b).toNat
  | .mul => .ok (a * b).toNat
  | .div =>
    if b = 0 then .error .divZero
    else if t.signed then
      if a = BitVec.intMin t.w ∧ b = BitVec.allOnes t.w then .error .divOverflow
      else .ok (a.sdiv b).toNat
    else .ok (a / b).toNat
  | .rem =>
    if b = 0 then .error .remZero
    else if t.signed then
      if a = BitVec.intMin t.w ∧ b = BitVec.allOnes t.w then .error .remOverflow
      else .ok (a.srem b).toNat
    else .ok (a % b).toNat
  -- a negative count is, as an unsigned number, at least `2 ^ (w - 1)`, which
  -- is at least `w`: one test covers both rules
  | .shl => if t.w ≤ b.toNat then .error .shiftRange else .ok (a <<< b.toNat).toNat
  | .shr =>
    if t.w ≤ b.toNat then .error .shiftRange
    else if t.signed then .ok (a.sshiftRight b.toNat).toNat
    else .ok (a >>> b.toNat).toNat
  | .band => .ok (a &&& b).toNat
  | .bor => .ok (a ||| b).toNat
  | .bxor => .ok (a ^^^ b).toNat
  | .eq => .ok (ofBool (a == b))
  | .ne => .ok (ofBool (a != b))
  | .lt => .ok (ofBool (if t.signed then a.slt b else a.ult b))
  | .le => .ok (ofBool (if t.signed then a.sle b else a.ule b))
  | .gt => .ok (ofBool (if t.signed then b.slt a else b.ult a))
  | .ge => .ok (ofBool (if t.signed then b.sle a else b.ule a))

/-- What a unary operator computes from an operand of type `t`. -/
def UnOp.run (op : UnOp) (t : ITy) (a : BitVec t.w) : Nat :=
  match op with
  | .neg => (-a).toNat
  | .bnot => (~~~a).toNat
  | .conv to =>
    if t.w ≤ to.w then
      (if t.signed then a.signExtend to.w else a.setWidth to.w).toNat
    else (a.setWidth to.w).toNat

/-! ### The table's results are numbers of the result type -/

theorem ofBool_lt (b : Bool) : ofBool b < 2 ^ 1 := by cases b <;> decide

theorem BinOp.run_lt {op : BinOp} {t : ITy} {a b : BitVec t.w} {n : Nat}
    (h : op.run t a b = .ok n) : n < 2 ^ (op.resTy t).w := by
  cases op <;> simp only [BinOp.run, BinOp.resTy, BinOp.isCmp] at h ⊢ <;>
    (repeat' split at h) <;> (try cases h) <;> first
      | exact BitVec.isLt _
      | exact ofBool_lt _
      | (simp only [ITy.bool]; exact ofBool_lt _)

theorem UnOp.run_lt (op : UnOp) (t : ITy) (a : BitVec t.w) : op.run t a < 2 ^ (op.resTy t).w := by
  cases op <;> simp only [UnOp.run, UnOp.resTy] <;> (try split) <;> (try split) <;>
    exact BitVec.isLt _

/-- An operator that is not checked does not panic. -/
theorem BinOp.run_ok {op : BinOp} (h : op.checked = false) (t : ITy) (a b : BitVec t.w) :
    ∃ n, op.run t a b = .ok n := by
  cases op <;> simp [BinOp.checked, BinOp.run] at h ⊢

/-! ### The table, checked on the cases §6.1 names -/

-- wrapping
example : BinOp.run .add ITy.u8 255 1 = .ok 0 := by decide
example : BinOp.run .sub ITy.u8 0 1 = .ok 255 := by decide
example : BinOp.run .mul ITy.i32 (BitVec.intMin 32) 2 = .ok 0 := by decide
-- division and remainder: by zero, the signed overflow, truncation toward zero
example : BinOp.run .div ITy.i64 7 0 = .error .divZero := by decide
example : BinOp.run .rem ITy.u64 7 0 = .error .remZero := by decide
example : BinOp.run .div ITy.i64 (BitVec.intMin 64) (-1) = .error .divOverflow := by decide
example : BinOp.run .rem ITy.i64 (BitVec.intMin 64) (-1) = .error .remOverflow := by decide
example : BinOp.run .div ITy.i32 (-7) 2 = .ok (-3 : BitVec 32).toNat := by decide
example : BinOp.run .rem ITy.i32 (-7) 2 = .ok (-1 : BitVec 32).toNat := by decide
example : BinOp.run .div ITy.u8 255 2 = .ok 127 := by decide
-- shifts: arithmetic for signed, logical for unsigned, the count checked, never masked
example : BinOp.run .shr ITy.i32 (-8) 1 = .ok (-4 : BitVec 32).toNat := by decide
example : BinOp.run .shr ITy.u8 128 7 = .ok 1 := by decide
example : BinOp.run .shl ITy.u8 1 8 = .error .shiftRange := by decide
example : BinOp.run .shl ITy.i32 1 (-1) = .error .shiftRange := by decide
-- comparisons by the operands' sign
example : BinOp.run .lt ITy.i32 (-1) 0 = .ok 1 := by decide
example : BinOp.run .lt ITy.u8 255 0 = .ok 0 := by decide
-- conversions
example : UnOp.run (.conv ITy.i64) ITy.i32 (-1) = (-1 : BitVec 64).toNat := by decide
example : UnOp.run (.conv ITy.u64) ITy.u8 255 = 255 := by decide
example : UnOp.run (.conv ITy.u8) ITy.i64 0x1ff = 255 := by decide

end F
