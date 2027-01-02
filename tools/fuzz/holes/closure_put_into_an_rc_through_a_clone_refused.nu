// closure_put_into_an_rc_through_a_clone_refused: a closure put into an Rc by rc_set through one handle and run through another
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure put into an Rc by rc_set through one handle and run through another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) ) : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( Rc ( @ v ) ) a ( rc_new [( @ v )] \ → v {} )
    : ( Rc ( @ v ) ) b2 ( rc_clone [( @ v )] a )
    ( rc_set [( @ v )] b2 \ → v { ( rc_set [( Vec i )] q ( mk 1 ) ) } )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( @ v ) h ( rc_get [( @ v )] a ) ( h )
    ^ ( first w )
}
