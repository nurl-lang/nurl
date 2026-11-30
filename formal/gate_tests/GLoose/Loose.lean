module

@[expose] public section

namespace GLoose

/-- ... but not this one: nothing imports it, so it is never built, and the
    gate must say so rather than pass over it. (It would not even compile.) -/
theorem wrong : 1 = 2 := this_is_not_a_proof

end GLoose
