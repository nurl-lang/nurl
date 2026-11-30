// diag_holder_field_view_outlives_replaced_owner.nu — a struct literal that
// holds a view borrows what that view points into, but a field it was given
// whole — an Arc or a Vec a call made — owns storage of its own. A view of
// that field stored into the struct (directly, or bound first) ends where the
// field is given a new value, which releases the old one: reading the struct
// after it is rejected, as for a field an owner binding was stored into.

$ `stdlib/std/arc.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Arc ( Vec i ) ) a ( Slice i ) s }
: V { ( Vec i ) a ( Slice i ) s }

@ one i x → ( Vec i ) {
    : ( Vec i ) r ( vec_new [i] )
    ( vec_push [i] r x )
    ^ r
}

// The Arc's payload viewed through the field, stored into a sibling field.
@ arc_direct → i {
    : ( Vec i ) e ( one 7 )
    : ~ W y @ W { ( arc_new [( Vec i )] ( one 5 ) ) ( slice_from_vec [i] e ) }
    = . y s ( slice_from_vec [i] ( arc_get [( Vec i )] . y a ) )
    = . y a ( arc_new [( Vec i )] ( one 9 ) )
    ^ ( slice_at [i] . y s 0 )
}

// …bound to a local first, then stored.
@ arc_bound_first → i {
    : ( Vec i ) e ( one 7 )
    : ~ W y @ W { ( arc_new [( Vec i )] ( one 5 ) ) ( slice_from_vec [i] e ) }
    : ( Slice i ) t ( slice_from_vec [i] ( arc_get [( Vec i )] . y a ) )
    = . y s t
    = . y a ( arc_new [( Vec i )] ( one 9 ) )
    ^ ( slice_at [i] . y s 0 )
}

// A Vec field given a call's result.
@ vec_direct → i {
    : ( Vec i ) e ( one 7 )
    : ~ V y @ V { ( one 5 ) ( slice_from_vec [i] e ) }
    = . y s ( slice_from_vec [i] . y a )
    = . y a ( one 9 )
    ^ ( slice_at [i] . y s 0 )
}

// A Vec field an owner binding was stored into, its view bound first.
@ vec_bound_first → i {
    : ( Vec i ) e ( one 7 )
    : ( Vec i ) v ( one 5 )
    : ~ V y @ V { v ( slice_from_vec [i] e ) }
    : ( Slice i ) t ( slice_from_vec [i] . y a )
    = . y s t
    = . y a ( one 9 )
    ^ ( slice_at [i] . y s 0 )
}

@ main → i {
    ( nurl_println_int ( arc_direct ) )
    ( nurl_println_int ( arc_bound_first ) )
    ( nurl_println_int ( vec_direct ) )
    ( nurl_println_int ( vec_bound_first ) )
    ^ 0
}
