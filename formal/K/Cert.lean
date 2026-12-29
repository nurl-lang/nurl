module
public import C.Complete
public import K.Loops
meta import K.Pass

@[expose] public section

/-!
# What the kernel runs for a certificate's verdict (AGORA-1407)

The checker of a program on one thread, with functions assumed or none
(`C/Cert.lean`, `C/Complete.lean`), in the form `K/Pass.lean` writes.
`K/Cert3.lean` has the checkers of the rest.
-/

namespace C

/-- The functions of a large program from the `a`-th, `n` of them (`C.AllTo.step`'s question). -/
@[reducible] def fnsB (P : A2.Prog) (a n : Nat) : Bool := rangeB (fnAtB P) a n

/-- …with the functions at `A` assumed. -/
@[reducible] def fnsBA (P : A2.Prog) (A : List Nat) (a n : Nat) : Bool := rangeB (fnAtBA P A) a n

end C

kernel_form C.certOK2B C.certOK2BA C.fnsB C.fnsBA
