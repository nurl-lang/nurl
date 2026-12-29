module

public import GForms.Made
meta import GForms.Pass

@[expose] public section

/-! A form whose theorem is not proved: the gate looks at what the program
    wrote as it looks at the proof. -/

theorem GFormsSorry.wrong : GForms.two = 3 := sorry
