// field_of_an_element_grown_by_a_call_ends_a_view_of_it: safe code grows the String in a field of a Vec's element, the Vec in a struct in a field of its parameter; the caller holds a view of that String across the call.
// `r.in.rows[*].name` is four steps: the summary cut it at the element, where a buffer that moves is none.
// main 4552f6ad9: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: an effect's path in a summary keeps the field of an element it is in
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Row { String name i m }

: In { ( Vec Row ) rows i n }

: Res { In in i n }

@ grow Res r → v { ( string_push_str . ( vec_at [Row] . . r in rows 0 ) name `, and a good deal more text so the buffer has to move somewhere else` ) }

@ rows → ( Vec Row ) {
    : ( Vec Row ) v ( vec_new [Row] )
    ( vec_push [Row] v @ Row { ( string_from `a name` ) 1 } )
    ^ v
}

@ main → i {
    : Res r @ Res { @ In { ( rows ) 1 } 1 }
    : s view ( string_data . ( vec_at [Row] . . r in rows 0 ) name )
    ( grow r )
    ( nurl_println view )
    ^ 0
}
