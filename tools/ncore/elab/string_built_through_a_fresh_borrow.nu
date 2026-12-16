// (AGORA-1298) A String a function builds itself (`string_from`, then moved
// into its binding) changed through a fresh borrow of it: `edit false`, a
// change its callers do not see as one through a borrow; a Vec of its own
// reserved and shrunk the same way. A parameter it only reads is no frame
// owner.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ build s w → i {
    : ~ String line ( string_from w )
    ( string_push_str line `-x` )
    ( string_push_char line 33 )
    ^ ( string_len line )
}

@ grow → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ( vec_reserve [i] v 8 )
    ( vec_shrink_to_fit [i] v )
    ( vec_truncate [i] v 0 )
    ^ ( vec_len [i] v )
}

@ main → i {
    ^ - + ( build `ab` ) ( grow ) 5
}
