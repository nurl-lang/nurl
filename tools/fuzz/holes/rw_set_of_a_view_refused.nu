// rw_set_of_a_view_refused: rw_set does not say that the RwLocked holds the view
// map: §2.11 | A2 | rejected | - | AGORA-2270: rw_set does not say that the RwLocked holds the view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rwlock.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ mkh i n → ( RwLocked ( Slice i ) ) { : ( Vec i ) lv ( mk n ) : ( Slice i ) x ( slice_from_vec [i] lv ) : ( RwLocked ( Slice i ) ) h ( rw_new [( Slice i )] ( slice_empty [i] ) ) ( rw_set [( Slice i )] h x ) ^ h }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ~ String t ( string_from `a string long enough to own a heap buffer of its own 01234567890123456789` )
    : ( RwLocked ( Slice i ) ) h ( mkh 7 )

    : ( RGuard ( Slice i ) ) g9 ( rw_read [( Slice i )] h ) : ( Slice i ) z9 ( rguard_get [( Slice i )] g9 )
    ( nurl_println_int ( first z9 ) )
    ^ 0
}
