// cursor_of_a_sink_parameter_or_a_payload_stored_into_a_literal_runs_clean: a `: ~` name holds a `sink` parameter's value on one path and a local option's payload on the other, and a struct literal takes it; neither is read after. Each String is released once.
// map: §7.6 | A1 | runs-clean | - | AGORA-1609: a cursor over a binding or a payload hands on whichever it is over, once
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/option.nu`

: W { String s }

@ run sink String e b c → i {
    : ?String o @ ?String { T ( string_from `a payload long enough to be on the heap` ) }
    : ~ String a e
    ? c { ?? o { T p → { = a p } F → {} } } {}
    : W w @ W { a }
    ^ ( string_len . w s )
}

@ main → i {
    ( nurl_println_int ( run ( string_from `a text long enough to be on the heap, surely` ) T ) )
    ( nurl_println_int ( run ( string_from `a text long enough to be on the heap, surely` ) F ) )
    ^ 0
}
