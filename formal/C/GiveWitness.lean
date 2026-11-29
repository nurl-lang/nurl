module

public import C.A2Prog

@[expose] public section

/-! A loop left by a `break` after a helper changed its element
(AGORA-1058), as the translator writes

    @ wipe ( Vec String ) v → v { ( vec_clear [String] v ) }
    …
    ~ r vv { ( wipe r )  ? == ( vec_len [String] r ) 0 { break } {} }

The loop hands each element over (`withElem 2 (.var 11) 9 …`): the helper
takes it `inout`. The `break` (`.exit 1`) leaves the round while the
element is handed over; nurlc's element never left its slot, and A2 gives
it back on the exit (`Stmt.give`, `ExitAt.give`; the steps:
`A2.GiveWitness.exit_gives_back`). The verified checker asks, at the
exit, what the round's end asks: that the element can go back
(`oblGiveT`: `StmtT.withElem`'s body is typed at `Exits.give`). Before
AGORA-1058 the body of a `withElem` had no exits, and such a loop was
refused. The same round with the element released before the `break` has
nothing to give back, and is refused. Witnesses only: no certificate
imports this file. -/

namespace C.GiveWitness

open A2

/-- `wipe`: its parameter's elements dropped (`vec_clear`), through a
    borrow of it. -/
def wipe : Fn :=
  { params := [((.inout .drop), (.vec (.vec .int)))], resTy := .int, resOwn := false, lends := [],
    rholds := [], outHolds := [], body := (.block (.seq (.letv 2 (.borrow 0)
      (.edit true 2 (.trunc (.lit 0)))) (.assign 1 (.expr (.lit 0))))), nvars := 4 }

/-- `main`: two rows pushed into `2`, then the loop: element `11` of `2`
    handed over to `9`, the index stepped, `wipe` called on the element,
    and then `k`. -/
def main (k : Stmt) : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letv 1 (.new (.vec (.vec .int))) (.letv 2 (.var 1)
      (.letv 3 (.new (.vec .int)) (.letv 4 (.var 3) (.letv 5 (.new .int) (.seq (.push 4 5)
      (.seq (.push 2 4) (.letv 6 (.new (.vec .int)) (.letv 7 (.var 6) (.letv 8 (.new .int)
      (.seq (.push 7 8) (.seq (.push 2 7) (.seq (.block (.letv 11 (.expr (.lit 0))
        (.loop (.ite (.lt (.var 11) (.len 2))
          (.block (.withElem 2 (.var 11) 9 (.seq (.assign 11 (.expr (.add (.var 11) (.lit 1))))
            (.letcall 15 0 [9] k))))
          (.exit 0)))))
        (.letv 16 (.expr (.len 2)) (.assign 0 (.expr .any)))))))))))))))) (.exit 0))), nvars := 18 }

/-- The round left by a `break` on some condition, as the translator
    writes `? … { break } {}`. -/
def leaves : Stmt := .ite .any (.exit 1) .skip

/-- The element released (`vec_free`), then the `break`. -/
def freed : Stmt := .seq (.free 9) (.exit 1)

/-- The loop left while its element is handed over: accepted. -/
theorem leftByBreak_ok : fnOK2B [wipe, main leaves] 1 (main leaves) = true := by decide +kernel

/-- ... so it is well typed (A2's `FnOK`). -/
theorem leftByBreak_typed : FnOK [wipe, main leaves] (main leaves) := fnOK2B_sound rfl leftByBreak_ok

/-- The same loop left after the element was released has no element to
    give back: refused. -/
theorem freedThenLeft_refused : fnOK2B [wipe, main freed] 1 (main freed) = false := by decide +kernel

end C.GiveWitness
