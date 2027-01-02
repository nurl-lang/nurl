// fiber_local_set_of_a_view_refused: fiber_local_set does not say that the slot holds the view
// map: §2.11 | A2 | rejected | - | AGORA-2270: fiber_local_set does not say that the slot holds the view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fiber_local.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Vec i ) u ( mk 8 )
    : ( FiberLocal ( Slice i ) ) c ( fiber_local_new [( Slice i )] ) : ?( Slice i ) q ( fiber_local_set [( Slice i )] c @ ?( Slice i ) { T ( slice_from_vec [i] v ) } )
    = v ( mk 9 )
    : i y ?? ( fiber_local_get [( Slice i )] c ) { T x → ( first x ) F → 0 }
    ( nurl_println_int y )
    ^ 0
}
