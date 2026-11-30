module

@[expose] public section

namespace GLong

/-- An axiom whose name alone is longer than the 120 columns at which Lean
    breaks the list `#print axioms` prints: the text gate matched the list
    line by line, found none, and passed. -/
axiom anAxiomWhoseNameIsLongEnoughThatLeanBreaksTheListItPrintsOverSeveralLinesAndTheTextGateThatReadItLineByLineFoundNoListAtAll : 0 = 1

/-- Rests on it and on the standard three: `#print axioms GLong.absurd` prints
    a list of four names, broken over several lines. -/
theorem absurd (p : Prop) : (p ∨ ¬ p) ∧ 0 = 1 :=
  ⟨Classical.em p,
    anAxiomWhoseNameIsLongEnoughThatLeanBreaksTheListItPrintsOverSeveralLinesAndTheTextGateThatReadItLineByLineFoundNoListAtAll⟩

end GLong
