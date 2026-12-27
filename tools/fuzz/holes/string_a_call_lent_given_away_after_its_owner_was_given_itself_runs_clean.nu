// string_a_call_lent_given_away_after_its_owner_was_given_itself_runs_clean: `: String k ( may c s )  = s s  ( eat k )  ( eat s )`: `( eat k )` is given a copy where `k` is lent `s`.
// Closed: `= s s` counted as a new value for `s`: `( eat k )` took the text itself, and `( eat s )` read it after it was released.
// AGORA-1914. ASan: heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | a value given to itself is no new one: what a name lent it gives away is a copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ may b c String x → String { ^ ? c x ( mk 7 ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ f b c → i {
    : ~ i r 0
    : ~ String s ( mk 1 )
    : String k ( may c s )
    = s s
    = r ( eat k )
    = r + r ( eat s )
    ^ r
}

@ main → i {
    ( nurl_println_int ( f T ) )
    ( nurl_println_int ( f F ) )
    ^ 0
}
