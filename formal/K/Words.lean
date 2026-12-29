module

@[expose] public section

/-!
# How a certificate's Elab.lean writes the program's words (AGORA-1407)

Program.core as Lean data is a list of a few thousand lines of a few numbers
each. Written with brackets, Lean's elaborator makes and checks a term for
every word, twice what the numbers themselves cost; written with these, one
for every line, and one for 32 of them. `l3 a b c` is `[a, b, c]`, and `l9`
and `b32` go on with what follows.
-/

namespace K

def l1 (a : Nat) : List Nat := [a]
def l2 (a b : Nat) : List Nat := [a, b]
def l3 (a b c : Nat) : List Nat := [a, b, c]
def l4 (a b c d : Nat) : List Nat := [a, b, c, d]
def l5 (a b c d e : Nat) : List Nat := [a, b, c, d, e]
def l6 (a b c d e f : Nat) : List Nat := [a, b, c, d, e, f]
def l7 (a b c d e f g : Nat) : List Nat := [a, b, c, d, e, f, g]
def l8 (a b c d e f g h : Nat) : List Nat := [a, b, c, d, e, f, g, h]

/-- Eight words and the rest of the line. -/
def l9 (a b c d e f g h : Nat) (r : List Nat) : List Nat := a :: b :: c :: d :: e :: f :: g :: h :: r

/-- 32 lines and those after them. -/
def b32 (x0 x1 x2 x3 x4 x5 x6 x7 x8 x9 x10 x11 x12 x13 x14 x15 x16 x17 x18 x19 x20 x21 x22 x23 x24 x25 x26 x27
    x28 x29 x30 x31 : List Nat) (r : List (List Nat)) : List (List Nat) :=
  x0 :: x1 :: x2 :: x3 :: x4 :: x5 :: x6 :: x7 :: x8 :: x9 :: x10 :: x11 :: x12 :: x13 :: x14 :: x15 :: x16 :: x17 ::
  x18 :: x19 :: x20 :: x21 :: x22 :: x23 :: x24 :: x25 :: x26 :: x27 :: x28 :: x29 :: x30 :: x31 :: r

end K
