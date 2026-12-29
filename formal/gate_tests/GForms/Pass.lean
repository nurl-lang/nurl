module

public meta import Lean

public meta section

/-! A program that writes declarations, as `K/Pass.lean` does. -/

open Lean Elab Command

namespace GForms

/-- `made_two`: `GForms.two` and a theorem of it. -/
elab "made_two" : command => liftCoreM do
  let nat := Expr.const ``Nat []
  let two := Expr.const `GForms.two []
  addDecl (forceExpose := true) (.defnDecl
    { name := `GForms.two, levelParams := [], type := nat, value := .lit (.natVal 2), hints := .abbrev, safety := .safe })
  addDecl (.thmDecl
    { name := `GForms.two_eq, levelParams := [], type := mkApp3 (.const ``Eq [1]) nat two (.lit (.natVal 2)),
      value := mkApp2 (.const ``Eq.refl [1]) nat two })

end GForms
