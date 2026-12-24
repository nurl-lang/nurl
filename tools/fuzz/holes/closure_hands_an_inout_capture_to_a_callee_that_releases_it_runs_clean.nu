// closure_hands_an_inout_capture_to_a_callee_that_releases_it_runs_clean: `@ take String a → i { … ( string_free a ) … }` is given an `inout` parameter captured by a closure
// The callee is not declared to take it; what the body hands on is a copy, and the value stays the caller's. On main c2d72a573 the caller read the released string.
// map: §7.5 | A1 | runs-clean | - | AGORA-1526: a closure hands over a copy of an `inout` parameter
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ take String a → i { : i n ( string_len a ) ( string_free a ) ^ n }

@ outer inout String s → i {
    : ( @ i ) g \ → i { ^ ( take s ) }
    ^ + ( g ) ( string_len s )
}

@ main → i {
    : ~ String z ( mk 1 )
    ( nurl_println_int ( outer z ) )
    ( nurl_println ( string_data z ) )
    ^ 0
}
