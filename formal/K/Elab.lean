module
public import C.ElabParts
public import K.Loops
public import K.Words
meta import K.Pass

@[expose] public section

/-!
# What the kernel runs for a certificate's Elab.lean (AGORA-1407)

The checks that Program.lean's term is the one `C.Elab.elabIR` builds from
the program's words, whole (`C/Elab.lean`) and in parts (`C/ElabParts.lean`),
in the form `K/Pass.lean` writes: `K.elabIs_of` and the rest take the second
form's answer to the first's, whose theorems (`C.Elab.elabIs_sound` …) say
what it means.
-/

/-- `restB` of a program with globals set at start and no parameter marked
    (what `C.Elab.elabIRG_of` asks). -/
@[reducible] def C.Elab.restGB (ir : IR) (A : List Nat) (cond : Bool) (P : A2.Prog) (n : Nat)
    (D : List (Nat × A2.Ty)) (thr : Bool) (sp : List Nat) (e : A2.Stmt) : Bool :=
  (marksOf P).isEmpty && restB true ir A cond P n D thr sp e

kernel_form C.Elab.elabIs C.Elab.elabIsCond C.Elab.elabIs3 C.Elab.elabIs3Cond C.Elab.elabIsMarked C.Elab.elabIsG
  C.Elab.segB C.Elab.restB C.Elab.restGB
