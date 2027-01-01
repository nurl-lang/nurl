// callee_runs_a_copy_of_a_closure_it_was_lent_refused: a function runs the closure that it read out of the Rc it was handed: it replaces what is viewed
// Only the parameter itself, and a second name of it, counted for the caller's closure; a copy did not.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a function runs the closure that it read out of the Rc it was handed: it replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ run ( Rc ( @ i ) ) x → i { : ( @ i ) g ( rc_get [( @ i )] x ) ^ ( g ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( Rc ( @ i ) ) h ( rc_new [( @ i )] \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 } )
    : i y ( run h )
    ^ + y ( first w )
}
