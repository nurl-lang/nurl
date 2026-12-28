// closure_that_gives_away_a_payload_of_an_option_in_an_option: …out of an option in an option (AGORA-1947).
// map: §7.5 | A2 | rejected | - | AGORA-1947: a closure that gives away a payload a match named takes it out of its option
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ main → i {
    : ?? String o @ ?? String { T @ ?String { T ( mk `a text long enough for the heap` ) } }
    ?? o { T q → { ?? q { T a → { : ( @ i ) g \ → i { ^ ( eat a ) } ( nurl_println_int ( g ) ) } F → {} } } F → {} }
    ( nurl_println_int ?? o { T q → ?? q { T s → ( string_len s ) F → 0 } F → 0 } )
    ^ 0
}
