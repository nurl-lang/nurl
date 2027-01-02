// closure_handed_back_on_one_path_released_on_the_other: a function hands back the closure it took, or another: the `% Drop` of its capture replaces what is viewed
// As where it is kept.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function hands back the closure it took, or another: the `% Drop` of its capture replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ pick sink ( @ i ) x b q → ( @ i ) { : ~ ( @ i ) g \ → i { ^ 0 } ? q { = g x } {} ^ g }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( @ i ) g ( pick ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) F )
    ^ ( first w )
}
