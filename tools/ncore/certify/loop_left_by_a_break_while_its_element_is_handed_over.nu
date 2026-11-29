$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ wipe ( Vec String ) v → v { ( vec_clear [String] v ) }

@ main → i {
    : ( Vec ( Vec String ) ) vv ( vec_new [( Vec String )] )
    : ~ ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a string long enough for a heap buffer here` ) )
    ( vec_push [( Vec String )] vv t )
    : ~ ( Vec String ) t2 ( vec_new [String] )
    ( vec_push [String] t2 ( string_from `a second string long enough for a heap buffer` ) )
    ( vec_push [( Vec String )] vv t2 )
    ~ r vv {
        ( wipe r )
        ? == ( vec_len [String] r ) 0 { break } {}
    }
    ^ - ( vec_len [( Vec String )] vv ) 2
}
