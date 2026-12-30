module

public import C.A2Prog

@[expose] public section

/-! An inner loop left at once after the outer element is cleared
(AGORA-1055), as the translator writes the hole probe
`inner_loop_left_right_after_the_outer_element_is_cleared_runs_clean`:

    ~ r vv { : ~ cur r  ~ x r { ( nurl_println ( string_data x ) )  ( vec_clear cur )  break } }

The clear (`.edit true 14 (.trunc 0)`, through a borrow of the cursor)
ends the inner loop's view of the outer element, and the `break`
(`.exit 1`) leaves the inner loop right after it: the view is never read
again. The verified checker carries the exit through the scopes around it
(`tailUnderT`), so the inner block never falls through, and the inner
loop's round ends in the loop's own context (`iteBothT`). The same body
without the `break` reads the view after the clear on the next round,
and is refused. Witnesses only: no certificate imports this file. -/

namespace C.TailWitness

open A2

/-- The inner loop's round: element `8` of the view `13` of the outer
    element `6`, a view `9` of it read (`15`), then the outer element
    cleared through `14`, a borrow of the cursor `7`, and then `k`. -/
def inner (k : Stmt) : Stmt :=
  .block (.letv 8 (.sat 13 (.var 12)) (.seq (.assign 12 (.expr (.add (.var 12) (.lit 1))))
    (.letv 9 (.view 8) (.letv 15 (.expr (.slen 9))
      (.seq (.letv 14 (.borrow 7) (.edit true 14 (.trunc (.lit 0)))) k)))))

/-- `main`, with the inner round ending in `k`. -/
def main (k : Stmt) : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letv 1 (.new (.vec (.vec .int))) (.letv 2 (.var 1)
      (.letv 3 (.new (.vec .int)) (.letv 4 (.var 3) (.letv 5 (.new .int) (.seq (.push 4 5)
      (.seq (.push 2 4) (.seq (.block (.letv 10 (.expr (.lit 0)) (.letv 11 (.view 2)
        (.loop (.ite (.lt (.var 10) (.slen 11))
          (.block (.letv 6 (.sat 11 (.var 10)) (.seq (.assign 10 (.expr (.add (.var 10) (.lit 1))))
            (.letv 7 (.borrow 6) (.block (.letv 12 (.expr (.lit 0)) (.letv 13 (.view 6)
              (.loop (.ite (.lt (.var 12) (.slen 13)) (inner k) (.exit 0))))))))))
          (.exit 0)))))) (.assign 0 (.expr .any)))))))))) (.exit 0))), nvars := 17 }

/-- The inner loop left right after the clear: accepted. -/
theorem leftAtOnce_ok : fnOK2B [main (.exit 1)] 0 (main (.exit 1)) = true := by decide +kernel

/-- ... so it is well typed (A2's `FnOK`). -/
theorem leftAtOnce_typed : FnOK [main (.exit 1)] (main (.exit 1)) := fnOK2B_sound rfl leftAtOnce_ok

/-- The same round going on after the clear reads the dead view again:
    refused. -/
theorem goesOn_refused : fnOK2B [main .skip] 0 (main .skip) = false := by decide +kernel

/-! A body whose last statement is a loop that nothing leaves but the
function's `ret` (AGORA-2168):

    @ f i n → ( Vec i ) { ~ T { : ( Vec i ) v ( vec_new [i] )  ? … { ^ v } {} } }

The loop's own end is its beginning, where the result `1` is not set. The
translators put a panic after it, which no run comes to, and the checker
takes its end to be where the `ret` left (`deadEndT`). -/

/-- `f`, with `r` in the round before the `ret` and `k` after the loop. -/
def forever (r k : Stmt) : Fn :=
  { params := [(.inp, .int)], resTy := .vec .int, resOwn := true, lends := [], rholds := [],
    outHolds := [], body := .block (.letv 4 (.new .int) (.seq
      (.block (.loop (.block (.letv 2 (.new .int) (.seq r
        (.ite .any (.seq (.assign 1 (.var 2)) (.exit 2)) .skip)))))) k)), nvars := 5 }

/-- With the panic: accepted, and so well typed. -/
theorem deadEnd_ok : fnOK2B [forever .skip .panic] 0 (forever .skip .panic) = true := by decide +kernel

theorem deadEnd_typed : FnOK [forever .skip .panic] (forever .skip .panic) := fnOK2B_sound rfl deadEnd_ok

/-- Without it the function's end is the loop's, with no result: refused. -/
theorem noDeadEnd_refused : fnOK2B [forever .skip .skip] 0 (forever .skip .skip) = false := by decide +kernel

/-- What the loop's rounds do is checked as before: one that gives an owner
    away, which the next would give away again, is refused. -/
theorem deadEnd_moved_refused :
    fnOK2B [forever (.letv 3 (.var 4) .skip) .panic] 0 (forever (.letv 3 (.var 4) .skip) .panic) = false := by
  decide +kernel

end C.TailWitness
