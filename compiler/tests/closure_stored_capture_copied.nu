// closure_stored_capture_copied.nu — a closure stored into a struct is
// given its own deep copy of each capture when it is stored
// (`nurl_closure_adopt`, docs/MEMORY.md §2.12): reading the captured value
// afterwards, or releasing it, leaves the stored closure running on its
// copy. The borrow walk refused both; the ownership engine, which decides
// since AGORA-877, accepts them, and they run clean under ASan.

$ `stdlib/core/vec.nu`

: Box { ( @ i ) f }

// In a struct literal.
@ literal → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 41 )
    : Box b @ Box { \ → i { ^ ( vec_len [i] a ) } }
    ( nurl_println_int ( vec_len [i] a ) )
    ( vec_free [i] a )
    : ( @ i ) g . b f
    ^ ( g )
}

// Through a field assignment.
@ field_store → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 41 )
    : ~ Box b @ Box { \ → i { ^ 0 } }
    = . b f \ → i { ^ ( vec_len [i] a ) }
    ( vec_free [i] a )
    : ( @ i ) g . b f
    ^ ( g )
}

@ main → i {
    ^ + ( literal ) ( field_store )
}
