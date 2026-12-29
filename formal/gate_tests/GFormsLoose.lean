module

public import GForms.Pass

@[expose] public section

/-! A module of such a library that imports the program itself, not as a tool
    of its build: what imports this one would load it too. -/

theorem GFormsLoose.two : 1 + 1 = 2 := rfl
