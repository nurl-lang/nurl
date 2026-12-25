// string_grown_four_fields_down_by_a_call_ends_a_view_of_it: safe code grows a String four fields down in its parameter; the caller holds a view of that String across the call.
// A summary kept three steps of an effect's path, and the effect was one on the struct there, which has no buffer: nothing ended. It keeps the fields that follow.
// main 4552f6ad9: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: an effect's path in a summary keeps every field of the value it is in
$ `stdlib/core/string.nu`

: Zed { String s i n }

: A { Zed z i n }

: B { A a i n }

: Res { B b i n }

@ grow Res r → v { ( string_push_str . . . . r b a z s `, and a good deal more text so the buffer has to move somewhere else` ) }

@ main → i {
    : Res r @ Res { @ B { @ A { @ Zed { ( string_from `short` ) 1 } 1 } 1 } 1 }
    : s view ( string_data . . . . r b a z s )
    ( grow r )
    ( nurl_println view )
    ^ 0
}
