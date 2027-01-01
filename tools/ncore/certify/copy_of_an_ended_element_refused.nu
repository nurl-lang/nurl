// AGORA-2246: a copy reads what it copies: of an element whose Vec was
// cleared, no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `xy` ) )
    : String x ( vec_at [String] v 0 )
    ( vec_clear [String] v )
    : String c ( mem_dup x )
    ^ - ( string_len c ) 2
}
