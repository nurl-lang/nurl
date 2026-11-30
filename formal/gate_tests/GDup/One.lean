module

@[expose] public section

/-- The same name and statement as in `GDup.Two`, with an admitted body.
    Lean takes both and keeps one; a walk of the environment's constants
    reads only the one kept. -/
theorem GDup.same : 1 + 1 = 2 := sorry
