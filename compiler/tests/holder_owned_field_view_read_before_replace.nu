// holder_owned_field_view_read_before_replace.nu — a struct literal that holds
// a view, with an Arc field a call made: a view of that field's payload read
// before the field is given a new value, and one taken from the new value
// after it, are fine; so is the struct's own view, which points elsewhere.

$ `stdlib/std/arc.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Arc ( Vec i ) ) a ( Slice i ) s }

@ one i x → ( Vec i ) {
    : ( Vec i ) r ( vec_new [i] )
    ( vec_push [i] r x )
    ^ r
}

@ main → i {
    : ( Vec i ) e ( one 7 )
    : ~ W y @ W { ( arc_new [( Vec i )] ( one 5 ) ) ( slice_from_vec [i] e ) }
    : ( Slice i ) t ( slice_from_vec [i] ( arc_get [( Vec i )] . y a ) )
    ( nurl_println_int ( slice_at [i] t 0 ) )
    = . y a ( arc_new [( Vec i )] ( one 9 ) )
    ( nurl_println_int ( slice_at [i] . y s 0 ) )
    : ( Slice i ) u ( slice_from_vec [i] ( arc_get [( Vec i )] . y a ) )
    ( nurl_println_int ( slice_at [i] u 0 ) )
    ^ 0
}
