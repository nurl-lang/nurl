module

public import C.Complete
public import A2.ThruPartWitness
public import A2.HeldViewThruWitness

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
text's own `String` changed while it lives (`get_text_free`).

A `thru` call may hand a text on beside the value it changes (`name_prog`), and
views of real memory (`name_views`). The callee changes nothing through them:
there their regions are sealed (`regionS`), so a body that changes elements
through one is refused as soon as it has a `thru` parameter (`sealed`).
The kernel checks each verdict. -/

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

/-- AGORA-1528: `( put arr )  ( put arr )`, and `arr` read after: the call
    leaves `arr` the borrow of `t` it was. -/
theorem get_put_twice :
    (checkA2 Pg [0, 1, 2, 3, 4, 5, 6, 7] Kg []
      (.letcall 4 1 [0, 1] (.letcall 5 0 [4] (.letcall 6 0 [4] (.letv 7 (.expr (.len 4)) .skip))))).isSome = true := by
  decide +kernel

/-- ... but not a view into `arr` taken before the call: the change ended it. -/
theorem get_put_view :
    (checkA2 Pg [0, 1, 2, 3, 4, 5, 6, 7] Kg []
      (.letcall 4 1 [0, 1] (.letv 6 (.view 4) (.letcall 5 0 [4] (.letv 7 (.expr (.slen 6)) .skip))))).isSome = false := by
  decide +kernel

/-- ... which may be read before it. -/
theorem get_view_put :
    (checkA2 Pg [0, 1, 2, 3, 4, 5, 6, 7] Kg []
      (.letcall 4 1 [0, 1] (.letv 6 (.view 4) (.letv 7 (.expr (.slen 6)) (.letcall 5 0 [4] .skip))))).isSome = true := by
  decide +kernel

/-- `@ twice ( Vec i ) a → i { ( put a )  ( put a )  ^ 0 }`: a part parameter
    handed on twice, at the end the borrow it began as (`PartEnd`). -/
def twice : Fn :=
  { params := [(.inp, .vec .int)], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
    nvars := 4, thru := [0], thruPart := [0],
    body := .letcall 2 0 [0] (.letcall 3 0 [0] (.assign 1 (.expr (.lit 0)))) }

theorem twice_prog : progOK2B [A2.ThruPartWitness.put, twice] = true := by decide +kernel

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

/-! ### A text handed along -/

/-- `@ put_name ( Vec i ) a s name → i`: `put` with a text it reads. -/
def putName : Fn :=
  { params := [(.inp, .vec .int), (.inp, .slice .int)], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], nvars := 5, thru := [0], thruPart := [0],
    body := .letv 3 (.expr (.slen 1)) (.seq (.edit true 0 (.push 3)) (.assign 2 (.expr (.lit 0)))) }

/-- `@ outer @ ( Vec i ) a s name → i`: hands both on, `name` its own parameter,
    whose view is of its region. (The value is lent first: a direct call stores
    a part parameter back to its argument, a borrow.) -/
def outer : Fn :=
  { params := [(.inout .drop, .vec .int), (.inp, .slice .int)], resTy := .int, resOwn := false, lends := [],
    rholds := [], outHolds := [], nvars := 5,
    body := .letv 4 (.borrow 0) (.letcall 3 0 [4, 1] (.assign 2 (.expr (.lit 0)))) }

theorem name_prog : progOK2B [putName, outer] = true := by decide +kernel

/-- `put_all`: `put_name`, handed a `Vec` of texts. -/
def putAll : Fn :=
  { params := [(.inp, .vec .int), (.inp, .vec (.slice .int))], resTy := .int, resOwn := false, lends := [],
    rholds := [], outHolds := [], nvars := 5, thru := [0], thruPart := [0],
    body := .letv 3 (.expr (.len 1)) (.seq (.edit true 0 (.push 3)) (.assign 2 (.expr (.lit 0)))) }

/-- The value changed (0), a `Vec` of texts (1) that view a `String` (2). -/
def Kn : Ctx := fun w =>
  if w = 0 then some ⟨.vec .int, .own, true, [], [], false, false, false, false⟩
  else if w = 1 then some ⟨.vec (.slice .int), .own, true, [], [⟨2, .view⟩], false, false, false, false⟩
  else if w = 2 then some ⟨.vec .int, .own, true, [], [], false, false, false, false⟩ else none

theorem name_views :
    (checkA2 [putAll] [0, 1, 2, 3, 4, 5] Kn []
      (.letv 5 (.borrow 0) (.letcall 3 0 [5, 1] (.letv 4 (.expr (.len 1)) .skip)))).isSome = true := by
  decide +kernel

/-- ... but not the changed value itself viewed by one of them. -/
theorem name_self :
    (checkA2 [putAll] [0, 1, 2, 3, 4, 5] (setE Kn 1 ⟨.vec (.slice .int), .own, true, [], [⟨0, .view⟩], false, false, false, false⟩) []
      (.letv 5 (.borrow 0) (.letcall 3 0 [5, 1] (.letv 4 (.expr (.len 1)) .skip)))).isSome = false := by
  decide +kernel

/-- `f1` (`A2/HeldViewThruWitness.lean`'s kind) changes an element of what `vv` views. -/
def reach : Fn :=
  { params := [(.inp, .vec .int), (.inp, A2.HeldViewThruWitness.vsv)], resTy := .int, resOwn := false, lends := [],
    rholds := [], outHolds := [], nvars := 6,
    body := (.letv 3 (.at 1 (.lit 0)) (.letv 4 (.sat 3 (.lit 0)) (.letv 5 (.expr (.lit 7))
      (.seq (.edit true 4 (.push 5)) (.assign 2 (.expr (.lit 0))))))) }

theorem unsealed : fnOK2B [reach] 0 reach = true := by decide +kernel

/-- The same body beside a `thru` parameter: refused. -/
theorem sealed : fnOK2B [{ reach with thru := [0] }] 0 { reach with thru := [0] } = false := by decide +kernel

/-- ... for the change through the region alone: the element may be read. -/
theorem sealed_read :
    let r := { reach with thru := [0], body := .letv 3 (.at 1 (.lit 0)) (.letv 4 (.sat 3 (.lit 0))
      (.letv 5 (.expr (.len 4)) (.seq (.edit true 0 (.push 5)) (.assign 2 (.expr (.lit 0)))))) }
    fnOK2B [r] 0 r = true := by decide +kernel

end C.ThruWitness
