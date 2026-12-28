// closure_that_gives_away_a_matched_payload_and_the_option_read_after: a closure hands the payload that a match took out of `o` to a sink, and `o` is read after (AGORA-1947).
// map: §7.5 | A2 | rejected | - | AGORA-1947: a closure that gives away a payload a match named takes it out of its option
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ main → i {
    : ?String o @ ?String { T ( mk `a text long enough for the heap` ) }
    ?? o { T a → { : ( @ i ) g \ → i { ^ ( eat a ) } ( nurl_println_int ( g ) ) } F → {} }
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
