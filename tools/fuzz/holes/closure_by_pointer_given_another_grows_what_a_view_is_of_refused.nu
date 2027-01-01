// closure_by_pointer_given_another_grows_what_a_view_is_of_refused: a closure that runs the one a changeable binding holds, and gives it another on some runs: the one it finds replaces what is viewed
// What the body gives the binding was taken for all it may run.
// map: §2.10 | A2 | rejected | - | AGORA-2254: a closure that runs the one a changeable binding holds, and gives it another on some runs: the one it finds replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ~ ( @ i ) h \ → i { ^ 0 }
    : ( @ i ) g0 \ → i { ? > ( nurl_argc ) 8 { = h \ → i { ^ 3 } } {} ^ ( h ) }
    : ( @ i ) g1 \ → i { ^ ( g0 ) }
    = h \ → i { ( rc_set [( Vec i )] r ( vec_new [i] ) ) ^ 0 }
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : i y ( g1 )
    ^ + y ( first w )
}
