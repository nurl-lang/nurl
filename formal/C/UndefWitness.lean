module

public import C.A2Prog

@[expose] public section

/-! An owner declared before its value (AGORA-1257): nurlc's `let x none` of
an owned type at the join of a value-producing `?` or `??`, which every arm
then gives its value, as the translator writes

    @ pick i a → String { ^ ? > a 1 { ( string_from `big` ) } { ( string_from `small` ) } }

The join `2` is bound with `.undef` (A2's `StmtT.letu`): a dead owner whose
slot holds nothing (`Step.letvU`). Each arm moves a fresh value into it
(`assign`, which revives a dead owner), and the function hands it back.
The verified checker accepts that; it refuses the join read before any arm
gives it a value (its entry is dead), and the join an arm leaves without one
(the function would hand back a dead owner). Witnesses only: no certificate
imports this file. -/

namespace C.UndefWitness

open A2

/-- `pick`, its join `2` bound before its value, then `k`, then the join
    handed back. -/
def pick (k : Stmt) : Fn :=
  { params := [(.inp, .int)], resTy := (.vec .int), resOwn := true, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letv 2 (.undef (.vec .int)) (.seq k (.assign 1 (.var 2))))
      (.exit 0))), nvars := 7 }

/-- Each arm gives the join a fresh value. -/
def bothArms : Stmt :=
  .ite .any (.letv 3 (.new .int) (.assign 2 (.var 3))) (.letv 4 (.new .int) (.assign 2 (.var 4)))

/-- Only the first arm does. -/
def oneArm : Stmt :=
  .ite .any (.letv 3 (.new .int) (.assign 2 (.var 3))) .skip

/-- Every arm gives the join its value: accepted. -/
theorem bothArms_ok : fnOK2B [pick bothArms] 0 (pick bothArms) = true := by decide +kernel

/-- ... so it is well typed (A2's `FnOK`). -/
theorem bothArms_typed : FnOK [pick bothArms] (pick bothArms) := fnOK2B_sound rfl bothArms_ok

/-- An arm that leaves the join without a value: refused. -/
theorem oneArm_refused : fnOK2B [pick oneArm] 0 (pick oneArm) = false := by decide +kernel

/-- The join read before any arm gives it a value: refused. -/
theorem readFirst_refused :
    fnOK2B [pick (.seq (.letv 5 (.expr (.len 2)) .skip) bothArms)] 0
      (pick (.seq (.letv 5 (.expr (.len 2)) .skip) bothArms)) = false := by decide +kernel

end C.UndefWitness
