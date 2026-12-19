// An instance of a generic no declaration names is refused where it is
// written (AGORA-1367): `( Box A )` with stdlib/core/box.nu not imported
// compiled, and the LLVM verifier refused the module ("Cannot allocate
// unsized type"), with no source position. The diagnostic names the file
// that declares Box.
$ `stdlib/core/vec.nu`

: A { i x }
: B { ( Box A ) a }

@ main → i {
    : ( Vec B ) v ( vec_new [B] )
    ?? ( vec_pop [B] v ) { T b → { ^ 1 } F → { ^ 0 } }
}
