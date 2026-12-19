// A plain struct written as a generic (CodeRabbit on github#3080): `Foo`
// takes no type arguments, so `( Foo A )` names no type. Refused where it
// is written (AGORA-1367), not by the LLVM verifier.
: Foo { i x }
: B { ( Foo A ) a }

@ main → i { ^ 0 }
