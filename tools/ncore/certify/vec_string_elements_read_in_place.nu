$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// (AGORA-1301) A String element read in place by `vec_at`: lent (A2's
// `at`), read by callees that only read it, never copied.
@ len_at ( Vec String ) v i k → i {
    ^ ( string_len ( vec_at [String] v k ) )
}

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `hello` ) )
    ( vec_push [String] v ( string_from `world` ) )
    : ( Vec ( Vec i ) ) vv ( vec_new [( Vec i )] )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 3 )
    ( vec_push [( Vec i )] vv a )
    ( nurl_println ( string_data ( vec_at [String] v 1 ) ) )
    ^ + + ( len_at v 0 ) ( vec_len [i] ( vec_at [( Vec i )] vv 0 ) ) ( vec_at [i] ( vec_at [( Vec i )] vv 0 ) 0 )
}
