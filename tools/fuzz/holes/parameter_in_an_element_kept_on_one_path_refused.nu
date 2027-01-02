// parameter_in_an_element_kept_on_one_path_refused: a closure over the parameter is in a Vec on one path, and the element is kept
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure over the parameter is in a Vec on one path, and the element is kept
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ go ( Vec ( @ i ) ) fs sink ( @ i ) x b c → v {
    : ( Vec ( @ i ) ) q ( vec_new [( @ i )] )
    ? c { ( vec_push [( @ i )] q \ → i { ^ ( x ) } ) } { ( vec_push [( @ i )] q \ → i { ^ 1 } ) }
    ?? ( vec_pop [( @ i )] q ) { T g → { ( vec_push [( @ i )] fs g ) } F → {} }
}

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( go fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) F )
    ^ ( first w )
}
