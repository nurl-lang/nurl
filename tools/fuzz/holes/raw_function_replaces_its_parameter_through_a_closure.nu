// raw_function_replaces_its_parameter_through_a_closure: an `unsafe` function whose closure hands its `inout` parameter's field to a function that gives it a new value: the view its caller holds of the old one was read after that was released.
// map: §2.10 | A2 | rejected | - | AGORA-1810
$ `stdlib/core/string.nu`

: H { String a i n }

@ another inout String x → v { = x ( string_from `another text long enough for the heap` ) }

@ run ( @ v ) g → v { ( g ) }

unsafe @ f inout H h → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( run \ → v { ( another . h a ) } )
}

@ main → i {
    : ~ H r @ H { ( string_from `a text long enough for the heap` ) 1 }
    : s view ( string_data . r a )
    ( f r )
    ( nurl_println view )
    ^ 0
}
