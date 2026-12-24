// sink_parameter_with_a_field_taken_out_returned_in_a_literal_through_a_cursor: a field of a `sink` parameter is handed to a `sink`, then a `: ~` name of the parameter goes back to the caller in a literal.
// main 0ac27d483: rejected; with a local in the parameter's place accepted (ASan: heap-use-after-free).
// map: §7.6 | A1 | rejected | - | AGORA-1609: a literal reads the cursor it takes a value through
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String t String u }

: X { P p }

@ text → String { ^ ( string_from `a text long enough to be on the heap, surely` ) }

@ eat sink String x → v { ( nurl_println ( string_data x ) ) }

@ run sink P e → X {
    : ~ P a e
    ( eat . e t )
    ^ @ X { a }
}

@ main → i {
    : X w ( run @ P { ( text ) ( text ) } )
    ( nurl_println ( string_data . . w p u ) )
    ^ 0
}
