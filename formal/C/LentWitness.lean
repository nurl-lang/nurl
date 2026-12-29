module

public import C.CompleteWitness

@[expose] public section

/-! C17's witness for a literal of lent parts (AGORA-1644, `Rhs.lent`): the
program

    @ answer ( Vec i ) body → Answer { ^ @ Answer { 200 body } }

    @ main → i {
        : ( Vec i ) v ( vec_new [i] )
        : Answer a ( answer v )
        … ( vec_len [i] . a body ) …
        ( eat v )
    }

and what must not pass: the answer read after its `v` was released, and one
handed back past the owner's end. -/

namespace C

open A2

/-- `answer`: a borrow of `body` under a struct, handed back as a lend of it. -/
def lentWitnessAnswer : Fn :=
  { params := [(.inp, .vec .int)], resTy := .prod .int (.vec .int), resOwn := false, lends := [(0, .view), (0, .self)],
    rholds := [], outHolds := [],
    body := .letv 2 (.expr (.lit 200)) (.letv 3 (.var 0) (.letv 4 (.lent .pair 2 3) (.assign 1 (.var 4)))), nvars := 5 }

/-- `eat`, which takes its `Vec`. -/
def lentWitnessEat : Fn :=
  { params := [(.sink, .vec .int)], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
    body := .assign 1 (.expr (.lit 0)), nvars := 2 }

/-- `main`: the answer read, then `v` released (`swap`: the other way round). -/
def lentWitnessMain (swap : Bool) : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
    body := .letv 1 (.new .int) (.letcall 2 0 [1] (cond swap
      (.letcall 5 1 [1] (.letv 3 (.snd 2) (.letv 4 (.expr (.len 3)) (.assign 0 (.expr (.var 4))))))
      (.letv 3 (.snd 2) (.letv 4 (.expr (.len 3)) (.letcall 5 1 [1] (.assign 0 (.expr (.var 4)))))))), nvars := 6 }

/-- An answer that borrows a `Vec` of the function's own, handed back. -/
def lentWitnessOut : Fn :=
  { lentWitnessAnswer with
    body := .letv 2 (.expr (.lit 200)) (.letv 5 (.new .int) (.letv 3 (.borrow 5) (.letv 4 (.lent .pair 2 3)
      (.assign 1 (.var 4))))), nvars := 6 }

def lentWitnessEntry : Stmt := .letcall 0 2 [] .skip

theorem lent_witness_ok :
    progOK2B [lentWitnessAnswer, lentWitnessEat, lentWitnessMain false] = true := by decide +kernel

/-- Read after what it lends was released: refused. -/
theorem lent_witness_late_read_refused :
    progOK2B [lentWitnessAnswer, lentWitnessEat, lentWitnessMain true] = false := by decide +kernel

/-- Handed back past the end of what it lends: refused. -/
theorem lent_witness_escape_refused :
    progOK2B [lentWitnessOut, lentWitnessEat, lentWitnessMain false] = false := by decide +kernel

/-- A part that owns is no part of such a literal: borrowed first, or refused. -/
theorem lent_witness_owner_refused :
    progOK2B [{ lentWitnessOut with body := .letv 2 (.expr (.lit 200)) (.letv 5 (.new .int) (.letv 4 (.lent .pair 2 5)
      (.assign 1 (.var 4)))) }, lentWitnessEat, lentWitnessMain false] = false := by decide +kernel

end C
