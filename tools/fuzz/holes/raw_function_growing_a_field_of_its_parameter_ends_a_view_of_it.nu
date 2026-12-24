// raw_function_growing_a_field_of_its_parameter_ends_a_view_of_it: an `unsafe` function whose body uses raw memory grows a String in a field of its parameter; the caller, safe code, holds a view of that String across the call.
// Such a body is not read by the ownership engine: the walk answers that parameter 0 may be reallocated, and that was taken for the struct itself, which has no buffer, so nothing ended. It ends the views of every buffer the function names.
// main 4552f6ad9: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: a raw function's change of a parameter is one of the buffers in the fields it names
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Res { String name i fd }

unsafe @ grow Res r → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( string_push_str . r name `, and a good deal more text so the buffer has to move somewhere else` )
}

@ main → i {
    : Res r @ Res { ( string_from `a name long enough to live on the heap` ) 1 }
    : s view ( string_data . r name )
    ( grow r )
    ( nurl_println view )
    ^ 0
}
