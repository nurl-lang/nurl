// callee_runs_a_closure_it_was_lent_or_its_own_refused: a function runs the closure it was handed or one of its own: the one it was handed replaces what is viewed
// One body that was known hid that the other may be the caller's.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a function runs the closure it was handed or one of its own: the one it was handed replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ run ( @ i ) x → i { : ( @ i ) g ? > ( nurl_argc ) 0 x \ → i { ^ 0 } ^ ( g ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : i y ( run \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 } )
    ^ + y ( first w )
}
