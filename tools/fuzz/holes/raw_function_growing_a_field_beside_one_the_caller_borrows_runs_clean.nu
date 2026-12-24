// raw_function_growing_a_field_beside_one_the_caller_borrows_runs_clean: an `unsafe` function whose body uses raw memory grows one field of its parameter and names no other that holds a buffer: what the caller borrowed out of the other field stays good, and the grown field is read after the call.
// The twin of raw_function_growing_a_field_of_its_parameter_ends_a_view_of_it: what the walk says of the whole parameter is held to the fields the body names.
// map: §2.10 | A2 | runs-clean | - | AGORA-1559: a raw function's change of a parameter leaves the fields it does not name alone
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Res { String name i fd ( Vec String ) items }

unsafe @ grow inout Res r → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    = . r fd + . r fd 1
    ( string_push_str . r name `, and a good deal more text so the buffer has to move somewhere else` )
}

@ items → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `an element long enough to live on the heap` ) )
    ^ v
}

@ main → i {
    : ~ Res r @ Res { ( string_from `a name long enough to live on the heap` ) 1 ( items ) }
    : String e ( vec_at [String] . r items 0 )
    : s view ( string_data e )
    ( grow r )
    ( nurl_println ( string_data e ) )
    ( nurl_println view )
    ( nurl_println ( string_data . r name ) )
    ( nurl_println_int . r fd )
    ^ 0
}
