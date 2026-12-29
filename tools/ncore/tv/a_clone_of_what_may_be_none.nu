// (AGORA-2051) The clones nurlc writes of a value there may be none of, and of one that is one
// thing or another: what is there is copied, and what is not owns nothing. selftest.sh has
// them ask the wrong way round, hand back what is there, and copy one of the two alone.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Has { ? String a ! String String r }

@ keep ( Vec Has ) v Has t → v { ( vec_push [Has] v ( mem_dup t ) ) }

@ main → i {
    : ( Vec Has ) v ( vec_new [Has] )
    : Has t @ Has { @ ?String { T ( string_from `a` ) } @ !String String { F ( string_from `b` ) } }
    ( keep v t )
    ^ - ( vec_len [Has] v ) 1
}
