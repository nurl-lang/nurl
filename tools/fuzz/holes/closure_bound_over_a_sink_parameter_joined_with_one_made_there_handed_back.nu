// closure_bound_over_a_sink_parameter_joined_with_one_made_there_handed_back: `: ( @ i ) k \ → i { ^ ( string_len x ) }  ^ ? c k \ → i { … x … }`: the closure made in the `^` owns its `x`, `k` holds it as the function does, which releases it on the way out. The one was taken to speak for both.
// map: §2.7, §7.5 | A2 | rejected | - | AGORA-1826
$ `stdlib/core/string.nu`

@ go sink String x b c → ( @ i ) {
    : ( @ i ) k \ → i { ^ ( string_len x ) }
    ^ ? c k \ → i { ^ + 1 ( string_len x ) }
}

@ main → i {
    : ( @ i ) r ( go ( string_from `a text long enough for the heap` ) T )
    ( nurl_println_int ( r ) )
    ^ 0
}
