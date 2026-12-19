// A plain struct written as a generic (CodeRabbit on github#3080): `Foo`
// takes no type arguments, so `( Foo A )` names no type. Refused where it
// is written (AGORA-1367), not by the LLVM verifier; this module declares
// no generic at all, so it has no table of them to look the name up in.
: Foo { i x }
: A { i y }
: B { ( Foo A ) a }

@ main → i { ^ 0 }
