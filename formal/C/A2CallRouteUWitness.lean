module

public import C.A2Call
public import A2.HeldViewThruWitness

@[expose] public section

/-! AGORA-1316: the verified checker decides route U (`callThruOKB`). The
call A2 types by route U in `A2/HeldViewThruWitness.lean` (`thru_ok`,
`( f1 vv )` in `K2`: a view of the real root `w` handed to code that changes
it only inside its elements) is accepted by `callB2`, which before decided
the regions-only branch alone and refused it. Apart from `C/A2Call.lean`
so that a certificate loads no witness program. -/

namespace C

open A2 A2.HeldViewThruWitness

/-- Route U's premise holds, decided. -/
example : callThruOKB P [0, 1, 2] K2 [] f1 [1] = true := by decide +kernel

/-- …and the checker accepts the call, which its regions-only branch
    refuses (`w` is no region). -/
example : regionsB K2 [1] = false ∧ (callB2 P [0, 1, 2] K2 [] 1 [1]).isSome = true := by decide +kernel

end C
