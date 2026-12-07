// vec_element_viewing_its_own_buffer_survives_a_sibling_removal_runs_clean: the guard of AGORA-1156: each element's slice views its own Vec (made where the element was a value of its own, then pushed); one element is removed and another's slice read
// map: §2.10 | A2 | runs-clean | - | guard: an element's view of its own parts goes with it; only a view of a sibling's is kept ended (AGORA-1156)
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: E { ( Vec u ) v ( Slice u ) s }
: R { ( Rc ( Vec u ) ) r ( Slice u ) s }

@ mk u b → E {
    : ( Vec u ) va ( vec_new [u] )
    ( vec_push [u] va b )
    : ( Slice u ) w ( slice_from_vec [u] va )
    ^ @ E { va w }
}

@ main → i {
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es ( mk 7 ) )
    ( vec_push [E] es ( mk 8 ) )
    ( vec_remove [E] es 0 )
    : ( Slice u ) s1 . ( vec_at [E] es 0 ) s
    ( nurl_println_int # i ( slice_byte s1 0 ) )
    : ( Vec R ) rs ( vec_new [R] )
    : ( Vec u ) vb ( vec_new [u] )
    ( vec_push [u] vb 9 )
    : ( Rc ( Vec u ) ) h ( rc_new [( Vec u )] vb )
    : ( Slice u ) w ( slice_from_vec [u] ( rc_get [( Vec u )] h ) )
    ( vec_push [R] rs @ R { h w } )
    ( vec_pop [R] rs )
    ^ 0
}
