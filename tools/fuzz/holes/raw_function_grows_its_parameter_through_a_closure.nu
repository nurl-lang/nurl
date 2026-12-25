// raw_function_grows_its_parameter_through_a_closure: an `unsafe` function whose closure grows the caller's String: the summary its callers go by said nothing of it, and a view they hold across the call was read after the buffer had moved.
// map: §2.10 | A2 | rejected | - | AGORA-1810
$ `stdlib/core/string.nu`

unsafe @ grow String s → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    : ( @ v ) g \ → v { ( string_push_str s `, and a good deal more text than there was room for before, so that the buffer moves away` ) }
    ( g )
}

@ main → i {
    : String r ( string_from `short` )
    : s view ( string_data r )
    ( grow r )
    ( nurl_println view )
    ^ 0
}
