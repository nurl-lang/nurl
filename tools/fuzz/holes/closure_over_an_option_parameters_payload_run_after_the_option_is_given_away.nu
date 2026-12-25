// closure_over_an_option_parameters_payload_run_after_the_option_is_given_away:
// `cap` hands back a closure that views the payload of the option it was lent.
// AGORA-1830: nurlc refuses it; nurl-cert read `cap`'s result as its caller's own.
// map: §6.6 | A2 | rejected | - | a closure returned as a match arm over a parameter's payload, run after the option was given to a sink
$ `stdlib/core/string.nu`

@ cap ? String o → ( @ i ) {
    ^ ?? o { T s → \ → i { ^ ( string_len s ) } F → \ → i { ^ 0 } }
}

@ eat sink ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }

@ main → i {
    : ?String o @ ?String { T ( string_from `a field option value long enough for the heap` ) }
    : ( @ i ) c ( cap o )
    : i k ( eat o )
    ^ - + k ( c ) 88
}
