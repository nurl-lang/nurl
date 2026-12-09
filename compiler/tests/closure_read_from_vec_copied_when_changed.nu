// closure_read_from_vec_copied_when_changed.nu — a closure read out of a
// local Vec (`( vec_at [( @ u64 u64 )] fs 0 )`) is lent while the Vec is
// unchanged, at no cost (agora #552). Where the Vec is cleared, freed or
// given a new element while the binding lives, the read copies it, so the
// call afterwards runs the copy. The borrow walk refused these; the
// ownership engine, which decides since AGORA-877, accepts them.

$ `stdlib/core/vec.nu`

@ mk u64 k → ( @ u64 u64 ) { ^ \ u64 x → u64 { ^ + x k } }

@ after_clear ( Vec u64 ) cap → u64 {
    : ( Vec ( @ u64 u64 ) ) fs ( vec_new [( @ u64 u64 )] )
    ( vec_push [( @ u64 u64 )] fs ( mk ( vec_at [u64] cap 0 ) ) )
    : ( @ u64 u64 ) f ( vec_at [( @ u64 u64 )] fs 0 )
    ( vec_clear [( @ u64 u64 )] fs )
    ^ ( f 1 )
}

@ after_free ( Vec u64 ) cap → u64 {
    : ( Vec ( @ u64 u64 ) ) fs ( vec_new [( @ u64 u64 )] )
    ( vec_push [( @ u64 u64 )] fs ( mk ( vec_at [u64] cap 0 ) ) )
    : ( @ u64 u64 ) f ( vec_at [( @ u64 u64 )] fs 0 )
    ( vec_free [( @ u64 u64 )] fs )
    ^ ( f 1 )
}

@ after_set ( Vec u64 ) cap → u64 {
    : ( Vec ( @ u64 u64 ) ) fs ( vec_new [( @ u64 u64 )] )
    ( vec_push [( @ u64 u64 )] fs ( mk ( vec_at [u64] cap 0 ) ) )
    : ( @ u64 u64 ) f ( vec_at [( @ u64 u64 )] fs 0 )
    ( vec_set [( @ u64 u64 )] fs 0 \ u64 y → u64 { ^ y } )
    ^ ( f 1 )
}

@ main → i {
    : ( Vec u64 ) cap ( vec_new [u64] )
    ( vec_push [u64] cap 7 )
    ^ # i + + ( after_clear cap ) ( after_free cap ) ( after_set cap )
}
