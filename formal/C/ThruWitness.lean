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
`callB2`'s `thruCallB`), and refuse `( put arr )` beside a second live view of
`t`'s elements. The kernel checks each verdict. -/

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

theorem put_refused :
    (checkA2 A2.ThruPartWitness.P [0, 1, 2, 3] A2.ThruPartWitness.K' [] (.letcall 3 0 [1] .skip)).isSome = false := by
  decide +kernel

end C.ThruWitness
