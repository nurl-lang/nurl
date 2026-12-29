module

public import F.Loop

@[expose] public section

/-!
# F — a call is its callee's model (AGORA-1022)

A function's equation for every argument, used where it is called: from any
store that holds its arguments at the call's base `b` (the parameters'
slots, `b … b + np - 1`), its result's slot `b + np` empty, and nothing
above it, the run of its body relates to its model by `F.FnRel`. A normal
end leaves the model's number in the result's slot and changes nothing but
the function's own slots (`F.Frame`: everything below the result's slot
and above it is as it was, the heap's addresses from before as they were);
a panic is the model's, with the same frame, so the caller's scopes unwind
from it as from any store. A run out of fuel or stuck claims nothing.
-/

namespace F

open A2

/-- What a function's body changes: nothing below its result's slot (the
    caller's bindings and its own parameters), nothing above it (its locals
    are gone again, and so are the frames of what it called), no address
    of the heap it began with; `nid` and `nv` only grow; and each block it
    leaves is one it began with or owns only addresses it made
    (`F.BlkFrom`, AGORA-1296: a caller's literal, swept after the call,
    then frees none of the caller's store); and, given a store whose
    blocks lie below its next fresh address, it leaves one whose blocks lie
    below its own (`F.BlkNone`, `F.BlkBelow`: the block premises a caller
    needs past the call come back with it). -/
def Frame (b np : Nat) (m0 m : Mem) : Prop :=
  (∀ y, y < b + np → m.st y = m0.st y) ∧ (∀ y, b + np < y → m.st y = m0.st y) ∧
  m0.nid ≤ m.nid ∧ (∀ a, a < m0.nid → m.alloc a = m0.alloc a) ∧ m0.nv ≤ m.nv ∧
  BlkFrom m0.nid m0.blk m.blk ∧
  (BlkNone m0.nid m0.blk → BlkBelow m0.nid m0.blk → BlkNone m.nid m.blk ∧ BlkBelow m.nid m.blk)

/-- A body's run against its model's: the same output; a normal end with
    the model's number `v` (of width `w`) in the result's slot, or the
    model's panic, the result's slot still a binding of a number (the
    caller's scopes unwind through it); the frame. -/
def FnRel (b np w : Nat) (m0 : Mem) : Outcome × List Nat → Except Panic Nat × List Nat → Prop
  | (.ok m, o), (r, o') => o' = o ∧ match r with
    | .ok v => m.st (b + np) = some ⟨false, some (.int v)⟩ ∧ v < 2 ^ w ∧ Frame b np m0 m
    | _ => False
  | (.panic m p, o), (r, o') =>
    o' = o ∧ r = .error p ∧ ∃ v, m.st (b + np) = some ⟨false, v⟩ ∧ Frame b np m0 m
  | (.exit _ _, _), _ => False
  | (.fuel, _), _ => True
  | (.stuck, _), _ => True

/-- A function whose parameters are all `in` is renamed by an offset: its
    variables are placed from the call's base on, whatever the arguments. -/
theorem callRen_inp (ps : List (PMode × Ty)) (args : List Var) (b : Nat)
    (h : ps.all (fun p => p.1 == .inp) = true) : callRen ps args b = fun v => b + v := by
  funext v
  simp only [callRen]
  split
  · next e t heq =>
    exfalso
    have hm : (PMode.inout e, t) ∈ ps := List.mem_of_getElem? heq
    have := List.all_eq_true.mp h _ hm
    simp at this
  · rfl

/-- A run's result, if it ends, is `v`: a generated equation's form (a run
    out of fuel, or stuck, is `none`, and claims nothing). -/
def EndsAs {α : Type} (r : Option α) (v : α) : Prop := r = none ∨ r = some v

/-- An `if` on a bound the context proves (AGORA-1296): after a call, the
    store's `nv` is known only from below (the callee's frame), so a
    generated proof's simp takes the branch by this rewrite, its bound
    discharged by `omega`, where an equation for `nv` let it decide. -/
theorem ite_lt_pos {α : Sort _} {a n : Nat} (x y : α) (h : a < n) : (if a < n then x else y) = x := ite_eq_left h

theorem Frame.refl (b np : Nat) (m : Mem) : Frame b np m m :=
  ⟨fun _ _ => rfl, fun _ _ => rfl, Nat.le_refl _, fun _ _ => rfl, Nat.le_refl _, BlkFrom.refl _ _, fun h1 h2 => ⟨h1, h2⟩⟩

end F
