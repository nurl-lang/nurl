module
public import C.CertG
public import K.Cert
meta import K.Pass

@[expose] public section

/-!
# …of a program with threads, or with globals set at start (AGORA-1407)

`C/Cert3.lean`, `C/Complete3.lean`, `C/CertG.lean`; the functions
`K/Cert.lean` has the forms of are taken from there.
-/

kernel_form C.certOK3B C.certOK3BA C.certOKGB C.certOKGBA C.certOKGHA
