// A closure of class `lent` (another closure captures it, so the program
// copies it) handed to a library function that runs it, `vec_each`: the
// library function's stub would not name the call its body makes, so the
// program is refused there (`stub: a library function handed a closure`),
// as C.Elab refuses it (review of #3020).
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 1 )
    : ( @ v i ) show \ i x → v { ( nurl_println_int x ) }
    : ( @ i ) twice \ → i {
        ( show 1 )
        ( show 2 )
        ^ 0
    }
    ( vec_each [i] xs show )
    ^ ( twice )
}
