// closure_that_gives_away_a_copy_of_a_matched_payload_runs_clean: the closure hands a copy on, `( eat ( mem_dup a ) )`: it runs twice, and `o` keeps its own (AGORA-1947).
// map: §7.5 | A2 | runs-clean | - | AGORA-1947: a closure that gives away a copy of a payload leaves its option
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ main → i {
    : ?String o @ ?String { T ( mk `a text long enough for the heap` ) }
    ?? o { T a → { : ( @ i ) g \ → i { ^ ( eat ( mem_dup a ) ) } ( nurl_println_int + ( g ) ( g ) ) } F → {} }
    ( nurl_println_int ?? o { T s → ( string_len s ) F → 0 } )
    ^ 0
}
