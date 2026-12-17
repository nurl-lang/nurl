// A function that hands back a closure taking an `inout` parameter takes
// no `inout` parameter itself: its arguments are ordinary values, a
// closure literal among them (AGORA-1317). nurlc read the result type's
// `inout` positions as the function's own and refused the call ("inout
// argument to 'twice' must be a mutable ': ~' binding").

: P { i pos }

// A parser step run twice, the second after the first: the returned
// closure captures `step` and changes the state it is handed.
@ twice i k ( @ i inout P ) step → ( @ i inout P ) {
    ^ \ inout P q → i {
        : i a ( step q )
        : i b ( step q )
        ^ + + a b k
    }
}

@ main → i {
    : ( @ i inout P ) both ( twice 100 \ inout P q → i { = . q pos + . q pos 1 ^ . q pos } )
    : ~ P p @ P { 0 }
    : i r ( both p )
    ( nurl_print ( nurl_str_int r ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int . p pos ) ) ( nurl_print `\n` )
    ^ 0
}
