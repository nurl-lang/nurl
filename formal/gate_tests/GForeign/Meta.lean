import Lean

/-! A module of a proof library that imports Lean's elaborator: it could run
    code that puts a declaration into the environment. The gate refuses the
    import itself. -/

namespace GForeign

theorem two : 1 + 1 = 2 := rfl

end GForeign
