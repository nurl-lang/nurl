// literal_over_a_local_of_views_kept_by_copy_past_the_viewed_text: as literal_over_a_local_kept_by_copy_in_an_rc_payload_runs_clean, the local a Vec of views of a text that ends before the Rc is read. The copy has a Vec of its own, and in it the same views.
// map: §2.10 | A2 | rejected | - | AGORA-1798: a copy of an argument holds the views of what a literal names, whose source must outlive it
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: N { ? ( Vec s ) up i n }

@ set_up ( Rc N ) t ? ( Vec s ) m → v {
    : ~ N x ( rc_take [N] t )
    = . x up m
    ( rc_restore [N] t x )
}

@ words String a → ( Vec s ) {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v ( string_data a ) )
    ^ v
}

@ main → i {
    : ( Rc N ) t ( rc_new [N] @ N { @ ?( Vec s ) { F } 1 } )
    {
        : String loc ( string_from `a text long enough to be on the heap for sure` )
        : ( Vec s ) c ( words loc )
        ( set_up t @ ?( Vec s ) { T c } )
    }
    : N x ( rc_get [N] t )
    ?? . x up {
        T v → { ( nurl_println ( vec_at [s] v 0 ) ) }
        F → {}
    }
    ^ 0
}
