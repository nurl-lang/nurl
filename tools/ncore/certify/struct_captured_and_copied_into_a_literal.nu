// (AGORA-2258) A closure that makes a struct of a struct it captured: the
// literal has a copy, and the environment keeps its own for the next run.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Ag { ( Vec i ) k String t }

: Part { i nr Ag ag }

@ twice ( @ v inout ( Vec Part ) ) f → i {
    : ~ ( Vec Part ) v ( vec_new [Part] )
    ( f v )
    ( f v )
    ^ ( vec_len [Part] v )
}

@ main → i {
    : Ag ag @ Ag { ( vec_new [i] ) ( string_from `t` ) }
    : i me 1
    ^ - ( twice \ inout ( Vec Part ) ps → v { ( vec_push [Part] ps @ Part { me ag } ) } ) 2
}
