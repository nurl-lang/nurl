// enum_payload_with_a_destructor_of_its_own.nu — a one-pointer struct with a
// destructor the program wrote, a `% Drop` or an `S_drop`, is an enum's
// payload like any other: its destructor runs once for every value, one that
// holds a null pointer included, and one in a struct of its own. The enum,
// its uses and the destructors stand in either order.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ early s p → v {
    { : Post a @ Post { HasConn @ Conn { p } } ( show a ) }
    { : Post a @ Post { HasRaw @ Raw { p } } ( show a ) }
    { : Post a @ Post { HasWrap 1 @ Wrap { @ Raw { p } } } ( show a ) }
    ( nurl_println `` )
}

@ show Post q → v {
    ( nurl_print ?? q { HasConn _ → ` conn` HasRaw _ → ` raw` HasWrap _ _ → ` wrap` Free _ → ` free` } )
}

: | Post { HasConn Conn HasRaw Raw HasWrap i Wrap Free i }

: Wrap { Raw r }

: Conn { s p }

: Raw { s p }

@ main → i {
    ( early # s 0 )
    ( early `x` )
    ( late # s 0 )
    ( late `x` )
    ^ 0
}

@ Conn_drop sink Conn c → v { ( nurl_print ? == 0 # i . c p `[conn null]` `[conn]` ) }

% Drop Raw { @ drop Raw r → v { ( nurl_print ? == 0 # i . r p `[raw null]` `[raw]` ) } }

@ late s p → v {
    : ( Vec Post ) v ( vec_new [Post] )
    ( vec_push [Post] v @ Post { HasConn @ Conn { p } } )
    ( vec_push [Post] v @ Post { HasRaw @ Raw { p } } )
    ( vec_push [Post] v @ Post { HasWrap 2 @ Wrap { @ Raw { p } } } )
    ( vec_push [Post] v @ Post { Free 3 } )
    ( nurl_println ( nurl_str_int ( vec_len [Post] v ) ) )
}
