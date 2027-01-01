// AGORA-2246: a copy is read after the Vec it was copied out of was cleared,
// and after the name it was copied from got another value.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ twice [A] ( Vec A ) v → ( Vec A ) {
    : ( Vec A ) o ( vec_new [A] )
    ~ x v { ( vec_push [A] o ( mem_dup x ) ) ( vec_push [A] o ( mem_dup x ) ) }
    ^ o
}

@ main → i {
    : ( Vec i ) n ( vec_new [i] )
    ( vec_push [i] n 4 )
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `xy` ) )
    : String c ( mem_dup ( vec_at [String] v 0 ) )
    ( vec_clear [String] v )
    : ~ String d ( string_from `zz` )
    : String e ( mem_dup d )
    = d ( string_from `q` )
    ^ - + ( vec_len [i] ( twice [i] n ) ) + ( string_len c ) ( string_len e ) 6
}
