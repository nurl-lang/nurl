// closure_gives_away_its_copy_of_a_second_name_of_an_inout_parameter_runs_clean: `: String z a  : ( @ i ) g \ → i { ^ ( eat z ) }`, `a` an `inout` parameter, which is given a new value after `g` ran.
// Closed: the closure's env was lent `a`'s value, so its own copy was released by nobody. AGORA-1918. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | a closure that gives away a name that only lends holds a copy of its own
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ f inout String a → i {
    : String z a
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i r ( g )
    = a ( st 3 )
    ^ r
}

@ main → i {
    : ~ String p ( st 1 )
    ( nurl_println_int ( f p ) )
    = p ( st 5 )
    ( nurl_println_int ( string_len p ) )
    ^ 0
}
