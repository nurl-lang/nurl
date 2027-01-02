// vec_append_of_views_refused: vec_append does not say that the one holds what the other held
// map: §2.11 | A2 | rejected | - | AGORA-2270: vec_append does not say that the one holds what the other held
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Vec i ) u ( mk 8 )
    : ( Vec ( Slice i ) ) c ( vec_new [( Slice i )] ) ( vec_push [( Slice i )] c ( slice_from_vec [i] v ) ) : ( Vec ( Slice i ) ) d ( vec_new [( Slice i )] ) ( vec_append [( Slice i )] d c )
    = v ( mk 9 )
    : i y ( first ( vec_at [( Slice i )] d 0 ) )
    ( nurl_println_int y )
    ^ 0
}
