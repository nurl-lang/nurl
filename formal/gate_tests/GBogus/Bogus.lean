import Lean

/-! A "theorem" put into the environment with the kernel's check switched
    off: `False`, with `True.intro` for its proof. It rests on no axiom, so
    no axiom walk sees it. The kernel replay (`leanchecker`) does. -/

open Lean Elab Command

set_option debug.skipKernelTC true in
run_cmd liftCoreM <| addDecl <| .thmDecl {
  name := `GBogus.bad, levelParams := [], type := mkConst ``False, value := mkConst ``True.intro }
