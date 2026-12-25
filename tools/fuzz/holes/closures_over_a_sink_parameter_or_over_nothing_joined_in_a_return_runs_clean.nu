// closures_over_a_sink_parameter_or_over_nothing_joined_in_a_return_runs_clean: `^ ? c \ → i { … x … } \ → i { ^ 7 }`, `x` a `sink` parameter: each closure is made where it is handed back, and the one that captures `x` owns it.
// map: §2.7, §7.5 | A2 | runs-clean | - | AGORA-1826
$ `stdlib/core/string.nu`

@ or_nothing sink String x b c → ( @ i ) { ^ ? c \ → i { ^ ( string_len x ) } \ → i { ^ 7 } }

@ or_a_number sink String x b c → ( @ i ) {
    : i n 5
    ^ ? c \ → i { ^ + n ( string_len x ) } \ → i { ^ n }
}

@ in_both sink String x b c → ( @ i ) { ^ ? c \ → i { ^ ( string_len x ) } \ → i { ^ + 1 ( string_len x ) } }

@ tx → String { ^ ( string_from `a text long enough for the heap` ) }

@ sum b c → i {
    : ( @ i ) a ( or_nothing ( tx ) c )
    : ( @ i ) b ( or_a_number ( tx ) c )
    : ( @ i ) d ( in_both ( tx ) c )
    ^ + + ( a ) ( b ) ( d )
}

@ main → i {
    ? | != ( sum T ) 98 != ( sum F ) 44 { ( nurl_eprintln `probe check failed: a closure read a wrong text` ) } {}
    ^ 0
}
