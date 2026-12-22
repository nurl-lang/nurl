// diag_view_read_after_a_raw_release_in_a_callee.nu — a `raw` function that
// releases what its parameter holds ends every view of it at the call. The
// runtime has two releases, `nurl_free` and `nurl_block_free`; a read
// through the old view is refused after either.

$ `stdlib/core/vec.nu`

raw @ let_go ( Vec i ) v → v { ( nurl_free . v ctl ) }

raw @ let_go_block ( Vec i ) v → v { ( nurl_block_free . v ctl ) }

unsafe @ read_after → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    : *i d ( vec_data [i] v )
    ( let_go v )
    ^ . d 0
}

unsafe @ read_after_block → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    : *i d ( vec_data [i] v )
    ( let_go_block v )
    ^ . d 0
}

@ main → i { ^ + ( read_after ) ( read_after_block ) }
