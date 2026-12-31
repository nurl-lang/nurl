// (AGORA-2208) vec_pop takes the last element out of the vector's memory and leaves its place empty.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a` ) )
    ( vec_push [String] v ( string_from `b` ) )
    ?? ( vec_pop [String] v ) {
        T x → { ( nurl_println ( string_data x ) ) }
        F → {}
    }
    ^ 0
}
