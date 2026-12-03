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

/-- Whether a run ended normally with no binding `x` in its store. -/
def Outcome.gone (o : Outcome) (x : Var) : Bool :=
  match o with
  | .ok m => (m.st x).isNone
  | _ => false

/-- Whether a run ended normally with `x` an owned binding whose value
    was moved out of it (a `sink` argument after the call). -/
def Outcome.moved (o : Outcome) (x : Var) : Bool :=
  match o with
  | .ok m => match m.st x with
    | some ⟨true, none⟩ => true
    | _ => false
  | _ => false

/-- The panic a run ended with. -/
def Outcome.panicOf : Outcome → Option Panic
  | .panic _ p => some p
  | _ => none

/-- A store with one binding, `0`, holding `n` (borrowed: a copy of a
    number, as a parameter `in` is). -/
def store0 (n : Nat) : Mem := (emptyMem 8).set 0 ⟨false, some (.int n)⟩

def i64 := ITy.i64
def v (x : Var) : VExpr := .tvar i64 x
def k (n : Nat) : VExpr := .tlit i64 n

/-- `: ~ i 1  ~ <= i bound { = acc + acc i  = i + i 1 }`, with `acc` the
    binding `0`: the sum `1 + … + bound`, with `op` for the sum's `+` and
    `cmp` for the loop's test. -/
def sumTo (op : BinOp) (cmp : BinOp) (bound : Nat) : VStmt :=
  .letv 1 (.expr (k 1))
    (.while (.bin cmp i64 (v 1) (k bound))
      (.seq (.assign 0 (.expr (.bin op i64 (v 0) (v 1))))
            (.assign 1 (.expr (.bin .add i64 (v 1) (k 1))))))

example : (run [] 100 (store0 0) (sumTo .add .le 10)).read i64 0 = some 55 := by decide
-- a mutated operator, a changed constant, a dropped loop round: each computes
-- its own value (`0 - 1 - … - 10` wraps to `2^64 - 55`; the other two stop at 9)
example : (run [] 100 (store0 0) (sumTo .sub .le 10)).read i64 0 = some (2 ^ 64 - 55) := by decide
example : (run [] 100 (store0 0) (sumTo .add .le 9)).read i64 0 = some 45 := by decide
example : (run [] 100 (store0 0) (sumTo .add .lt 10)).read i64 0 = some 45 := by decide
-- wrapping at the width: `0 - 1` is `2^64 - 1` as an `i64`'s bits
example : (run [] 10 (store0 0) (.assign 0 (.expr (.bin .sub i64 (v 0) (k 1))))).read i64 0 =
    some (2 ^ 64 - 1) := by decide

/-- `? == d 0 { a } { b }` over the binding `0`. -/
def pick (a b : Nat) : VStmt :=
  .ite (.bin .eq i64 (v 0) (k 0)) (.assign 0 (.expr (k a))) (.assign 0 (.expr (k b)))

example : (run [] 10 (store0 0) (pick 7 9)).read i64 0 = some 7 := by decide
example : (run [] 10 (store0 3) (pick 7 9)).read i64 0 = some 9 := by decide
-- a swapped branch takes the other value
example : (run [] 10 (store0 0) (pick 9 7)).read i64 0 = some 9 := by decide

/-- `: q / 7 d`: a division, a checked operator. -/
def divBy : VStmt := .letv 1 (.expr (.bin .div i64 (k 7) (v 0))) (.assign 0 (.expr (v 1)))

example : (run [] 10 (store0 2) divBy).read i64 0 = some 3 := by decide
example : (run [] 10 (store0 0) divBy).panicOf = some .divZero := by decide
-- signed: `7 / -1` is `-7`
example : (run [] 10 (store0 (2 ^ 64 - 1)) divBy).read i64 0 = some (2 ^ 64 - 7) := by decide
-- ... and its erasure has the panic point (A2's run of it may panic there)
example : divBy.erase = .seq (.ite .any .panic .skip)
    (.letv 1 (.expr (.add .any (.lt (.add (.add (.lit 0) (.lit 7)) (.var 0)) (.lit 0))))
      (.assign 0 (.expr (.var 1)))) := rfl

/-- The translator's loop (`tolean.nu`): `(.block (.letv i … (.loop (.ite
    test (.block body) (.exit 0)))))`, where `exit 0` in `body` is a
    `continue` and `exit 1` a `break`. Here: the even numbers up to 10
    summed, the odd ones skipped by a `continue`, and a `break` once `i`
    passes `stop`. -/
def evens (stop : Nat) : VStmt :=
  .block (.letv 1 (.expr (k 0))
    (.loop (.ite (.bin .le i64 (v 1) (k 10))
      (.block (.seq (.assign 1 (.expr (.bin .add i64 (v 1) (k 1))))
               (.seq (.ite (.bin .gt i64 (v 1) (k stop)) (.exit 1) .skip)
               (.seq (.ite (.bin .eq i64 (.bin .band i64 (v 1) (k 1)) (k 1)) (.exit 0) .skip)
                     (.assign 0 (.expr (.bin .add i64 (v 0) (v 1))))))))
      (.exit 0))))

example : (run [] 400 (store0 0) (evens 100)).read i64 0 = some 30 := by decide
example : (run [] 400 (store0 0) (evens 6)).read i64 0 = some 12 := by decide
-- the binding the loop made is gone, whether the loop ended by its test or by a `break`
example : (run [] 400 (store0 0) (evens 100)).gone 1 = true := by decide
example : (run [] 400 (store0 0) (evens 6)).gone 1 = true := by decide
-- an exit through a scope (an early `^`): the scope's binding is dropped on the way
example : (run [] 20 (store0 0) (.block (.letv 2 (.expr (k 5)) (.seq (.assign 0 (.expr (v 2))) (.seq (.exit 0)
    (.assign 0 (.expr (k 9)))))))).read i64 0 = some 5 := by decide

/-- Structs and options of numbers: `: p { a b }` from two numbers, its
    fields read back; an `Option i` built as `some x` (`inr`) and matched by
    value. A match on the other variant panics. -/
def structs : VStmt :=
  .letv 1 (.expr (k 3)) (.letv 2 (.expr (k 4))
    (.letv 3 (.pair 1 2)
      (.letv 4 (.fst 3) (.letv 5 (.snd 3)
        (.assign 0 (.expr (.bin .mul i64 (v 4) (v 5))))))))

example : (run [] 30 (store0 0) structs).read i64 0 = some 12 := by decide

/-- `some x` taken apart by a match: the `some` arm when `isSome`, else a
    `none` default; `wrong` matches the other variant by value. -/
def option (some_ wrong : Bool) : VStmt :=
  .letv 1 (.expr (k 7))
    (.letv 2 (if some_ then .inr .int 1 else .inl 1 .int)
      (.ite (.isl 2)
        (if wrong then .letv 3 (.taker 2) (.assign 0 (.expr (v 3))) else .assign 0 (.expr (k 0)))
        (.letv 3 (.taker 2) (.assign 0 (.expr (.bin .add i64 (v 3) (k 1)))))))

example : (run [] 30 (store0 0) (option true false)).read i64 0 = some 8 := by decide
example : (run [] 30 (store0 0) (option false false)).read i64 0 = some 0 := by decide
example : (run [] 30 (store0 0) (option false true)).panicOf = some .variant := by decide

/-- Whether a run that ended normally or by a panic left any of the first
    `n` addresses allocated. -/
def Outcome.leaks (o : Outcome) (n : Nat) : Bool :=
  match o with
  | .ok m => (List.range n).any m.alloc
  | .panic m _ => (List.range n).any m.alloc
  | _ => true

/-- A `Vec i` of `xs`, then its elements summed by index in the translator's
    loop, then `tail` run on it (a read past the end, a pop). -/
def vecSum (xs : List Nat) (tail : VStmt) : VStmt :=
  .letv 1 (.new .int)
    (xs.foldr (fun x s => .seq (.letv 2 (.expr (k x)) (.push 1 2)) s)
      (.seq (.block (.letv 3 (.expr (k 0))
          (.loop (.ite (.bin .lt i64 (v 3) (.len 1))
            (.block (.seq (.letv 4 (.at 1 (v 3)) (.assign 0 (.expr (.bin .add i64 (v 0) (v 4)))))
                          (.assign 3 (.expr (.bin .add i64 (v 3) (k 1))))))
            (.exit 0)))))
        tail))

example : (run [] 200 (store0 0) (vecSum [10, 20, 12] .skip)).read i64 0 = some 42 := by decide
-- the `Vec`'s two addresses are freed at its scope's end
example : (run [] 200 (store0 0) (vecSum [10, 20, 12] .skip)).leaks 4 = false := by decide
-- a read past the end panics, and the unwinding frees the `Vec` too
example : (run [] 200 (store0 0) (vecSum [10, 20, 12] (.letv 5 (.at 1 (k 3)) .skip))).panicOf =
    some .bounds := by decide
example : (run [] 200 (store0 0) (vecSum [10, 20, 12] (.letv 5 (.at 1 (k 3)) .skip))).leaks 4 = false := by
  decide
-- `vec_pop` takes the last element; on an empty `Vec` it panics
example : (run [] 200 (store0 0) (vecSum [10, 20, 12] (.letv 5 (.pop 1) (.assign 0 (.expr (v 5)))))).read
    i64 0 = some 12 := by decide
example : (run [] 200 (store0 0) (vecSum [] (.letv 5 (.pop 1) .skip))).panicOf = some .empty := by decide

/-- A function `@ sq i a → i { ^ * a a }` with its `in` parameter `0` and
    its result slot `1`, and `@ pick i n → i` that takes a `sink`
    `Option i` and returns its payload or 0 through an early return. -/
def sqFn : VFn :=
  ⟨[(.inp, .int)], .int, false, [], [], [],
   .block (.seq (.assign 1 (.expr (.bin .mul i64 (v 0) (v 0)))) (.exit 0)), 2⟩

def pickFn : VFn :=
  ⟨[(.sink, .sum .int .int)], .int, false, [], [], [],
   .block (.ite (.isl 0) (.seq (.assign 1 (.expr (k 0))) (.exit 0))
     (.letv 2 (.taker 0) (.seq (.assign 1 (.expr (v 2))) (.exit 0)))), 3⟩

/-- `: y ( sq 7 )`, then `: z ( pick ( some 5 ) )`, the sum in `0`. -/
def calls : VStmt :=
  .letv 1 (.expr (k 7))
    (.letcall 2 0 [1]
      (.letv 3 (.expr (k 5)) (.letv 4 (.inr .int 3)
        (.letcall 5 1 [4] (.assign 0 (.expr (.bin .add i64 (v 2) (v 5))))))))

example : (run [sqFn, pickFn] 200 (store0 0) calls).read i64 0 = some 54 := by decide
-- a call frees its frame: after the run only the binding `0` is left, none of
-- the callees' frames (from `8` on) nor the caller's bindings
example : (List.range' 1 19).all (run [sqFn, pickFn] 200 (store0 0) calls).gone = true := by decide
-- a `sink` argument is moved: after the call, in its continuation, the
-- argument's binding is still there, owned and empty (here it is the
-- store's own binding `4`, so no enclosing scope removes it)
example : (run [sqFn, pickFn] 200 ((store0 0).set 4 ⟨true, some (.inr (.int 5))⟩)
    (.letcall 5 1 [4] (.assign 0 (.expr (v 5))))).moved 4 = true := by decide
example : (run [sqFn, pickFn] 200 ((store0 0).set 4 ⟨true, some (.inr (.int 5))⟩)
    (.letcall 5 1 [4] (.assign 0 (.expr (v 5))))).read i64 0 = some 5 := by decide
-- the callee's body mutated (`+` for `*`) computes `7 + 7 + 5 = 19`
example : (run [{ sqFn with body := .block (.seq (.assign 1 (.expr (.bin .add i64 (v 0) (v 0))))
    (.exit 0)) }, pickFn] 200 (store0 0) calls).read i64 0 = some 19 := by decide

/-- `@ size Vec i v → i { ^ vec_len v }`, its `in` parameter a borrowed
    handle (`href`), called on a `Vec` of two numbers: the length is read
    through the borrow, from the caller's `Vec` (`F.nodeOf`). -/
def lenFn : VFn :=
  ⟨[(.inp, .vec .int)], .int, false, [], [], [],
   .block (.seq (.assign 1 (.expr (.len 0))) (.exit 0)), 2⟩

def lenCall : VStmt :=
  .letv 1 (.new .int)
    (.seq (.letv 2 (.expr (k 10)) (.push 1 2)) (.seq (.letv 2 (.expr (k 20)) (.push 1 2))
      (.letcall 3 0 [1] (.assign 0 (.expr (v 3))))))

example : (run [lenFn] 100 (store0 0) lenCall).read i64 0 = some 2 := by decide
example : (run [lenFn] 100 (store0 0) lenCall).leaks 4 = false := by decide

-- a run out of fuel says so, and never guesses
example : (run [] 3 (store0 0) (sumTo .add .le 10)) matches .fuel := by decide

end F
