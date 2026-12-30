module
public import C.CertG

@[expose] public section

/-!
# A refusal in one part (AGORA-2106)

A verdict asks first after each function of the program (`progOK2B`,
`progOK2BA`). `C/Parts.lean` joins the answers for ranges of them into the
verdict that accepts; the other way one range is enough: where it is not
accepted, no verdict that asks after the program's functions is. So the kernel
decides that range alone, and not the program up to it.
-/

namespace C
open A2

/-- A range within the first `n` that `p` does not accept. -/
theorem rangeB_refused {p : Nat → Bool} {a k n : Nat} (h : rangeB p a k = false) (hn : a + k ≤ n) :
    (List.range n).all p = false := by
  rw [Bool.eq_false_iff] at h ⊢
  exact fun hall => h (List.all_eq_true.mpr fun f hf =>
    List.all_eq_true.mp hall f (List.mem_range.mpr (Nat.lt_of_lt_of_le (List.mem_range'_1.mp hf).2 hn)))

theorem progOK2B_refused {P : Prog} {a k : Nat} (h : rangeB (fnAtB P) a k = false) (hn : a + k ≤ P.length) :
    progOK2B P = false := rangeB_refused h hn

theorem progOK2BA_refused {P : Prog} {A : List Nat} {a k : Nat} (h : rangeB (fnAtBA P A) a k = false)
    (hn : a + k ≤ P.length) : progOK2BA P A = false := by
  rw [progOK2BA, rangeB_refused h hn, Bool.and_false]

theorem certOK2B_refused {P : Prog} {s : Stmt} {nv a k : Nat} (h : rangeB (fnAtB P) a k = false)
    (hn : a + k ≤ P.length) : certOK2B P s nv = false := by
  simp only [certOK2B, progOK2B_refused h hn, Bool.false_and]

theorem certOK2BA_refused {P : Prog} {A : List Nat} {s : Stmt} {nv a k : Nat}
    (h : rangeB (fnAtBA P A) a k = false) (hn : a + k ≤ P.length) : certOK2BA P A s nv = false := by
  simp only [certOK2BA, progOK2BA_refused h hn, Bool.false_and]

/-- …of a program with threads. -/
theorem certOK3B_refused {P : Prog} {sp : List Nat} {s : Stmt} {nv a k : Nat} (h : rangeB (fnAtB P) a k = false)
    (hn : a + k ≤ P.length) : certOK3B P sp s nv = false := by
  simp only [certOK3B, certOK2B_refused h hn, Bool.false_and]

theorem certOK3BA_refused {P : Prog} {sp A : List Nat} {s : Stmt} {nv a k : Nat}
    (h : rangeB (fnAtBA P A) a k = false) (hn : a + k ≤ P.length) : certOK3BA P sp A s nv = false := by
  simp only [certOK3BA, certOK2BA_refused h hn, Bool.false_and]

/-- …with globals set at start. -/
theorem certOKGB_refused {P : Prog} {sp : List Nat} {D : List A3.Decl} {s : Stmt} {nv a k : Nat}
    (h : rangeB (fnAtB P) a k = false) (hn : a + k ≤ P.length) : certOKGB P sp D s nv = false := by
  simp only [certOKGB, certOK2B_refused h hn, Bool.false_and]

theorem certOKGBA_refused {P : Prog} {sp A : List Nat} {D : List A3.Decl} {s : Stmt} {nv a k : Nat}
    (h : rangeB (fnAtBA P A) a k = false) (hn : a + k ≤ P.length) : certOKGBA P sp A D s nv = false := by
  simp only [certOKGBA, certOK2BA_refused h hn, Bool.false_and]

end C
