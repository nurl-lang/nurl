// raw_function_reads_its_parameter_through_a_closure_runs_clean: an `unsafe` function whose closure only reads what its caller holds a view of: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1810
$ `stdlib/core/string.nu`

unsafe @ length String s → i {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    : ( @ i ) g \ → i { ^ ( string_len s ) }
    ^ ( g )
}

@ main → i {
    : String r ( string_from `a text long enough for the heap` )
    : s view ( string_data r )
    : i n ( length r )
    ( nurl_println view )
    ^ - n 31
}
