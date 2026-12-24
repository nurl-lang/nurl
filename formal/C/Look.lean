module

public import A2.Typing

@[expose] public section

/-!
# Functions looked up, and sets of them

A program is a list of functions, and a checker asks two things of it at
nearly every call: which function an index names, and whether the index is
in some set of functions. `P[f]?` walks the program from its start, and
`f ∈ L` walks the set, so that both took the kernel steps in proportion to
the number of functions, and a program's check grew with the square of it
(AGORA-1657).

`fnOf P f` starts at the block of sixteen that `f` is in. The kernel keeps
each block's start once it has found it (`blockOf P k`, reached from the
block before).

A set is a number, bit `f` set where `f` is in it (`bitB`, `bitSet`,
`maskOf`): the kernel does arithmetic on literals in one step.
-/

namespace C

open A2

/-- `P` from its block `k` on, sixteen functions a block. -/
def blockOf (P : Prog) : Nat → List Fn
  | 0 => P
  | k + 1 => (blockOf P k).drop 16

/-- The function at index `f`. -/
def fnOf (P : Prog) (f : Nat) : Option Fn := (blockOf P (f / 16))[f % 16]?

theorem blockOf_eq (P : Prog) : ∀ k, blockOf P k = P.drop (16 * k)
  | 0 => rfl
  | k + 1 => by rw [blockOf, blockOf_eq P k, List.drop_drop]; rfl

theorem fnOf_eq (P : Prog) (f : Nat) : fnOf P f = P[f]? := by
  rw [fnOf, blockOf_eq, List.getElem?_drop, Nat.div_add_mod]

/-- Is `f` in the set `m`? -/
def bitB (m f : Nat) : Bool := Nat.beq (Nat.land (Nat.shiftRight m f) 1) 1

/-- The set `m` and `f`. -/
def bitSet (m f : Nat) : Nat := Nat.lor m (Nat.shiftLeft 1 f)

theorem bitB_eq (m f : Nat) : bitB m f = m.testBit f := by
  have h : ∀ x : Nat, Nat.beq x 1 = decide (x = 1) := fun x => by
    rw [Bool.eq_iff_iff, Nat.beq_eq, decide_eq_true_eq]
  show Nat.beq ((m >>> f) &&& 1) 1 = _
  rw [h, Nat.and_one_is_mod, Nat.testBit_eq_decide_div_mod_eq, Nat.shiftRight_eq_div_pow]

theorem bitB_zero (f : Nat) : bitB 0 f = false := by rw [bitB_eq, Nat.zero_testBit]

theorem bitB_set (m f g : Nat) : bitB (bitSet m f) g = (bitB m g || decide (g = f)) := by
  show bitB (m ||| (1 <<< f)) g = _
  rw [bitB_eq, bitB_eq, Nat.testBit_or, Nat.shiftLeft_eq, Nat.one_mul, Nat.testBit_two_pow]
  congr 1
  exact decide_eq_decide.mpr eq_comm

/-- The set `m` and the members of a list, one at a time: the match has the
    kernel work each step's number out before the next. -/
def maskGo : List Nat → Nat → Nat
  | [], m => m
  | f :: L, m => match bitB m f with
    | true => maskGo L m
    | false => maskGo L (bitSet m f)

/-- The set of a list's members. -/
def maskOf (L : List Nat) : Nat := maskGo L 0

theorem maskGo_mem : ∀ {L : List Nat} {m g : Nat}, bitB (maskGo L m) g = true → bitB m g = true ∨ g ∈ L
  | [], _, _, h => .inl h
  | f :: L, m, g, h => by
    simp only [maskGo] at h
    split at h
    · exact (maskGo_mem h).imp_right (.tail _)
    · rcases maskGo_mem h with h | h
      · rw [bitB_set, Bool.or_eq_true, decide_eq_true_eq] at h
        rcases h with h | rfl
        · exact .inl h
        · exact .inr (.head _)
      · exact .inr (.tail _ h)

theorem maskOf_mem {L : List Nat} {g : Nat} (h : bitB (maskOf L) g = true) : g ∈ L := by
  rcases maskGo_mem h with h | h
  · rw [bitB_zero] at h; cases h
  · exact h

end C
