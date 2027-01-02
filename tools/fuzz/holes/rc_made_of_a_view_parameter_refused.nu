// rc_made_of_a_view_parameter_refused: rc_new of a parameter that is a view: the result is not said to hold it
// map: §2.11 | A2 | rejected | - | AGORA-2270: rc_new of a parameter that is a view: the result is not said to hold it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mkh ( Slice i ) x → ( Rc ( Slice i ) ) { ^ ( rc_new [( Slice i )] x ) }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Rc ( Slice i ) ) h ( mkh ( slice_from_vec [i] v ) )
    = v ( mk 9 )
    ^ ( first ( rc_get [( Slice i )] h ) )
}
