// closures_filtered_by_a_callee: a function filters a Vec of closures and lets go of the copies: the `% Drop` of a capture replaces what is viewed
// The copies have the captures that have no copy.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function filters a Vec of closures and lets go of the copies: the `% Drop` of a capture replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ f ( Vec ( @ i ) ) x → v { : ( Vec ( @ i ) ) y ( vec_filter [( @ i )] x \ ( @ i ) c → b { ^ T } ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( f fs )
    ^ ( first w )
}
