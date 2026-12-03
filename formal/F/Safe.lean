module

public import A2.Soundness
public import F.Eval

@[expose] public section

/-!
# F — A2's theorems hold of the evaluator's runs (AGORA-1022)

The evaluator's runs are A2's (`F.run_ok_steps`, `F.run_panic_steps`), so
A2's memory-safety and leak theorems apply to them as they stand.
-/

namespace F

open A2

/-- A well-typed program run by the evaluator from the empty store never
    reaches a stuck state on its way, and when it ends normally it has
    nothing allocated and no block left (`A2.memory_safe`, `A2.no_leak_end`). -/
theorem run_no_leak {VP : VProg} (hP : ProgOK VP.erase) (hPc : ProgCodes VP.erase) {s : VStmt}
    {Δ : Ctx} (ht : StmtT VP.erase .none (fun _ => none) [] s.erase Δ) (hs : s.erase.src = true)
    (hsc : s.erase.codesOK VP.erase) {nv : Nat} (hv : ∀ v ∈ s.erase.vars, v < nv) {k : Nat} {m' : Mem}
    (h : run VP k (emptyMem nv) s = .ok m') : (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none :=
  no_leak_end hP hPc ht hs hsc hv (run_ok_steps (fun _ => rfl) h)

/-- ... and when it panics, the unwinding leaves nothing allocated and no
    block (`A2.no_leak_panic`). -/
theorem run_panic_no_leak {VP : VProg} (hP : ProgOK VP.erase) (hPc : ProgCodes VP.erase)
    {s : VStmt} {Δ : Ctx} (ht : StmtT VP.erase .none (fun _ => none) [] s.erase Δ)
    (hs : s.erase.src = true) (hsc : s.erase.codesOK VP.erase) {nv : Nat}
    (hv : ∀ v ∈ s.erase.vars, v < nv) {k : Nat} {m' : Mem}
    {p : Panic} (h : run VP k (emptyMem nv) s = .panic m' p) :
    (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none :=
  no_leak_panic hP hPc ht hs hsc hv (run_panic_steps (fun _ => rfl) h)

end F
