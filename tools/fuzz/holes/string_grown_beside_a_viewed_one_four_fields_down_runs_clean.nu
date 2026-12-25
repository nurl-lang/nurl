// string_grown_beside_a_viewed_one_four_fields_down_runs_clean: safe code grows a String four fields down in its parameter, and one in a field of an element; the caller's view of the String beside the first, and its handle of the element, stay good across the calls.
// The twin of string_grown_four_fields_down_by_a_call_ends_a_view_of_it and field_of_an_element_grown_by_a_call_ends_a_view_of_it.
// map: §2.10 | A2 | runs-clean | - | AGORA-1559: an effect's path in a summary leaves the fields beside it alone
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Row { String name i m }

: Zed { String s String near ( Vec Row ) rows i n }

: A { Zed z i n }

: B { A a i n }

: Res { B b i n }

@ grow Res r → v { ( string_push_str . . . . r b a z s `, and a good deal more text so the buffer has to move somewhere else` ) }

@ rename Res r → v { ( string_push_str . ( vec_at [Row] . . . . r b a z rows 0 ) name `, and a good deal more text so the buffer has to move somewhere else` ) }

@ rows → ( Vec Row ) {
    : ( Vec Row ) v ( vec_new [Row] )
    ( vec_push [Row] v @ Row { ( string_from `a name` ) 1 } )
    ^ v
}

@ main → i {
    : Res r @ Res { @ B { @ A { @ Zed { ( string_from `short` ) ( string_from `the one beside it` ) ( rows ) 1 } 1 } 1 } 1 }
    : s view ( string_data . . . . r b a z near )
    : Row row ( vec_at [Row] . . . . r b a z rows 0 )
    ( grow r )
    ( rename r )
    ( nurl_println view )
    ( nurl_println ( string_data . row name ) )
    ( nurl_println ( string_data . . . . r b a z s ) )
    ^ 0
}
