// closure_over_a_sink_parameter_handed_back_by_name: `@ go sink String x → ( @ i ) { : ( @ i ) k \ → i { ^ ( string_len x ) }  ^ k }`: the closure holds `x` as the function does, which releases it on the way out; the caller runs it after. Refused, as with a local in `x`'s place. (`^ \ → i { … }` takes `x` into its environment and is right.)
// map: §2.7, §7.5 | A2 | rejected | - | AGORA-1826
$ `stdlib/core/string.nu`

@ go sink String x → ( @ i ) {
    : ( @ i ) k \ → i { ^ ( string_len x ) }
    ^ k
}

@ main → i {
    : ( @ i ) r ( go ( string_from `a text long enough for the heap` ) )
    ( nurl_println_int ( r ) )
    ^ 0
}
