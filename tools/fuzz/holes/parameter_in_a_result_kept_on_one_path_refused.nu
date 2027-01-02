// parameter_in_a_result_kept_on_one_path_refused: a closure over the parameter is in a result on one path, and its payload is kept
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure over the parameter is in a result on one path, and its payload is kept
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ pick b c ( @ i ) a ( @ i ) z → !( @ i ) i { ? c { ^ @ !( @ i ) i { T a } } {} ^ @ !( @ i ) i { T z } }

@ go ( Vec ( @ i ) ) fs sink ( @ i ) x b c → v {
    : ( @ i ) z \ → i { ^ 1 }
    ?? ( pick c x z ) { T g → { ( vec_push [( @ i )] fs g ) } F e → {} }
}

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    ( go fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) F )
    ^ ( first w )
}
