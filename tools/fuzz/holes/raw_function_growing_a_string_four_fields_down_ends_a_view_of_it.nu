// raw_function_growing_a_string_four_fields_down_ends_a_view_of_it: as string_grown_four_fields_down_by_a_call_ends_a_view_of_it, the callee a function whose body uses raw memory, called through a safe one.
// main 4552f6ad9: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: a raw function's change of a parameter is one of the buffers it names, however deep
$ `stdlib/core/string.nu`

: Zed { String s i n }

: A { Zed z i n }

: B { A a i n }

: Res { B b i n }

unsafe @ grow Res r → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( string_push_str . . . . r b a z s `, and a good deal more text so the buffer has to move somewhere else` )
}

@ pass Res r → v { ( grow r ) }

@ main → i {
    : Res r @ Res { @ B { @ A { @ Zed { ( string_from `short` ) 1 } 1 } 1 } 1 }
    : s view ( string_data . . . . r b a z s )
    ( pass r )
    ( nurl_println view )
    ^ 0
}
