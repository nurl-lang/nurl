module

public import C.Complete
public import A2.ThruPartWitness

@[expose] public section

/-! # AGORA-1316 (stage 5): the verified checker decides `thru` functions

The checker's deciders accept the stage-3/4 witnesses' programs: `add`, a
`thru` function changing its parameter in place; `fwd`, which hands its `thru`
parameter on; `put`, whose `thru` parameter is a part one
(`progOK2B`, `fnOK2B` in the callee's view `sigCtxT`). They accept the calls
`( add v )` on an owner and `( put arr )` on a part of `t` (`checkA2`,
`callB2`'s `thruCallB`).

Stage 4c: a second live view of `t`'s elements beside `arr` ends at the call
(`preThruT`), as in nurlc: the program that uses it no more is accepted
(`put_old`), the one that reads it after the call is refused
(`put_old_used`). A part lent out of a value by a text (`json_obj_get t s`)
borrows that value only, so it may be handed on to `put` (`get_put`), and the
text's own `String` changed while it lives (`get_text_free`). The kernel
checks each verdict. -/

namespace C.ThruWitness
open A2

theorem add_prog : progOK2B A2.ThruAddWitness.P = true := by decide +kernel
theorem fwd_prog : progOK2B A2.ThruFwdWitness.P = true := by decide +kernel
theorem put_prog : progOK2B A2.ThruPartWitness.P = true := by decide +kernel

theorem add_call :
    (checkA2 A2.ThruAddWitness.P [0, 1, 2] A2.ThruAddWitness.K [] (.letcall 1 0 [0] .skip)).isSome = true := by
  decide +kernel

theorem put_call :
    (checkA2 A2.ThruPartWitness.P [0, 1, 2] A2.ThruPartWitness.K [] (.letcall 2 0 [1] .skip)).isSome = true := by
  decide +kernel

/-- A view of `t`'s elements the caller uses no more: the call ends it. -/
theorem put_old :
    (checkA2 A2.ThruPartWitness.P [0, 1, 2, 3, 4] A2.ThruPartWitness.K' []
      (.seq (.letv 4 (.expr (.len 2)) .skip) (.letcall 3 0 [1] (.letv 4 (.expr (.len 0)) .skip)))).isSome = true := by
  decide +kernel

/-- ... and one it still reads after the call: refused, where it is read. -/
theorem put_old_used :
    (checkA2 A2.ThruPartWitness.P [0, 1, 2, 3, 4] A2.ThruPartWitness.K' []
      (.letcall 3 0 [1] (.letv 4 (.expr (.len 2)) .skip))).isSome = false := by
  decide +kernel

/-! ### A part looked up by a text -/

/-- `@ get ( Vec ( Vec i ) ) t s name → & ( Vec i )`: a part of `t`, looked up by a
    text (`json_obj_get`'s signature). -/
def get : Fn :=
  { params := [(.inp, A2.ThruPartWitness.vvi), (.inp, .slice .int)], resTy := .vec .int, resOwn := false,
    lends := [(0, .inner)], rholds := [], outHolds := [], body := .assign 2 (.at 0 (.lit 0)), nvars := 3 }

def Pg : Prog := [A2.ThruPartWitness.put, get]

/-- `t` an owner (0), `name` (1) a view of an owned `String` (2), a number (3). -/
def Kg : Ctx := fun w =>
  if w = 0 then some A2.ThruPartWitness.Et
  else if w = 1 then some ⟨.slice .int, .bor, true, [⟨2, .view⟩], [], false, false, false, false⟩
  else if w = 2 then some ⟨.vec .int, .own, true, [], [], false, false, false, false⟩
  else if w = 3 then some intE else none

theorem get_prog : progOK2B Pg = true := by decide +kernel

/-- `: arr ( get t name )  ( put arr )`: `arr` borrows `t` only. -/
theorem get_put :
    (checkA2 Pg [0, 1, 2, 3, 4, 5] Kg [] (.letcall 4 1 [0, 1] (.letcall 5 0 [4] .skip))).isSome = true := by
  decide +kernel

/-- ... so the text's own `String` may change while `arr` lives. -/
theorem get_text_free :
    (checkA2 Pg [0, 1, 2, 3, 4, 5] Kg []
      (.letcall 4 1 [0, 1] (.seq (.push 2 3) (.letv 5 (.expr (.len 4)) .skip)))).isSome = true := by
  decide +kernel

/-- ... and `t` may not. -/
theorem get_t_held :
    (checkA2 Pg [0, 1, 2, 3, 4, 5, 6] Kg []
      (.letcall 4 1 [0, 1] (.seq (.letv 6 (.pop 0) .skip) (.letv 5 (.expr (.len 4)) .skip)))).isSome = false := by
  decide +kernel

end C.ThruWitness
