// callee_hands_one_closure_to_another_that_runs_it_refused: a function hands one of its closure arguments to the other, which runs it: it replaces what is viewed
// As closure_argument_runs_the_elements_it_is_handed_refused.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a function hands one of its closure arguments to the other, which runs it: it replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ apply ( @ i ) x ( @ v ( @ i ) ) f → v { ( f x ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( apply \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 } \ ( @ i ) g → v { : i y ( g ) } )
    ^ ( first w )
}
