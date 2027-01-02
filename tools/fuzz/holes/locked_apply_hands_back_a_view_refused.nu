// locked_apply_hands_back_a_view_refused: locked_apply gives a view of the value, which locked_set replaces
// map: §2.11 | A2 | rejected | - | AGORA-2270: locked_apply gives a view of the value, which locked_set replaces
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Locked ( Vec i ) ) c ( locked_new [( Vec i )] ( mk 7 ) ) : ( Slice i ) d ( locked_apply [( Vec i ) ( Slice i )] c \ inout ( Vec i ) x → ( Slice i ) { ^ ( slice_from_vec [i] x ) } )
    ( locked_set [( Vec i )] c ( mk 8 ) )
    : i y ( first d )
    ( nurl_println_int y )
    ^ 0
}
