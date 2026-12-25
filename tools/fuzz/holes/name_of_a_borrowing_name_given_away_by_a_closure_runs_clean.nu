// name_of_a_borrowing_name_given_away_by_a_closure_runs_clean: `: ~ H v p : H z v`, and a
// closure gives `z` away when it runs: `z` takes the value from `p`, a parameter, a
// `sink` one or a local, though `v` between them only borrows it.
// map: §2.3, §2.4 | A2 | runs-clean | - | the closure stopped the program on its first run, "a closure that gave away a value it captured was run again" (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ parameter H p → i {
    : ~ H v p
    : H z v
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ parameter_on_some_runs b c H p → i {
    : ~ H v p
    ? c { = v p } {}
    : H z v
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ? c ( g ) 0
}

@ sink_parameter sink H p → i {
    : ~ H v p
    = v p
    : H z v
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ local → i {
    : H p ( mk 4 )
    : ~ H v p
    : H z v
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ main → i {
    ( check == ( parameter ( mk 1 ) ) 1 `a parameter` )
    ( check == ( parameter_on_some_runs T ( mk 2 ) ) 2 `given back on this run` )
    ( check == ( parameter_on_some_runs F ( mk 2 ) ) 0 `not given back, nor away` )
    ( check == ( sink_parameter ( mk 3 ) ) 3 `a sink parameter` )
    ( check == ( local ) 4 `a local` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
