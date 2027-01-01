// AGORA-2244: an element that a function hands back is read after the Vec it
// lies in was cleared. No certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ name_at ( Vec String ) v i k → String { ^ ( vec_at [String] v k ) }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `xy` ) )
    : String x ( name_at v 0 )
    ( vec_clear [String] v )
    ^ - ( string_len x ) 2
}
