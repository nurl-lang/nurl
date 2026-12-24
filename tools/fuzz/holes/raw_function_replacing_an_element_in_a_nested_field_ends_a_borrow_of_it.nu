// raw_function_replacing_an_element_in_a_nested_field_ends_a_borrow_of_it: an `unsafe` function whose body uses raw memory gives an element of a Vec a new value, the Vec in a struct in a field of its `inout` parameter; the caller, safe code, holds the old element across the call.
// main 4552f6ad9: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: a raw function's change of what a parameter holds is one of the elements in the fields it names
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: In { ( Vec String ) items i n }

: Res { i fd In in }

unsafe @ touch inout Res r → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( vec_set [String] . . r in items 0 ( string_from `another element, on the heap too` ) )
}

@ items → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `an element long enough to live on the heap` ) )
    ^ v
}

@ main → i {
    : ~ Res r @ Res { 1 @ In { ( items ) 1 } }
    : String e ( vec_at [String] . . r in items 0 )
    ( touch r )
    ( nurl_println ( string_data e ) )
    ^ 0
}
