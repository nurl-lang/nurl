$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ keep String p → i {
    : ( Vec String ) v ( vec_new [String] )
    : String z p
    ( vec_push [String] v z )
    ^ ( vec_len [String] v )
}

@ main → i {
    : String a ( string_from `a text of its own, long enough` )
    ( nurl_println_int + ( keep a ) ( string_len a ) )
    ^ 0
}
