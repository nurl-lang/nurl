// two_elements_of_one_vec_refused: the destructor of one element ends what that of the next reads
// map: §2.11 | A2 | rejected | - | AGORA-2270: the destructor of one element ends what that of the next reads
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Both { ? ( Slice i ) vw ( Rc ( Vec i ) ) q }

% Drop Both { @ drop Both d → v { ?? . d vw { T x → ( nurl_println_int ( first x ) ) F → {} } ( rc_set [( Vec i )] . d q ( mk 1 ) ) } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec Both ) hs ( vec_new [Both] )
    ( vec_push [Both] hs @ Both { @ ?( Slice i ) { F } ( rc_clone [( Vec i )] r ) } )
    ( vec_push [Both] hs @ Both { @ ?( Slice i ) { T ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) } ( rc_clone [( Vec i )] r ) } )
    ^ 0
}
