// A closure's code changes a Vec of its own through a borrow: `vec_clear` of its local, and an own function's change through its parameter. The code changes elements through a borrow, and so its type's interface says it may (AGORA-1187).
$ `stdlib/core/vec.nu`

@ refill ( Vec i ) v i n → v {
    ( vec_clear [i] v )
    ( vec_push [i] v n )
}

@ main → i {
    : ( @ i ( Vec i ) ) count \ ( Vec i ) p → i {
        : ( Vec i ) r ( vec_new [i] )
        ( vec_push [i] r 1 )
        ( vec_clear [i] r )
        ( refill r ( vec_len [i] p ) )
        ^ ( vec_at [i] r 0 )
    }
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 1 )
    ( vec_push [i] w 2 )
    ^ ( count w )
}
