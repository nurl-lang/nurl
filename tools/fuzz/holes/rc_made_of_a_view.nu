// rc_made_of_a_view: an Rc is made of a view, and read after what it views was given another value
// `rc_new`'s declared summary says what its argument holds: where that is a view itself, it is held too.
// map: §2.13 | A2 | rejected | - | AGORA-2270: an Rc is made of a view, and read after what it views was given another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Slice i ) ) c ( rc_new [( Slice i )] ( slice_from_vec [i] v ) )
    = v ( vec_new [i] )
    ( nurl_println_int ( first ( rc_get [( Slice i )] c ) ) )
    ^ 0
}
