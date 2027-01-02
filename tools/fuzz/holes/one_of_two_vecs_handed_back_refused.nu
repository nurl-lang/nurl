// one_of_two_vecs_handed_back_refused: one of two parameters is handed back, and the other released
// map: §2.11 | A2 | rejected | - | AGORA-2270: one of two parameters is handed back, and the other released
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ pick b c sink ( Vec ( @ i ) ) a sink ( Vec ( @ i ) ) z → ( Vec ( @ i ) ) { ^ ? c a z }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec ( @ i ) ) ks ( vec_new [( @ i )] )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : ( Vec ( @ i ) ) v2 ( vec_new [( @ i )] ) ( vec_push [( @ i )] v2 ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) ) : ( Vec ( @ i ) ) k ( pick T ks v2 )
    ^ ( first w )
}
