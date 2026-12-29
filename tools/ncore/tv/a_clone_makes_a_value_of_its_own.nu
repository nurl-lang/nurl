// (AGORA-2051) The clones nurlc writes: of a `String`, of a struct with two of them, and of a
// `Vec` of that struct. Each makes a value of its own, which its caller releases. selftest.sh
// has one hand back what it is given, leave a part, put one in twice and copy elements that
// own something with no clone of them.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Two { String a i n String b }

@ keep ( Vec Two ) v Two t → v { ( vec_push [Two] v ( mem_dup t ) ) }

@ main → i {
    : ( Vec Two ) v ( vec_new [Two] )
    : Two t @ Two { ( string_from `a` ) 1 ( string_from `b` ) }
    ( keep v t )
    : ( Vec Two ) w ( mem_dup v )
    ^ - ( vec_len [Two] w ) 1
}
