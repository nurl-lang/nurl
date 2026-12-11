// closure_field_store_after_owned_reassign.nu — a `: ~` struct binding
// made by one call that never lends and then given the result of another
// call that never lends still owns its value, so a closure may give one
// of its fields a new value through its pointer (AGORA-1227 review): the
// call identities of both values are kept, not dropped to "unknown". A
// value given under a condition from a call that lends answers per call
// on the path that took it. So does a binding given, in one arm only,
// another binding bound from a call that hands back its argument on some
// calls and a fresh value on others, and one itself bound from such a call
// given another such binding in one arm (its slot then names both calls,
// past the arm): every outcome runs clean.

$ `stdlib/core/string.nu`

: R { String b }

@ mk1 → R { ^ @ R { ( string_from `made by mk1, long enough for the heap` ) } }

@ mk2 → R { ^ @ R { ( string_from `made by mk2, long enough for the heap` ) } }

@ pick R a → R { ^ a }

@ either R a i c → R {
    ? == c 0 { ^ ( mk2 ) } {}
    ^ ( pick a )
}

@ go R a i c → i {
    : ~ R r ( mk1 )
    ? == c 1 { = r ( pick a ) } {}
    ( nurl_println ( string_data . r b ) )
    ^ 0
}

@ go2 R a i c i d → i {
    : ~ R r ( mk1 )
    : R s ( either a c )
    ? == d 1 { = r s } {}
    ( nurl_println ( string_data . r b ) )
    ^ 0
}

@ go3 R a R k i c i e i d → i {
    : ~ R r ( either a c )
    : R s ( either k e )
    ? == d 1 { = r s } {}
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
    ( go2 k 0 0 ) ( go2 k 0 1 ) ( go2 k 1 0 ) ( go2 k 1 1 )
    : R k2 ( mk1 )
    : ~ i m 0
    ~ < m 8 {
        ( go3 k k2 & m 1 & >> m 1 1 & >> m 2 1 )
        = m + m 1
    }
    ( nurl_println ( string_data . k b ) )
    ^ 0
}
