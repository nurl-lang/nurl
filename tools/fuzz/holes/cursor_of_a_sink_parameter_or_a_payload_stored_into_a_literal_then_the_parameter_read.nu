// cursor_of_a_sink_parameter_or_a_payload_stored_into_a_literal_then_the_parameter_read: a `: ~` name holds a `sink` parameter's value on one path and a local option's payload on the other, a struct literal takes it, and the parameter is read under its own name.
// The literal moves the value out of whichever owns it, so the parameter is moved on some paths. The reference checker asked for owners of one kind only (all bindings, or all payloads) and took a mix of both for a copy.
// main 0ac27d483: accepted (runs clean: the literal's owner is still there); with a local in the parameter's place nurlc refuses it, the reference checker does not.
// map: §7.6 | A1 | rejected | - | AGORA-1609: a cursor over a binding or a payload hands on whichever it is over
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/option.nu`

: W { String s }

@ run sink String e b c → v {
    : ?String o @ ?String { T ( string_from `a payload long enough to be on the heap` ) }
    : ~ String a e
    ? c { ?? o { T p → { = a p } F → {} } } {}
    : W w @ W { a }
    ( nurl_println ( string_data . w s ) )
    ( nurl_println ( string_data e ) )
}

@ main → i {
    ( run ( string_from `a text long enough to be on the heap, surely` ) T )
    ( run ( string_from `a text long enough to be on the heap, surely` ) F )
    ^ 0
}
