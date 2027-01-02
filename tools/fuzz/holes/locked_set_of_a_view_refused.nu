// locked_set_of_a_view_refused: locked_set does not say that the Locked holds the view
// map: §2.11 | A2 | rejected | - | AGORA-2270: locked_set does not say that the Locked holds the view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Vec i ) u ( mk 8 )
    : ( Locked ( Slice i ) ) c ( locked_new [( Slice i )] ( slice_from_vec [i] u ) ) ( locked_set [( Slice i )] c ( slice_from_vec [i] v ) )
    = v ( mk 9 )
    : i y ( first ( locked_get [( Slice i )] c ) )
    ( nurl_println_int y )
    ^ 0
}
