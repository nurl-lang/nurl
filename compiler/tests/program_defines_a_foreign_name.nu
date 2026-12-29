// A NURL function that takes the name of a foreign function the standard
// library declares, with its signature (`sqrt`, libm's in
// stdlib/std/float.nu), defines that symbol for the whole program:
// `float_sqrt`'s call runs this body. Its core-IR summary has no `ffi=1`
// (it is no foreign function here: nurl-cert translates it as the
// program's own), where a declaration alone (`fabs`, `float_abs`'s) has
// one; core_ir.sh asks (AGORA-1307).
$ `stdlib/std/float.nu`

@ sqrt f x → f { ^ * x 0.5 }

@ main → i {
    : f r ( float_sqrt 16.0 )
    : f a ( float_abs - 0.0 2.0 )
    // (With a constant in the program's own call too: the optimiser knows what
    // libm's gives for one, and this is not libm's.)
    ( nurl_println_int # i ( sqrt 100.0 ) )
    ^ - + # i r # i a 10
}
