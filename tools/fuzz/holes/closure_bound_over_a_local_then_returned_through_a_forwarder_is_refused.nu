// closure_bound_over_a_local_then_returned_through_a_forwarder_is_refused: a closure bound over a local (`: g \ … s …`) and returned through a function that hands its argument back (`^ ( id g )`): `g`'s environment holds only the handle, as `^ g` finds.
// Closed: what a call hands back of a closure made elsewhere holds the handles its environment held, and the return is refused as `^ g` is.
// main d7284588e: accepted; AddressSanitizer: heap-use-after-free.
// map: §7.5 | A2 | rejected | - | AGORA-1680: a closure bound over a local
$ `stdlib/core/string.nu`

@ id ( @ i ) f → ( @ i ) { ^ f }

@ mk → ( @ i ) {
    : String s ( string_from `a local string long enough for the heap` )
    : ( @ i ) g \ → i { ^ ( string_len s ) }
    ^ ( id g )
}

@ main → i {
    : ( @ i ) f ( mk )
    ( nurl_println_int ( f ) )
    ^ 0
}
