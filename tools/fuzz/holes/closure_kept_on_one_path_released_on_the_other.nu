// closure_kept_on_one_path_released_on_the_other: a function keeps a closure on one path and lets go of it on the other: the `% Drop` of its capture replaces what is viewed
// Kept somewhere on one way out says nothing of the other (`join_loose`).
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function keeps a closure on one path and lets go of it on the other: the `% Drop` of its capture replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ maybe ( Vec ( @ i ) ) fs sink ( @ i ) x b keep → v { ? keep { ( vec_push [( @ i )] fs x ) } {} }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( maybe fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) F )
    ^ ( first w )
}
