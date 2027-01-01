// AGORA-2244: an option read out of a Vec, in place and as a value.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ len_at ( Vec ? String ) v i k → i {
    ?? ( vec_at [? String] v k ) { T x → { ^ ( string_len x ) } F → { ^ 0 } }
}

@ value_at ( Vec ? i ) v i k → i { ^ ?? ( vec_at [? i] v k ) { T x → x F → 0 } }

@ main → i {
    : ( Vec ? String ) v ( vec_new [? String] )
    ( vec_push [? String] v @ ?String { T ( string_from `abc` ) } )
    ( vec_push [? String] v @ ?String { F } )
    : ( Vec ? i ) w ( vec_new [? i] )
    ( vec_push [? i] w @ ?i { T 4 } )
    : i n + + ( len_at v 0 ) ( len_at v 1 ) ( value_at w 0 )
    ^ ? == n 7 0 1
}
