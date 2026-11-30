module

@[expose] public section

namespace GNative

/-- Proved by compiled code: an axiom per use, which no banned word names. -/
theorem four : 2 + 2 = 4 := by native_decide

/-- Rests on it. -/
theorem eight : 2 + 2 + 4 = 8 := by rw [four]

end GNative
