module

@[expose] public section

namespace GPos

/-- No axiom at all. -/
theorem two : 1 + 1 = 2 := rfl

/-- The three standard axioms are allowed. -/
theorem em (p : Prop) : p ∨ ¬ p := Classical.em p

end GPos
