// (AGORA-1656) The closure hands the Vec it captured to a function of the
// program's that pushes into it.
$ `stdlib/core/vec.nu`

@ add ( Vec i ) v i x → v { ( vec_push [i] v x ) }

@ twice ( @ i i ) f → i { ^ + ( f 1 ) ( f 2 ) }

@ main → i {
    : ( Vec i ) log ( vec_new [i] )
    : i r ( twice \ i x → i {
        ( add log x )
        ^ x
    } )
    ^ - + r ( vec_len [i] log ) 5
}
