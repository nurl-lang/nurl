// closure_that_gives_away_a_second_name_of_a_local_run_after_the_local_went: `: ~ String b h`, a closure that hands `b` to a sink, and `h` read after it was made (AGORA-1947).
// map: §7.5 | A2 | rejected | - | AGORA-1947: a closure that gives away a name of a whole local takes the local
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ main → i {
    : ~ String h ( mk `a text long enough for the heap` )
    : ~ String b h
    : ( @ i ) g \ → i { ^ ( eat b ) }
    ( nurl_println_int ( g ) )
    ( nurl_println_int ( string_len h ) )
    ^ 0
}
