// closure_field_store_after_owned_reassign.nu — a `: ~` struct binding
// made by one call that never lends and then given the result of another
// call that never lends still owns its value, so a closure may give one
// of its fields a new value through its pointer (AGORA-1227 review): the
// call identities of both values are kept, not dropped to "unknown". A
// value given under a condition from a call that lends answers per call
// on the path that took it.

$ `stdlib/core/string.nu`

: R { String b }

@ mk1 → R { ^ @ R { ( string_from `made by mk1, long enough for the heap` ) } }

@ mk2 → R { ^ @ R { ( string_from `made by mk2, long enough for the heap` ) } }

@ pick R a → R { ^ a }

@ go R a i c → i {
    : ~ R r ( mk1 )
    ? == c 1 { = r ( pick a ) } {}
    ( nurl_println ( string_data . r b ) )
    ^ 0
}

@ main → i {
    : ~ R r ( mk1 )
    : R s ( mk2 )
    = r s
    : ( @ v ) h \ → v { = . r b ( string_from `gamma, also long enough for the heap` ) }
    ( h )
    ( nurl_println ( string_data . r b ) )
    : R k ( mk2 )
    ( go k 0 ) ( go k 1 ) ( go k 0 )
    ( nurl_println ( string_data . k b ) )
    ^ 0
}
