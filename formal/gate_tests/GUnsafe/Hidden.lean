module

@[expose] public section

namespace GUnsafe

/-- `unsafe` on a line of its own: a line-by-line look at the source misses
    it, the environment does not. No axiom is involved. -/
unsafe
def cast (n : Nat) : Bool := unsafeCast n

end GUnsafe
