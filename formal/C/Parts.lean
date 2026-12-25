module

@[expose] public section

/-!
# A check in parts (AGORA-1632)

The kernel keeps what it has reduced until a declaration is done, so one
theorem about a large program takes the memory of all its functions. A
certificate states a program's check as several theorems, each about a
range of its functions, and joins them (`AllTo.step`): the peak is that of
the largest part.
-/

namespace C

/-- `p` accepts the `n` numbers from `a` on. -/
def rangeB (p : Nat → Bool) (a n : Nat) : Bool := (List.range' a n).all p

/-- `p` accepts every number below `n`. -/
def AllTo (p : Nat → Bool) (n : Nat) : Prop := ∀ f, f < n → p f = true

theorem AllTo.zero {p : Nat → Bool} : AllTo p 0 := fun _ h => absurd h (Nat.not_lt_zero _)

/-- The next part. -/
theorem AllTo.step {p : Nat → Bool} {a : Nat} (h : AllTo p a) (n : Nat) (hn : rangeB p a n = true) :
    AllTo p (a + n) := fun f hf => by
  rcases Nat.lt_or_ge f a with h' | h'
  · exact h f h'
  · exact List.all_eq_true.mp hn f (List.mem_range'_1.mpr ⟨h', hf⟩)

/-- All of them. -/
theorem AllTo.all {p : Nat → Bool} {n : Nat} (h : AllTo p n) : (List.range n).all p = true :=
  List.all_eq_true.mpr fun f hf => h f (List.mem_range.mp hf)

end C
