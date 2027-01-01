// AGORA-2244: a function stores over an element of the Vec it is handed, and
// its caller reads the element it held from before. No certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ rename inout ( Vec String ) v → v { ( vec_put [String] v 0 ( string_from `new` ) ) }

@ main → i {
    : ~ ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `old` ) )
    : String x ( vec_at [String] v 0 )
    ( rename v )
    ^ - ( string_len x ) 3
}
