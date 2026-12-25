// A NURL function named after a C function the library declares defines that
// function for the whole program, so it is to be of the same kind: said where
// it is defined, before a call of the library's is found wrong (AGORA-1552).
$ `stdlib/std/float.nu`

@ floor f x f step → f { ^ x }

@ main → i { ^ # i ( floor 7.5 0.5 ) }
