// vec_map_hands_back_views_of_the_elements_refused: vec_map gives views of the elements, and the Vec is cleared
// map: §2.11 | A2 | rejected | - | AGORA-2270: vec_map gives views of the elements, and the Vec is cleared
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Vec ( Vec i ) ) c ( vec_new [( Vec i )] ) ( vec_push [( Vec i )] c ( mk 7 ) ) : ( Vec ( Slice i ) ) d ( vec_map [( Vec i ) ( Slice i )] c \ ( Vec i ) x → ( Slice i ) { ^ ( slice_from_vec [i] x ) } )
    ( vec_clear [( Vec i )] c )
    : i y ( first ( vec_at [( Slice i )] d 0 ) )
    ( nurl_println_int y )
    ^ 0
}
