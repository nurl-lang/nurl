module

public import F.Eval

@[expose] public section

/-!
# F — the evaluator runs (AGORA-1022)

The evaluator is a Lean function, so it runs: here in the kernel, by
`decide`, on small programs, with the result each must give. A program
mutated as the functional model's selftest will mutate generated code (an
operator, a constant, a branch, a loop's bound) computes something else,
and each mutation is shown to.
-/

namespace F

open A2

/-- What a binding holds at the end of a run that ended normally. -/
def Outcome.read (o : Outcome) (t : ITy) (x : Var) : Option Nat :=
  match o with
  | .ok m => readInt m t x
  | _ => none

/-- The panic a run ended with. -/
def Outcome.panicOf : Outcome → Option Panic
  | .panic _ p => some p
  | _ => none

/-- A store with one binding, `0`, holding `n` (borrowed: a copy of a
    number, as a parameter `in` is). -/
def store0 (n : Nat) : Mem := (emptyMem 8).set 0 ⟨false, some (.int n)⟩

def i64 := ITy.i64
def v (x : Var) : VExpr := .var i64 x
def k (n : Nat) : VExpr := .lit i64 n

/-- `: ~ i 1  ~ <= i bound { = acc + acc i  = i + i 1 }`, with `acc` the
    binding `0`: the sum `1 + … + bound`, with `op` for the sum's `+` and
    `cmp` for the loop's test. -/
def sumTo (op : BinOp) (cmp : BinOp) (bound : Nat) : VStmt :=
  .letv 1 (k 1)
    (.while (.bin cmp i64 (v 1) (k bound))
      (.seq (.assign 0 (.bin op i64 (v 0) (v 1)))
            (.assign 1 (.bin .add i64 (v 1) (k 1)))))

example : (run 100 (store0 0) (sumTo .add .le 10)).read i64 0 = some 55 := by decide
-- a mutated operator, a changed constant, a dropped loop round
example : (run 100 (store0 0) (sumTo .sub .le 10)).read i64 0 ≠ some 55 := by decide
example : (run 100 (store0 0) (sumTo .add .le 9)).read i64 0 ≠ some 55 := by decide
example : (run 100 (store0 0) (sumTo .add .lt 10)).read i64 0 ≠ some 55 := by decide
-- wrapping at the width: `0 - 1` is `2^64 - 1` as an `i64`'s bits
example : (run 10 (store0 0) (.assign 0 (.bin .sub i64 (v 0) (k 1)))).read i64 0 =
    some (2 ^ 64 - 1) := by decide

/-- `? == d 0 { a } { b }` over the binding `0`. -/
def pick (a b : Nat) : VStmt :=
  .ite (.bin .eq i64 (v 0) (k 0)) (.assign 0 (k a)) (.assign 0 (k b))

example : (run 10 (store0 0) (pick 7 9)).read i64 0 = some 7 := by decide
example : (run 10 (store0 3) (pick 7 9)).read i64 0 = some 9 := by decide
-- a swapped branch
example : (run 10 (store0 0) (pick 9 7)).read i64 0 ≠ some 7 := by decide

/-- `: q / 7 d`: a division, a checked operator. -/
def divBy : VStmt := .letv 1 (.bin .div i64 (k 7) (v 0)) (.assign 0 (v 1))

example : (run 10 (store0 2) divBy).read i64 0 = some 3 := by decide
example : (run 10 (store0 0) divBy).panicOf = some .divZero := by decide
-- signed: `7 / -1` is `-7`
example : (run 10 (store0 (2 ^ 64 - 1)) divBy).read i64 0 = some (2 ^ 64 - 7) := by decide
-- ... and its erasure has the panic point (A2's run of it may panic there)
example : divBy.erase = .seq (.ite .any .panic .skip)
    (.letv 1 (.expr (.add .any (.lt (.add (.add (.lit 0) (.lit 7)) (.var 0)) (.lit 0))))
      (.assign 0 (.expr (.var 1)))) := rfl

-- a run out of fuel says so, and never guesses
example : (run 3 (store0 0) (sumTo .add .le 10)).read i64 0 = none := by decide

end F
