module

public import C.A2Prog

@[expose] public section

/-! A run-once closure (AGORA-1054), as the translator writes the hole probe
`closure_sinks_its_capture_called_once_runs_clean`:

    : String x ( string_from `…` )
    : ( @ i ) c \ → i { ^ ( eat x ) }      // eat takes its argument `sink`
    ( nurl_println_int ( c ) )

nurlc's code of `c` gives its capture away and marks it taken in the
environment; a later use of the capture panics (`__clo_taken_check`). In
A2 the environment is an option of the capture (`inr x` at the literal):
the call hands it over to the code (`callcE`), which takes the capture out
of it (`take` on an option's place, `RhsT.takeS`), leaving `none`, where
nurlc marks it; taken already, the take panics (`EvalR.takeSP`). The
verified checker accepts the program. The same code on an environment
lent to it, as a call through a package lends one (`callc`), may not take
the capture out of it: refused. Witnesses only: no certificate imports
this file. -/

namespace C.TakeSWitness

open A2

/-- `eat`: a `String` (a `Vec` of bytes) taken `sink`, its length answered. -/
def eat : Fn :=
  { params := [(.sink, (.vec .int))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letv 2 (.expr (.len 0)) (.assign 1 (.expr .any))) (.exit 0))), nvars := 4 }

/-- The closure's code: its environment `0` (an option of the capture,
    taken in the mode `pm`), the capture taken out of it and handed to
    `eat`. -/
def code (pm : PMode) : Fn :=
  { params := [(pm, (.sum .int (.vec .int)))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.letv 2 (.take 0) (.seq (.letcall 4 0 [2] (.assign 1 (.expr .any))) (.exit 0)))),
    nvars := 6 }

/-- `main`: the capture `2`, its option `6`, the closure `4`, called once. -/
def main : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letv 1 (.new .int) (.letv 2 (.var 1) (.letv 6 (.inr .int 2)
      (.letv 3 (.pack [1] (.sum .int (.vec .int)) [3] 6 []) (.letv 4 (.var 3)
        (.callcE 5 4 0 [] (.assign 0 (.expr .any)))))))) (.exit 0))), nvars := 8 }

/-- The closure type's interface: the receiver in the mode `pm`. -/
def iface (pm : PMode) : Fn :=
  { params := [(pm, (.fn [3] .any))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.assign 1 (.expr (.lit 0))) (.exit 0))), nvars := 2 }

def P (pm : PMode) : Prog := [eat, code pm, main, iface pm]

def entry : Stmt := .letcall 0 2 [] .skip

/-- The environment handed over `inout .replace`: accepted. -/
theorem once_ok : progOK2B (P (.inout .replace)) = true := by decide +kernel

/-- ... so the program is well typed (A2's `ProgOK`). -/
theorem once_typed : ProgOK (P (.inout .replace)) ∧ ProgCodes (P (.inout .replace)) :=
  progOK2B_sound once_ok

/-- ... and so is its entry. -/
theorem once_entry_ok :
    (checkA2 (P (.inout .replace)) entry.vars (fun _ => none) [] entry).isSome = true := by decide +kernel

/-- The code on a lent environment may not take the capture out of it:
    refused. -/
theorem lent_refused : fnOK2B (P .inp) 1 (code .inp) = false := by decide +kernel

end C.TakeSWitness
